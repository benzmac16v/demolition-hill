#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Caps the brightest spots of a Radiance .hdr panorama, in place.

Usage: cap-sky.py FILE.hdr [EXPONENT]

The sun's disc is thousands of times brighter than the sky. The game lights
the scene with a DirectionalLight3D in the same place, so left in the
panorama it would be counted twice, without shadows. Everything above
2^EXPONENT (default 4: 16) is brought down to that, keeping its hue. Only the
rows that hold such pixels are written anew.
"""
import sys


def main():
    path = sys.argv[1]
    top = 128 + (int(sys.argv[2]) if len(sys.argv) > 2 else 4)
    data = open(path, "rb").read()
    head = data.index(b"\n\n") + 2
    head = data.index(b"\n", head) + 1
    size = data[:head].split(b"\n")[-2].split()  # -Y height +X width
    height, width = int(size[1]), int(size[3])
    out = bytearray(data[:head])
    at = head
    capped = 0
    for _ in range(height):
        start = at
        assert data[at] == 2 and data[at + 1] == 2, "only run-length encoded files"
        at += 4
        planes = []
        for _ in range(4):
            plane = bytearray()
            while len(plane) < width:
                count = data[at]
                if count > 128:
                    plane += data[at + 1:at + 2] * (count - 128)
                    at += 2
                else:
                    plane += data[at + 1:at + 1 + count]
                    at += 1 + count
            planes.append(plane)
        red, green, blue, exponent = planes
        hot = [x for x in range(width) if exponent[x] > top]
        if not hot:
            out += data[start:at]
            continue
        capped += len(hot)
        for x in hot:
            scale = 255 / max(red[x], green[x], blue[x], 1)
            red[x], green[x], blue[x] = (int(c * scale) for c in (red[x], green[x], blue[x]))
            exponent[x] = top
        out += data[start:start + 4]
        for plane in planes:
            for i in range(0, width, 128):
                part = plane[i:i + 128]
                out += bytes([len(part)]) + part
    open(path, "wb").write(out)
    print(f"{path}: {width}x{height}, {capped} pixels capped")


main()
