# SPDX-License-Identifier: GPL-3.0-or-later
"""What the photoreal cars of the 80s and later share in shape: bumpers of
moulded plastic that wrap round the corners, and lamps that do the same.

A style gives its curves as tables and calls `use`, which puts them in
sedan_shape's place (see muscle_shape.py). Only numpy: car_maps.py needs it too.
"""
import numpy as np

import sedan_shape as S
from sedan_shape import curve, rounded, smooth


def mirrored(right):
    left = np.array(right, float)
    left[:, 0] *= -1
    return [np.array(right, float), left[::-1]]


def strip_width(z):
    """The body reaches in to the foot of the cab where that stands."""
    z = np.asarray(z, float)
    f = np.clip((S.shoulder_height(z) - S.CAB_LOW) / S.CAB["height"], 0, 1)
    return np.where((z > S.STRIP[0]) & (z < S.STRIP[1]), S.cab_half(f) - 0.007, S.LID)


def door_over_arch(back, top=0.60, clear=0.045):
    """The back edge of a rear door that ends at `back`, above the wheel: down
    from the glass and then round the opening."""
    arch = S.arch_line(True, 60)
    out = arch - [S.AXLES[1], S.AXLE_Y]
    out = arch + out / np.linalg.norm(out, axis=1, keepdims=True) * clear
    keep = out[out[:, 0] < back - 0.004][::-1]
    down = np.linspace(top, keep[0][1] + 0.03, 6)
    return np.concatenate([np.stack([np.full(6, back), down], 1), keep, [[keep[-1][0] - 0.004, -0.56]]])


def groove(d, half=0.0020):
    """A shut line that's only drawn: height of the metal beside it, how dark."""
    slot = 1 - smooth(half, half * 1.9, d)
    return -0.005 * slot - 0.0012 * np.exp(-(d / 0.008) ** 2), slot


def box(a, b, centre, half, r):
    """Distance to a rounded rectangle, negative inside."""
    qx, qy = np.abs(a - centre[0]) - half[0] + r, np.abs(b - centre[1]) - half[1] + r
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r


def rolled_sill(z, y, r=0.045):
    low = np.clip((S.bottom(z) + r - y) / r, 0, 1)
    return -r * (1 - np.sqrt(np.clip(1 - low * low, 0, 1)))


def wheel_lips(z, y):
    return S.LIP[0] * np.exp(-(np.maximum(S.arch_reach(z, y), 0) / S.LIP[1]) ** 2)


def _even(line, count):
    """`count` points evenly along a line, and how far along each is."""
    length = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
    at = np.linspace(0, length[-1], count)
    return np.stack([np.interp(at, length, line[:, k]) for k in range(line.shape[1])], 1), at


def _eased(line, reach):
    """Takes the corners off a line of evenly spaced points, ends held."""
    half = max(1, int(reach))
    k = np.hanning(2 * half + 3)[1:-1]
    k /= k.sum()
    out = []
    for c in line.T:
        # Mirrored through its ends, so those stay put.
        wide = np.concatenate([2 * c[0] - c[half:0:-1], c, 2 * c[-1] - c[-2:-half - 2:-1]])
        out.append(np.convolve(wide, k, "valid"))
    return np.stack(out, 1)


