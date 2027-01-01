# SPDX-License-Identifier: GPL-3.0-or-later
"""What the photoreal cars of the 80s and later are fitted with, over what
car_mesh.py builds for any car: plastic bumpers, lamps that wrap round the
corners, moulded mirrors, flap handles, cast wheels and roof racks. Their
shapes come from late_shape.py.
"""
import numpy as np

import sedan_shape as S
from car_mesh import *  # noqa: F401,F403

MOULDED = (1.0, 1.0, 1.0, 0.94)        # plastic in the car's own paint: it can't rust
DULL = (0.030, 0.030, 0.031, 0.6)
GREY = (0.115, 0.115, 0.118, 0.6)
IRON = (0.10, 0.052, 0.030, 0.6)
PIPE = (0.16, 0.10, 0.07, 0.6)
PLATE = (0.42, 0.42, 0.39, 0.6)


def recoloured(part, since, color):
    """Gives all that was added to a part since it had `since` lots a colour."""
    for k in range(since, len(part.c)):
        part.c[k] = np.broadcast_to(np.asarray(color, float), part.c[k].shape)


def bumper_cover(shape, color=MOULDED, openings=()):
    """The skin of a late_shape.Cover, with openings cut in it and darkness
    behind them."""
    name = "FrontBumper" if shape.end < 0 else "RearBumper"
    part = parts[name]
    since = len(part.c)
    out = lambda p: np.stack([p[:, 0] * 0.6, np.full(len(p), 0.05), np.full(len(p), float(shape.end))], 1)
    us = np.linspace(-shape.length + 0.004, shape.length - 0.004, 90)
    lines = [(np.stack([us, np.full(90, v)], 1), False) for v in shape.folds if 0.006 < v < shape.height - 0.006]
    loops = [spaced(o, 0.02, True) for o in openings]

    def sort(m):
        keep = np.ones(len(m), bool)
        for loop in loops:
            keep &= ~inside(m, loop)
        return np.where(keep, name, "")
    grid = np.stack(np.meshgrid(np.linspace(-shape.length + 0.02, shape.length - 0.02, 84), np.linspace(0.012, shape.height - 0.012, 17), indexing="ij"), -1).reshape(-1, 2)
    skin(shape.chart, shape.place, shape.outline(), lines + [(loop, True) for loop in loops], out, sort, (0.035, 0.018), grid=grid, rim=True)
    recoloured(part, since, color)
    for loop in loops:
        p, n = outline_on(shape.place, loop, out)
        ring = inward_of(p, n)
        deep = p - n * 0.055
        ribbon(part, np.array([p - n * 0.018, deep]), np.array([ring, ring]), BLACK)
        part.add(np.vstack([deep, deep.mean(0)]), np.vstack([n, n.mean(0)]), [(i, (i + 1) % len(deep), len(deep)) for i in range(len(deep))], BLACK)


def along_cover(shape, v, u0, u1, section, color, steps=60, lift=0.0, caps=True):
    """A strip laid along it between two places on its drawing."""
    out = lambda p: np.stack([p[:, 0] * 0.6, np.zeros(len(p)), np.full(len(p), float(shape.end))], 1)
    p, n = outline_on(shape.place, np.stack([np.linspace(u0, u1, steps), np.full(steps, v)], 1), out)
    sweep(parts["FrontBumper" if shape.end < 0 else "RearBumper"], p + n * lift, n, section, color, caps=caps)


def slats(shape, x0, x1, y0, y1, count, color=DULL, back=0.020):
    """Bars across an opening in a cover."""
    part = parts["FrontBumper" if shape.end < 0 else "RearBumper"]
    for y in np.linspace(y0, y1, count + 2)[1:-1]:
        xs = np.linspace(x0, x1, 13)
        u = np.sign(xs) * np.array([shape.u_at(abs(x)) for x in xs])
        p = shape.place(u, np.full(13, shape.v_at(y))) - [0, 0, shape.end * back]
        sweep(part, p, np.tile([0, 0, float(shape.end)], (13, 1)), [[-0.016, -0.0035], [0.0, -0.0035], [0.002, 0.0], [0.0, 0.0035], [-0.016, 0.0035]], color, caps=False)


