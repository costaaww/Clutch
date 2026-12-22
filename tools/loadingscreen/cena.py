# Clutch PvP - animação da loading screen (Blender 5.3, Eevee).
# Vetoriza a logo oficial (clutch-logo.webp), extrude-a em 3D e renderiza:
#   frames   1..90  -> intro (toca uma vez): o C entra, a lâmina e o traço acendem,
#                      e "CLUTCH PVP" sai de dentro do C (máscara no lado direito do emblema);
#   frames  91..330 -> loop de 8 s sem salto (tudo periódico em t = (frame-91)/240).
# O último frame da intro encaixa no primeiro do loop (posição, rotação, brilhos e câmara).
#
# Uso (a partir da raiz do repo):
#   blender -b --factory-startup -P tools/loadingscreen/cena.py -- <pasta_frames> [inicio fim] [escala%]
#   blender -b --factory-startup -P tools/loadingscreen/codificar.py -- <pasta_frames> intro.webm 1 90
#   blender -b --factory-startup -P tools/loadingscreen/codificar.py -- <pasta_frames> loop.webm 91 330
#   blender -b --factory-startup -P tools/loadingscreen/som.py -- intro.wav
import bpy, math, sys, os
import numpy as np

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
OUT = argv[0] if argv else os.path.join(os.getcwd(), 'frames')
INTRO = 90
LOOP = 240
LAST = INTRO + LOOP
F0 = int(argv[1]) if len(argv) > 1 else 1
F1 = int(argv[2]) if len(argv) > 2 else LAST
PCT = int(argv[3]) if len(argv) > 3 else 100
RES = (2560, 1440)

LOGO = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'clutch-logo.webp')  # cópia de _marca/clutch-logo.webp
PXM = 0.0145  # metros por píxel da webp (logo com ~23 m de largura)
SPLIT_PX = 540  # à esquerda: emblema (C, lâmina, traço); à direita: CLUTCH PVP

def srgb(h):
    h = h.lstrip('#')
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in c) + (1.0,)

WHITE = srgb('#ece8e1')
RED = srgb('#ff2d3a')
RED_OFF = srgb('#2a0609')

import warnings; warnings.filterwarnings('ignore')
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
scene = bpy.context.scene
col = scene.collection

def empty(name, parent=None):
    o = bpy.data.objects.new(name, None)
    col.objects.link(o)
    o.parent = parent
    return o

root = empty('logo')
# Referencial fixo da máscara (não se mexe dentro da logo): o texto só existe à direita do emblema.
mask_ref = empty('mascara', root)

# ---------- materiais ----------
def mat_metal(name, color, rough):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled'); bsdf.name = 'BSDF'
    bsdf.inputs['Base Color'].default_value = color
    bsdf.inputs['Metallic'].default_value = 1.0
    bsdf.inputs['Roughness'].default_value = rough
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    # Faixa de luz diagonal que atravessa a logo: emissão = banda em (x + 0.45*y - pos).
    geo = nt.nodes.new('ShaderNodeNewGeometry')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(geo.outputs['Position'], sep.inputs[0])
    my = nt.nodes.new('ShaderNodeMath'); my.operation = 'MULTIPLY'; my.inputs[1].default_value = 0.45
    nt.links.new(sep.outputs['Y'], my.inputs[0])
    add = nt.nodes.new('ShaderNodeMath'); add.operation = 'ADD'
    nt.links.new(sep.outputs['X'], add.inputs[0]); nt.links.new(my.outputs[0], add.inputs[1])
    val = nt.nodes.new('ShaderNodeValue'); val.name = 'SWEEP'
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

def mat_neon(name, base=RED):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes['Principled BSDF']; bsdf.name = 'BSDF'
    bsdf.inputs['Base Color'].default_value = base
    bsdf.inputs['Roughness'].default_value = 0.25
    bsdf.inputs['Emission Color'].default_value = RED
    bsdf.inputs['Emission Strength'].default_value = 2.0
    return m

def link(obj, mat, parent):
    col.objects.link(obj)
    obj.data.materials.append(mat)
    obj.parent = parent
    return obj

# ---------- logo (vetorizada a partir da logo oficial) ----------
# A webp tem alpha: separa-se o vermelho do branco, seguem-se os contornos dos píxeis, suavizam-se
# e simplificam-se, e cada grupo vira uma curva 2D com enchimento, extrudida e com bisel.
img = bpy.data.images.load(LOGO)
W, H = img.size
px = np.array(img.pixels[:], dtype=np.float32).reshape(H, W, 4)  # linha 0 = baixo
alpha = px[..., 3] > 0.5
red_mask = alpha & ((px[..., 0] - px[..., 1]) > 0.4)
white_mask = alpha & ~red_mask
ys, xs = np.nonzero(alpha)
CX, CY = (xs.min() + xs.max() + 1) / 2, (ys.min() + ys.max() + 1) / 2
emb_cols = np.nonzero(alpha[:, :SPLIT_PX].any(axis=0))[0]
MASK_X = (emb_cols.max() + 1 - CX) * PXM + 0.05  # borda direita do emblema (traço vermelho)
TEXT_MIN = (np.nonzero(alpha[:, SPLIT_PX:].any(axis=0))[0].min() + SPLIT_PX - CX) * PXM
TEXT_MAX = (xs.max() + 1 - CX) * PXM
print('LOGO px', xs.min(), xs.max(), ys.min(), ys.max(), 'mascara', MASK_X)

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
        if len(loop) > 8 * UP:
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

