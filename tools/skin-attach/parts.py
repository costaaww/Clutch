# Procedural attachment parts. Units: metres. +X = barrel direction, +Z = up.
# Each builder appends geometry to a bmesh with a material role index:
#   0 MAIN, 1 SEC, 2 TER, 3 ACC, 4 DARK, 5 GLOW
import bmesh, math
from mathutils import Vector, Matrix

MAIN, SEC, TER, ACC, DARK, GLOW = range(6)


def _tag(bm, faces, role):
    for f in faces:
        f.material_index = role


def cyl(bm, x0, x1, r0, r1=None, role=MAIN, seg=24, cap0=True, cap1=True, y=0.0, z=0.0, axis='x', bevel=False):
    """Frustum along an axis from a0 to a1 (axis x, y or z), centred on the other two coords."""
    r1 = r0 if r1 is None else r1
    def P(a, ang, r):
        c, s = math.cos(ang) * r, math.sin(ang) * r
        if axis == 'x':
            return Vector((a, y + c, z + s))
        if axis == 'y':
            return Vector((y + c, a, z + s))
        return Vector((y + c, z + s, a))
    ring0 = [bm.verts.new(P(x0, 2 * math.pi * i / seg, r0)) for i in range(seg)]
    ring1 = [bm.verts.new(P(x1, 2 * math.pi * i / seg, r1)) for i in range(seg)]
    faces = []
    for i in range(seg):
        j = (i + 1) % seg
        faces.append(bm.faces.new((ring0[i], ring0[j], ring1[j], ring1[i])))
    if cap0:
        faces.append(bm.faces.new(list(reversed(ring0))))
    if cap1:
        faces.append(bm.faces.new(ring1))
    _tag(bm, faces, role)
    return faces


def tube(bm, x0, x1, ro, ri, role=MAIN, inner_role=DARK, seg=24, axis='x', y=0.0, z=0.0):
    """Hollow tube (outer radius ro, inner ri) with annular caps."""
    def P(a, ang, r):
        c, s = math.cos(ang) * r, math.sin(ang) * r
        if axis == 'x':
            return Vector((a, y + c, z + s))
        if axis == 'y':
            return Vector((y + c, a, z + s))
        return Vector((y + c, z + s, a))
    o0 = [bm.verts.new(P(x0, 2 * math.pi * i / seg, ro)) for i in range(seg)]
    o1 = [bm.verts.new(P(x1, 2 * math.pi * i / seg, ro)) for i in range(seg)]
    i0 = [bm.verts.new(P(x0, 2 * math.pi * i / seg, ri)) for i in range(seg)]
    i1 = [bm.verts.new(P(x1, 2 * math.pi * i / seg, ri)) for i in range(seg)]
    outer, inner = [], []
    for i in range(seg):
        j = (i + 1) % seg
        outer.append(bm.faces.new((o0[i], o0[j], o1[j], o1[i])))
        inner.append(bm.faces.new((i1[i], i1[j], i0[j], i0[i])))
        outer.append(bm.faces.new((o0[j], o0[i], i0[i], i0[j])))
        outer.append(bm.faces.new((o1[i], o1[j], i1[j], i1[i])))
    _tag(bm, outer, role)
    _tag(bm, inner, inner_role)


def box(bm, mn, mx, role=MAIN, mat=None):
    mn, mx = Vector(mn), Vector(mx)
    c = [Vector((x, y, z)) for x in (mn.x, mx.x) for y in (mn.y, mx.y) for z in (mn.z, mx.z)]
    if mat:
        c = [mat @ v for v in c]
    v = [bm.verts.new(p) for p in c]
    idx = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    faces = [bm.faces.new([v[i] for i in f]) for f in idx]
    _tag(bm, faces, role)
    return faces


