import bpy, addon_utils, sys, os, re, time, json
addon_utils.enable('bl_ext.user_default.sollumz', default_set=True)
from bl_ext.user_default.sollumz.shared.game_assets.game_files import GameFiles
from szio import VPath
out=sys.argv[sys.argv.index('--')+1]
t=time.time()
g=GameFiles(r"D:\GTAV")
idx=g.read_asset_filelist([(".ydr",),(".ytd",)])
print("SCAN",time.time()-t)
pat=re.compile(r"^(w_at_|w_pi_pistol|w_pi_pistol50|w_sb_microsmg|w_sb_pdw|w_sb_assaultsmg|w_ar_bullpup|w_ar_specialcarbine|w_ar_advancedrifle)")
names={}
for ext,files in idx.items():
    for n,paths in files.items():
        if pat.match(n.lower()):
            p=VPath(paths[-1]) if not isinstance(paths[-1],VPath) else paths[-1]
            try:
                data=p.read_bytes()
                open(os.path.join(out,n+''.join(ext)),'wb').write(data); names[n+''.join(ext)]=str(paths[-1])
            except Exception as e: print("ERR",n,e)
json.dump(names,open(os.path.join(out,"_index.json"),"w"),indent=1)
print("DONE",len(names))