def bumper_irons(reach, heights=(-0.26, -0.26), x=0.42, size=(0.10, 0.085)):
    """The beam behind each cover and the rails that carry it: seen once it's
    gone, or from below."""
    for end, name, y in ((-1, "FrontBumper", heights[0]), (1, "RearBumper", heights[1])):
        for side_ in (-1, 1):
            at = np.array([x * side_, y, 0.0])
            tube(parts["Fittings"], [at + [0, 0, end * (reach - 0.34)], at + [0, 0, end * (reach - 0.13)]], 0.024, IRON, 8)
        xs = np.linspace(-x - 0.16, x + 0.16, 7)
        beam = np.stack([xs, np.full(7, y), end * (reach - 0.115 - 0.05 * (xs / (x + 0.16)) ** 2)], 1)
        sweep(parts["Fittings"], beam, np.tile([0, 0, float(end)], (7, 1)), np.array([[-0.5, -0.5], [0.5, -0.5], [0.5, 0.5], [-0.5, 0.5]]) * [size[1] * 0.5, size[0]], IRON)


# --- Lamps ------------------------------------------------------------------------

class Wrap:
    """A lamp that follows the body round a corner. `inner`, `back`, `low` and
    `high` as in late_shape.lamp_hole. Places on it are (s, t): s 0 at the inner
    end, 1 at the corner of the car, 2 at the far end; t 0-1 from foot to top."""

    def __init__(self, end, inner, back, low, high, gap=0.0035):
        self.end, self.inner, self.back, self.low, self.high, self.gap = end, inner, back, low, high, gap

    def place(self, s, t, depth=0.0, side_=1):
        """On the body's skin where the lamp is, `depth` further in."""
        s, t = np.broadcast_arrays(np.asarray(s, float), np.asarray(t, float))
        s, t = s.ravel(), t.ravel()
        round_ = np.clip(s - 1, 0, 1)
        y = (self.low[0] + (self.low[1] - self.low[0]) * round_) * (1 - t) + (self.high[0] + (self.high[1] - self.high[0]) * round_) * t
        edge = S.side(np.full(len(y), self.end * S.U_END), y)[:, 0]
        x = (self.inner[0] * (1 - t) + self.inner[1] * t)
        face_ = S.face(self.end)
        x = x + (edge - x) * np.clip(s, 0, 1)
        u = S.U_END + ((self.back[0] * (1 - t) + self.back[1] * t) - S.U_END) * round_
        on_face = lambda a, b: face_(a, b)
        on_side = lambda a, b: S.side(self.end * a, b)
        p1, n1 = normals_of(on_face, x, y, toward(self.end))
        p2, n2 = normals_of(on_side, u, y, lambda q: np.stack([np.ones(len(q)), np.zeros(len(q)), np.full(len(q), self.end * 0.3)], 1))
        far = (s > 1)[:, None]
        p, n = np.where(far, p2, p1), np.where(far, n2, n1)
        p = p - n * np.asarray(depth).reshape(-1, 1) if np.ndim(depth) else p - n * depth
        way = np.array([side_, 1, 1])
        return p * way, n * way

    def pane(self, s0, s1, color, side_=1, t0=0.0, t1=1.0, glass=False, dome=0.004, set_in=0.003, columns=14, rows=7):
        """A lens over part of it. `glass` shows a reflector behind it."""
        ss, ts = np.linspace(s0, s1, columns), np.linspace(t0, t1, rows)
        s, t = (g.ravel() for g in np.meshgrid(ss, ts, indexing="ij"))
        # Kept off the edges of the hole by a hair's breadth.
        high = self.high[0] - self.low[0]
        t = np.clip(t, self.gap / high, 1 - self.gap / high)
        x, y = (s - s0) / (s1 - s0) * 2 - 1, (t - t0) / (t1 - t0) * 2 - 1
        p, n = self.place(s, t, set_in - dome * (1 - x**4) * (1 - y**4), side_)
        tri = [q for i in range(columns - 1) for j in range(rows - 1) for q in ((i * rows + j, i * rows + j + 1, (i + 1) * rows + j), (i * rows + j + 1, (i + 1) * rows + j + 1, (i + 1) * rows + j))]
        parts["Lamps"].add(p, n, tri, color, np.stack([x * side_, y], 1) if glass else PLAIN_LENS)

    def divider(self, s, side_=1, width=0.004, color=DULL):
        """The dark joint between two lenses."""
        p, n = self.place(np.full(7, s), np.linspace(0.01, 0.99, 7), 0.002, side_)
        sweep(parts["Fittings"], p, n, [[-0.02, -width], [0.002, -width], [0.002, width], [-0.02, width]], color, caps=False)

    def housing(self, side_=1, depth=0.045):
        """The edge of the hole and the dark box behind the lenses."""
        s = np.concatenate([np.linspace(0, 1, 12), np.linspace(1, 2, 14)[1:]])
        line = [(a, 0.0) for a in s] + [(2.0, b) for b in np.linspace(0, 1, 5)[1:-1]] + [(a, 1.0) for a in s[::-1]] + [(0.0, b) for b in np.linspace(1, 0, 5)[1:-1]]
        s, t = np.array(line).T
        p, n = self.place(s, t, 0.0, side_)
        centre, _ = self.place(np.clip(s, 0.15, 1.85), np.full(len(s), 0.5), 0.0, side_)
        inward = centre - p
        rim = p - n * 0.007
        ribbon(parts["Body"], np.array([p, rim]), np.array([inward, inward]), PAINT)
        ribbon(parts["Body"], np.array([rim, p - n * depth]), np.array([inward, inward]), BLACK)
        s, t = (g.ravel() for g in np.meshgrid(np.linspace(0, 2, 15), np.linspace(0, 1, 3), indexing="ij"))
        q, m = self.place(s, t, 0.022, side_)
        tri = [k for i in range(14) for j in range(2) for k in ((i * 3 + j, i * 3 + j + 1, i * 3 + j + 3), (i * 3 + j + 1, i * 3 + j + 4, i * 3 + j + 3))]
        parts["Body"].add(q, m, tri, BLACK)


