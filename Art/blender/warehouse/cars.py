"""Four parked cars, each HQ's own design: no make, no badge, no copy of a real model. Simple, static, nose to -y, wheels on 0.
A body is a row of cross-sections from nose to tail, smoothed; its glass is a second, darker row."""
import math

import bmesh
import bpy

import base
from base import at, bar, box, cyl, put
from paint import glow, plain

RUBBER, TRIM = "#1C1D1F", "#26282B"


def loft(key, rows, ring, material, smooth=2):
    """`rows`: numbers for each cross-section; `ring` turns them into the points of its right half, bottom to top."""
    if key not in base._mesh:
        verts, faces = [], []
        for row in rows:
            half = ring(*row[1:])
            verts += [(x, row[0], z) for x, z in half] + [(-x, row[0], z) for x, z in reversed(half)]
        n = len(verts) // len(rows)
        for r in range(len(rows) - 1):
            faces += [(r * n + i, r * n + (i + 1) % n, (r + 1) * n + (i + 1) % n, (r + 1) * n + i) for i in range(n)]
        faces += [tuple(range(n)), tuple(reversed(range((len(rows) - 1) * n, len(rows) * n)))]
        data = bpy.data.meshes.new(key[0])
        data.from_pydata(verts, [], faces)
        solid = bmesh.new()  # every face looks outwards: the app draws only fronts
        solid.from_mesh(data)
        bmesh.ops.recalc_face_normals(solid, faces=solid.faces)
        solid.to_mesh(data)
        solid.free()
        for face in data.polygons:
            face.use_smooth = True
        base._mesh[key] = data
    thing = put(base._mesh[key], material)
    soft = thing.modifiers.new("soft", "SUBSURF")
    soft.levels = soft.render_levels = smooth
    return thing


def shell(w, low, waist, top):
    """A body's section: sill, side, shoulder, and the bonnet or deck over it."""
    return [(w * 0.80, low), (w * 0.97, low + 0.05), (w, low + (waist - low) * 0.45), (w * 0.985, waist - 0.05), (w * 0.93, waist), (w * 0.62, top), (w * 0.2, top + 0.01)]


def cabin(low_w, z0, top_w, z1):
    return [(low_w, z0), (low_w * 0.985, z0 + 0.03), ((low_w + top_w) / 2 + 0.015, (z0 + z1) / 2), (top_w, z1 - 0.05), (top_w * 0.9, z1), (top_w * 0.3, z1 + 0.012)]


def wheels(half, front, back, r, wide, rim, spokes):
    for y in (front, back):
        for s in (-1, 1):
            x = s * (half - wide / 2)
            cyl(r + 0.035, wide + 0.012, (x, y, r - (wide + 0.012) / 2 + 0.01), plain("#0E0F10", 0.9), rot=(0, 90, 0), sides=40)
            cyl(r, wide, (x + s * 0.012, y, r - wide / 2), plain(RUBBER, 0.85), rot=(0, 90, 0), sides=40, bevel=0.03)
            face = x + s * (wide / 2 + 0.012)
            cyl(r * 0.72, 0.012, (face, y, r - 0.006), plain("#2B2D30", 0.5, 0.4), rot=(0, 90, 0), sides=40)
            with at(face + s * 0.008, y, r):
                for k in range(spokes):  # through the middle, from rim to rim
                    turn = math.radians(k * 180 / spokes)
                    y1, z1 = math.sin(turn) * r * 0.68, math.cos(turn) * r * 0.68
                    bar((0, -y1, -z1), (0, y1, z1), 0.012 if spokes > 6 else 0.03, rim, 4)
                cyl(r * 0.16, 0.03, (0, 0, -0.015), rim, rot=(0, 90, 0), sides=20)


def lights(half, nose, tail, z_front, z_back, round_=0.0):
    for s in (-1, 1):
        if round_:
            cyl(round_, 0.05, (s * half * 0.72, nose, z_front), plain("#C9CBCD", 0.2, 0.9), rot=(90, 0, 0), sides=32)
            cyl(round_ * 0.84, 0.056, (s * half * 0.72, nose - 0.004, z_front), glow("#FFF6E4", 0.9), rot=(90, 0, 0), sides=32)
            cyl(0.05, 0.04, (s * half * 0.8, tail, z_back), plain("#7E1F1A", 0.3), rot=(90, 0, 0), sides=20)
        else:
            box((half * 0.42, 0.05, 0.035), (s * half * 0.66, nose, z_front), glow("#FFF8EC", 1.6), rot=(0, 0, s * 14), bevel=0.01)
            box((half * 0.6, 0.03, 0.03), (s * half * 0.5, tail, z_back), glow("#A3221B", 1.0), rot=(0, 0, -s * 5), bevel=0.008)


