import bpy, addon_utils, sys, os, json, re, math
from mathutils import Vector
from mathutils.bvhtree import BVHTree
addon_utils.enable('bl_ext.user_default.sollumz', default_set=True)
STREAM=r"D:\Skinforge_FULL_310_skins\skinforge\stream"  # the original skins (stream/ has them split by skinmod.py)
VAN=r"C:\Users\tcost\AppData\Local\Temp\claude\s\074818406574\scratchpad\van"
OUT=r"C:\Users\tcost\AppData\Local\Temp\claude\s\074818406574\scratchpad\gen\anchors.json"
VANILLA={'pistol':'w_pi_pistol','pistol50':'w_pi_pistol50','microsmg':'w_sb_microsmg','combatpdw':'w_sb_pdw','assaultsmg':'w_sb_assaultsmg',
 'bullpuprifle':'w_ar_bullpuprifle','specialcarbine':'w_ar_specialcarbine','bullpuprifle_mk2':'w_ar_bullpupriflemk2','advancedrifle':'w_ar_advancedrifle','specialcarbine_mk2':'w_ar_specialcarbinemk2'}
SIGHT_X={}  # (the Bullpup MK2 optic was removed from its skins: see skinmod.py)
BASE={'pistol':'field','pistol50':'field','microsmg':'heirloom','combatpdw':'heirloom','assaultsmg':'field','bullpuprifle':'field','specialcarbine':'field','bullpuprifle_mk2':'heirloom','advancedrifle':'heirloom','specialcarbine_mk2':'heirloom'}
src=open(r"D:\pvp\server-data\resources\[pvp]\pvp\shared\weaponskins.lua",encoding='utf8').read()
skins=re.findall(r"model = '(w_vg_(\w+?)_(field|heirloom|rally|crew|sunken|coin|boiler|cryo|ossuary|gala|sugar|ember))', kind = '(\w)'",src)
def clear():
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    for m in list(bpy.data.meshes): bpy.data.meshes.remove(m)
def load(d,n):
    clear(); bpy.ops.sollumz.import_assets(directory=d, files=[{"name":n+".ydr"}])
    bones={}; verts=[]; polys=[]
    for o in bpy.data.objects:
        if o.type=='ARMATURE':
            for b in o.data.bones: bones[b.name]=o.matrix_world@b.head_local
    for o in bpy.data.objects:
        if o.type=='MESH':
            off=len(verts); verts+=[o.matrix_world@v.co for v in o.data.vertices]
            polys+=[[i+off for i in p.vertices] for p in o.data.polygons]
    return bones,verts,polys