def face_lens(end, x, y, half_size, color, depth=0.014, dome=0.008, glass=False, columns=11, rows=7):
    """A lamp's glass that follows the nose or tail, `depth` in from it. With
    `glass` there's a reflector to be seen behind it."""
    xs, ys = np.linspace(-1, 1, columns), np.linspace(-1, 1, rows)
    a, b = (g.ravel() for g in np.meshgrid(xs, ys, indexing="ij"))

    def place(a, b):
        out = dome * (1 - a**4) * (1 - b**4) - depth
        return S.face(end)(x + a * half_size[0], y + b * half_size[1]) + np.stack([0 * a, 0 * a, end * out], 1)
    p, n = normals_of(place, a, b, toward(end))
    tri = [t for i in range(columns - 1) for j in range(rows - 1) for t in ((i * rows + j, i * rows + j + 1, (i + 1) * rows + j), (i * rows + j + 1, (i + 1) * rows + j + 1, (i + 1) * rows + j))]
    parts["Lamps"].add(p, n, tri, color, np.stack([a, b], 1) if glass else PLAIN_LENS)


# --- Small things -----------------------------------------------------------------

def moulded_mirrors(z, color, size=(0.088, 0.056), y=0.045):
    """A pair, each on a plastic foot in the front corner of the door glass."""
    for name, way in (("MirrorL", -1), ("MirrorR", 1)):
        part = parts.setdefault(name, Part())
        high = S.cab_y((S.shoulder_height(z) - S.CAB_LOW) / S.CAB["height"]) + y
        foot = S.cab_side(np.array([z]), np.array([high]))[0]
        ring = S.rounded([[-1, -1], [1, -1], [1, 1], [-1, 1]], 0.75, 5)
        ring = ring * [1.0, 1.0]
        # Foot, then a stubby neck out to the shell.
        block(part, (0.020, 0.075, 0.095), (foot + [0.006, 0.0, 0.0]) * [way, 1, 1], DULL, 0.006)
        tube(part, np.array([foot + [0.005, -0.008, 0.0], foot + [0.035, -0.004, -0.004], foot + [0.062, 0.002, -0.004]]) * [way, 1, 1], 0.017, DULL, 10)
        at = foot + [0.052 + size[0], 0.014, 0.0]
        rows = [(1.0, 0.028), (1.015, 0.010), (1.0, -0.012), (0.93, -0.034), (0.78, -0.053), (0.52, -0.066), (0.02, -0.072)]
        p = np.array([at + np.stack([ring[:, 0] * size[0] * k, ring[:, 1] * size[1] * k, np.full(len(ring), back)], 1) for k, back in rows])
        n = np.cross(np.gradient(p, axis=0), np.roll(p, -1, 1) - np.roll(p, 1, 1))
        n = np.where(((p - at - [0, 0, 0.02]) * n).sum(-1, keepdims=True) < 0, -n, n)
        n[-1] = [0, 0, -1.0]
        flip = np.array([way, 1, 1])
        ribbon(part, p * flip, n * flip, color)
        lip = at + np.stack([ring[:, 0] * size[0] * 0.90, ring[:, 1] * size[1] * 0.86, np.full(len(ring), 0.026)], 1)
        back = np.tile([0, 0, 1.0], (len(ring), 1))
        ribbon(part, np.array([p[0], lip]) * flip, np.array([back, back]), DULL)
        glass = lip - [0, 0, 0.007]
        inwards = (at - lip) * [1, 1, 0]
        ribbon(part, np.array([lip, glass]) * flip, np.array([inwards, inwards]) * flip, DULL)
        part.add(np.vstack([glass, glass.mean(0)]) * flip, np.tile([0, 0, 1.0], (len(glass) + 1, 1)), [(i, (i + 1) % len(glass), len(glass)) for i in range(len(glass))], (0.62, 0.64, 0.66, 0.8))