class Cover:
    """A plastic bumper: one skin from wheel arch to wheel arch round an end of
    the car. Its drawing has u along it, 0 in the middle and positive on the
    right, and v up it from the lower edge.

    end      -1 front, 1 rear
    reach    how far from the middle of the car it stands, metres
    bow      how much its corners lie back, and by what power
    proud    how far it stands out from the side of the body
    radius   of its corners, seen from above
    back     z of its ends, at the wheel arches
    section  [out, y] points from lower to upper edge; out 0 is its outermost
    ease     how soft the corners of the section are, metres
    flank    the share of the section's depth left along the sides
    """

    def __init__(self, end, reach, bow, proud, radius, back, section, ease=0.018, flank=0.30, low=None, chart=None):
        self.end, self.chart = end, chart or ("cover_front" if end < 0 else "cover_rear")
        self.low = low                       # [z, metres]: how much its lower edge rises
        side_z = np.linspace(abs(back), reach, 200)
        side = np.stack([S.half_width(end * side_z) + proud, side_z], 1)
        wide = side[-1, 0]
        xs = np.linspace(0, wide, 200)
        front = np.stack([xs, reach - bow[0] * (xs / wide) ** bow[1]], 1)
        corner = front[-1]
        side = side[side[:, 1] < corner[1] - radius]
        front = front[front[:, 0] < wide - radius]
        t = np.linspace(0, 1, 60)[:, None]
        bend = (1 - t) ** 2 * front[-1] + 2 * t * (1 - t) * corner + t * t * side[-1]
        line = np.concatenate([front, bend[1:-1], side[::-1]])
        line, _ = _even(line, 400)
        line = _eased(line, 14)
        line, at = _even(line, 120)
        self.length = at[-1]
        self._x, self._z = np.stack([at, line[:, 0]], 1), np.stack([at, line[:, 1]], 1)
        # Where its edges lead to, on the body: straight back from the front,
        # straight in from the sides, and both meet in the corner.
        deepest = -min(p[0] for p in section)
        ahead = np.interp(line[:, 0], xs, reach - bow[0] * (xs / wide) ** bow[1]) - deepest
        beside = np.interp(line[:, 1], side_z, S.half_width(end * side_z) + proud) - deepest * flank
        inner = _eased(np.stack([np.minimum(line[:, 0], beside), np.minimum(line[:, 1], ahead)], 1), 3)
        self._ix, self._iz = ((np.stack([at, (inner[:, k] - line[:, k]) / deepest], 1)) for k in (0, 1))
        corners = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(np.asarray(section, float), axis=0), axis=1))])
        sec, _ = _even(np.asarray(section, float), 200)
        total = corners[-1]
        sec = _eased(sec, max(1, ease / total * 200))
        sec, at = _even(sec, 90)
        self.height = at[-1]
        # Where it folds, for the mesh to have edges there.
        self.folds = [v for at_ in corners[1:-1] * self.height / total for v in (at_ - ease * 0.8, at_, at_ + ease * 0.8)]
        self._out, self._y = np.stack([at, sec[:, 0]], 1), np.stack([at, sec[:, 1]], 1)

    def v_at(self, y):
        """How far up the drawing its face is at height y."""
        return float(np.interp(y, self._y[:, 1], self._y[:, 0]))

    def u_at(self, x):
        return float(np.interp(x, self._x[:, 1], self._x[:, 0]))

    def u_back(self, z):
        """Where along it z is, past the corner."""
        return float(np.interp(-abs(z), -self._z[:, 1], self._z[:, 0]))

    def place(self, u, v):
        u, v = np.broadcast_arrays(np.asarray(u, float), np.asarray(v, float))
        a, way = np.abs(u), np.where(u < 0, -1.0, 1.0)
        out = curve(self._out, v)
        x = curve(self._x, a) - curve(self._ix, a) * out
        z = curve(self._z, a) - curve(self._iz, a) * out
        y = curve(self._y, v)
        if self.low is not None:
            y = y + curve(self.low, z) * (1 - smooth(0.0, 0.6, v / self.height))
        return np.stack([x * way, y, z * self.end], -1)

    def outline(self, along=70, up=12):
        u, v = np.linspace(-self.length, self.length, along), np.linspace(0, self.height, up)
        return np.concatenate([np.stack([u, np.zeros(along)], 1), np.stack([np.full(up - 2, self.length), v[1:-1]], 1),
                               np.stack([u[::-1], np.full(along, self.height)], 1), np.stack([np.full(up - 2, -self.length), v[1:-1][::-1]], 1)])

    def slot(self, x0, x1, y0, y1, r=0.012, steps=3):
        """An opening in its face, drawn by where it is on the car."""
        u0, u1 = (np.sign(x) * self.u_at(abs(x)) for x in (x0, x1))
        v0, v1 = self.v_at(y0), self.v_at(y1)
        return rounded([[u0, v0], [u1, v0], [u1, v1], [u0, v1]], r, steps)

    def sheet(self, grooves=(), ribs=()):
        """What car_maps.py draws on it: `grooves` are [v] lines along it, `ribs`
        raised ones, [v, half width, height]."""
        def paint(u, v):
            height, dark = np.zeros_like(u), np.zeros_like(u)
            for at in grooves:
                line, slot = groove(np.abs(v - at), 0.0016)
                height, dark = height + line, np.maximum(dark, slot)
            for at, half, tall in ribs:
                height += tall * (1 - smooth(half * 0.6, half * 1.4, np.abs(v - at)))
            rim = np.minimum(np.minimum(v, self.height - v), self.length - np.abs(u))
            edge = 0.55 * np.exp(-((np.abs(np.abs(u) - self.length * 0.72)) / 0.16) ** 2) * np.exp(-((v - self.height * 0.6) / 0.07) ** 2)
            gap = np.where(dark > 0.5, 0.0, np.maximum(rim, 0) + 0.004)
            return height, gap, edge, np.zeros_like(u), np.ones_like(u)
        return paint