def r3(v): return [round(v[0],4),round(v[1],4),round(v[2],4)]
van={w:load(VAN,n)[0] for w,n in VANILLA.items()}
res={}
for model,wid,theme,kind in skins:
    b=van[wid]; ky=0.016 if kind=='p' else 0.023
    org=b['Gun_GripR']+Vector((0.100,ky,0.057))
    _,P,F=load(STREAM,model)
    T=BVHTree.FromPolygons(P,F)
    def ray(o,d):
        h=T.ray_cast(Vector(o),Vector(d)); return h[0]
    def s(name): return (b[name]-org) if name in b else None
    A={'origin':r3(org),'weapon':wid,'theme':theme,'kind':kind}
    sup=s('WAPSupp') or s('Gun_Muzzle')
    band=[p for p in P if abs(p.y)<0.03 and sup.z-0.05<p.z<sup.z+0.07]
    mx=max(p.x for p in band); tip=[p for p in band if p.x>mx-0.006]
    bz=sum(p.z for p in tip)/len(tip)
    A['bore']=round(bz,4)
    # muzzle: frontmost hit of rays along -x around the bore line
    best=None
    for dz in (-0.006,-0.003,0,0.003,0.006):
        for dy in (-0.004,0,0.004):
            h=ray((1.5,dy,bz+dz),(-1,0,0))
            if h and (best is None or h.x>best): best=h.x
    A['muzzle']=r3(Vector((best,0,bz)))
    sc=s('WAPScop')
    if sc:
        # top surface profile along the gun; the mount goes on the lowest flat stretch (the rail) nearest the vanilla point
        xs=[sc.x+0.005*i for i in range(-14,30)]
        zs=[]
        for x in xs:
            h=ray((x,0,1.0),(0,0,-1)); zs.append(h.z if h else None)
        ok=[z for z in zs if z is not None and z>bz]
        rail=sorted(ok)[len(ok)//4] if ok else bz+0.03
        best=None
        for i,x in enumerate(xs):
            win=[zs[j] for j in range(max(0,i-6),min(len(xs),i+7))]
            if all(z is not None and z<=rail+0.006 for z in win):
                d=abs(x-sc.x)
                if best is None or d<best[0]: best=(d,x,max(win))
        A['sight']=r3(Vector((best[1],0,best[2])) if best else Vector((sc.x,0,max(ok) if ok else bz+0.03)))
    if wid == 'bullpuprifle_mk2':
        A['sight']=r3(Vector((sc.x,0,0.0745)))  # rail top: the optic of the skin is removed by skinmod.py
    if wid in SIGHT_X:
        h=ray((SIGHT_X[wid],0,1.0),(0,0,-1)); A['sight']=r3(h)
    fl=s('WAPFlshLasr')
    if fl:
        if abs(fl.y)>0.01:
            sgn=-1 if fl.y<0 else 1
            h=ray((fl.x,sgn*1.0,bz-0.003),(0,-sgn,0)); A['flash']=r3(h if h else Vector((fl.x,sgn*0.025,bz))); A['flash_side']=sgn
        else:
            h=ray((fl.x,0,-1.0),(0,0,1)); A['flash']=r3(h if h else Vector((fl.x,0,bz-0.03))); A['flash_side']=0
    g=s('WAPGrip')
    if g:
        h=ray((g.x,0,-1.0),(0,0,1)); A['grip']=r3(h if h else Vector((g.x,0,bz-0.03)))
    # mag: lowest region of the skin, followed upwards slice by slice to get its lean
    mz=min(p.z for p in P); low=[p for p in P if p.z<mz+0.012]
    cx=(min(p.x for p in low)+max(p.x for p in low))/2
    pts=[]; prev=cx; w=l=None
    for k in range(1,7):
        z=mz+0.007*k
        hb=ray((prev-0.07,0,z),(1,0,0)); hf=ray((prev+0.07,0,z),(-1,0,0))
        if not hb or not hf or hf.x<=hb.x or abs((hb.x+hf.x)/2-prev)>0.03: break
        c=(hb.x+hf.x)/2; pts.append((z-mz,c)); prev=c
        if k==2:
            l=hf.x-hb.x
            hl=ray((c,-0.2,z),(0,1,0)); hr=ray((c,0.2,z),(0,-1,0))
            w=(hr.y-hl.y) if hl and hr else None
    if len(pts)>=2:
        n=len(pts); mzz=sum(z for z,_ in pts)/n; mx_=sum(x for _,x in pts)/n
        k=sum((z-mzz)*(x-mx_) for z,x in pts)/max(1e-9,sum((z-mzz)**2 for z,_ in pts))
        A['mag_tilt']=round(math.degrees(math.atan(k)),1)
    else: A['mag_tilt']=0
    A['mag_size']=[round(l or 0,4),round(w or 0,4)]
    if pts: cx=pts[0][1]-math.tan(math.radians(A['mag_tilt']))*pts[0][0]
    A['mag']=r3(Vector((cx,0,mz)))
    A['bb']=[r3(Vector([min(p[i] for p in P) for i in range(3)])),r3(Vector([max(p[i] for p in P) for i in range(3)]))]
    res[model]=A
    print("OK",model,flush=True)
json.dump(res,open(OUT,'w'),indent=1)