def flap_handles(color=DULL, flap=None, size=(0.165, 0.050)):
    """Handles of the kind you put your fingers behind: a flap in a dished tray."""
    flap = flap or color
    for z, y in S.HANDLES:
        at, n = outline_on(S.side, np.array([[z, y]]), right)
        at, n = at[0], n[0]
        up_ = np.cross([0, 0, 1.0], n)
        turn = np.stack([n, up_ / np.linalg.norm(up_), [0, 0, 1.0]], 1)
        block(half["Body"], (0.008, size[1], size[0]), at, color, 0.003, turn)
        block(half["Body"], (0.004, size[1] - 0.014, size[0] - 0.016), at + n * 0.0035, BLACK, 0.001, turn)
        block(half["Body"], (0.016, size[1] * 0.52, size[0] - 0.022), at + n * 0.006 + turn[:, 1] * size[1] * 0.17, flap, 0.005, turn)
        lock, m = outline_on(S.side, np.array([[z + size[0] * 0.5 + 0.030, y]]), right)
        disc(half["Body"], lock[0] - m[0] * 0.002, m[0], 0.0100, 0.0045, CHROME if flap is not MOULDED else DULL, 14, 0.001)


def side_moulding(y, runs, high=0.021, out=0.014, color=DULL, bright=False):
    """A rubbing strip along the doors and wings: (piece, from, to) each. `y` is a
    height, or a function of z."""
    for name, a, b in runs:
        zs = np.linspace(a, b, max(3, int((b - a) / 0.06)))
        ys = y(zs) if callable(y) else np.full(len(zs), y)
        p, n = outline_on(S.side, np.stack([zs, ys], 1), right)
        sweep(half[name], p, n, [[-0.003, -high], [out * 0.55, -high * 0.96], [out, -high * 0.55], [out, high * 0.55], [out * 0.55, high * 0.96], [-0.003, high]], color)
        if bright:
            sweep(half[name], p + n * (out - 0.001), n, [[0.0, -0.0045], [0.0025, -0.003], [0.0025, 0.003], [0.0, 0.0045]], CHROME)


