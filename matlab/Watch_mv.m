% Watch Sperm Movie

foldername = 'Sperm_movie';

framesALL = 65315:65540;

for ctr = 1:10:length(framesALL)
    fin = sprintf('%s/im_%d.TIF',foldername,framesALL(ctr));
    I = imread(fin);
    imshow(I);
    pause(.1)
end