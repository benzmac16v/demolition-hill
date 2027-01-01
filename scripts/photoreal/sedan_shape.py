# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal sedan's surfaces, as plain numpy functions.

A made-up late-70s American full-size sedan. Axes are the game's: x to the
right, y up, z to the back, metres. Each part of the skin is a "chart": a flat
drawing that `sedan_mesh.py` triangulates and `sedan_maps.py` draws panel gaps
on, with a function here that bends the drawing into place. Because the mesh
and the normal map come from one drawing, nothing has to be ray-baked, and the
fine detail stays right when the metal under it is dented.

The cab keeps the generated sedan's size and lean (car_body_builder.gd), so the
game's own interior, cage and driver fit.
"""
import numpy as np

END = 2.62            # nose and tail faces (the bumpers stand out further)
ROUND = 0.050         # radius of the edges round the nose and tail
SHOULDER = 0.046      # radius of the top edge of the wings
LID = 0.80            # half width of hood and trunk lid
HOOD_BACK = -1.03
TRUNK_FRONT = 1.56
AXLES = (-1.5, 1.5)
AXLE_Y = -0.37
ARCH = 0.45
DOOR_FRONT = -0.926
DOOR_MIDDLE = 0.25
HANDLES = [(DOOR_MIDDLE - 0.17, 0.215), (0.95, 0.215)]
STRIP = (-0.80, 1.35)   # where the cab stands on the body
ARCH_POWER = (2.5, 2.7)  # how square the front and rear openings are; 2 is round
ARCH_TALL = (1.0, 0.78)  # and how tall for their width
LIP = (0.013, 0.034)    # how far their edge flares out, and over how much
BRIGHT = True           # chrome round them
CHROMED = True          # and round windows, roof and grille; black rubber if not
RAIL = 1.0              # how far the drip rail stands out; later cars had next to none
HOOD_FOLDS = (-0.375, -0.335, -0.012, 0.012, 0.335, 0.375)
TRUNK_FOLDS = (-0.50, -0.46, 0.46, 0.50)
BELT_ENDS = 9.0         # how far back the moulding at the foot of the cab runs
RIBS = (-0.08, 0.90)    # pressed into the roof, from and to
CAB_FOOT = -0.03        # how far the cab's skin runs down behind the body, as a share of its height
CAB_STEP = 0.055        # how fine its sides are
CAB_SHARED = (0, 2048, 1940, 2500)  # where they are on the sheet, once for both sides of the car
SEAM = 0.0022        # half the open gap between two panels
CAB = dict(length=2.45, z=0.25, height=0.53, front_rake=0.62, rear_rake=0.38, inset=0.15, bow=0.17, rear_bow=0.13, half=0.92)
CAB_Y = 0.582904      # middle of the cab
CAB_LOW = CAB_Y - CAB["height"] * 0.5
ROOF_AT = 0.93        # share of the cab's height where the roof panel begins


def smooth(a, b, x):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def curve(points, x):
    """Monotone-ish cubic through [x, y] points, like CarShape._curve."""
    px = np.array([p[0] for p in points], float)
    py = np.array([p[1] for p in points], float)
    x = np.clip(np.asarray(x, float), px[0], px[-1])
    i = np.clip(np.searchsorted(px, x, side="right") - 1, 0, len(px) - 2)
    slope = np.gradient(py, px)
    h = px[i + 1] - px[i]
    t = (x - px[i]) / h
    return ((2 * t**3 - 3 * t**2 + 1) * py[i] + (t**3 - 2 * t**2 + t) * h * slope[i]
            + (-2 * t**3 + 3 * t**2) * py[i + 1] + (t**3 - t**2) * h * slope[i + 1])


def shoulder_height(z):
    return curve([[-2.62, 0.232], [-2.2, 0.252], [-1.6, 0.276], [-1.0, 0.306], [-0.5, 0.322], [0.6, 0.327], [1.5, 0.333], [2.1, 0.322], [2.62, 0.300]], z)


def bottom(z):
    return curve([[-2.62, -0.36], [-2.3, -0.43], [-1.95, -0.50], [-1.5, -0.52], [0.0, -0.52], [1.6, -0.52], [2.0, -0.49], [2.35, -0.43], [2.62, -0.36]], z)


def half_width(z):
    z = np.asarray(z, float)
    # Never straight: a long bow from nose to tail, closing in at the corners.
    return 0.992 - 0.020 * np.abs(z / 2.62) ** 2 - 0.018 * np.abs(z / 2.62) ** 7


def arch_reach(z, y):
    """Metres outside the nearest wheel opening (negative inside), roughly."""
    out = []
    for i, axle in enumerate(AXLES):
        power = ARCH_POWER[i]
        up = np.asarray(y, float) - AXLE_Y
        up = np.where(up > 0, up / ARCH_TALL[i], up)
        out.append((np.abs(z - axle) ** power + np.abs(up) ** power) ** (1.0 / power) - ARCH)
    return np.minimum(*out)


def arch_line(rear, steps=44):
    """The edge of a wheel opening from its front foot, over the top, to its rear."""
    power, tall = ARCH_POWER[int(rear)], ARCH_TALL[int(rear)]
    a = np.linspace(np.pi + 0.62, -0.62, steps)
    c, s = np.cos(a), np.sin(a)
    reach = ARCH / (np.abs(c) ** power + np.abs(s) ** power) ** (1.0 / power)
    y = s * reach
    return np.stack([AXLES[1 if rear else 0] + c * reach, AXLE_Y + np.where(y > 0, y * tall, y)], 1)


def side_folds():
    """Lines on the side drawing the metal is folded along, over and above the
    crease: the mesh gets edges there."""
    return []


def crease_height(z):
    return 0.150 + 0.012 * np.asarray(z, float) / 2.6


def side_profile(z, y):
    """How far the side stands in from half_width: the pressed shape of the doors."""
    line = crease_height(z)
    ends = 1.0 - 0.45 * smooth(1.9, 2.6, np.abs(z))
    x = -0.014 * ends * smooth(line - 0.010, line + 0.013, y)                     # the shelf under the windows
    x = x - 0.034 * np.clip((y - line + 0.03) / 0.20, 0, 1.2) ** 1.7
    x = x - 0.015 * ends * np.exp(-((y - (line - 0.080)) / 0.050) ** 2)           # hollow below it
    # A second fold low on the doors, fading out before the wheels.
    x = x + 0.007 * ends * np.exp(-(np.maximum(y + 0.285, 0) / 0.050) ** 2) * smooth(-0.40, -0.285, y) * smooth(1.05, 0.8, np.abs(z))
    # The door is one long arc from there to the sill, fullest at bumper height.
    x = x - 0.075 * np.clip((-0.02 - y) / 0.50, 0, 1) ** 1.9
    x = x - 0.006 * np.clip((y + 0.02) / 0.17, 0, 1) ** 2
    low = np.clip((bottom(z) + 0.045 - y) / 0.045, 0, 1)
    x = x - 0.045 * (1 - np.sqrt(np.clip(1 - low * low, 0, 1)))                   # rolled sill
    reach = arch_reach(z, y)
    x = x + LIP[0] * np.exp(-(np.maximum(reach, 0) / LIP[1]) ** 2)                  # raised wheel lips
    return x


def end_shift(x, y, end):
    """The nose and tail faces bow back to the corners and lean."""
    top = 0.25
    bow, lean = np.where(np.asarray(end) < 0, 0.080, 0.062), np.where(np.asarray(end) < 0, 0.040, 0.034)
    return bow * (np.abs(x) / 0.95) ** 2.4 + lean * np.clip((top - y) / 0.62, 0, 1)


def _finish(x, y, z):
    end = np.sign(z)
    fade = smooth(END - 0.62, END, np.abs(z))
    return np.stack([x, y, z - end * fade * end_shift(x, y, end)], -1)


def _rounded_end(u):
    """Splits a lengthwise drawing coordinate into z and how far the corner pulls in."""
    a = np.clip((np.abs(u) - (END - ROUND)) / ROUND, 0, np.pi / 2)
    z = np.where(a > 0, np.sign(u) * (END - ROUND + ROUND * np.sin(a)), u)
    return z, ROUND * (1 - np.cos(a))


U_END = END - ROUND + ROUND * np.pi / 2


def strip_width(z):
    """Half width at the inner edge of the wing tops."""
    z = np.asarray(z, float)
    return np.where((z > STRIP[0]) & (z < STRIP[1]), 0.915, LID)


def side_top(z, x):
    """The side drawing's height for a point on the wing's top at half width x."""
    ys = shoulder_height(z) - SHOULDER
    x0 = half_width(z) + side_profile(z, ys) - SHOULDER
    return ys + SHOULDER * np.pi / 2 + (x0 - x)


def side(u, v):
    """Right side: u along the car, v up the door, over the shoulder and in."""
    z, inset = _rounded_end(u)
    top = shoulder_height(z)
    ys = top - SHOULDER
    x0 = half_width(z) + side_profile(z, np.minimum(v, ys))
    phi = np.clip((v - ys) / SHOULDER, 0, np.pi / 2)
    over = np.maximum(v - ys - SHOULDER * np.pi / 2, 0)
    x = x0 - SHOULDER * (1 - np.cos(phi)) - over
    # The wing's top is an arc too: up from the shoulder and down into the gap.
    share = np.clip(over / np.maximum(x0 - SHOULDER - LID, 0.02), 0, 1)
    y = np.where(v < ys, v, ys + SHOULDER * np.sin(phi) + 0.012 * 4 * share * (1 - share) - 0.012 * smooth(0.0, 1.0, share))
    return _finish(x - inset * np.cos(phi), y - inset * np.sin(phi), z)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(HOOD_BACK + 0.25, HOOD_BACK - 0.05, z)
    nose = 1 - 0.55 * smooth(-1.9, -2.6, z)
    y = shoulder_height(z) - 0.012 + 0.034 * (1 - (ax / LID) ** 2) * (1 - 0.35 * smooth(2.0, 2.62, np.abs(z)))
    y = y + ahead * nose * 0.022 * (1 - smooth(0.33, 0.38, ax))          # raised middle of the hood
    y = y + ahead * nose * 0.010 * np.exp(-(ax / 0.018) ** 2)               # and its spine
    y = y - ahead * nose * 0.006 * np.exp(-((ax - 0.17) / 0.10) ** 2)       # hollowed either side of that
    behind = smooth(TRUNK_FRONT, TRUNK_FRONT + 0.2, z) * (1 - 0.6 * smooth(2.2, 2.6, z))
    y = y - behind * 0.007 * (1 - smooth(0.46, 0.50, ax))                   # pressed panel in the trunk lid
    return y


def top(x, u):
    """Hood, cowl, rear deck and trunk lid, seen from above."""
    z, inset = _rounded_end(u)
    return _finish(x, lid_height(x, z) - inset, z)


def face(end):
    """The nose (-1) or tail (+1), seen head on: (x, y)."""
    def place(x, y):
        return np.stack([x, y, end * (END - end_shift(x, y, end))], -1)
    return place


def cab_half(f):
    return CAB["half"] * (1 - CAB["inset"] * f) + 0.018 * 4 * f * (1 - f)


def cab_end(end, x, f):
    """Z of the windscreen or rear window, as CarShape.cabin_end."""
    rake = CAB["front_rake"] if end < 0 else CAB["rear_rake"]
    bow = CAB["bow"] if end < 0 else CAB["rear_bow"]
    across = np.minimum(np.abs(x) / cab_half(f), 1.0)
    wrap = 0.6 * across**2 + 0.4 * across**5
    return CAB["z"] + end * (CAB["length"] * 0.5 - rake * f + 0.035 * 4 * f * (1 - f) - bow * wrap)


def deck_foot(end, x):
    """Share of the cab's height at which cowl or rear deck runs into the glass."""
    return np.full(np.shape(x), 0.03)