def clad(name, outline, lines, keep, out, color, step=0.045):
    """Plastic over part of the side: what `keep` says of the inside of `outline`
    on the side drawing, `out` proud of the metal. `lines` are where it ends."""
    v, f, middle = fill(np.asarray(outline, float), lines, step)
    f = f[keep(middle[:, 0], middle[:, 1])]
    used = np.unique(f)
    p, n = np.zeros((len(v), 3)), np.zeros((len(v), 3))
    p[used], n[used] = outline_on(S.side, v[used], right)
    half[name].add(p + n * out, n, f, color)
    # Its edge, down to the metal.
    edges = np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    third = np.concatenate([f[:, 2], f[:, 0], f[:, 1]])
    _, first, count = np.unique(np.sort(edges, 1), axis=0, return_index=True, return_counts=True)
    rim, inner = edges[first[count == 1]], third[first[count == 1]]
    for (a, b), c in zip(rim, inner):
        side_ = np.cross(p[b] - p[a], n[a])
        side_ *= np.sign(side_ @ (p[a] - p[c]))
        q = np.array([p[a] + n[a] * out, p[b] + n[b] * out, p[a] - n[a] * 0.003, p[b] - n[b] * 0.003])
        half[name].add(q, np.tile(side_ / max(np.linalg.norm(side_), 1e-9), (4, 1)), [(0, 1, 2), (1, 3, 2)], color)


def arch_band(rear, wide):
    """A line round a wheel opening, `wide` outside its edge."""
    was, S.ARCH = S.ARCH, S.ARCH + wide
    line = S.arch_line(rear, 60)
    S.ARCH = was
    return line


def clad_sides(top, color, out=0.008, flares=0.0, ends=()):
    """Grey plastic on the lower doors and wings, below `top`, and with `flares`
    a band that wide round the wheel openings. `ends` are the z it reaches, front
    and back, past the wheels."""
    lines = [(arch_band(rear, 0.0015), False) for rear in (False, True)]
    if flares:
        lines += [(arch_band(rear, flares), False) for rear in (False, True)]
    lines.append((np.array([[z, top] for z in np.linspace(-2.5, 2.5, 90)]), False))
    gap = S.rear_door_gap()
    gap = gap[np.argsort(gap[:, 1])]
    front, back = ends if ends else (S.AXLES[0], S.AXLES[1])

    def keep(z, y):
        reach = S.arch_reach(z, y)
        between = (z > S.AXLES[0]) & (z < S.AXLES[1])
        return (reach > 0.0014) & (((y < top) & (between | (reach < 0.5))) | (reach < flares))
    tall = top + 0.005 if not flares else S.AXLE_Y + S.ARCH + flares + 0.02
    foot = lambda z: S.bottom(z) + 0.012

    def panel(name, left, right_, left_line=None, right_line=None):
        """`left_line` and `right_line` are [z, y] edges that aren't upright."""
        zs = np.linspace(left, right_, max(4, int((right_ - left) / 0.05)))
        low = [[z, float(foot(z))] for z in zs]
        up_right = [[right_, tall]] if right_line is None else right_line
        up_left = [[left, tall]] if left_line is None else left_line
        clad(name, np.array(low + list(up_right) + list(up_left)[::-1]), lines, keep, out, color)
    slit = 0.006
    edge = lambda way: [[float(np.interp(y, gap[:, 1], gap[:, 0])) + way * slit, y] for y in np.linspace(float(foot(gap[0, 0])) + 0.01, tall, 24)]
    panel("WingF", front, S.DOOR_FRONT - slit)
    first = S.DOOR_MIDDLE if S.DOOR_MIDDLE is not None else None
    if first is not None:
        panel("Body", S.DOOR_FRONT + slit, first - slit)
        start = first + slit
    else:
        start = S.DOOR_FRONT + slit
    panel("Body", start, edge(-1)[0][0], right_line=edge(-1))
    panel("WingR", edge(1)[0][0], back, left_line=edge(1))


