# Splits each skin into pieces so attachments can replace parts of it:
# Version 3 names (cr3, pc3, at3): the game keeps models cached by name, so a changed shape needs a new name.
#  - <model>                 the skin without its magazine and muzzle device (overwrites stream/<model>.ydr)
#  - w_vg_pc_mag_<skin>      the skin's own magazine (drawn when no extended mag / drum)
#  - w_vg_pc_mz_<skin>       the skin's own muzzle device (drawn when no suppressor / brake / heavy barrel)
#  - w_vg_at_magx_<skin>     the skin's magazine stretched down: the extended magazine
# Bullpup MK2 also loses the optic built into the skin. Originals are read from the Skinforge pack folder.
# Usage: blender -b -P skinmod.py -- <outdir> [model ...]
import bpy, addon_utils, sys, os, json, math, bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree
addon_utils.enable('bl_ext.user_default.sollumz', default_set=True)
from bl_ext.user_default.sollumz.tools.drawablehelper import convert_obj_to_drawable
HERE = os.path.dirname(os.path.abspath(__file__))
STREAM = r"D:\pvp\server-data\resources\[pvp]\pvp\stream"
ORIG = r"D:\Skinforge_FULL_310_skins\skinforge\stream"   # untouched originals (the bullpup MK2 gets overwritten in STREAM)
args = sys.argv[sys.argv.index('--') + 1:]
OUT = args[0]
ANCH = json.load(open(os.path.join(HERE, 'anchors.json')))
models = args[1:] or list(ANCH)
STRETCH = 1.45
os.makedirs(os.path.join(OUT, 'skins'), exist_ok=True)
info = {}


def export(drawable, directory):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    def sel(o):
        o.select_set(True)
        for c in o.children:
            sel(c)
    sel(drawable)
    return bpy.ops.sollumz.export_assets(directory=directory, direct_export=True, use_custom_settings=True,
                                         target_formats={'NATIVE'}, target_versions={'GEN8'}, limit_to_selected=True)


def piece(bm, faces, name, mw, stretch=None):
    """Export the given faces of bm as a drawable named name (geometry kept in the skin frame)."""
    b2 = bm.copy()
    bm.faces.index_update()
    b2.faces.index_update()
    keep = set(f.index for f in faces)
    b2.faces.ensure_lookup_table()
    bmesh.ops.delete(b2, geom=[f for f in b2.faces if f.index not in keep], context='FACES')
    if stretch:
        for v in b2.verts:
            v.co = stretch(v.co)
    me = bpy.data.meshes.new(name)
    b2.to_mesh(me)
    b2.free()
    for m in MATS:
        me.materials.append(m)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    d = convert_obj_to_drawable(o)
    d.location = (0, 0, 0)
    d.name = name
    o.name = name + '_m'
    r = export(d, os.path.join(OUT, 'skins'))
    P = [v.co.copy() for v in me.vertices]
    return r, ([min(q[i] for q in P) for i in range(3)], [max(q[i] for q in P) for i in range(3)])