PILLAR = 0.035        # radius of the corners between the glass and the sides


def cab_side_range(f):
    """Where the cab's flat side starts and ends at height share f."""
    x = cab_half(f)
    return cab_end(-1, x, f) + PILLAR * 0.6, cab_end(1, x, f) - PILLAR * 0.6


def cab_side(z, y):
    """Right side of the cab, seen square on: (z, y)."""
    f = (y - CAB_LOW) / CAB["height"]
    front, back = cab_side_range(f)
    near = np.minimum(z - front, back - z)
    pull = PILLAR - np.sqrt(np.clip(PILLAR**2 - np.clip(PILLAR - near, 0, PILLAR) ** 2, 0, None))
    x = cab_half(f) - 0.55 * pull
    return np.stack([x, y * np.ones_like(z), z], -1)


def cab_glass(end):
    """The frame round the windscreen or rear window, seen head on: (x, y)."""
    def place(x, y):
        f = (y - CAB_LOW) / CAB["height"]
        front, back = cab_side_range(f)
        flat = cab_end(end, x, f)
        edge = cab_half(f) - 0.55 * PILLAR
        meet = front if end < 0 else back
        # Roll round into the pillar over the last few centimetres.
        t = smooth(edge - 0.05, edge, np.abs(x))
        return np.stack([x, y * np.ones_like(x), flat + (meet - flat) * t], -1)
    return place