def black_post(z, wide, low, high):
    """A door post painted out in black, `low` to `high` up the cab."""
    ys = S.cab_y(np.linspace(low, high, 8))
    p, n = outline_on(S.cab_side, np.stack([np.full(8, z), ys], 1), right)
    sweep(half["Cabin"], p, n, [[-0.002, -wide], [0.0022, -wide], [0.0022, wide], [-0.002, wide]], RUBBER)


def waist_band(color=DULL, half_height=0.027):
    """The black moulding across a tailgate where the cab stands on the body. Its
    ends turn the corners and meet the one along the sides."""
    xs = np.linspace(0, S.LID, 14)
    body = S.top(xs, np.full(14, S.U_END))
    y = body[:, 1] + 0.010
    z = np.maximum(body[:, 2] - 0.004, S.cab_end(1, xs, (y - S.CAB_LOW) / S.CAB["height"]))
    tip = np.array([xs[-1], y[-1], z[-1]])
    last = S.cab_side_range(0.028)[1]
    # It sinks into the cab there, under the end of the other one.
    side_ = S.cab_side(np.array([last - 0.10]), np.array([S.cab_y(0.022)])) - [0.035, 0.010, 0]
    # Bent round where the two lines would meet.
    corner = np.array([side_[0, 0] + 0.050, tip[1] + 0.006, tip[2] + 0.004])
    t = np.linspace(0, 1, 14)[:, None]
    bend = (1 - t) ** 2 * tip + 2 * t * (1 - t) * corner + t * t * side_[0]
    line = np.concatenate([np.stack([xs, y, z], 1)[:-1], bend])
    n = np.gradient(line, axis=0)
    n = np.stack([-n[:, 2], np.zeros(len(n)), n[:, 0]], 1)
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    n[:, 1] = 0.30
    line = np.concatenate([line[:0:-1] * [-1, 1, 1], line])
    n = np.concatenate([n[:0:-1] * [-1, 1, 1], n])
    h = half_height
    sweep(parts["Cabin"], line, n, [[-0.045, -h], [0.004, -h], [0.009, -h * 0.75], [0.009, h * 0.75], [0.004, h], [-0.045, h]], color)


def rear_wiper(share):
    """Parked at the foot of the tailgate's glass."""
    fit = parts["Fittings"]
    xs = np.linspace(-0.05, 0.36, 7)
    y = S.cab_y(share + 0.035 + 0.02 * np.linspace(0, 1, 7))
    blade = S.cab_glass(1)(xs, y) + [0, 0, 0.014]
    foot = S.cab_glass(1)(np.array([0.0]), np.array([S.cab_y(share - 0.045)]))[0]
    disc(fit, foot - [0, 0, 0.002], [0, 0.2, 1], 0.019, 0.020, DULL, 14, 0.005)
    tube(fit, [foot + [0, 0, 0.018], foot + [0.06, 0.020, 0.022], blade[3] + [0, 0, 0.006]], 0.0045, DULL, 6)
    tube(fit, blade, 0.0035, RUBBER, 5)