def chamfer_box(bm, mn, mx, ch, role=MAIN, mat=None):
    """Box with chamfered edges along X (octagonal section)."""
    mn, mx = Vector(mn), Vector(mx)
    y0, y1, z0, z1 = mn.y, mx.y, mn.z, mx.z
    prof = [(y0 + ch, z0), (y1 - ch, z0), (y1, z0 + ch), (y1, z1 - ch), (y1 - ch, z1), (y0 + ch, z1), (y0, z1 - ch), (y0, z0 + ch)]
    def V(x, p):
        q = Vector((x, p[0], p[1]))
        return bm.verts.new(mat @ q if mat else q)
    a = [V(mn.x, p) for p in prof]
    b = [V(mx.x, p) for p in prof]
    n = len(prof)
    faces = [bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i])) for i in range(n)]
    faces.append(bm.faces.new(list(reversed(a))))
    faces.append(bm.faces.new(b))
    _tag(bm, faces, role)
    return faces


# ---------------------------------------------------------------- theme motifs
def motif_ring(bm, theme, x, r, role_band=ACC):
    """A decorative band around a tube at x (radius r), shaped by theme."""
    if theme == 'boiler':  # gear ring
        teeth = 16
        cyl(bm, x - 0.004, x + 0.004, r + 0.0015, role=role_band, seg=32)
        for i in range(teeth):
            a = 2 * math.pi * i / teeth
            m = Matrix.Translation((x, 0, 0)) @ Matrix.Rotation(a, 4, 'X')
            box(bm, (-0.003, -0.0018, r + 0.001), (0.003, 0.0018, r + 0.0045), role=role_band, mat=m)
    elif theme == 'cryo':  # cooling fins
        for k in range(3):
            cyl(bm, x - 0.007 + k * 0.006, x - 0.005 + k * 0.006, r + 0.004, role=role_band, seg=28)
    elif theme in ('ember', 'ossuary'):  # spikes / bone teeth
        n = 6
        cyl(bm, x - 0.003, x + 0.003, r + 0.001, role=role_band, seg=24)
        for i in range(n):
            a = 2 * math.pi * (i + 0.5) / n
            m = Matrix.Translation((x, 0, 0)) @ Matrix.Rotation(a, 4, 'X')
            v0 = bm.verts.new(m @ Vector((-0.004, -0.002, r)))
            v1 = bm.verts.new(m @ Vector((0.004, -0.002, r)))
            v2 = bm.verts.new(m @ Vector((0.004, 0.002, r)))
            v3 = bm.verts.new(m @ Vector((-0.004, 0.002, r)))
            tip = bm.verts.new(m @ Vector((0.006 if theme == 'ember' else 0.0, 0.0, r + (0.009 if theme == 'ember' else 0.006))))
            fs = [bm.faces.new((v0, v1, tip)), bm.faces.new((v1, v2, tip)), bm.faces.new((v2, v3, tip)), bm.faces.new((v3, v0, tip))]
            _tag(bm, fs, role_band)
    elif theme == 'gala':  # ribbon + baubles
        cyl(bm, x - 0.004, x + 0.004, r + 0.0012, role=role_band, seg=28)
        for i in range(4):
            a = 2 * math.pi * i / 4 + 0.4
            cy, cz = math.cos(a) * (r + 0.004), math.sin(a) * (r + 0.004)
            cyl(bm, x - 0.0025, x + 0.0025, 0.0025, role=GLOW, seg=10, y=cy, z=cz)
    elif theme == 'sugar':  # candy stripes
        for k in range(3):
            cyl(bm, x - 0.009 + k * 0.007, x - 0.006 + k * 0.007, r + 0.0012, role=role_band if k % 2 == 0 else GLOW, seg=24)
    elif theme == 'coin':  # arcade buttons
        cyl(bm, x - 0.004, x + 0.004, r + 0.001, role=role_band, seg=24)
        for i in range(3):
            a = math.pi / 2 + (i - 1) * 0.7
            cy, cz = math.cos(a) * (r + 0.001), math.sin(a) * (r + 0.001)
            m = Matrix.Translation((x, cy, cz)) @ Matrix.Rotation(a - math.pi / 2, 4, 'X')
            cyl(bm, 0, 0.003, 0.0022, role=GLOW, seg=12, axis='z')
            for v in bm.verts[-24:]:
                v.co = m @ v.co
    elif theme == 'crew':  # hazard band
        cyl(bm, x - 0.006, x + 0.006, r + 0.001, role=role_band, seg=24)
    elif theme == 'sunken':  # barnacles
        cyl(bm, x - 0.003, x + 0.003, r + 0.0008, role=role_band, seg=20)
        for i in range(5):
            a = 2 * math.pi * i / 5 + 0.3
            cy, cz = math.cos(a) * (r + 0.001), math.sin(a) * (r + 0.001)
            cyl(bm, x - 0.002 + (i % 2) * 0.006, x + 0.001 + (i % 2) * 0.006, 0.0022, 0.0012, role=role_band, seg=8, y=cy, z=cz)
    elif theme == 'rally':  # racing stripes
        cyl(bm, x - 0.008, x - 0.005, r + 0.001, role=role_band, seg=24)
        cyl(bm, x - 0.002, x + 0.001, r + 0.001, role=role_band, seg=24)
    else:  # field / heirloom: simple metal band
        cyl(bm, x - 0.003, x + 0.003, r + 0.0008, role=role_band, seg=24)


