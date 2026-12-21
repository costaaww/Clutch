# Clutch PvP - animação da loading screen (Blender 5.3, Eevee).
# Constrói a logo (C aberto + mira + CLUTCH/PVP) em 3D e renderiza um loop de 8 s a 30 fps.
#
# Uso (a partir da raiz do repo):
#   blender -b --factory-startup -P tools/loadingscreen/cena.py -- <pasta_frames> [inicio fim] [escala%]
# Depois: blender -b --factory-startup -P tools/loadingscreen/codificar.py -- <pasta_frames> <saida.webm>
#
# O loop não salta: tudo o que se mexe é função periódica de t = frame/240
# (rotações seno, gema a rodar 180°, que é simétrica) e o brilho que passa entra e sai fora da logo.
import bpy, bmesh, math, sys, os
from mathutils import Vector

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
OUT = argv[0] if argv else os.path.join(os.getcwd(), 'frames')
F0 = int(argv[1]) if len(argv) > 1 else 1
F1 = int(argv[2]) if len(argv) > 2 else 240
PCT = int(argv[3]) if len(argv) > 3 else 100

FRAMES = 240
S = 0.1  # 1 unidade do SVG = 0.1 m
FONT = 'C:/Windows/Fonts/seguibl.ttf'

def srgb(h):
    h = h.lstrip('#')
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in c) + (1.0,)

WHITE = srgb('#ece8e1')
RED = srgb('#ff4f5e')

import warnings; warnings.filterwarnings('ignore')
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
scene = bpy.context.scene
col = scene.collection

# ---------- materiais ----------
def mat_metal(name, color, rough, sweep=True):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    bsdf.inputs['Base Color'].default_value = color
    bsdf.inputs['Metallic'].default_value = 1.0
    bsdf.inputs['Roughness'].default_value = rough
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    if sweep:
        # Faixa de luz diagonal que atravessa a logo: emissão = banda em (x + 0.45*y - pos).
        tc = nt.nodes.new('ShaderNodeNewGeometry')
        sep = nt.nodes.new('ShaderNodeSeparateXYZ')
        nt.links.new(tc.outputs['Position'], sep.inputs[0])
        my = nt.nodes.new('ShaderNodeMath'); my.operation = 'MULTIPLY'; my.inputs[1].default_value = 0.45
        nt.links.new(sep.outputs['Y'], my.inputs[0])
        add = nt.nodes.new('ShaderNodeMath'); add.operation = 'ADD'
        nt.links.new(sep.outputs['X'], add.inputs[0]); nt.links.new(my.outputs[0], add.inputs[1])
        val = nt.nodes.new('ShaderNodeValue'); val.name = 'SWEEP'; val.label = 'SWEEP'
        sub = nt.nodes.new('ShaderNodeMath'); sub.operation = 'SUBTRACT'
        nt.links.new(add.outputs[0], sub.inputs[0]); nt.links.new(val.outputs[0], sub.inputs[1])
        ab = nt.nodes.new('ShaderNodeMath'); ab.operation = 'ABSOLUTE'
        nt.links.new(sub.outputs[0], ab.inputs[0])
        band = nt.nodes.new('ShaderNodeMapRange')
        band.inputs['From Min'].default_value = 0.0
        band.inputs['From Max'].default_value = 1.1
        band.inputs['To Min'].default_value = 1.0
        band.inputs['To Max'].default_value = 0.0
        band.interpolation_type = 'SMOOTHSTEP'
        nt.links.new(ab.outputs[0], band.inputs['Value'])
        st = nt.nodes.new('ShaderNodeMath'); st.operation = 'MULTIPLY'; st.inputs[1].default_value = 3.0
        nt.links.new(band.outputs[0], st.inputs[0])
        bsdf.inputs['Emission Color'].default_value = (1.0, 0.93, 0.9, 1)
        nt.links.new(st.outputs[0], bsdf.inputs['Emission Strength'])
    return m