def number_plate(part, y, out=0.004):
    """Blank, screwed to the middle of the tail at height y and leaning with it."""
    low, high = S.face(1)(np.zeros(2), np.array([y - 0.07, y + 0.07]))
    lean = np.arctan2(high[2] - low[2], 0.14)
    turn = np.array([[1, 0, 0], [0, np.cos(lean), -np.sin(lean)], [0, np.sin(lean), np.cos(lean)]])
    at = (low + high) / 2 + [0, 0, out]
    block(part, (0.31, 0.155, 0.005), at - [0, 0, 0.001], PLATE, 0.002, turn)
    # Its face in small squares, so that it bends with the metal behind it.
    xs, ys = np.meshgrid(np.linspace(-0.153, 0.153, 13), np.linspace(-0.0755, 0.0755, 7))
    face_ = at + np.stack([xs, ys, np.full(xs.shape, 0.0030)], -1) @ turn.T
    ribbon(part, face_, np.broadcast_to(turn @ np.array([0, 0, 1.0]), face_.shape), PLATE, False)
    for x in (-0.09, 0.09):
        disc(part, at + turn @ np.array([x, 0.062, 0.002]), turn @ np.array([0, 0, 1.0]), 0.006, 0.003, CHROME, 8)


def high_brake_lamp(share, back=0.055):
    """The third one, on the shelf behind the rear glass, `share` of the way up the cab."""
    y = S.cab_y(share)
    z = float(S.cab_end(1, np.float64(0.0), share)) - back
    block(parts["Cabin"], (0.200, 0.040, 0.055), np.array([0.0, y, z]), DULL, 0.008)
    parts["Lamps"].add(*plain_lens(np.array([0.0, y, z + 0.0285]), (0.090, 0.014), 1, 0.003), (0.8, 0.04, 0.03, 0.12), PLAIN_LENS)


def tailpipe(x, y, back, radius=0.024):
    pipe = parts["Exhaust"]
    tube(pipe, [[x, y + 0.015, back - 0.46], [x, y + 0.02, back - 0.22], [x, y, back]], radius, PIPE, 12)
    disc(pipe, np.array([x, y + 0.0005, back - 0.001]), [0, -0.05, 1], radius - 0.005, 0.002, BLACK, 12)


def roof_rack(x, z0, z1, feet, cross, high=0.050, color=DULL):
    """Two rails on feet, part of the cab so they bend with its roof."""
    part = parts["Cabin"]
    roof_ = lambda a, z: S.roof(np.atleast_1d(np.asarray(a, float)), np.atleast_1d(np.asarray(z, float)))
    for way in (-1, 1):
        zs = np.linspace(z0, z1, 15)
        base = roof_(np.full(15, x), zs) * [way, 1, 1]
        sag = smooth_ends(np.linspace(0, 1, 15))
        rail = base + np.stack([np.zeros(15), 0.010 + high * sag, np.zeros(15)], 1)
        soft_sweep(part, rail, np.tile([0, 1.0, 0], (15, 1)), np.stack([np.sin(np.linspace(0, 2 * np.pi, 9)[:-1]) * 0.010, np.cos(np.linspace(0, 2 * np.pi, 9)[:-1]) * 0.014], 1), color)
        for z in feet:
            at = roof_(x, z)[0] * [way, 1, 1]
            block(part, (0.030, high + 0.016, 0.075), at + [0, high * 0.5, 0], color, 0.008)
    for z in cross:
        xs = np.linspace(-x, x, 9)
        y = roof_(x, z)[0][1] + high + 0.012
        bar = np.stack([xs, y + 0.010 * (1 - (xs / x) ** 2), np.full(9, z)], 1)
        soft_sweep(part, bar, np.tile([0, 1.0, 0], (9, 1)), np.stack([np.sin(np.linspace(0, 2 * np.pi, 9)[:-1]) * 0.007, np.cos(np.linspace(0, 2 * np.pi, 9)[:-1]) * 0.017], 1), color)


def smooth_ends(f):
    """0 at both ends of 0-1, 1 between."""
    return S.smooth(0.0, 0.07, f) * (1 - S.smooth(0.93, 1.0, f))


def face_strip(end, x0, x1, y, section, color, part="Fittings", steps=13, back=0.0):
    """Something across the nose or tail at height y."""
    xs = np.linspace(x0, x1, steps)
    p = S.face(end)(xs, np.full(steps, y)) - [0, 0, end * back]
    sweep(parts[part], p, np.tile([0, 0, float(end)], (steps, 1)), section, color)