def roof_outline(steps=40):
    """The roof panel's edge from above, right half, front middle to back middle."""
    y = CAB_LOW + ROOF_AT * CAB["height"]
    edge = cab_half(ROOF_AT) - 0.55 * PILLAR
    front, back = cab_side_range(ROOF_AT)
    xs = np.linspace(0, edge, 16)
    a = cab_glass(-1)(xs, np.full_like(xs, y))[:, [0, 2]]
    zs = np.linspace(front, back, steps)
    b = cab_side(zs, np.full_like(zs, y))[:, [0, 2]]
    c = cab_glass(1)(xs[::-1], np.full_like(xs, y))[:, [0, 2]]
    return np.concatenate([a, b[1:-1], c])


_ROOF = roof_outline(160)


def settle():
    """Works out again what follows from the measurements, once a style changed them."""
    global U_END, CAB_LOW, _ROOF
    U_END = END - ROUND + ROUND * np.pi / 2
    CAB_LOW = CAB_Y - CAB["height"] * 0.5
    _ROOF = roof_outline(160)


def roof(x, z):
    """The roof from above: a crowned panel with rolled edges."""
    shape = np.shape(x)
    p = np.stack([np.abs(np.ravel(x)), np.ravel(z)], 1)
    a, b = _ROOF[:-1], _ROOF[1:]
    ab = b - a
    t = np.clip(((p[:, None] - a) * ab).sum(-1) / (ab**2).sum(-1), 0, 1)
    d = np.sqrt((((a + t[..., None] * ab) - p[:, None]) ** 2).sum(-1)).min(1).reshape(shape)
    low = CAB_LOW + ROOF_AT * CAB["height"]
    edge = 0.075
    t = np.clip((edge - d) / edge, 0, 1)
    rise = 0.052 * np.sqrt(np.clip(1 - t**2.0, 0, 1))
    crown = 0.024 * (1 - np.clip(np.abs(x) / 0.80, 0, 1) ** 2) * smooth(0, 0.45, d)
    return np.stack([x, low + rise + crown, z], -1)


