import bpy, sys, numpy as np
a=sys.argv[sys.argv.index('--')+1:]; out=a[0]; ins=a[1:]
rows=[]
for f in ins:
    im=bpy.data.images.load(f); W,H=im.size
    px=np.array(im.pixels[:]).reshape(H,W,4)
    px=px[int(H*0.12):int(H*0.92), int(W*0.1):int(W*0.98)]  # crop margins
    rows.append(px)
w=min(r.shape[1] for r in rows); rows=[r[:, :w] for r in rows]
sheet=np.concatenate(rows[::-1],axis=0)  # blender images are bottom-up
o=bpy.data.images.new('s',sheet.shape[1],sheet.shape[0]); o.pixels=sheet.ravel(); o.filepath_raw=out; o.file_format='PNG'; o.save()