# ---------------------------------------------------------------- parts
def suppressor(bm, theme, r, L):
    tube(bm, -0.012, 0.0, r * 0.62, r * 0.42, role=SEC)                 # thread collar (overlaps the barrel)
    cyl(bm, 0.0, 0.006, r * 0.75, r, role=SEC, seg=28, cap0=True, cap1=False)
    cyl(bm, 0.006, L - 0.008, r, role=MAIN, seg=28, cap0=False, cap1=False)
    cyl(bm, L - 0.008, L, r, r * 0.85, role=SEC, seg=28, cap0=False, cap1=False)
    tube(bm, L, L + 0.002, r * 0.85, r * 0.3, role=SEC)
    cyl(bm, L - 0.004, L + 0.0005, r * 0.3, role=DARK, seg=12, cap0=False)
    # glowing slots along the body
    for i in range(6):
        a = 2 * math.pi * i / 6
        m = Matrix.Rotation(a, 4, 'X')
        box(bm, (0.02, -0.0016, r - 0.0004), (L - 0.03, 0.0016, r + 0.0006), role=GLOW, mat=m)
    motif_ring(bm, theme, 0.012, r)
    motif_ring(bm, theme, L - 0.016, r)


def flashlight(bm, theme, r, L, gap):
    """Hangs below the mount point (-Z). gap = distance from mount face to tube axis."""
    zc = -gap
    box(bm, (L * 0.25, -0.006, zc + r * 0.4), (L * 0.75, 0.006, 0.0015), role=SEC)   # clamp
    cyl(bm, 0.0, L, r, role=MAIN, seg=20, z=zc)
    cyl(bm, L, L + 0.006, r, r * 1.35, role=SEC, seg=20, z=zc, cap1=False)
    tube(bm, L + 0.006, L + 0.008, r * 1.35, r * 1.05, role=SEC, z=zc, seg=20)
    cyl(bm, L + 0.004, L + 0.0065, r * 1.08, role=GLOW, seg=20, z=zc, cap0=False)   # lens
    cyl(bm, -0.004, 0.0, r * 0.7, role=DARK, seg=12, z=zc, cap1=False)              # tail cap
    if theme in ('boiler', 'cryo', 'gala', 'sugar', 'ember', 'ossuary'):
        motif_ring(bm, theme, L * 0.5, r)
    else:
        cyl(bm, L * 0.45, L * 0.55, r + 0.0008, role=ACC, seg=20, z=zc)


def rail_base(bm, L, w=0.012, h=0.005, role=SEC):
    chamfer_box(bm, (-L / 2, -w / 2, 0.0), (L / 2, w / 2, h), 0.0015, role=role)