# Where the covers' drawings go on the sheet of a car with a short cab.
def cover_charts(front, rear, at=((960, 3200), (960, 3600)), scale=0.90):
    for cover, corner in zip((front, rear), at):
        S.CHARTS[cover.chart] = dict(at=corner, low=(-cover.length - 0.012, -0.012), size=(2 * cover.length + 0.024, cover.height + 0.024), scale=scale)


def lamp_hole(end, inner, back, low, high):
    """The hole for a lamp that wraps round a corner: where its inner end is on
    the face ([x at its foot, x at its top]), its far end on the side ([u at its
    foot, at its top]), and heights, each [inner end, far end]. Returns the
    outlines to cut out of the face, both sides, and out of the side."""
    u_end = S.END - S.ROUND + S.ROUND * np.pi / 2     # S.settle() may not have run yet
    beyond = 0.05    # drawn on past the corner, so nothing is left there
    face = [[inner[0], low[0]], [1.3, low[0]], [1.3, high[0]], [inner[1], high[0]]]
    flank = [[end * (u_end + beyond), low[0]], [end * u_end, low[0]], [end * back[0], low[1]], [end * back[1], high[1]], [end * u_end, high[0]], [end * (u_end + beyond), high[0]]]
    return mirrored(face), np.array(flank)


def roof(x, z):
    """The roof from above, as sedan_shape's, but the glass runs on into it: at
    the front and back it starts at the slope the glass has there."""
    edge = S.cab_half(S.ROOF_AT) - 0.55 * S.PILLAR
    line = S.roof_outline(40)
    ahead, behind = line[:16], line[-16:][::-1]
    ax, z = np.abs(x), np.asarray(z, float)
    from_front = z - np.interp(ax, ahead[:, 0], ahead[:, 1])
    from_back = np.interp(ax, behind[:, 0], behind[:, 1]) - z
    beside = np.clip(1 - (edge - ax) / 0.070, 0, 1)
    side_ = np.sqrt(np.clip(1 - beside**2.2, 0, 1))
    def over(d, rake):
        # As steep as the glass, easing off to flat.
        reach = 2 * ROOF_RISE * rake / S.CAB["height"]
        return 1 - np.clip(1 - d / max(reach, 0.055), 0, 1) ** 2
    rise = ROOF_RISE * side_ * over(from_front, S.CAB["front_rake"]) * over(from_back, S.CAB["rear_rake"])
    crown = 0.022 * (1 - np.clip(ax / 0.80, 0, 1) ** 2) * smooth(0, 0.45, np.minimum(np.minimum(from_front, from_back), edge - ax))
    return np.stack([x, np.full(np.shape(x), S.CAB_LOW + S.ROOF_AT * S.CAB["height"]) + rise + crown, z], -1)


ROOF_RISE = 0.046


def use(**what):
    """Puts a style's functions in sedan_shape's place."""
    what.setdefault("strip_width", strip_width)
    what.setdefault("roof", roof)
    for name, thing in what.items():
        setattr(S, name, thing)
    S.settle()


def tall_charts(front, rear, cab, height, roof):
    """The sheet of a car whose cab runs to the tail: `cab` the low corner and
    size of the drawing of its sides, `height` [low, size] of the glass, `roof`
    [z where it starts, length]. CAB_SHEET and SMALL_SHEET tell the shader. A car
    with steel bumpers has no covers to draw: None for both."""
    S.CAB_SHARED = (0, 2046, 2795, 2725)
    S.CHARTS["cab"] = dict(at=(0, 2050), low=cab[0], size=cab[1], scale=1.0)
    S.CHARTS["nose"] = dict(at=(2800, 2050), low=(-0.98, -0.42), size=(1.96, 0.84), scale=0.88)
    S.CHARTS["tail"] = dict(at=(0, 2730), low=(-0.98, -0.42), size=(1.96, 0.84), scale=0.92)
    S.CHARTS["roof"] = dict(at=(1470, 2730), low=(roof[0], -0.90), size=(roof[1], 1.80), scale=0.40)
    S.CHARTS["front_glass"] = dict(at=(2400, 2730), low=(-0.95, height[0]), size=(1.90, height[1]), scale=0.74)
    S.CHARTS["rear_glass"] = dict(at=(0, 3330), low=(-0.95, height[0]), size=(1.90, height[1]), scale=0.74)
    if front is not None:
        cover_charts(front, rear, ((1060, 3330), (1060, 3710)))