# --- Cast and plastic wheels ----------------------------------------------------------

def cast(radii, depths, windows, color=None, back=0.030, circles=(0.040, 0.060), nuts=5, nut_ring=0.056, nut_x=None, cap=0.033, floor=None):
    """A wheel face pressed or cast in one: `radii` and `depths` its profile,
    `windows` outlines cut through it. Returns what build_wheel wants."""
    color = color or RIM_CHROME

    def build(part):
        profile = np.linspace(0, 0.179, 220)
        depth = np.convolve(np.pad(np.interp(profile, radii, depths), 4, "edge"), np.ones(9) / 9, "valid")

        def place(y, z):
            return np.stack([np.interp(np.hypot(y, z), profile, depth), y, z], 1)
        around = np.linspace(0, 2 * np.pi, WHEEL_STEPS, endpoint=False)
        ring = lambda r, step: np.stack([np.cos(around[::step]), np.sin(around[::step])], 1) * r
        v, f, middle = fill(ring(0.179, 1), [(w, True) for w in windows] + [(ring(r, 2), True) for r in circles], 0.024)
        keep = np.ones(len(middle), bool)
        for w in windows:
            keep &= ~inside(middle, w)
        face_ = lambda q: np.tile([1.0, 0, 0], (len(q), 1))
        p, n = normals_of(place, v[:, 0], v[:, 1], face_)
        colors = np.tile(color, (len(v), 1))
        colors[:, 2] = np.interp(np.hypot(v[:, 0], v[:, 1]), [0, 0.05, 0.065, 0.12, 0.17], [0.85, 0.8, 0.6, 1.0, 0.65])
        part.add(p, n, f[keep], colors, v * 2.0 + 0.5)
        for w in windows:
            p, n = outline_on(place, w, face_)
            ribbon(part, np.array([p, p - n * back]), np.array([-inward_of(p, n)] * 2), (0.0, 0.0, 0.35, 0.6), True, np.tile(w * 2.0 + 0.5, (2, 1)))
        deep = depths[-1] - back - 0.010 if floor is None else floor
        lathe(part, [[0.176, deep], [0.0004, deep - 0.002]], RIM_DARK, [0.15, 0.3], steps=28)
        lathe(part, [[0.176, deep], [0.1790, depths[-1]], [0.1850, 0.072]], color, [0.3, 0.6, 0.8])
        x = float(np.interp(nut_ring, radii, depths)) - 0.006 if nut_x is None else nut_x
        for turn in np.linspace(0, 2 * np.pi, nuts, endpoint=False) + 0.3:
            disc(part, np.array([x, np.cos(turn) * nut_ring, np.sin(turn) * nut_ring]), [1.0, 0, 0], 0.0090, 0.014, (0.0, 0.0, 0.9, 0.8), 6, 0.002)
        x = depths[0]
        lathe(part, [[cap + 0.002, x - 0.002], [cap, x + 0.007], [cap * 0.85, x + 0.010], [0.0004, x + 0.012]], color, [0.5, 0.9, 1, 1], steps=20)
    return build


def windows_of(count, outer, inner, wide, narrow, corner=0.010, turn=0.0, lean=0.0):
    """`count` openings round a wheel between two radii; `wide` and `narrow` are
    the angles they span there, and `lean` twists them."""
    found = []
    for at in np.linspace(0, 2 * np.pi, count, endpoint=False) + turn:
        far, near = np.linspace(-wide / 2, wide / 2, 5) + at + lean, np.linspace(narrow / 2, -narrow / 2, 3) + at
        shape = np.concatenate([np.stack([np.cos(far), np.sin(far)], 1) * outer, np.stack([np.cos(near), np.sin(near)], 1) * inner])
        found.append(S.rounded(shape, [corner, 0.09, 0.09, 0.09, corner, corner, 0.03, corner], 3))
    return found