def scope_tube(bm, theme, r, L, h, bell=1.35, glow_lens=True):
    """Scope tube centred at height h, from -L/2 to L/2."""
    rail_base(bm, L * 0.55)
    for xm in (-L * 0.18, L * 0.18):  # rings
        box(bm, (xm - 0.004, -0.004, 0.004), (xm + 0.004, 0.004, h), role=SEC)
        cyl(bm, xm - 0.005, xm + 0.005, r + 0.0015, role=SEC, seg=24, z=h)
    cyl(bm, -L * 0.32, L * 0.30, r, role=MAIN, seg=24, z=h, cap0=False, cap1=False)
    cyl(bm, L * 0.30, L * 0.40, r, r * bell, role=MAIN, seg=24, z=h, cap0=False, cap1=False)
    cyl(bm, L * 0.40, L * 0.5, r * bell, role=SEC, seg=24, z=h, cap0=False, cap1=False)
    cyl(bm, -L * 0.42, -L * 0.32, r * 1.15, r, role=MAIN, seg=24, z=h, cap0=False, cap1=False)
    cyl(bm, -L * 0.5, -L * 0.42, r * 1.15, role=SEC, seg=24, z=h, cap0=False, cap1=False)
    # lenses
    cyl(bm, L * 0.5 - 0.002, L * 0.5, r * bell * 0.92, role=GLOW if glow_lens else DARK, seg=24, z=h, cap0=False)
    cyl(bm, -L * 0.5, -L * 0.5 + 0.002, r * 1.05, role=DARK, seg=24, z=h, cap1=False)
    # turrets
    cyl(bm, h + r - 0.001, h + r + 0.008, 0.0055, role=SEC, seg=16, axis='z')
    cyl(bm, -r + 0.001, -r - 0.008, 0.0055, role=SEC, seg=16, axis='y', z=h)
    motif_ring(bm, theme, -L * 0.08, r)


def arc(bm, x0, x1, ro, ri, a0, a1, role=MAIN, seg=16, z=0.0):
    """Part of a tube along X between angles a0..a1 (radians, 0 = +Y, pi/2 = +Z), centred at height z."""
    def P(x, a, r):
        return Vector((x, math.cos(a) * r, z + math.sin(a) * r))
    ang = [a0 + (a1 - a0) * i / seg for i in range(seg + 1)]
    o0 = [bm.verts.new(P(x0, a, ro)) for a in ang]
    o1 = [bm.verts.new(P(x1, a, ro)) for a in ang]
    i0 = [bm.verts.new(P(x0, a, ri)) for a in ang]
    i1 = [bm.verts.new(P(x1, a, ri)) for a in ang]
    fs = []
    for i in range(seg):
        fs.append(bm.faces.new((o0[i], o1[i], o1[i + 1], o0[i + 1])))
        fs.append(bm.faces.new((i0[i + 1], i1[i + 1], i1[i], i0[i])))
        fs.append(bm.faces.new((o0[i + 1], i0[i + 1], i0[i], o0[i])))
        fs.append(bm.faces.new((o1[i], i1[i], i1[i + 1], o1[i + 1])))
    fs.append(bm.faces.new((o0[0], i0[0], i1[0], o1[0])))
    fs.append(bm.faces.new((o1[-1], i1[-1], i0[-1], o0[-1])))
    _tag(bm, fs, role)


def holo(bm, theme):
    rail_base(bm, 0.05)
    chamfer_box(bm, (-0.024, -0.0125, 0.004), (0.024, 0.0125, 0.013), 0.0025, role=MAIN)    # body
    arc(bm, -0.006, 0.016, 0.0135, 0.0105, -0.15, math.pi + 0.15, role=MAIN, z=0.013)      # hood
    arc(bm, 0.013, 0.016, 0.0106, 0.0098, 0.0, math.pi, role=SEC, z=0.013)                 # hood lip
    box(bm, (0.0045, -0.0105, 0.013), (0.0055, 0.0105, 0.023), role=GLOW)                  # glass
    cyl(bm, 0.005, 0.0062, 0.0016, role=GLOW, seg=10, z=0.017)                             # reticle dot
    chamfer_box(bm, (-0.022, -0.008, 0.013), (-0.008, 0.008, 0.021), 0.002, role=SEC)      # emitter / battery
    cyl(bm, 0.0, 0.005, 0.0042, role=ACC, seg=14, axis='y', y=-0.016, z=0.0085)            # brightness knob
    for x in (-0.017, 0.017):
        box(bm, (x - 0.003, -0.0135, 0.004), (x + 0.003, 0.0135, 0.007), role=SEC)         # clamp bolts
    motif_ring(bm, theme, -0.015, 0.0) if theme in ('gala', 'coin') else None