def hypercar():
    """Low and wide, the cabin far forward, a long tail with a fin."""
    paint, glass = plain("#8F3A24", 0.24, 0.35), plain("#14181C", 0.08, 0.2)
    loft(("hyper body",), [(-2.28, 0.84, 0.16, 0.36, 0.36), (-2.12, 0.98, 0.12, 0.52, 0.45), (-1.8, 1.04, 0.11, 0.74, 0.52), (-1.42, 1.05, 0.11, 0.84, 0.58), (-1.0, 1.02, 0.11, 0.76, 0.64), (-0.4, 0.97, 0.11, 0.66, 0.72),
                           (0.4, 0.97, 0.11, 0.70, 0.76), (1.0, 1.04, 0.12, 0.84, 0.80), (1.4, 1.06, 0.12, 0.88, 0.82), (1.95, 1.02, 0.17, 0.84, 0.80), (2.26, 0.92, 0.32, 0.76, 0.76)], shell, paint)
    loft(("hyper glass",), [(-1.2, 0.60, 0.60, 0.42, 0.66), (-0.55, 0.70, 0.64, 0.50, 1.04), (0.2, 0.68, 0.68, 0.48, 1.12), (0.95, 0.52, 0.74, 0.34, 1.02), (1.75, 0.26, 0.76, 0.14, 0.84)], cabin, glass)
    for s in (-1, 1):  # intakes behind the doors, and a slim splitter
        box((0.03, 0.62, 0.2), (s * 0.965, 0.55, 0.36), plain("#101214", 0.7), rot=(18, 0, 0), bevel=0.01)
    box((1.7, 0.3, 0.03), (0, -2.1, 0.08), plain(TRIM, 0.5)), box((1.7, 0.36, 0.03), (0, 2.1, 0.88), plain(TRIM, 0.4), bevel=0.01)
    for s in (-1, 1):
        box((0.03, 0.2, 0.12), (s * 0.6, 2.08, 0.78), plain(TRIM, 0.4))
    wheels(1.0, -1.42, 1.38, 0.345, 0.3, plain("#3C3E41", 0.35, 0.8), 5)
    lights(0.92, -2.12, 2.27, 0.44, 0.62)


def tourer():
    """A long bonnet, a small cabin set far back, a fastback tail."""
    paint, glass = plain("#1F3D34", 0.22, 0.35), plain("#14181C", 0.08, 0.2)
    loft(("tourer body",), [(-2.36, 0.80, 0.24, 0.54, 0.54), (-2.2, 0.94, 0.17, 0.68, 0.66), (-1.85, 0.99, 0.16, 0.82, 0.74), (-1.5, 1.0, 0.16, 0.87, 0.80), (-1.05, 0.98, 0.16, 0.84, 0.84), (-0.3, 0.93, 0.16, 0.82, 0.89),
                            (0.6, 0.94, 0.16, 0.84, 0.92), (1.05, 0.99, 0.17, 0.88, 0.94), (1.45, 1.01, 0.17, 0.90, 0.94), (2.05, 0.95, 0.24, 0.84, 0.88), (2.36, 0.80, 0.36, 0.76, 0.78)], shell, paint)
    loft(("tourer glass",), [(-0.55, 0.68, 0.84, 0.54, 0.88), (0.1, 0.74, 0.86, 0.55, 1.27), (0.75, 0.74, 0.88, 0.54, 1.33), (1.35, 0.66, 0.90, 0.46, 1.2), (2.0, 0.5, 0.88, 0.36, 0.95)], cabin, glass)
    loft(("tourer roof",), [(0.08, 0.52, 1.2, 0.50, 1.29), (0.45, 0.56, 1.24, 0.53, 1.345), (0.9, 0.54, 1.23, 0.51, 1.335), (1.4, 0.45, 1.1, 0.43, 1.205)], cabin, paint)
    for k in range(6):  # a plain upright grille
        box((0.02, 0.03, 0.2), ((k - 2.5) * 0.11, -2.345, 0.3), plain("#B9BBBD", 0.25, 0.9), bevel=0.004)
    box((1.76, 2.2, 0.03), (0, 0.0, 0.17), plain(TRIM, 0.5))
    wheels(0.955, -1.5, 1.42, 0.355, 0.26, plain("#B9BBBD", 0.25, 0.9), 10)
    lights(0.86, -2.27, 2.36, 0.56, 0.68)


