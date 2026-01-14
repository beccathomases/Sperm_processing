% Look at initial moving heads

foldername = 'Sperm_movie';

framesALL = 65315:65540;
load('heads.mat'); % This is a file with "moving heads identified"


fin = sprintf('%s/im_%d.TIF',foldername,framesALL(1));
I = imread(fin);
imshow(I);
hold on
plot(pp(:,1),pp(:,2),'ro','MarkerSize',12);
shg