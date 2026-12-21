import bpy, addon_utils, sys, os, json
from pathlib import Path
from mathutils import Vector
addon_utils.enable('bl_ext.user_default.sollumz', default_set=True)
from szio.gta5 import AssetMapTypes, Archetype, ArchetypeType, ArchetypeAssetType, AssetTarget, AssetFormat, AssetVersion, SaveOptions, save_asset, try_load_asset
from szio import VPath
out=sys.argv[sys.argv.index('--')+1]
B=json.load(open(os.path.join(out,'bounds.json')))
arch=[]
for name,b in sorted(B.items()):
    mn,mx=Vector(b['min']),Vector(b['max']); c=(mn+mx)/2
    arch.append(Archetype(name=name,type=ArchetypeType.BASE,flags=32,lod_dist=60.0,special_attribute=0,hd_texture_dist=20.0,
        texture_dictionary=b['txd'],clip_dictionary='',drawable_dictionary='',physics_dictionary='',bb_min=mn,bb_max=mx,bs_center=c,bs_radius=(mx-mn).length/2,
        asset_name=name,asset_type=ArchetypeAssetType.DRAWABLE,extensions=[]))
a=AssetMapTypes(name='clutch_attach',archetypes=arch)
d=Path(out)
save_asset(a,(AssetTarget(AssetFormat.NATIVE,AssetVersion.GEN8),),d,'clutch_attach',SaveOptions(gen8_directory=d,gen9_directory=d/'gen9',tool_metadata=('Sollumz','2.9.1')))
r=try_load_asset(VPath(str(d/'clutch_attach.ytyp')))
open(os.path.join(out,'ytyp_check.txt'),'w').write(f"{r.name} {len(r.archetypes)} {r.archetypes[0]}")