# Contornos com precisão de 1/UP de píxel: o alpha (e o "quão vermelho") é ampliado com
# interpolação bilinear antes do limiar, como num marching squares, para as letras não ficarem
# com degraus nem ondulações.
UP = 4
X0, X1 = xs.min() - 3, xs.max() + 4
Y0, Y1 = ys.min() - 3, ys.max() + 4

def upsample(a):
    h, w = a.shape
    def axis_interp(arr, n_out, axis):
        c = (np.arange(n_out) + 0.5) / UP - 0.5
        i0 = np.clip(np.floor(c).astype(int), 0, arr.shape[axis] - 1)
        i1 = np.clip(i0 + 1, 0, arr.shape[axis] - 1)
        f = np.clip(c - np.floor(c), 0, 1)
        a0 = np.take(arr, i0, axis=axis); a1 = np.take(arr, i1, axis=axis)
        shape = [1, 1]; shape[axis] = n_out
        f = f.reshape(shape)
        return a0 * (1 - f) + a1 * f
    return axis_interp(axis_interp(a, h * UP, 0), w * UP, 1)

crop = px[Y0:Y1, X0:X1]
a_f = crop[..., 3]
red_f = a_f * np.clip((crop[..., 0] - crop[..., 1] - 0.2) / 0.4, 0, 1)
HI_RED = upsample(red_f) > 0.5
HI_WHITE = upsample(a_f - red_f) > 0.5

def loops_of(mask_hi, left):
    res = []
    for loop in trace(mask_hi):
        loop = loop / UP + (X0, Y0)  # volta a píxeis da webp
        if area(loop) < 40:
            continue
        if (loop[:, 0].mean() < SPLIT_PX) == left:
            res.append(loop)
    return res

def logo_curve(name, loops, mat, depth, parent):
    cu = bpy.data.curves.new(name, 'CURVE')
    cu.dimensions = '2D'
    cu.fill_mode = 'BOTH'
    cu.extrude = depth
    cu.bevel_depth = 0.02
    cu.bevel_resolution = 3
    cu.resolution_u = 1
    for loop in loops:
        pts = simplify(smooth(loop, k=8, it=3), 0.12)
        sp = cu.splines.new('POLY')
        sp.points.add(len(pts) - 1)
        for q, (x, y) in zip(sp.points, pts):
            q.co = ((x - CX) * PXM, (y - CY) * PXM, 0, 1)
        sp.use_cyclic_u = True
        sp.use_smooth = True  # paredes laterais lisas (sem riscas de facetas)
    print(name, 'contornos', len(loops))
    return link(bpy.data.objects.new(name, cu), mat, parent)

M_C = mat_metal('metal_c', WHITE, 0.28)
M_TXT = mat_metal('metal_texto', WHITE, 0.28)
M_EMB = mat_neon('neon_emblema', base=RED_OFF)
M_PVP = mat_neon('neon_pvp')

c_pivot = empty('c_pivot', root)            # o C entra a rodar/escalar à volta do seu centro
c_cols = np.nonzero(white_mask[:, :SPLIT_PX].any(axis=0))[0]
c_rows = np.nonzero(white_mask[:, :SPLIT_PX].any(axis=1))[0]
c_centre = (((c_cols.min() + c_cols.max()) / 2 - CX) * PXM, ((c_rows.min() + c_rows.max()) / 2 - CY) * PXM, 0)
c_pivot.location = c_centre
c_obj = logo_curve('C', loops_of(HI_WHITE, True), M_C, 0.32, c_pivot)
c_obj.location = (-c_centre[0], -c_centre[1], 0)
emb_obj = logo_curve('lamina_traco', loops_of(HI_RED, True), M_EMB, 0.26, root)
emb_obj.location.z = 0.04
text = empty('texto', root)
clutch = logo_curve('CLUTCH', loops_of(HI_WHITE, False), M_TXT, 0.32, text)
pvp = logo_curve('PVP', loops_of(HI_RED, False), M_PVP, 0.26, text)
pvp.location.z = 0.04
# Máscara geométrica: o texto passa a malha e é cortado (Boolean INTERSECT) por uma caixa que começa
# na borda direita do emblema e está presa ao referencial da logo. Enquanto desliza, só a parte que
# já "saiu" do C existe; a parte de trás nem é desenhada (com alpha dava riscas no C).
bpy.ops.mesh.primitive_cube_add(size=1)
mask_box = bpy.context.object; mask_box.name = 'mascara_caixa'
mask_box.parent = mask_ref
mask_box.scale = (80, 30, 6)
mask_box.location = (MASK_X + 40, 0, 0)
mask_box.hide_render = True
mask_box.display_type = 'WIRE'
deps = bpy.context.evaluated_depsgraph_get()
def to_mesh_masked(o):
    me = bpy.data.meshes.new_from_object(o.evaluated_get(deps))
    m = bpy.data.objects.new(o.name, me)
    col.objects.link(m)
    m.parent = o.parent
    m.location = o.location
    for p in m.data.polygons:
        p.use_smooth = True
    bpy.data.objects.remove(o, do_unlink=True)
    b = m.modifiers.new('mascara', 'BOOLEAN')
    b.operation = 'INTERSECT'
    b.object = mask_box
    b.solver = 'EXACT'
    return m