for model in models:
    a = ANCH[model]
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    for me in list(bpy.data.meshes):
        bpy.data.meshes.remove(me)
    bpy.ops.sollumz.import_assets(directory=ORIG, files=[{"name": model + ".ydr"}])
    drawable = next(o for o in bpy.data.objects if o.sollum_type == 'sollumz_drawable')
    ob = next(o for o in bpy.data.objects if o.type == 'MESH' and o.sollum_type == 'sollumz_drawable_model')
    assert (ob.matrix_world.translation.length < 1e-6 and abs(ob.matrix_world.determinant() - 1) < 1e-4), model
    MATS = list(ob.data.materials)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.faces.ensure_lookup_table()
    T = BVHTree.FromBMesh(bm)
    def ray(o, d):
        return T.ray_cast(Vector(o), Vector(d))[0]
    rec = {'theme': a['theme']}
    remove = set()

    # muzzle device: walk back from the tip while the profile is wider than the bare barrel
    bz = a['bore']
    tip = a['muzzle'][0]
    xs, rs = [], []
    x = tip - 0.001
    while x > tip - 0.40:
        h = ray((x, 0, bz + 0.3), (0, 0, -1))
        xs.append(x)
        rs.append((h.z - bz) if h else 0.0)
        x -= 0.002
    valid = [r for r in rs if r > 0.001]
    rb = min(valid) if valid else 0
    cut = None
    if valid:
        i = 0
        while i < len(rs) and rs[i] > rb + 0.0025 and rs[i] < 0.03:
            i += 1
        if 3 <= i <= 45 and i < len(rs) and rs[i] <= rb + 0.0025:  # 6 mm to 9 cm: longer is the handguard, not a muzzle device
            cut = xs[i]
    # long bare barrels: with a suppressor or brake the barrel is cut 3 cm in front of the handguard
    # (the handguard is where the profile stays thick for 4 cm)
    # (not on the Bullpup Rifle: Antonio wants it with its long barrel, 21/12)
    for i in (range(len(rs) - 20) if a['weapon'] != 'bullpuprifle' else []):
        if all(r > 0.016 for r in rs[i:i + 20]):
            hg = xs[i] + 0.03
            if hg < (cut or tip) - 0.01:
                rec['barrel_cut'] = round(hg, 4)
                cut = hg
            break
    if cut:
        # split the faces that cross the cut (a barrel is often one long cylinder)
        near = [f for f in bm.faces if all(abs(v.co.y) < 0.045 and abs(v.co.z - bz) < 0.045 for v in f.verts)]
        bmesh.ops.bisect_plane(bm, geom=list(set([e for f in near for e in f.edges] + near + [v for f in near for v in f.verts])), plane_co=(cut, 0, 0), plane_no=(1, 0, 0))
        bm.faces.index_update()
        bm.faces.ensure_lookup_table()
        mz = [f for f in bm.faces if f.index not in remove and all(v.co.x > cut - 0.0005 and abs(v.co.y) < 0.045 and abs(v.co.z - bz) < 0.045 for v in f.verts)]
        rec['muzzle_cut'] = round(cut, 4)
        rec['muzzle_piece'] = 'w_vg_pc6_mz_' + model[5:]
        r, bb = piece(bm, mz, rec['muzzle_piece'], None)
        rec['mzbb'] = bb
        remove |= set(f.index for f in mz)
        print("MUZZLE", model, "cut %.3f" % cut, len(mz), r, flush=True)

    # Bullpup MK2 and Advanced Rifle: the optic built into the skin goes away for good
    if a['weapon'] in ('bullpuprifle_mk2', 'advancedrifle'):
        if a['weapon'] == 'bullpuprifle_mk2':
            rail = 0.0786
        else:  # top of the receiver just in front of the optic
            hs = [ray((x, 0, 1.0), (0, 0, -1)) for x in (0.09, 0.10, 0.11, 0.12, 0.13)]
            zs = sorted(h.z for h in hs if h)
            rail = zs[len(zs) // 2]
        rec['sight'] = [-0.0182, 0, round(0.0745 if a['weapon'] == 'bullpuprifle_mk2' else rail, 4)]
        for f in bm.faces:
            c = f.calc_center_median()
            if c.z > rail + 0.0025 and all(-0.14 < v.co.x < 0.085 for v in f.verts):
                remove.add(f.index)
        rec['sight_removed'] = len(remove)

    # magazine (not on pistols: there the grip is the magazine and the extended one sticks out below)
    # pistols and the Micro SMG: the magazine is inside the grip, so the lower 3.5 cm of the grip is the mag (stretched down when extended)
    grip_mag = a['kind'] == 'p' or a['weapon'] == 'microsmg'
    stretch = 1.85 if grip_mag else STRETCH
    if True:
        bx, bzm = a['mag'][0], a['mag'][2]
        k = math.tan(math.radians(a['mag_tilt']))
        L = a['mag_size'][0] or 0.05
        zcut = bzm + 0.035 if grip_mag else None
        z = bzm + 0.01
        while zcut is None and z < bzm + 0.25:
            def wide(z):
                cx = bx + k * (z - bzm)
                hb = ray((cx - 0.15, 0, z), (1, 0, 0))
                hf = ray((cx + 0.15, 0, z), (-1, 0, 0))
                return not hb or not hf or (hf.x - hb.x) > L * 1.5 or hb.x < cx - L * 0.9 or hf.x > cx + L * 0.9
            # the receiver is tall: it must stay wide for 1.2 cm (a strap or sling crossing the mag is thin)
            if wide(z) and wide(z + 0.006) and wide(z + 0.012):
                zcut = z - 0.003
                break
            z += 0.003
        if zcut is not None:
            # the cut must reach the receiver: rays from below just in front of and behind the mag hit its underside
            # (the rays above stop early when the grip or trigger guard is close behind the mag)
            cx = bx + k * (zcut - bzm)
            ups = [ray((cx + d, 0, zcut - 0.05), (0, 0, 1)) for d in (-(L / 2 + 0.006), L / 2 + 0.006)]
            reach = 0.09  # the whole visible magazine comes off: up to the underside of the gun
            ups = [h.z for h in ups if h and h.z < zcut + reach]  # higher than that is inside the receiver, not its underside
            if ups and max(ups) > zcut and not grip_mag:
                zcut = max(ups) - 0.001
            # split every long face that crosses the cut, so the mag ends exactly at the cut and the body keeps the rest
            near = [f for f in bm.faces if f.index not in remove and all(abs(v.co.x - (bx + k * (v.co.z - bzm))) < L / 2 + 0.03 and abs(v.co.y) < 0.05 and v.co.z < zcut + 0.1 for v in f.verts)]
            bmesh.ops.bisect_plane(bm, geom=list(set([e for f in near for e in f.edges] + near + [v for f in near for v in f.verts])), plane_co=(0, 0, zcut), plane_no=(0, 0, 1))
            bm.faces.index_update()
            bm.faces.ensure_lookup_table()
            T = BVHTree.FromBMesh(bm)
            # the mag's own back and front edges, measured low on the mag (nothing else is next to it down there),
            # and continued up along its lean: everything between them below the cut is the mag (not the trigger guard)
            def edges_at(z, cx):
                r_ = L / 2 + 0.025  # start just outside the mag, so the grip or anything else further away is not hit
                hb = T.ray_cast(Vector((cx - r_, 0, z)), Vector((1, 0, 0)), r_ * 2)[0]
                hf = T.ray_cast(Vector((cx + r_, 0, z)), Vector((-1, 0, 0)), r_ * 2)[0]
                return (hb.x, hf.x) if hb and hf and hf.x > hb.x else None
            e1 = edges_at(bzm + 0.02, bx + k * 0.02)
            e2 = edges_at(bzm + 0.06, bx + k * 0.06)
            if e1 and e2 and not grip_mag:
                kk = ((e2[0] + e2[1]) / 2 - (e1[0] + e1[1]) / 2) / 0.04
                def band(z):
                    dz = z - (bzm + 0.02)
                    return e1[0] + kk * dz - 0.004, e1[1] + kk * dz + 0.004
            else:
                kk = k
                def band(z):
                    cx = bx + k * (z - bzm)
                    return cx - L / 2 - 0.008, cx + L / 2 + 0.008
            rec['mag_k'] = round(kk, 3)
            YW = 0.05 if grip_mag else (a['mag_size'][1] or 0.03) / 2 + 0.008  # keeps straps beside the mag in the body
            # pieces of the mesh below the cut, grouped by touching vertices: a piece goes with the mag only if it lies
            # (almost) all inside the mag's band. The trigger guard or a strap touching the mag is its own piece, mostly
            # outside the band, so it stays in the body.
            cand = [f for f in bm.faces if f.index not in remove and all(v.co.z < zcut + 0.0005 and abs(v.co.y) < 0.05 for v in f.verts)]
            parent = {f.index: f.index for f in cand}
            def find(i):
                while parent[i] != i:
                    parent[i] = parent[parent[i]]
                    i = parent[i]
                return i
            owner = {}
            for f in cand:
                for v in f.verts:
                    key_ = (round(v.co.x * 5000), round(v.co.y * 5000), round(v.co.z * 5000))
                    if key_ in owner:
                        ra, rb = find(owner[key_]), find(f.index)
                        if ra != rb:
                            parent[ra] = rb
                    else:
                        owner[key_] = f.index
            groups = {}
            for f in cand:
                groups.setdefault(find(f.index), []).append(f)
            def inside(p, extra=0.0):
                lo, hi = band(p.z)
                return lo - extra <= p.x <= hi + extra and abs(p.y) < YW + extra
            mf = []
            for g in groups.values():
                vs = [v.co for f in g for v in f.verts]
                core_ = sum(1 for p in vs if inside(p))
                wide_ = sum(1 for p in vs if inside(p, 0.02))  # the base plate lip sticks out a little
                if wide_ >= 0.85 * len(vs) and core_ >= 0.5 * len(vs):
                    mf += g
                if os.environ.get('MAGDBG'):
                    zs_ = [p.z for p in vs]; xs_ = [p.x for p in vs]
                    print('GRP %d verts core %.2f wide %.2f x[%.3f,%.3f] z[%.3f,%.3f] %s' % (len(vs), core_ / len(vs), wide_ / len(vs), min(xs_), max(xs_), min(zs_), max(zs_), 'IN' if (wide_ >= 0.85 * len(vs) and core_ >= 0.5 * len(vs)) else 'out'), flush=True)
            rec['zcut'] = round(zcut, 4)
            rec['magwell'] = [round(bx + k * (zcut - bzm), 4), 0, round(zcut, 4)]
            # drums: the GTA drum's sides rise beside the magazine up to the underside of the gun, so they line up
            # with the underside next to the mag (not with the bottom of a magwell sleeve)
            mx_ = bx + k * (zcut - bzm)
            sides = [ray((mx_ + dx, dy, zcut - 0.1), (0, 0, 1)) for dy in (-0.045, -0.035, 0.035, 0.045) for dx in (-0.01, 0.01)]
            sides = [h.z for h in sides if h and zcut < h.z < zcut + 0.12]
            rec['drumwell'] = [round(mx_, 4), 0, round(min(sides) if sides else zcut, 4)]
            # the real opening of the magazine well: the top of the skin's magazine. The drum body is centred on it
            # (the GTA drum body is centred on the GTA magazine)
            topx = [v.co.x for f in mf for v in f.verts if v.co.z > zcut - 0.03]  # top of the mag (its faces can go up into the gun)
            if topx:
                rec['opening'] = [round(min(topx), 4), round(max(topx), 4)]
                rec['magwell'] = [round((min(topx) + max(topx)) / 2, 4), 0, round(zcut, 4)]  # centre of the opening
            rec['mag_piece'] = 'w_vg_pc6_mag_' + model[5:]
            rec['magx'] = 'w_vg_at7_magx_' + model[5:]
            r1, rec['magbb'] = piece(bm, mf, rec['mag_piece'], None)
            # stretch along the magazine's own axis (from the centre of its top to the centre of its bottom),
            # so the extended mag keeps the line of the normal one and sits in the opening
            mv = [v.co.copy() for f in mf for v in f.verts]
            zlo = min(p.z for p in mv)
            tp = [p for p in mv if p.z > zcut - 0.012] or mv
            bt = [p for p in mv if p.z < zlo + 0.012] or mv
            top_c = Vector((sum(p.x for p in tp) / len(tp), 0, zcut))
            bot_c = Vector((sum(p.x for p in bt) / len(bt), 0, zlo))
            axis = (top_c - bot_c).normalized()
            rec['magaxis'] = [round(axis.x, 3), round(axis.z, 3)]
            def st(co):
                # straight down from the cut, following the mag's lean: the top stays where it is, nothing shears
                d = zcut - co.z
                if d <= 0:
                    return co
                nz = zcut - d * stretch
                return Vector((co.x + kk * (nz - co.z), co.y, nz))
            r2, rec['magxbb'] = piece(bm, mf, rec['magx'], None, stretch=st)
            remove |= set(f.index for f in mf)
            print("MAG", model, "zcut %.3f" % zcut, len(mf), r1, r2, flush=True)
        else:
            print("NOMAG", model, flush=True)

    # Combat PDW: the skin has its own foregrip; it becomes a piece so the themed grip can replace it
    if a['weapon'] == 'combatpdw' and a.get('grip'):
        hz = a['grip'][2]
        gf = [f for f in bm.faces if f.index not in remove and all(v.co.z < hz - 0.006 and 0.12 < v.co.x < 0.30 and abs(v.co.y) < 0.04 for v in f.verts)]
        if gf:
            xs_ = [v.co.x for f in gf for v in f.verts]
            rec['grip_piece'] = 'w_vg_pc6_grip_' + model[5:]
            rec['grip'] = [round((min(xs_) + max(xs_)) / 2, 4), 0, hz]
            r, rec['gripbb'] = piece(bm, gf, rec['grip_piece'], None)
            remove |= set(f.index for f in gf)
            print('GRIP', model, len(gf), rec['grip'], r, flush=True)

    # the core: everything else. New name (w_vg_cr_*): clients keep the old skin models cached by name
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index in remove], context='FACES')
    bm.to_mesh(ob.data)
    bm.free()
    for o in bpy.data.objects:  # pieces are exported; drop them before exporting the core
        if o.name.startswith('w_vg_pc') or o.name.startswith('w_vg_at'):
            bpy.data.objects.remove(o)
    rec['core'] = 'w_vg_cr6_' + model[5:]
    drawable.name = rec['core']
    bb_ = [v.co for v in ob.data.vertices]
    rec['corebb'] = ([min(q[i] for q in bb_) for i in range(3)], [max(q[i] for q in bb_) for i in range(3)])
    r = export(drawable, os.path.join(OUT, 'skins'))
    print("CORE", model, r, flush=True)
    info[model] = rec

f = os.path.join(OUT, 'skinmod.json')
old = json.load(open(f)) if os.path.exists(f) else {}
old.update(info)
json.dump(old, open(f, 'w'), indent=1)
