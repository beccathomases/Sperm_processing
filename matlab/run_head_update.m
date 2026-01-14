close all; clear; clc;

foldername = 'Sperm_movie';

framesALL = 65315:65540;

thresh = 0.95;

show_progress = 10;      % frames

outdir = 'Tracks';
if ~exist(outdir,'dir'), mkdir(outdir); end

Spp = load('heads.mat');
pp = Spp.pp;          % N x 2 [x y]
cntrsin = pp.';       % 2 x N
ctrs_tot_out(:,:,1) = cntrsin;

N = size(cntrsin,2);
fin = sprintf('%s/im_%d.TIF',foldername,framesALL(1));
Iinit = imread(fin);
Iold = Iinit;

T = length(framesALL);

for t = 2:T
    fin = sprintf('%s/im_%d.TIF',foldername,framesALL(t));

    I = imread(fin);
    cntrs_prev = cntrsin;

    [cntrs_new, st,opts_used] = get_head_update_30fps(Iold, I, cntrsin, thresh);
    % ---- TELEPORT GUARD (right here) ----
    jump = hypot(cntrs_new(1,:) - cntrs_prev(1,:), cntrs_new(2,:) - cntrs_prev(2,:));
    badJump = jump > opts_used.maxStep;

    % if bad jump, treat as failure (keep old if you want continuity)
    cntrs_new(:, badJump) = cntrs_prev(:, badJump);   % or NaN if you prefer
    st(badJump) = 0;


    cntrsin = cntrs_new;
    ctrs_tot_out(:,:,t) = cntrsin;
    if numel(st)==N, status_all(:,t) = st; end

    Iold = I;

    if mod(t, show_progress)==0
        fprintf('  frame %d / %d\n', t, T);
    end
end

Ifinal = Iold;

fout = sprintf('%s/tracks_new.mat', outdir);
save(fout, 'Ifinal','Iinit','ctrs_tot_out','thresh','pp');

fprintf('Saved %s\n', fout);

figure
C=imfuse(Iinit,Ifinal,'ColorChannels',[1 2 2]);  % blue to red
imshow(C,'InitialMagnification',200);
hold on
plot(squeeze(ctrs_tot_out(1,:,:))',squeeze(ctrs_tot_out(2,:,:))')