clutch = to_mesh_masked(clutch)
pvp = to_mesh_masked(pvp)
TEXT_START = -(TEXT_MAX - MASK_X) - 0.3     # todo o texto escondido atrás da borda do emblema

# ---------- fundo, luz, câmara ----------
world = bpy.data.worlds.new('mundo'); scene.world = world
world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Color'].default_value = srgb('#06070a')

# Fundo: só emissão (não apanha as luzes), quase preto com um brilho vermelho suave atrás da logo.
bpy.ops.mesh.primitive_plane_add(size=140, location=(0, 0, -4))
back = bpy.context.object; back.name = 'fundo'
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
hn.links.new(pw.outputs[0], hs.inputs[0])
mix = hn.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'
mix.inputs['A'].default_value = srgb('#07080b'); mix.inputs['B'].default_value = srgb('#4a0e16')
hn.links.new(hs.outputs[0], mix.inputs['Factor'])
hn.links.new(mix.outputs['Result'], em.inputs['Color'])
hn.links.new(em.outputs[0], ho.inputs[0])
back.data.materials.append(hm)

def light(name, loc, rot, energy, size, color=(1, 1, 1)):
    ld = bpy.data.lights.new(name, 'AREA'); ld.energy = energy; ld.size = size; ld.color = color
    o = bpy.data.objects.new(name, ld); o.location = loc; o.rotation_euler = rot
    col.objects.link(o); return o

light('chave', (-6, 5, 9), (math.radians(-25), math.radians(-30), 0), 600, 6)
light('recorte', (8, -4, 6), (math.radians(35), math.radians(45), 0), 500, 4, (1, 0.75, 0.78))
light('cima', (0, 8, 4), (math.radians(-60), 0, 0), 250, 10)

cam_d = bpy.data.cameras.new('cam'); cam_d.lens = 50
cam = bpy.data.objects.new('cam', cam_d); col.objects.link(cam)
scene.camera = cam
root.location = (0, 2.2, 0)  # logo acima do centro: a barra de progresso fica por baixo
CAM_Z = 52

# ---------- animação ----------
def clamp01(x): return max(0.0, min(1.0, x))
def ramp(f, a, b): return clamp01((f - a) / (b - a))
def smooth01(x): return x * x * (3 - 2 * x)
def out_cubic(x): return 1 - (1 - x) ** 3
def out_quint(x): return 1 - (1 - x) ** 5
def out_back(x, k=1.4):
    return 1 + (k + 1) * (x - 1) ** 3 + k * (x - 1) ** 2

def loop_state(t):
    w = 2 * math.pi * t
    rot = (math.radians(4) * math.sin(w + 0.6), math.radians(8) * math.sin(w), math.radians(0.6) * math.sin(2 * w))
    k = (t - 0.22) / 0.33
    sweep = -15 + 30 * (0.5 - 0.5 * math.cos(math.pi * k)) if 0 <= k <= 1 else (-30 if k < 0 else 30)
    pulse = 0.5 + 0.5 * math.cos(w)
    return rot, sweep, 1.3 + 0.8 * pulse, 0.5 + 0.25 * pulse

scene.frame_start = 1; scene.frame_end = LAST
scene.render.fps = 30
sweeps = [M_C.node_tree.nodes['SWEEP'], M_TXT.node_tree.nodes['SWEEP']]
emb_bsdf = M_EMB.node_tree.nodes['BSDF']
pvp_bsdf = M_PVP.node_tree.nodes['BSDF']
halo_n = hm.node_tree.nodes['HALO']

def key(sock_or_obj, path, value, f):
    setattr(sock_or_obj, path, value)
    sock_or_obj.keyframe_insert(path, frame=f)

