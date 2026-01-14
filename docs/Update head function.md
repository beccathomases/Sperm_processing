# About: `get_head_updates_30fps`


You have **N sperm heads** and you already know their positions at time **t−1** (`cntrsin`, a 2×N array of `[x;y]`). Given the **previous frame** `Iold` and the **current frame** `I`, this function tries to update each head position to time **t**.

It returns:

* `cntrsout2` (2×N): updated head positions
* `status` (N×1): how it succeeded (or failed) for each head
* `opts_used`: the final parameters actually used (defaults + any overrides)

---

## Big picture algorithm (high-level)

For each head:

1. **Find candidate “objects”** in the image that look like a head:

   * must be **dark** (intensity low)
   * must be **moving** (changed from `Iold` to `I`)
2. Group those pixels into **connected blobs** and compute blob properties (centroid, area, intensity).
3. For each head, pick the **best blob near the old head location**, one-to-one.
4. If no blob works, optionally do **template matching** (`normxcorr2`) as a fallback.
5. If still no match: either **keep the old position** or output **NaN**, depending on `keepOldOnFail`.

---

## Where MATLAB Image Processing Toolbox is doing the heavy lifting

### Step 0: Convert images to the right types

```matlab
Iold = uint8(Iold);
I    = uint8(I);
Id = double(I);
Io = double(Iold);
```

* `uint8` is typical for grayscale images (0–255).
* `double` is used for math like subtraction and thresholds without integer clipping.

---

## Step 1: Build the “dark AND moving” candidate mask

### A) Dark pixels 

```matlab
mvf = mean(Id(:));
darkMask = (Id < thresh * mvf);
```

* Compute global mean brightness.
* Mark pixels as “dark” if they’re below a fraction of that mean.

**This part is not a special toolbox function**—it’s basic MATLAB array logic.

### B) Moving pixels (difference between frames)

```matlab
D = abs(Id - Io);
thrM = quantile(D(:), d.motionQ);
motionMask = (D >= thrM);
```

* `abs(Id - Io)` gives a motion/change image.
* `quantile(..., 0.985)` picks a **high threshold**, so only the top ~1.5% most-changed pixels count as motion.

`quantile` is MATLAB stats functionality (core-ish), not image toolbox per se—but it’s standard.

### C) Morphological dilation (Image Processing Toolbox)

```matlab
motionMask = imdilate(motionMask, strel('disk', d.dilateR));
```

* `strel('disk', r)` creates a **structuring element** (a little disk).
* `imdilate` expands the motion regions so you don’t miss a head because the motion pixels are sparse.

✅ Toolbox functions: `strel`, `imdilate`

### D) Combine to define candidates

```matlab
candMask = darkMask & motionMask;
```

Only pixels that are **both** dark and moving.

### E) Clean up the binary mask (Image Processing Toolbox)

```matlab
candMask = bwareaopen(candMask, d.minArea);
candMask = imfill(candMask, 'holes');
```

* `bwareaopen`: removes tiny specks smaller than `minArea`.
* `imfill(...,'holes')`: fills holes inside blobs (helps make blobs solid).

✅ Toolbox: `bwareaopen`, `imfill`

---

## Step 1.5: Turn candidate pixels into blobs + measure them

### Connected components (Image Processing Toolbox)

```matlab
CC = bwconncomp(candMask, 8);
```

* Finds connected regions (“blobs”) in a binary image.
* `8` means diagonal connectivity counts.

✅ Toolbox: `bwconncomp`

### Region properties (Image Processing Toolbox)

```matlab
props = regionprops(CC, I, 'Centroid','Area','MeanIntensity');
```

* For each blob:

  * `Centroid` = center (x,y)
  * `Area` = pixel count
  * `MeanIntensity` = average grayscale value in `I` (lower = darker)

✅ Toolbox: `regionprops`

Then you filter blobs by area (`minArea`, `maxArea`) and store a table-ish array:

```matlab
blobs(j,:) = [xCentroid, yCentroid, area, meanIntensity];
```

---

## Step 2: Assign blobs to heads (your logic)


For each head position `(xi, yi)`:

* compute distances to all blob centroids
* restrict to blobs within `searchRad`
* enforce one-to-one matching with `used`
* confirm it won’t jump too far (`maxStep`)
* optionally prefer darker blobs via a score

### Local intensity gating 

You compute a local patch mean around the prior head location:

```matlab
patch = double(I(yr1:yr2, xr1:xr2));
localMean = mean(patch(:));
localThr  = d.localDarkFactor * localMean;
ok = ok & (blobs(:,4) <= localThr);
```

Interpretation:

* “Only accept a blob if it’s dark relative to the local neighborhood.”


### Scoring + choosing best blob

```matlab
score = wDist*dist + wDark*darkScore;
[~, jbest] = min(score);
```

* distance is primary
* darkness is a small tie-breaker

Then the hard “teleport” guard:

```matlab
if dmin <= d.maxStep
   accept blob
end
```

This avoids crazy jumps.

---

## Step 3: Template-matching fallback (Image Processing Toolbox)

If blob matching fails, you try template matching:

```matlab
C = normxcorr2(templ, searchImg);
[corrpk, idx] = max(C(:));
```

✅ Toolbox: `normxcorr2` (normalized cross-correlation)

What it does:

* Take a small patch around the old head in `Iold` = **template**
* Search a window in `I` near the old head location
* `normxcorr2` measures “how similar” the template is at each possible offset
* pick the highest correlation peak → estimated new location

Then you gate it:

* require correlation ≥ `minCorr`
* require motion not too huge (`<= 2*maxStep`)

---

## Step 4: What is `status`?

At the end of each head’s update:

* `status(i) = 1` → found a blob match
* `status(i) = 2` → blob failed, template fallback succeeded
* `status(i) = 0` → both failed (then either keep old or NaN)

So **`status` is the per-head “what happened?” flag** and is useful for debugging and for downstream quality filtering.

---
 

#### These are the Image Processing Toolbox workhorses:

* **`strel`, `imdilate`**: morphology (grow/merge motion regions)
* **`bwareaopen`**: remove tiny blobs (denoise)
* **`imfill`**: fill holes in blobs
* **`bwconncomp`**: find connected components (blobs)
* **`regionprops`**: compute blob centroids/areas/intensity
* **`normxcorr2`**: template matching fallback

Everything else is mostly:

* array math, thresholds, loops
* nearest-neighbor-ish assignment logic
* sanity gates (`searchRad`, `maxStep`)

---
