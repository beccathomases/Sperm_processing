% How to get initial moving heads

foldername = 'Sperm_movie';

framesALL = 65315:65540;

fin = sprintf('%s/im_%d.TIF',foldername,framesALL(1));
I1 = imread(fin);
fin = sprintf('%s/im_%d.TIF',foldername,framesALL(120));
I2 = imread(fin);
C=imfuse(I1,I2,'ColorChannels',[1 2 2]);  % blue to red
imshow(C,'InitialMagnification',200);
pp = ginput;  % this will create a interactive point picker
pickedpaths=pp;
figure
fprintf('Showing results\n');
imshow(I1,'InitialMagnification',500)
hold on
plot(pickedpaths(:,1),pickedpaths(:,2),'ro','MarkerSize',12);
