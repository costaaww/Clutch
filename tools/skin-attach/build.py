# Build the themed attachment models for one or more themes and export them as .ydr (Sollumz, native gen8).
# Usage: blender -b -P build.py -- <outdir> <theme> [<theme> ...]
import bpy, addon_utils, sys, os, json, math, bmesh, collections
from mathutils import Vector
addon_utils.enable('bl_ext.user_default.sollumz', default_set=True)
HERE = os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(HERE, 'parts.py')).read())
from bl_ext.user_default.sollumz.tools.drawablehelper import convert_obj_to_drawable

STREAM = r"D:\pvp\server-data\resources\[pvp]\pvp\stream"
args = sys.argv[sys.argv.index('--') + 1:]
OUT, THEMES = args[0], args[1:]
SPEC = json.load(open(os.path.join(HERE, 'spec.json')))
ANCH = json.load(open(os.path.join(HERE, 'anchors.json')))
TILE = 0.06  # metres per texture repeat


def clear():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    for m in list(bpy.data.meshes):
        bpy.data.meshes.remove(m)


def theme_materials(theme):
    """Import one skin of the theme; return its materials ordered by role (MAIN..DARK, GLOW)."""
    cands = sorted((m for m, a in ANCH.items() if a['theme'] == theme), key=lambda m: ANCH[m]['kind'] != 'l')
    for model in cands:
        clear()
        bpy.ops.sollumz.import_assets(directory=STREAM, files=[{"name": model + ".ydr"}])
        area = collections.Counter()
        for o in bpy.data.objects:
            if o.type == 'MESH' and o.sollum_type == 'sollumz_drawable_model':
                for p in o.data.polygons:
                    area[o.data.materials[p.material_index]] += p.area
        mats = [m for m, _ in area.most_common()]
        glow = next((m for m in mats if m.name.split('.')[0].endswith('_g')), None)
        if glow:
            break
    rest = [m for m in mats if m is not glow]
    while len(rest) < 5:
        rest.append(rest[len(rest) % max(1, len(rest))])
    roles = rest[:5] + [glow or rest[3]]
    clear()  # keep the materials (they are still in bpy.data)
    return roles


def uv_box(bm):
    uv = bm.loops.layers.uv.verify()
    for f in bm.faces:
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for l in f.loops:
            c = l.vert.co
            if ax == 0:
                u, v = c.y, c.z
            elif ax == 1:
                u, v = c.x, c.z
            else:
                u, v = c.x, c.y
            l[uv].uv = (u / TILE, v / TILE)


def make(part, theme, roles):
    bm = bmesh.new()
    PARTS[part](bm, theme)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.00001)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    for e in bm.edges:
        if len(e.link_faces) == 2:
            e.smooth = e.calc_face_angle(0) < math.radians(35)
        else:
            e.smooth = False
    for f in bm.faces:
        f.smooth = True
    uv_box(bm)
    name = f"w_vg_at_{part}_{theme}"
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.uv_layers[0].name = 'UVMap 0'
    col = me.color_attributes.new('Color 1', 'BYTE_COLOR', 'CORNER')
    for d in col.data:
        d.color_srgb = (1, 1, 1, 1)
    for m in roles:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    mn = [min(v.co[i] for v in me.vertices) for i in range(3)]
    mx = [max(v.co[i] for v in me.vertices) for i in range(3)]
    return ob, mn, mx


bounds = {}
for theme in THEMES:
    roles = theme_materials(theme)
    print("ROLES", theme, [m.name for m in roles], flush=True)
    os.makedirs(os.path.join(OUT, theme), exist_ok=True)
    for part in SPEC['themes'][theme]:
        ob, mn, mx = make(part, theme, roles)
        nm = ob.name
        d = convert_obj_to_drawable(ob)
        d.name = nm
        ob.name = nm + "_m"
        for o in bpy.context.scene.objects:
            o.select_set(o == d or o.parent == d)
        r = bpy.ops.sollumz.export_assets(directory=os.path.join(OUT, theme), direct_export=True, use_custom_settings=True,
                                          target_formats={'NATIVE'}, target_versions={'GEN8'}, limit_to_selected=True)
        print("EXPORT", nm, r, flush=True)
        bounds[nm] = {'min': mn, 'max': mx, 'txd': 'vgt_' + theme}
        for o in list(bpy.context.scene.objects):
            bpy.data.objects.remove(o)
bf = os.path.join(OUT, 'bounds.json')
old = json.load(open(bf)) if os.path.exists(bf) else {}
old.update(bounds)
json.dump(old, open(bf, 'w'), indent=1)