def rear_door_gap():
    """The back edge of the rear door: down from the glass, round the wheel arch."""
    pts = [[1.125, 0.60], [1.125, 0.30], [1.128, 0.15], [1.136, 0.02]]
    arch = arch_line(True, 60)
    out = (arch - [AXLES[1], AXLE_Y])
    out = arch + out / np.linalg.norm(out, axis=1, keepdims=True) * 0.045
    keep = out[(out[:, 0] < 1.146) & (out[:, 1] < -0.045)][::-1]
    return np.concatenate([np.array(pts), keep, [[keep[-1][0] - 0.004, -0.56]]])


# --- Openings ---------------------------------------------------------------------

def rounded(points, radius, steps=6):
    """A closed outline with its corners rounded off."""
    pts = np.asarray(points, float)
    radius = np.broadcast_to(radius, len(pts))
    out = []
    for i, p in enumerate(pts):
        a, b = pts[i - 1] - p, pts[(i + 1) % len(pts)] - p
        la, lb = np.linalg.norm(a), np.linalg.norm(b)
        a, b = a / la, b / lb
        half = np.arccos(np.clip(a @ b, -1, 1)) / 2
        cut = min(radius[i] / np.tan(half), la * 0.48, lb * 0.48)
        for t in np.linspace(0, 1, steps + 1):
            out.append((1 - t) ** 2 * (p + a * cut) + 2 * t * (1 - t) * p + t * t * (p + b * cut))
    return np.array(out)


def cab_y(f):
    return CAB_LOW + f * CAB["height"]


