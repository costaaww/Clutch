# Where each part type goes on a skin (skin-local frame). Mirrored in the Lua runtime.
BARREL_LEN = 0.055

def place(part, a, on=()):
    """Return (location, rotation degrees XYZ) for part on a skin with anchors a. on = other parts fitted."""
    if part.startswith('sup') or part.startswith('mz_'):
        m = list(a['muzzle'])
        if 'barrel' in on:
            m[0] += BARREL_LEN
        return m, (0, 0, 0)
    if part == 'barrel':
        return list(a['muzzle']), (0, 0, 0)
    if part.startswith('sc_'):
        return list(a['sight']), (0, 0, 0)
    if part.startswith('fl_'):
        return list(a['flash']), (a.get('flash_side', 0) * 90, 0, 0)
    if part == 'grip':
        return list(a['grip']), (0, 0, 0)
    # mags and drum
    m = list(a['mag'])
    m[2] += 0.004
    return m, (0, a.get('mag_tilt', 0), 0)