def macro(bm, theme, r=0.011, L=0.045):
    rail_base(bm, 0.035)
    h = 0.006 + r
    box(bm, (-0.012, -0.006, 0.004), (0.012, 0.006, h), role=SEC)
    tube(bm, -L / 2, L / 2, r, r * 0.8, role=MAIN, inner_role=DARK)
    for v in bm.verts[-96:]:
        v.co.z += h
    cyl(bm, L / 2 - 0.004, L / 2 - 0.002, r * 0.8, role=GLOW, seg=24, z=h)
    cyl(bm, h + r - 0.001, h + r + 0.006, 0.0045, role=SEC, seg=14, axis='z')
    motif_ring(bm, theme, -L * 0.2, r)


def grip(bm, theme, L=0.065, r=0.0115):
    chamfer_box(bm, (-0.02, -0.008, -0.006), (0.02, 0.008, 0.001), 0.002, role=SEC)
    cyl(bm, -0.006, -L, r, r * 0.88, role=MAIN, seg=20, axis='z')
    for k in range(4):
        z = -0.016 - k * 0.011
        cyl(bm, z, z - 0.004, r + 0.001, role=ACC, seg=20, axis='z')
    cyl(bm, -L, -L - 0.006, r * 1.1, r * 0.9, role=SEC, seg=20, axis='z')
    cyl(bm, -L - 0.006, -L - 0.008, r * 0.55, role=GLOW, seg=16, axis='z', cap0=False)


def brake(bm, theme, kind, r=0.0115):
    tube(bm, -0.010, 0.0, r * 0.7, r * 0.45, role=SEC)
    if kind == 'flat':
        cyl(bm, 0.0, 0.04, r, role=MAIN, seg=20)
        for x in (0.01, 0.02, 0.03):  # side ports
            box(bm, (x - 0.003, -r - 0.0005, -r * 0.5), (x + 0.003, r + 0.0005, r * 0.5), role=GLOW)
        cyl(bm, 0.04, 0.043, r * 0.8, role=DARK, seg=20)
    elif kind == 'tactical':
        cyl(bm, 0.0, 0.006, r * 0.9, r * 1.1, role=SEC, seg=8, cap0=True, cap1=False)
        cyl(bm, 0.006, 0.042, r * 1.1, role=MAIN, seg=8, cap0=False, cap1=False)
        cyl(bm, 0.042, 0.05, r * 1.1, r * 0.7, role=MAIN, seg=8, cap0=False)
        for i in range(4):
            m = Matrix.Rotation(i * math.pi / 2 + math.pi / 8, 4, 'X')
            box(bm, (0.012, -0.0025, r * 0.9), (0.036, 0.0025, r * 1.18), role=GLOW, mat=m)
    else:  # precision: fins
        cyl(bm, 0.0, 0.05, r * 0.85, role=MAIN, seg=20)
        for k in range(5):
            x = 0.008 + k * 0.009
            cyl(bm, x, x + 0.003, r * 1.35, role=SEC if k % 2 else ACC, seg=20)
        cyl(bm, 0.05, 0.052, r * 0.6, role=GLOW, seg=16, cap0=False)
    motif_ring(bm, theme, 0.003, r)


def heavy_barrel(bm, theme, r=0.0105, L=0.055):
    tube(bm, -0.010, L, r, r * 0.45, role=MAIN)
    for i in range(6):  # flutes
        m = Matrix.Rotation(i * math.pi / 3, 4, 'X')
        box(bm, (0.006, -0.0012, r - 0.0006), (L - 0.008, 0.0012, r + 0.0004), role=GLOW, mat=m)
    cyl(bm, L - 0.006, L, r * 1.12, role=SEC, seg=20, cap0=True)
    motif_ring(bm, theme, 0.0, r)


