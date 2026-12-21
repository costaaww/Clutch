import bpy, addon_utils, json
from mathutils import Vector
from mathutils.bvhtree import BVHTree
addon_utils.enable('bl_ext.user_default.sollumz', default_set=True)
VAN=r"C:\Users\tcost\AppData\Local\Temp\claude\s\074818406574\scratchpad\van"
A=json.load(open(r"C:\Users\tcost\AppData\Local\Temp\claude\s\074818406574\scratchpad\gen\anchors.json"))
M=json.load(open(r"C:\Users\tcost\AppData\Local\Temp\claude\s\074818406574\scratchpad\out\skinmod.json"))
V={'combatpdw':'w_sb_pdw','specialcarbine':'w_ar_specialcarbine','bullpuprifle':'w_ar_bullpuprifle','bullpuprifle_mk2':'w_ar_bullpupriflemk2','specialcarbine_mk2':'w_ar_specialcarbinemk2'}
out={}
for w,n in V.items():
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    bpy.ops.sollumz.import_assets(directory=VAN, files=[{"name":n+".ydr"}])
    arm=next(o for o in bpy.data.objects if o.type=='ARMATURE')
    bones={b.name:arm.matrix_world@b.head_local for b in arm.data.bones}
    ob=max((o for o in bpy.data.objects if o.type=='MESH'),key=lambda o:len(o.data.vertices))
    P=[ob.matrix_world@v.co for v in ob.data.vertices]; F=[list(p.vertices) for p in ob.data.polygons]
    T=BVHTree.FromPolygons(P,F)
    m=next(k for k,a in A.items() if a['weapon']==w)
    org=Vector(A[m]['origin'])
    c=bones['WAPClip']; g=bones.get('WAPGrip')
    h=T.ray_cast(Vector((c.x,0,c.z-0.3)),Vector((0,0,1)))[0]
    hg=T.ray_cast(Vector((g.x,0,g.z-0.3)),Vector((0,0,1)))[0] if g else None
    out[w]={'clip_s':list(c-org),'recv_bottom_at_clip_s':(h.z-org.z) if h else None,'grip_s':list(g-org) if g else None,'hg_bottom_at_grip_s':(hg.z-org.z) if hg else None,'skin_magwell':M[m].get('magwell'),'skin_grip':A[m].get('grip'),'gripL':list(bones['Gun_GripL']-org) if 'Gun_GripL' in bones else None}
json.dump(out,open(r"C:\Users\tcost\AppData\Local\Temp\claude\s\074818406574\scratchpad\gen\vanbones.json","w"),indent=1)