def classic():
    """Small and round, open wings, chrome, a cloth roof."""
    paint, glass, chrome = plain("#DDD3BA", 0.3), plain("#1B2024", 0.1, 0.2), plain("#C9CBCD", 0.18, 0.95)
    loft(("classic body",), [(-1.98, 0.40, 0.34, 0.60, 0.66), (-1.8, 0.56, 0.24, 0.70, 0.78), (-1.1, 0.64, 0.22, 0.78, 0.88), (-0.3, 0.72, 0.22, 0.82, 0.92), (0.6, 0.76, 0.22, 0.82, 0.92),
                             (1.3, 0.70, 0.24, 0.80, 0.88), (1.85, 0.50, 0.32, 0.68, 0.74), (2.0, 0.34, 0.42, 0.6, 0.64)], shell, paint)
    for s in (-1, 1):  # the wings
        for name, y, long in (("front wing", -1.28, 0.62), ("back wing", 1.18, 0.66)):
            with at(s * 0.62, y):
                loft((name,), [(-long, 0.05, 0.36, 0.44, 0.46), (-long * 0.72, 0.16, 0.30, 0.62, 0.66), (0, 0.185, 0.36, 0.70, 0.78), (long * 0.7, 0.16, 0.26, 0.56, 0.6), (long * 1.05, 0.05, 0.24, 0.34, 0.36)], shell, paint)
        box((0.16, 1.3, 0.035), (s * 0.72, -0.04, 0.25), plain("#6B3F2A", 0.5), bevel=0.01)
    loft(("classic glass",), [(-0.42, 0.52, 0.88, 0.44, 0.92), (-0.2, 0.54, 0.88, 0.46, 1.22), (0.75, 0.54, 0.88, 0.46, 1.2), (1.1, 0.46, 0.86, 0.36, 0.95)], cabin, glass)
    loft(("classic roof",), [(-0.24, 0.47, 1.14, 0.45, 1.23), (0.2, 0.5, 1.16, 0.47, 1.31), (0.8, 0.49, 1.08, 0.46, 1.27), (1.18, 0.45, 0.88, 0.40, 1.0)], cabin, plain("#6B3F2A", 0.85))
    for k in range(7):
        box((0.018, 0.03, 0.3), ((k - 3) * 0.06, -1.985, 0.42), chrome, bevel=0.004)
    for y in (-2.1, 2.08):
        cyl(0.035, 1.3, (0, y, 0.36 - 0.65), chrome, rot=(0, 90, 0), sides=16)
        for x in (-0.3, 0.3):
            bar((x, y, 0.36), (x, y * 0.86, 0.4), 0.018, chrome)
    wheels(0.80, -1.28, 1.2, 0.33, 0.17, chrome, 12)
    lights(0.62, -1.93, 2.0, 0.66, 0.52, 0.115)


def offroader():
    """Upright and square, high on big tyres, a rack on the roof and a spare wheel behind."""
    paint, glass, trim = plain("#6E7C78", 0.42, 0.15), plain("#161A1E", 0.1, 0.2), plain(TRIM, 0.7)
    body = lambda w, low, waist, top: [(w * 0.9, low), (w * 0.99, low + 0.03), (w, low + 0.25), (w, waist - 0.05), (w * 0.985, waist), (w * 0.9, top), (w * 0.3, top)]
    loft(("off body",), [(-2.12, 0.86, 0.50, 1.02, 1.05), (-2.08, 0.92, 0.46, 1.08, 1.11), (-1.2, 0.93, 0.44, 1.12, 1.16), (-0.6, 0.93, 0.44, 1.14, 1.18), (0.6, 0.93, 0.44, 1.14, 1.18), (2.0, 0.93, 0.44, 1.14, 1.18),
                         (2.08, 0.90, 0.48, 1.12, 1.15)], body, paint, 1)
    house = lambda a, z0, b, z1: [(a, z0), (a, z0 + 0.03), ((a + b) / 2, (z0 + z1) / 2), (b, z1 - 0.03), (b * 0.97, z1), (b * 0.4, z1)]
    loft(("off glass",), [(-0.82, 0.86, 1.14, 0.80, 1.18), (-0.5, 0.87, 1.14, 0.79, 1.82), (1.98, 0.87, 1.14, 0.79, 1.82), (2.05, 0.86, 1.14, 0.78, 1.8)], house, glass, 1)
    box((1.68, 2.62, 0.09), (0, 0.75, 1.80), paint, bevel=0.03)
    for s in (-1, 1):
        for y in (-0.46, 0.42, 1.28, 1.99):
            box((0.05, 0.1, 0.7), (s * 0.835, y, 1.14), paint, rot=(0, -s * 6.5, 0), bevel=0.01)
        box((0.16, 4.0, 0.07), (s * 0.95, 0.0, 0.40), trim, bevel=0.02)
        for y in (-1.32, 1.3):
            box((0.13, 1.06, 0.09), (s * 0.96, y, 0.93), trim, bevel=0.03)
        box((0.04, 2.3, 0.04), (s * 0.72, 0.8, 1.98), trim)
    for k in range(6):
        box((1.46, 0.05, 0.03), (0, -0.25 + k * 0.42, 1.98), trim)
    box((1.92, 0.16, 0.2), (0, -2.18, 0.48), trim, bevel=0.03), box((1.92, 0.16, 0.2), (0, 2.14, 0.48), trim, bevel=0.03)
    box((1.36, 0.02, 0.24), (0, -2.125, 0.76), plain("#17191B", 0.5), bevel=0.02)
    cyl(0.37, 0.2, (0, 2.24, 0.92), plain(RUBBER, 0.85), rot=(90, 0, 0), sides=40, bevel=0.03), cyl(0.24, 0.22, (0, 2.25, 0.92), paint, rot=(90, 0, 0), sides=40)
    wheels(1.0, -1.32, 1.3, 0.41, 0.28, plain("#8A8C8F", 0.4, 0.7), 6)
    lights(0.8, -2.13, 2.1, 0.86, 0.9, 0.1)


CARS = {f.__name__: f for f in (hypercar, tourer, classic, offroader)}