def mag_ext(bm, theme, w, l, h, curve=0.0):
    """Magazine extension hanging below the mount point. curve = forward lean of the bottom (metres)."""
    n = 4
    for k in range(n):
        z0 = -h * k / n
        z1 = -h * (k + 1) / n
        x0 = curve * (k / n) ** 2
        x1 = curve * ((k + 1) / n) ** 2
        mn = Vector((-l / 2 + x0, -w / 2, z1))
        mx = Vector((l / 2 + x1, w / 2, z0 + (0.014 if k == 0 else 0.004)))
        chamfer_box(bm, (mn.x, mn.y, mn.z), (mx.x, mx.y, mx.z), 0.0015, role=MAIN if k % 2 == 0 else SEC)
    xb = curve
    chamfer_box(bm, (-l / 2 - 0.003 + xb, -w / 2 - 0.0015, -h - 0.007), (l / 2 + 0.003 + xb, w / 2 + 0.0015, -h + 0.001), 0.002, role=SEC)
    box(bm, (-l / 2 + 0.004 + xb * 0.5, -w / 2 - 0.0006, -h * 0.7), (l / 2 - 0.004 + xb * 0.5, -w / 2 + 0.0004, -h * 0.35), role=GLOW)
    box(bm, (-l / 2 + 0.004 + xb * 0.5, w / 2 - 0.0004, -h * 0.7), (l / 2 - 0.004 + xb * 0.5, w / 2 + 0.0006, -h * 0.35), role=GLOW)


def drum(bm, theme, R=0.038, w=0.03):
    box(bm, (-0.016, -0.009, -0.03), (0.016, 0.009, 0.004), role=SEC)                # feed neck
    zc = -0.03 - R * 0.85
    cyl(bm, -w / 2, w / 2, R, role=MAIN, seg=32, axis='y', z=zc)
    for s in (-1, 1):
        cyl(bm, s * w / 2, s * (w / 2 + 0.003), R * 0.92, R * 0.75, role=SEC, seg=32, axis='y', z=zc)
        cyl(bm, s * (w / 2 + 0.003), s * (w / 2 + 0.0045), R * 0.32, role=GLOW, seg=20, axis='y', z=zc)
    for i in range(8):  # ribs
        a = 2 * math.pi * i / 8
        m = Matrix.Translation((0, 0, zc)) @ Matrix.Rotation(a, 4, 'Y')
        box(bm, (R - 0.0005, -w / 2 - 0.0005, -0.002), (R + 0.0015, w / 2 + 0.0005, 0.002), role=ACC, mat=m)


def turn(bm, axis, deg):
    """Rotate the whole part about the origin (baked in the model: no rotation needed in game)."""
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(deg), 3, axis))


# type -> (builder, kwargs)
PARTS = {
    'sup_s':    lambda bm, t: suppressor(bm, t, 0.0135, 0.11),
    'sup_l':    lambda bm, t: suppressor(bm, t, 0.0175, 0.16),
    'fl_s':     lambda bm, t: flashlight(bm, t, 0.0085, 0.032, 0.015),
    'fl_l':     lambda bm, t: (flashlight(bm, t, 0.0105, 0.05, 0.021), turn(bm, 'X', -90)),  # hangs to the right side (-Y)
    'sc_holo':  lambda bm, t: holo(bm, t),
    'sc_macro': lambda bm, t: macro(bm, t),
    'sc_small': lambda bm, t: scope_tube(bm, t, 0.0105, 0.11, 0.024),
    'sc_med':   lambda bm, t: scope_tube(bm, t, 0.0125, 0.15, 0.027),
    'sc_large': lambda bm, t: scope_tube(bm, t, 0.0145, 0.19, 0.03, bell=1.45),
    'grip':     lambda bm, t: grip(bm, t),
    'mz_flat':  lambda bm, t: brake(bm, t, 'flat'),
    'mz_tac':   lambda bm, t: brake(bm, t, 'tactical'),
    'mz_prec':  lambda bm, t: brake(bm, t, 'precision'),
    'barrel':   lambda bm, t: heavy_barrel(bm, t),
    'mag_s':    lambda bm, t: (mag_ext(bm, t, 0.031, 0.05, 0.03), turn(bm, 'Y', 12.2)),  # pistol grips lean back 12 degrees
    'mag_m':    lambda bm, t: mag_ext(bm, t, 0.029, 0.05, 0.045),
    'mag_l':    lambda bm, t: mag_ext(bm, t, 0.033, 0.072, 0.055, curve=0.01),
    'drum':     lambda bm, t: drum(bm, t),
}
