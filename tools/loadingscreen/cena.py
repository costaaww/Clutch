# Clutch PvP - animação da loading screen (Blender 5.3, Eevee).
# Vetoriza a logo oficial (clutch-logo.webp), extrude-a em 3D e renderiza um loop de 8 s a 30 fps.
#
# Uso (a partir da raiz do repo):
#   blender -b --factory-startup -P tools/loadingscreen/cena.py -- <pasta_frames> [inicio fim] [escala%]
# Depois: blender -b --factory-startup -P tools/loadingscreen/codificar.py -- <pasta_frames> <saida.webm>
#
# O loop não salta: tudo o que se mexe é função periódica de t = frame/240
# (rotações seno, pulsar do néon) e o brilho que passa entra e sai fora da logo.
import bpy, bmesh, math, sys, os
from mathutils import Vector

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
OUT = argv[0] if argv else os.path.join(os.getcwd(), 'frames')
F0 = int(argv[1]) if len(argv) > 1 else 1
F1 = int(argv[2]) if len(argv) > 2 else 240
PCT = int(argv[3]) if len(argv) > 3 else 100

FRAMES = 240
LOGO = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'clutch-logo.webp')  # cópia de _marca/clutch-logo.webp
PXM = 0.0145  # metros por píxel da webp (logo com ~21 m de largura)

def srgb(h):
    h = h.lstrip('#')
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in c) + (1.0,)

WHITE = srgb('#ece8e1')
RED = srgb('#ff2d3a')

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

# ---------- logo (vetorizada a partir da logo oficial, _marca/clutch-logo.webp) ----------
# A webp tem alpha: separa-se o vermelho (lâmina, traço da mira e PVP) do branco (C e CLUTCH),
# seguem-se os contornos dos píxeis, suavizam-se e simplificam-se, e cada cor vira uma curva 2D
# com enchimento (os furos das letras saem sozinhos) extrudida e com bisel.
import numpy as np

root = bpy.data.objects.new('logo', None)
col.objects.link(root)

img = bpy.data.images.load(LOGO)
W, H = img.size
px = np.array(img.pixels[:], dtype=np.float32).reshape(H, W, 4)  # linha 0 = baixo
alpha = px[..., 3] > 0.5
red_mask = alpha & ((px[..., 0] - px[..., 1]) > 0.4)
white_mask = alpha & ~red_mask
ys, xs = np.nonzero(alpha)
CX, CY = (xs.min() + xs.max() + 1) / 2, (ys.min() + ys.max() + 1) / 2
print('LOGO px', xs.min(), xs.max(), ys.min(), ys.max())

def trace(mask):
    """Contornos fechados (em cantos de píxel) de uma máscara binária."""
    m = np.pad(mask, 1)
    inside = m[1:-1, 1:-1]
    edges = {}
    def add(a, b):
        edges.setdefault(a, []).append(b)
    yy, xx = np.nonzero(inside & ~m[:-2, 1:-1])   # vizinho de baixo fora
    for y, x in zip(yy, xx): add((x, y), (x + 1, y))
    yy, xx = np.nonzero(inside & ~m[1:-1, 2:])    # direita
    for y, x in zip(yy, xx): add((x + 1, y), (x + 1, y + 1))
    yy, xx = np.nonzero(inside & ~m[2:, 1:-1])    # cima
    for y, x in zip(yy, xx): add((x + 1, y + 1), (x, y + 1))
    yy, xx = np.nonzero(inside & ~m[1:-1, :-2])   # esquerda
    for y, x in zip(yy, xx): add((x, y + 1), (x, y))
    loops = []
    while edges:
        start = next(iter(edges))
        loop = [start]
        cur = start
        while True:
            nxt = edges[cur].pop()
            if not edges[cur]:
                del edges[cur]
            if nxt == start:
                break
            loop.append(nxt)
            cur = nxt
            if cur not in edges:
                break
        if len(loop) > 8:
            loops.append(np.array(loop, dtype=np.float64))
    return loops

def area(p):
    x, y = p[:, 0], p[:, 1]
    return 0.5 * abs(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1)))

def smooth(p, k=3, it=2):
    for _ in range(it):
        acc = np.zeros_like(p)
        for d in range(-k, k + 1):
            acc += np.roll(p, d, axis=0)
        p = acc / (2 * k + 1)
    return p

def rdp(p, eps):
    if len(p) < 3:
        return p
    a, b = p[0], p[-1]
    ab = b - a
    n = np.hypot(*ab)
    d = np.abs(np.cross(ab, p - a)) / n if n > 0 else np.hypot(*(p - a).T)
    i = int(np.argmax(d))
    if d[i] > eps:
        return np.vstack([rdp(p[:i + 1], eps)[:-1], rdp(p[i:], eps)])
    return np.vstack([a, b])

def simplify(p, eps=0.35):
    i = len(p) // 2  # fecha o anel dividindo em duas metades
    return np.vstack([rdp(p[:i + 1], eps)[:-1], rdp(np.vstack([p[i:], p[:1]]), eps)[:-1]])

def logo_curve(name, mask, mat, depth):
    cu = bpy.data.curves.new(name, 'CURVE')
    cu.dimensions = '2D'
    cu.fill_mode = 'BOTH'
    cu.extrude = depth
    cu.bevel_depth = 0.02
    cu.bevel_resolution = 2
    n = 0
    for loop in trace(mask):
        if area(loop) < 40:
            continue
        pts = simplify(smooth(loop))
        sp = cu.splines.new('POLY')
        sp.points.add(len(pts) - 1)
        for q, (x, y) in zip(sp.points, pts):
            q.co = ((x - CX) * PXM, (y - CY) * PXM, 0, 1)
        sp.use_cyclic_u = True
        n += 1
    print(name, 'contornos', n)
    o = bpy.data.objects.new(name, cu)
    return link(o, mat, root)

white_obj = logo_curve('branco', white_mask, M_WHITE, 0.32)
red_obj = logo_curve('vermelho', red_mask, M_NEON, 0.26)
red_obj.location.z = 0.04  # néon ligeiramente à frente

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

area('chave', (-6, 5, 9), (math.radians(-25), math.radians(-30), 0), 600, 6)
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
    # brilho: entra pela esquerda aos 2 s e sai pela direita aos 4.5 s; fora disso está longe.
    k = (t - 0.22) / 0.33
    pos = -30 + 60 * k if 0 <= k <= 1 else (-30 if k < 0 else 30)
    if 0 <= k <= 1:
        pos = -15 + 30 * (0.5 - 0.5 * math.cos(math.pi * k))
    for n in sweep_nodes:
        n.outputs[0].default_value = pos
        n.outputs[0].keyframe_insert('default_value', frame=f)
    pulse = 0.5 + 0.5 * math.cos(w)
    neon_bsdf.inputs['Emission Strength'].default_value = 1.3 + 0.8 * pulse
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
