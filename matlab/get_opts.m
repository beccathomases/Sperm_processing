opts = struct();
opts.searchRad = 35;
opts.maxStep   = 20;
opts.templRad  = 10;
opts.minArea   = 10;
opts.maxArea   = 1500;
opts.motionQ   = 0.985;
opts.dilateR   = 2;
opts.useTemplateFallback = true;
opts.minCorr   = 0.15;
opts.keepOldOnFail = true;     % IMPORTANT: don't kill tracks here
opts.localRad = 8;
opts.localDarkFactor = 0.98;

save('load_opts.mat','opts');