def side_windows():
    """Outlines (z, y) of the front and rear door glass."""
    lo, hi = 0.115, 0.855
    a0, a1 = cab_side_range(lo)[0], cab_side_range(hi)[0]
    post = DOOR_MIDDLE
    front = [[a0 + 0.075, cab_y(lo)], [post - 0.045, cab_y(lo)], [post - 0.040, cab_y(hi)], [a1 + 0.065, cab_y(hi)]]
    rear = [[post + 0.045, cab_y(lo)], [1.075, cab_y(lo)], [1.075, cab_y(0.30)], [0.835, cab_y(hi)], [post + 0.040, cab_y(hi)]]
    return rounded(front, [0.03, 0.02, 0.03, 0.05]), rounded(rear, [0.02, 0.03, 0.09, 0.06, 0.03])


def screen(end):
    """Outline (x, y) of the windscreen or rear window opening."""
    lo, hi = (0.085, 0.865) if end < 0 else (0.115, 0.845)
    side_gap = 0.075 if end < 0 else 0.125
    a, b = cab_half(lo) - side_gap, cab_half(hi) - side_gap
    return rounded([[-a, cab_y(lo)], [a, cab_y(lo)], [b, cab_y(hi)], [-b, cab_y(hi)]], [0.055, 0.055, 0.065, 0.065])


NOSE_OPENING = rounded([[-0.872, -0.105], [0.872, -0.105], [0.872, 0.158], [-0.872, 0.158]], 0.026, 4)


def nose_openings():
    return [NOSE_OPENING]


def side_cuts():
    """Holes in the sides and the corners, as outlines on the side drawing. They
    may run on past its edge. Nothing is put in them, unlike nose_openings."""
    return []


def face_cuts(end):
    """The same for the nose (-1) or tail (1)."""
    return []


def side_details(z, v):
    """What a style has pressed into its sides: height of the metal, how dark."""
    return np.zeros_like(z), np.zeros_like(z)


def cab_details(z, y):
    """The same for the sides of the cab, and for nose, tail and rear window frame."""
    return np.zeros_like(z), np.zeros_like(z)


def end_details(end, x, y):
    return np.zeros_like(x), np.zeros_like(x)


def own_sheet(chart):
    """What draws a chart only this style has, or has its own way (see car_maps.py)."""
    return None


def tail_openings():
    right = rounded([[0.36, -0.070], [0.866, -0.070], [0.866, 0.150], [0.36, 0.150]], 0.026, 4)
    left = right.copy()
    left[:, 0] *= -1
    return right, left[::-1]


# --- The texture sheet ------------------------------------------------------------

SHEET = 4096
DENSITY = SHEET / 5.5     # pixels per metre
# name: (left, top) pixel of the chart's origin corner, drawing's low corner, size in metres, scale
CHARTS = {
    "side": dict(at=(0, 0), low=(-2.75, -0.58), size=(5.5, 1.10), scale=1.0),
    "top": dict(at=(0, 824), low=(-2.75, -0.82), size=(5.5, 1.64), scale=1.0),        # (z, x)
    "cab": dict(at=(0, 2050), low=(-1.05, 0.28), size=(2.60, 0.60), scale=1.0),
    "nose": dict(at=(1960, 2050), low=(-0.98, -0.42), size=(1.96, 0.72), scale=1.0),
    "tail": dict(at=(0, 2600), low=(-0.98, -0.42), size=(1.96, 0.78), scale=1.0),
    "front_glass": dict(at=(1480, 2600), low=(-0.95, 0.28), size=(1.90, 0.56), scale=0.85),
    "rear_glass": dict(at=(2720, 2600), low=(-0.95, 0.28), size=(1.90, 0.56), scale=0.85),
    "roof": dict(at=(0, 3200), low=(-0.62, -0.86), size=(1.85, 1.72), scale=0.68),    # (z, x)
    "blank": dict(at=(3600, 3400), low=(0.0, 0.0), size=(0.3, 0.3), scale=1.0),
}


def uv(chart, a, b):
    """Sheet coordinates (0-1, v down) of a drawing's point; b runs up the sheet."""
    c = CHARTS[chart]
    d = DENSITY * c["scale"]
    col = c["at"][0] + (np.asarray(a, float) - c["low"][0]) * d
    row = c["at"][1] + (c["low"][1] + c["size"][1] - np.asarray(b, float)) * d
    return np.stack([col / SHEET, row / SHEET], -1)
