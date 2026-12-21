import bpy, addon_utils, sys, os
addon_utils.enable('bl_ext.user_default.sollumz', default_set=True)
d=r"D:\pvp\server-data\resources\[pvp]\pvp\stream"
out=sys.argv[sys.argv.index('--')+1]
th=sys.argv[sys.argv.index('--')+2:]
for t in th:
    before=set(bpy.data.images.keys())
    print("R",bpy.ops.sollumz.import_ytd(directory=d, files=[{"name":"vgt_%s.ytd"%t}]))
    for k in set(bpy.data.images.keys())-before:
        im=bpy.data.images[k]
        print("IMG",t,k,im.size[:])
        try:
            im.filepath_raw=os.path.join(out,t+"__"+k.replace('.dds','')+".png"); im.file_format='PNG'; im.save()
        except Exception as e: print("ERR",e)
