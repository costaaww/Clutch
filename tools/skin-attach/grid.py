import bpy, sys, numpy as np
a=sys.argv[sys.argv.index('--')+1:]; out=a[0]; ins=a[1:]
tiles=[]
for f in ins:
    im=bpy.data.images.load(f); im.scale(700,380)
    px=np.array(im.pixels[:]).reshape(380,700,4); tiles.append(px)
cols=2; rows=(len(tiles)+cols-1)//cols
bg=np.zeros((380,700,4)); bg[...,:3]=0.035; bg[...,3]=1
while len(tiles)<rows*cols: tiles.append(bg)
R=[np.concatenate(tiles[r*cols:(r+1)*cols],axis=1) for r in range(rows)]
sheet=np.concatenate(R[::-1],axis=0)
o=bpy.data.images.new('s',sheet.shape[1],sheet.shape[0]); o.pixels=sheet.ravel(); o.filepath_raw=out; o.file_format='PNG'; o.save()
