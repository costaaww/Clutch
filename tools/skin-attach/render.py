# Preview: a skin with its themed attachments (imported back from the exported .ydr files), rendered with EEVEE.
# Usage: blender -b -P render.py -- <outdir> <texdir> <out.png> <skin model> <part> [<part> ...]
import bpy, addon_utils, sys, os, json, math
from mathutils import Vector, Euler
addon_utils.enable('bl_ext.user_default.sollumz', default_set=True)
HERE = os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(HERE, 'place.py')).read())
STREAM = r"D:\pvp\server-data\resources\[pvp]\pvp\stream"
args = sys.argv[sys.argv.index('--') + 1:]
OUT, TEX, PNG, MODEL, PARTS_ON = args[0], args[1], args[2], args[3], args[4:]
ANCH = json.load(open(os.path.join(HERE, 'anchors.json')))
a = ANCH[MODEL]
theme = a['theme']

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)
SK = os.path.join(OUT, 'skins')
MOD = json.load(open(os.path.join(OUT, 'skinmod.json'))) if os.path.exists(os.path.join(OUT, 'skinmod.json')) else {}
mi = MOD.get(MODEL, {})
if 'muzzle_cut' in mi:
    a['muzzle'] = [mi['muzzle_cut'], 0, a['bore']]
if mi.get('core'):
    bpy.ops.sollumz.import_assets(directory=SK, files=[{'name': mi['core'] + '.ydr'}])
else:
    bpy.ops.sollumz.import_assets(directory=STREAM, files=[{'name': MODEL + '.ydr'}])
muzzle_on = any(p.startswith(('sup', 'mz_')) or p == 'barrel' for p in PARTS_ON)
mag_on = any(p.startswith('mag_') or p.startswith('drum') for p in PARTS_ON)
extra = []
if mi.get('muzzle_piece') and not muzzle_on: extra.append(mi['muzzle_piece'])
if mi.get('mag_piece'): extra.append(mi['magx'] if any(p.startswith('mag_') for p in PARTS_ON) else (None if mag_on else mi['mag_piece']))
for n in extra:
    if n: bpy.ops.sollumz.import_assets(directory=SK, files=[{"name": n + ".ydr"}])
if mi.get('grip_piece'):
    a['grip'] = mi['grip']
    if not any(p.startswith('grip') for p in PARTS_ON): extra2 = mi['grip_piece']; bpy.ops.sollumz.import_assets(directory=SK, files=[{'name': extra2 + '.ydr'}])
if mi.get('magwell'):
    a['mag'] = mi['magwell']
PARTS_ON = [p for p in PARTS_ON if not (mi.get('magx') and p.startswith('mag_'))]
for part in PARTS_ON:
    before = set(bpy.data.objects)
    bpy.ops.sollumz.import_assets(directory=os.path.join(OUT, theme), files=[{"name": f"w_vg_at_{part}_{theme}.ydr"}])
    new = [o for o in bpy.data.objects if o not in before]
    root = next(o for o in new if o.parent is None)
    loc, rot = place(part, a, PARTS_ON)
    root.location = loc
    root.rotation_euler = Euler([math.radians(r) for r in rot], 'XYZ')

# textures: point the images at the extracted PNGs
for im in bpy.data.images:
    base = im.name.split('.')[0]
    p = os.path.join(TEX, f"{theme}__{base}.png")
    if os.path.exists(p):
        im.filepath = p
        im.reload()

sc = bpy.context.scene
sc.render.engine = 'BLENDER_EEVEE'
sc.render.resolution_x, sc.render.resolution_y = 1400, 760
sc.render.film_transparent = False
w = sc.world or bpy.data.worlds.new('w')
sc.world = w
w.use_nodes = True
w.node_tree.nodes['Background'].inputs[0].default_value = (0.035, 0.037, 0.045, 1)
w.node_tree.nodes['Background'].inputs[1].default_value = 1.0
sc.view_settings.view_transform = 'AgX'
for o in list(bpy.data.objects):
    if o.type in ('LIGHT', 'CAMERA') or o.name == 'Cube':
        bpy.data.objects.remove(o)
def light(name, loc, energy, size=0.6):
    l = bpy.data.lights.new(name, 'AREA')
    l.energy, l.size = energy, size
    ob = bpy.data.objects.new(name, l)
    sc.collection.objects.link(ob)
    ob.location = loc
    ob.rotation_euler = (Vector((0.05, 0, 0)) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
light('key', (0.4, -1.2, 0.9), 120)
light('fill', (-0.8, -0.9, 0.2), 45)
light('rim', (0.2, 1.0, 0.6), 60)
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam'))
sc.collection.objects.link(cam)
sc.camera = cam
cam.data.lens = 85
bbmin, bbmax = Vector(a['bb'][0]), Vector(a['bb'][1])
c = (bbmin + bbmax) / 2
c.z -= 0.02
size = max(bbmax.x - bbmin.x, 0.3)
dist = size * 3.3
VIEW = os.environ.get("VIEW", "side")
FOCUS = os.environ.get("FOCUS")
if FOCUS and mi.get("magwell"):
    c = Vector(mi["magwell"]) - Vector((0, 0, 0.05))
    size = 0.16
    dist = size * 3.3
cam.location = c + (Vector((0.0, -dist, 0.0)) if FOCUS else Vector((dist, 0.0, 0.02)) if VIEW == "front" else Vector((0.0, -0.05, dist)) if VIEW == "top" else Vector((-0.18 * dist, -dist, 0.22 * dist)))
if any(p.startswith("fl_") for p in PARTS_ON) and a.get("flash_side", 0) == 1:
    cam.location.y = c.y + dist
cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
LABEL = os.environ.get("LABEL")
if LABEL:
    cu = bpy.data.curves.new("lbl", "FONT"); cu.body = LABEL; cu.size = size * 0.075; cu.align_x = "CENTER"
    t = bpy.data.objects.new("lbl", cu); sc.collection.objects.link(t)
    mt = bpy.data.materials.new("lblm"); mt.use_nodes = True
    mt.node_tree.nodes["Principled BSDF"].inputs["Emission Color"].default_value = (1, 1, 1, 1)
    mt.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 3.0
    cu.materials.append(mt)
    t.rotation_euler = cam.rotation_euler
    fwd = (c - cam.location).normalized()
    up = cam.rotation_euler.to_matrix() @ Vector((0, 1, 0))
    t.location = c - up * size * 0.36 - fwd * 0.0
sc.render.filepath = PNG
bpy.ops.render.render(write_still=True)
