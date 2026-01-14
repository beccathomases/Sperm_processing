function [cntrsout2, status,opts_used] = get_head_update_30fps(Iold, I, cntrsin, thresh, opts)
%GET_HEAD_UPDATE_30FPS  Update multiple head positions from frame t-1 -> t.
%
% Strategy:
%   (1) Build candidate "dark + moving" blobs using Iold and I
%   (2) Assign each head to ONE blob (greedy, one-to-one) using a score
%   (3) Optional template-match fallback (normxcorr2) near previous location
%   (4) On failure: return NaN (or keep old, if opts.keepOldOnFail=true)
%
% Inputs
%   Iold, I  : grayscale frames (uint8 or convertible)
%   cntrsin  : 2 x N current positions [x;y] at time t-1 (may include NaN)
%   thresh   : global dark threshold factor; darkMask = I < thresh*mean(I)
%   opts     : struct with fields (all optional):
%       searchRad  (35)   px
%       maxStep    (20)   px (gate)
%       templRad   (10)   px
%       minArea    (10)   px^2
%       maxArea    (1500) px^2
%       motionQ    (0.985) quantile for absdiff motion threshold
%       dilateR    (2)    dilation radius for motion mask
%       useTemplateFallback (true)
%       minCorr    (0.15) NCC threshold
%       keepOldOnFail (true)
%       localRad   (8)    px (for local intensity gating)
%       localDarkFactor (0.98)  accept blob if blobMeanI <= localDarkFactor*localMean
%
% Outputs
%   cntrsout2 : 2 x N updated head positions [x;y]
%   status    : N x 1 code:
%                1 = blob match
%                2 = template fallback
%                0 = fail (kept old or NaN depending on keepOldOnFail)

if nargin < 5, opts = struct(); end

% ---- defaults (match your finalized parameters) ----
d.searchRad = 35;
d.maxStep   = 20;
d.templRad  = 10;
d.minArea   = 10;
d.maxArea   = 1500;
d.motionQ   = 0.985;
d.dilateR   = 2;
d.useTemplateFallback = true;
d.minCorr   = 0.15;
d.keepOldOnFail = true;
d.localRad  = 8;
d.localDarkFactor = 0.98;

% override defaults with opts
fn = fieldnames(d);
for k=1:numel(fn)
    if isfield(opts, fn{k}) && ~isempty(opts.(fn{k}))
        d.(fn{k}) = opts.(fn{k});
    end
end

Iold = uint8(Iold);
I    = uint8(I);

N = size(cntrsin,2);
cntrsout2 = NaN(2,N);
status    = zeros(N,1);

if N == 0 || all(~isfinite(cntrsin(:)))
    return
end

% -------------------------
% 1) Build candidate blobs
% -------------------------
Id = double(I);
Io = double(Iold);

% global dark mask (like your original idea, but with thresh you tuned)
mvf = mean(Id(:));
darkMask = (Id < thresh * mvf);

% motion mask from abs difference
D = abs(Id - Io);
thrM = quantile(D(:), d.motionQ);
motionMask = (D >= thrM);

if d.dilateR > 0
    motionMask = imdilate(motionMask, strel('disk', d.dilateR));
end

candMask = darkMask & motionMask;

% cleanup
candMask = bwareaopen(candMask, d.minArea);
candMask = imfill(candMask, 'holes');

CC = bwconncomp(candMask, 8);

blobs = [];  % rows: [x y area meanI]
if CC.NumObjects > 0
    props = regionprops(CC, I, 'Centroid','Area','MeanIntensity');

    keep = arrayfun(@(p) p.Area >= d.minArea && p.Area <= d.maxArea, props);
    props = props(keep);

    if ~isempty(props)
        blobs = zeros(numel(props),4);
        for j=1:numel(props)
            blobs(j,1:2) = props(j).Centroid;      % [x y]
            blobs(j,3)   = props(j).Area;
            blobs(j,4)   = props(j).MeanIntensity; % lower=darker
        end
    end
end

used = false(size(blobs,1),1);