for f in range(1, LAST + 2):
    if f > INTRO:
        rot, sweep, neon, halo = loop_state((f - INTRO - 1) / LOOP)
        c_s, c_ry, emb_e, emb_base, tx, cam_z, rx = 1.0, 0.0, neon, 1.0, 0.0, CAM_Z, 0.0
    else:
        # entra devagar na oscilação do loop (valor e velocidade contínuos no frame 91)
        rot0, _, neon, halo1 = loop_state((f - INTRO - 1) / LOOP)
        env = smooth01(ramp(f, 40, INTRO + 1))
        rot = tuple(r * env for r in rot0)
        # 1) o C aparece (frames 4-28)
        x = ramp(f, 4, 28)
        c_s = max(0.001, out_back(x)) if x > 0 else 0.001
        c_ry = math.radians(-110) * (1 - out_cubic(x))
        # 2) lâmina e traço acendem com um clarão (frames 20-44)
        on = ramp(f, 20, 30)
        flash = math.exp(-((f - 30) / 6) ** 2)
        emb_e = neon * on + 6.0 * flash * on
        emb_base = on
        # 3) "CLUTCH PVP" sai de dentro do C (frames 34-74)
        tx = TEXT_START * (1 - out_quint(ramp(f, 34, 74)))
        # o emblema começa ao centro do ecrã e a logo desliza para o lugar enquanto o texto sai
        rx = -c_centre[0] * (1 - out_quint(ramp(f, 34, 78)))
        # brilho de fecho a passar na logo (frames 62-88), sai pela direita
        k = ramp(f, 62, 88)
        sweep = -15 + 30 * smooth01(k) if 0 < k < 1 else (-30 if k == 0 else 30)
        halo = halo1 * smooth01(ramp(f, 6, 60))
        cam_z = CAM_Z + 7 * (1 - smooth01(ramp(f, 1, INTRO + 1)))
    root.rotation_euler = rot; root.keyframe_insert('rotation_euler', frame=f)
    root.location = (rx, 2.2, 0); root.keyframe_insert('location', frame=f)
    c_pivot.scale = (c_s, c_s, c_s); c_pivot.keyframe_insert('scale', frame=f)
    c_pivot.rotation_euler = (0, c_ry, 0); c_pivot.keyframe_insert('rotation_euler', frame=f)
    text.location = (tx, 0, 0); text.keyframe_insert('location', frame=f)
    cam.location = (0, 0, cam_z); cam.keyframe_insert('location', frame=f)
    for n in sweeps:
        n.outputs[0].default_value = sweep
        n.outputs[0].keyframe_insert('default_value', frame=f)
    s = emb_bsdf.inputs['Emission Strength']; s.default_value = emb_e; s.keyframe_insert('default_value', frame=f)
    b = emb_bsdf.inputs['Base Color']
    b.default_value = tuple(RED_OFF[i] + (RED[i] - RED_OFF[i]) * emb_base for i in range(3)) + (1,)
    b.keyframe_insert('default_value', frame=f)
    s = pvp_bsdf.inputs['Emission Strength']; s.default_value = neon; s.keyframe_insert('default_value', frame=f)
    halo_n.inputs[1].default_value = halo; halo_n.inputs[1].keyframe_insert('default_value', frame=f)

for a in bpy.data.actions:
    for fc in getattr(a, 'fcurves', []):
        for kp in fc.keyframe_points:
            kp.interpolation = 'LINEAR'
for a in bpy.data.actions:  # Blender 5: canais dentro de layers/strips/channelbags
    for layer in getattr(a, 'layers', []):
        for strip in layer.strips:
            for bag in getattr(strip, 'channelbags', []):
                for fc in bag.fcurves:
                    for kp in fc.keyframe_points:
                        kp.interpolation = 'LINEAR'

# ---------- render ----------
r = scene.render
r.engine = 'BLENDER_EEVEE'
r.resolution_x, r.resolution_y = RES
r.resolution_percentage = PCT
r.film_transparent = False
r.filter_size = 1.2
scene.eevee.taa_render_samples = 96
scene.view_settings.view_transform = 'Standard'
scene.view_settings.look = 'None'
r.dither_intensity = 1.0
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
    for k, v in (('Type', 'Bloom'), ('Quality', 'High'), ('Threshold', 0.9), ('Strength', 0.6), ('Size', 0.6)):
        try:
            gl.inputs[k].default_value = v
        except Exception as e:
            print('glare', k, e)
    tree.links.new(rl.outputs['Image'], gl.inputs['Image'])
    tree.links.new(gl.outputs['Image'], go.inputs[0])
except Exception as e:
    print('compositor falhou', e)

os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, 'cena.blend'))
scene.frame_start = F0; scene.frame_end = F1
bpy.ops.render.render(animation=True)