def mat_neon(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes['Principled BSDF']
    bsdf.inputs['Base Color'].default_value = RED
    bsdf.inputs['Roughness'].default_value = 0.25
    bsdf.inputs['Emission Color'].default_value = RED
    bsdf.inputs['Emission Strength'].default_value = 4.0
    return m

M_WHITE = mat_metal('metal_claro', WHITE, 0.28)

M_NEON = mat_neon('neon')

def link(obj, mat, parent):
    col.objects.link(obj)
    obj.data.materials.append(mat)
    obj.parent = parent
    return obj

def bevel(obj, w, seg=3):
    b = obj.modifiers.new('bevel', 'BEVEL')
    b.width = w; b.segments = seg; b.limit_method = 'ANGLE'
    obj.modifiers.new('ws', 'WEIGHTED_NORMAL')

# ---------- logo ----------
root = bpy.data.objects.new('logo', None)
col.objects.link(root)

def P(x, y):  # coordenadas do SVG -> metros (y para cima)
    return Vector(((x) * S, -(y) * S, 0))

# C aberto: arco do SVG, centro (48,48) já com translate(16,16), raio 22, traço 7.
def ring_sector(name, cx, cy, r, w, a0, a1, depth, seg=96):
    bm = bmesh.new()
    vi, vo = [], []
    for i in range(seg + 1):
        a = math.radians(a0 + (a1 - a0) * i / seg)
        for rr, lst in ((r - w / 2, vi), (r + w / 2, vo)):
            lst.append(bm.verts.new((cx + rr * math.cos(a), cy + rr * math.sin(a), 0)))
    for i in range(seg):
        bm.faces.new((vi[i], vi[i + 1], vo[i + 1], vo[i]))
    ext = bmesh.ops.extrude_face_region(bm, geom=bm.faces[:])
    for v in [g for g in ext['geom'] if isinstance(g, bmesh.types.BMVert)]:
        v.co.z += depth
    bmesh.ops.translate(bm, verts=bm.verts[:], vec=(0, 0, -depth / 2))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    return bpy.data.objects.new(name, me)

c = ring_sector('C', 48 * S, -48 * S, 22 * S, 7 * S, 40, 320, 0.9)
link(c, M_WHITE, root); bevel(c, 0.06)

# Traço da mira (x 60..78, y 46..50) e gema (losango de meia-diagonal 7 em (48,48)).
def box(name, x0, x1, y0, y1, d):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts:
        v.co.x = (x0 + x1) / 2 * S + v.co.x * (x1 - x0) * S
        v.co.y = -(y0 + y1) / 2 * S + v.co.y * (y1 - y0) * S
        v.co.z *= d
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    return bpy.data.objects.new(name, me)

bar = box('mira', 60, 78, 46, 50, 0.4)
link(bar, M_NEON, root); bevel(bar, 0.04)

bm = bmesh.new()
h = 7 * S
top = bm.verts.new((0, 0, h * 0.9)); bot = bm.verts.new((0, 0, -h * 0.9))
eq = [bm.verts.new((h * math.cos(a), h * math.sin(a), 0)) for a in (0, math.pi / 2, math.pi, 3 * math.pi / 2)]
for i in range(4):
    bm.faces.new((eq[i], eq[(i + 1) % 4], top)); bm.faces.new((eq[(i + 1) % 4], eq[i], bot))
me = bpy.data.meshes.new('gema'); bm.to_mesh(me); bm.free()
gem_pivot = bpy.data.objects.new('gema_pivot', None)
col.objects.link(gem_pivot); gem_pivot.parent = root
gem_pivot.location = P(48, 48)
gem = link(bpy.data.objects.new('gema', me), M_NEON, gem_pivot)
gem.rotation_euler = (0, math.pi / 2, 0)  # bico para a câmara visto de lado -> losango de frente

def text(name, body, x, y, size, spacing, mat, depth):
    cu = bpy.data.curves.new(name, 'FONT')
    cu.body = body
    cu.font = bpy.data.fonts.load(FONT)
    cu.size = size * S
    cu.space_character = spacing
    cu.extrude = depth
    cu.bevel_depth = 0.012
    cu.bevel_resolution = 2
    o = bpy.data.objects.new(name, cu)
    o.location = P(x, y)
    return link(o, mat, root)

t1 = text('CLUTCH', 'CLUTCH', 96, 52, 40, 1.18, M_WHITE, 0.35)
t2 = text('PVP', 'PVP', 98, 76, 15, 2.3, M_NEON, 0.2)


bpy.context.view_layer.update()
pts = []
for o in (c, bar, t1, t2):
    pts += [o.matrix_world @ Vector(b) for b in o.bound_box]
mn = Vector((min(p.x for p in pts), min(p.y for p in pts), 0))
mx = Vector((max(p.x for p in pts), max(p.y for p in pts), 0))
centre = (mn + mx) / 2
for o in root.children:
    o.location -= centre
print('LOGO size', mx - mn)

# ---------- fundo, luz, câmara ----------
world = bpy.data.worlds.new('mundo'); scene.world = world
world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Color'].default_value = srgb('#06070a')
world.node_tree.nodes['Background'].inputs['Strength'].default_value = 1.0

# Fundo: só emissão (não apanha as luzes), quase preto com um brilho vermelho suave atrás da logo.
bpy.ops.mesh.primitive_plane_add(size=120, location=(0, 0, -4))
halo = bpy.context.object; halo.name = 'fundo'
hm = bpy.data.materials.new('fundo'); hm.use_nodes = True
hn = hm.node_tree; hn.nodes.clear()
ho = hn.nodes.new('ShaderNodeOutputMaterial')
em = hn.nodes.new('ShaderNodeEmission')
grad = hn.nodes.new('ShaderNodeTexGradient'); grad.gradient_type = 'SPHERICAL'
tcd = hn.nodes.new('ShaderNodeTexCoord')
mp = hn.nodes.new('ShaderNodeMapping')
mp.inputs['Location'].default_value = (0, -2.2 / 13, 0)
mp.inputs['Scale'].default_value = (1 / 26, 1 / 13, 1)
hn.links.new(tcd.outputs['Object'], mp.inputs[0]); hn.links.new(mp.outputs[0], grad.inputs[0])
pw = hn.nodes.new('ShaderNodeMath'); pw.operation = 'POWER'; pw.inputs[1].default_value = 1.8
hn.links.new(grad.outputs['Fac'], pw.inputs[0])
hs = hn.nodes.new('ShaderNodeMath'); hs.operation = 'MULTIPLY'; hs.inputs[1].default_value = 0.6; hs.name = 'HALO'
mix = hn.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'
mix.inputs['A'].default_value = srgb('#07080b'); mix.inputs['B'].default_value = srgb('#4a0e16')
hn.links.new(hs.outputs[0], mix.inputs['Factor'])
hn.links.new(mix.outputs['Result'], em.inputs['Color'])
hn.links.new(pw.outputs[0], hs.inputs[0])
hn.links.new(em.outputs[0], ho.inputs[0])
halo.data.materials.append(hm)

def area(name, loc, rot, energy, size, color=(1, 1, 1)):
    ld = bpy.data.lights.new(name, 'AREA'); ld.energy = energy; ld.size = size; ld.color = color
    o = bpy.data.objects.new(name, ld); o.location = loc; o.rotation_euler = rot
    col.objects.link(o); return o

area('chave', (-6, 5, 9), (math.radians(-25), math.radians(-30), 0), 900, 6)
area('recorte', (8, -4, 6), (math.radians(35), math.radians(45), 0), 500, 4, (1, 0.75, 0.78))
area('cima', (0, 8, 4), (math.radians(-60), 0, 0), 250, 10)

cam_d = bpy.data.cameras.new('cam'); cam_d.lens = 50
cam = bpy.data.objects.new('cam', cam_d); col.objects.link(cam)
cam.location = (0, 0, 52); cam.rotation_euler = (0, 0, 0)
scene.camera = cam
# Logo um pouco acima do centro, para a barra de progresso ficar por baixo.
root.location = (0, 2.2, 0)

# ---------- animação (periódica em 240 frames) ----------
scene.frame_start = 1; scene.frame_end = FRAMES
scene.render.fps = 30
sweep_nodes = [M_WHITE.node_tree.nodes['SWEEP']]
neon_bsdf = M_NEON.node_tree.nodes['Principled BSDF']
halo_n = hm.node_tree.nodes['HALO']
for f in range(1, FRAMES + 2):
    t = (f - 1) / FRAMES
    w = 2 * math.pi * t
    root.rotation_euler = (math.radians(5) * math.sin(w + 0.6), math.radians(9) * math.sin(w), math.radians(0.8) * math.sin(w * 2))
    root.keyframe_insert('rotation_euler', frame=f)
    gem_pivot.rotation_euler = (2 * math.pi * t, 0, 0)  # gema dá uma volta completa
    gem_pivot.keyframe_insert('rotation_euler', frame=f)
    # brilho: entra pela esquerda aos 2 s e sai pela direita aos 4.5 s; fora disso está longe.
    k = (t - 0.22) / 0.33
    pos = -30 + 60 * k if 0 <= k <= 1 else (-30 if k < 0 else 30)
    if 0 <= k <= 1:
        pos = -15 + 30 * (0.5 - 0.5 * math.cos(math.pi * k))
    for n in sweep_nodes:
        n.outputs[0].default_value = pos
        n.outputs[0].keyframe_insert('default_value', frame=f)
    pulse = 0.5 + 0.5 * math.cos(w)
    neon_bsdf.inputs['Emission Strength'].default_value = 2.2 + 1.3 * pulse
    neon_bsdf.inputs['Emission Strength'].keyframe_insert('default_value', frame=f)
    halo_n.inputs[1].default_value = 0.5 + 0.25 * pulse
    halo_n.inputs[1].keyframe_insert('default_value', frame=f)

for a in bpy.data.actions:
    for fc in getattr(a, 'fcurves', []):
        for kp in fc.keyframe_points:
            kp.interpolation = 'LINEAR'

# ---------- render ----------
r = scene.render
r.engine = 'BLENDER_EEVEE'
r.resolution_x = 1920; r.resolution_y = 1080; r.resolution_percentage = PCT
scene.eevee.taa_render_samples = 32
scene.view_settings.view_transform = 'Standard'
scene.view_settings.look = 'None'
r.image_settings.file_format = 'PNG'
r.image_settings.color_mode = 'RGB'
r.filepath = os.path.join(OUT, '####')

# Bloom no compositor (API 5.x: node group).
try:
    tree = bpy.data.node_groups.new('comp', 'CompositorNodeTree')
    scene.compositing_node_group = tree
    tree.interface.new_socket('Image', in_out='OUTPUT', socket_type='NodeSocketColor')
    rl = tree.nodes.new('CompositorNodeRLayers')
    gl = tree.nodes.new('CompositorNodeGlare')
    go = tree.nodes.new('NodeGroupOutput')
    def setp(node, key, val):
        if key in node.inputs:
            node.inputs[key].default_value = val
        else:
            setattr(node, key.lower().replace(' ', '_'), val)
    for k, v in (('Type', 'Bloom'), ('Quality', 'High'), ('Threshold', 0.9), ('Strength', 0.6), ('Size', 0.6)):
        try: setp(gl, k, v)
        except Exception as e: print('glare', k, e)
    tree.links.new(rl.outputs['Image'], gl.inputs['Image'])
    tree.links.new(gl.outputs['Image'], go.inputs[0])
    print('compositor ok', [i.name for i in gl.inputs])
except Exception as e:
    print('compositor falhou', e)

os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, 'cena.blend'))
scene.frame_start = F0; scene.frame_end = F1
bpy.ops.render.render(animation=True)