% --------------------------------------
% 2) Assign blobs to heads (one-to-one)
% --------------------------------------
wDist = 1.0;
wDark = 0.15;  % small preference for darker blobs (soft)

[H,W] = size(I);

for i = 1:N
    xi = cntrsin(1,i);
    yi = cntrsin(2,i);

    if ~isfinite(xi) || ~isfinite(yi)
        continue
    end

    % compute local intensity threshold around old position (optional gating)
    localThr = inf; % "no gating" if patch fails
    if isfinite(d.localRad) && d.localRad > 0
        xr1 = max(1, round(xi - d.localRad)); xr2 = min(W, round(xi + d.localRad));
        yr1 = max(1, round(yi - d.localRad)); yr2 = min(H, round(yi + d.localRad));
        patch = double(I(yr1:yr2, xr1:xr2));
        if ~isempty(patch)
            localMean = mean(patch(:));
            localThr  = d.localDarkFactor * localMean;
        end
    end

    % ---- blob assignment ----
    if ~isempty(blobs)
        dx = blobs(:,1) - xi;
        dy = blobs(:,2) - yi;
        dist = hypot(dx,dy);

        ok = (dist <= d.searchRad) & ~used;

        % local intensity gate: blob mean intensity should be "dark enough"
        % (if localThr is finite)
        if isfinite(localThr)
            ok = ok & (blobs(:,4) <= localThr);
        end

        if any(ok)
            meanI = blobs(:,4);
            Iref = median(meanI(ok));
            darkScore = (meanI - Iref); % negative means darker than typical

            score = wDist*dist + wDark*darkScore;
            score(~ok) = inf;

            [~, jbest] = min(score);
            dmin = dist(jbest);

            % hard gate by maxStep (prevents wild jumps)
            if dmin <= d.maxStep
                cntrsout2(:,i) = blobs(jbest,1:2).';
                status(i) = 1;
                used(jbest) = true;
                continue
            end
        end
    end

    % ---- template fallback ----
    if d.useTemplateFallback
        [x2,y2,corrpk] = template_fallback(Iold, I, xi, yi, d.templRad, d.searchRad);

        if isfinite(corrpk) && corrpk >= d.minCorr
            % looser gate for template (but still bounded)
            if hypot(x2-xi, y2-yi) <= 2*d.maxStep
                cntrsout2(:,i) = [x2; y2];
                status(i) = 2;
                continue
            end
        end
    end

    % ---- fail ----
    if d.keepOldOnFail
        cntrsout2(:,i) = [xi; yi];
    else
        cntrsout2(:,i) = [NaN; NaN];
    end
    status(i) = 0;
end

opts_in   = opts;
opts_used = d;   % resolved defaults + overrides (truth)

% ... rest of code ...


end

% ==========================================================
function [x2,y2,corrpk] = template_fallback(Iold, I, x, y, rT, rSearch)
% Template match a patch from Iold around (x,y) into I near (x,y).
% Returns best-match center and peak NCC.

x2 = NaN; y2 = NaN; corrpk = NaN;

[H,W] = size(I);

x = round(x); y = round(y);

% template bounds in Iold
x1 = max(1, x-rT); x2t = min(W, x+rT);
y1 = max(1, y-rT); y2t = min(H, y+rT);
templ = double(Iold(y1:y2t, x1:x2t));

if numel(templ) < 25
    return
end

% search window in I
xs1 = max(1, x-rSearch); xs2 = min(W, x+rSearch);
ys1 = max(1, y-rSearch); ys2 = min(H, y+rSearch);
searchImg = double(I(ys1:ys2, xs1:xs2));

if any(size(searchImg) <= size(templ))
    return
end

C = normxcorr2(templ, searchImg);
[corrpk, idx] = max(C(:));
[ypeak, xpeak] = ind2sub(size(C), idx);

yoff = ypeak - size(templ,1);
xoff = xpeak - size(templ,2);

xtl = xoff + 1;
ytl = yoff + 1;

xc = xs1 + xtl - 1 + (size(templ,2)-1)/2;
yc = ys1 + ytl - 1 + (size(templ,1)-1)/2;

x2 = xc;
y2 = yc;
end
