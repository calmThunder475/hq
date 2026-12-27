"""Turns what the warehouse scripts build into light pieces for the app: few triangles, few shared materials.
A piece is one USDC file. Everything plain in it shares one palette texture; wood, brick and concrete share a few tiles."""
import math
import sys
from contextlib import contextmanager
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE.parent / "warehouse"))
import base  # noqa: E402
import hall  # noqa: E402
import letters  # noqa: E402
import paint  # noqa: E402
import things  # noqa: E402

GRID = 64                     # the palette: 64 x 64 colours
SWATCH = 4                    # pixels a colour
palette = {}                  # (colour, roughness, metal) -> cell
heavy = {}                    # what the triangles are spent on
report = {}                   # piece -> triangles


# ---- Fewer triangles: the same shapes, with rounder things only where they are large

def lighten():
    box, cyl, ball, tube, fused = base.box, base.cyl, base.ball, base.tube, base.fused

    def light_box(size, loc, material, rot=(0, 0, 0), bevel=0.004, segments=2):
        small = min(size)
        keep = bevel if bevel >= 0.01 and small > 0.03 else 0.004 if bevel and small > 0.12 else 0
        return box(size, loc, material, rot, keep, 2 if keep >= 0.03 else 1)

    def light_cyl(r, h, loc, material, rot=(0, 0, 0), top=None, sides=28, bevel=0.0):
        n = max(6, min(sides, int(8 + max(r, top or 0) * 36)))
        return cyl(r, h, loc, material, rot, top, n, bevel if bevel >= 0.01 and r > 0.08 else 0)

    def light_ball(r, loc, material, scale=(1, 1, 1), rot=(0, 0, 0)):
        n = 8 if r < 0.03 else 12 if r < 0.09 else 18
        data = base.cached(("ball", n), lambda s: bmesh.ops.create_uvsphere(s, u_segments=n, v_segments=max(5, n * 2 // 3), radius=1), 180)
        return base.put(data, material, loc, rot, tuple(r * v for v in scale))

    def light_tube(lines, r, material, *a, **k):
        thing = tube(lines, r, material, *a, **k)
        thing.data.bevel_resolution = 0
        return thing

    def light_fused(key, parts, voxel=0.012, smooth=6, step=0.45):
        fresh = key not in base._mesh
        data = fused(key, parts, voxel * 1.25, smooth, step)
        if fresh and len(data.polygons) > 700:
            data = base._mesh[key] = thinned(data, max(700 / len(data.polygons), 0.09))
        return data

    names = {"write": letters.write, "_leaf": things._leaf, "rivets": hall.rivets}
    for name, module in list(sys.modules.items()):
        if str(getattr(module, "__file__", None) or "").startswith(str(HERE.parent)):
            for key, made in (("write", ribbons), ("_leaf", leaf), ("rivets", lambda *a, **k: None)):
                if getattr(module, key, None) is names[key]:
                    setattr(module, key, made)
    new = dict(box=light_box, cyl=light_cyl, ball=light_ball, tube=light_tube, fused=light_fused)
    for name, module in list(sys.modules.items()):  # every script imported these by name
        if str(getattr(module, "__file__", None) or "").startswith(str(HERE.parent)):
            for key, made in new.items():
                if getattr(module, key, None) is {"box": box, "cyl": cyl, "ball": ball, "tube": tube, "fused": fused}[key]:
                    setattr(module, key, made)


def ribbons(text, high, material, loc=(0, 0, 0), rot=(90, 0, 0), bold=0.42, centre=True):
    """Letters as flat bands: the same strokes, with a few triangles each."""
    k, x, verts, faces = high / 6, 0, [], []
    for c in text:
        for stroke in letters.G.get(c, []):
            for line in letters._parts(letters._round(stroke, 1)):
                line = [Vector((x + px, py)) for px, py in line]
                line = [p for i, p in enumerate(line) if not i or (p - line[i - 1]).length > 0.02]
                loop = len(line) > 2 and (line[0] - line[-1]).length < 0.05
                if len(line) < 2:
                    continue
                if not loop:  # round off the ends a little
                    line[0], line[-1] = line[0] + (line[0] - line[1]).normalized() * bold * 0.6, line[-1] + (line[-1] - line[-2]).normalized() * bold * 0.6
                first = len(verts)
                for i, p in enumerate(line):
                    before, after = (line[i - 1] if i else line[-2] if loop else None), (line[i + 1] if i + 1 < len(line) else line[1] if loop else None)
                    ways = [(b - a).normalized() for a, b in ((before, p), (p, after)) if a is not None and b is not None]
                    way = sum(ways, Vector((0, 0)))
                    way = way.normalized() if way.length > 0.2 else ways[0]
                    side = Vector((-way.y, way.x)) * bold / max(0.6, way.dot(ways[0]))
                    verts += [((p + side) * k).to_3d(), ((p - side) * k).to_3d()]
                    if i:
                        n = first + 2 * i
                        faces.append((n - 2, n - 1, n + 1, n))
        x += letters.WIDE.get(c, 4) + 1.7
    middle = Vector((-(x - 1.7) * k / 2 if centre else 0, 0, 0.004 * (high > 0.2)))
    data = bpy.data.meshes.new("letters")
    data.from_pydata([tuple(v + middle) for v in verts], [], faces)
    if data.polygons and data.polygons[0].normal.z < 0:
        data.flip_normals()
    return base.put(data, material, loc, rot)


def leaf(key, long, wide, droop, tip=1.6):
    """One bent leaf: a middle line and two edges."""
    n = 3 if wide < 0.08 else 4

    def build(shape):
        rows = []
        for i in range(n + 1):
            t = i / n
            half = wide / 2 * math.sin(math.pi * min(1, max(t, 0.06) ** 0.72)) ** (1 / tip) if i < n else 0.002
            y, z = long * t * (1 - 0.18 * droop * t), -droop * long * t * t * 0.55
            rows.append([shape.verts.new((u * half, y, z + abs(u) * half * 0.32)) for u in ((-1, 0, 1) if n > 3 else (-1, 1))])
        for a, b in zip(rows, rows[1:]):
            for k in range(len(a) - 1):
                shape.faces.new((a[k], a[k + 1], b[k + 1], b[k]))
    return base.cached((*key, "light"), build, 180)


def thinned(data, share):
    thing = bpy.data.objects.new("thin", data)
    bpy.data.scenes["scratch"].collection.objects.link(thing)
    less = thing.modifiers.new("less", "DECIMATE")
    less.ratio = share
    layer = bpy.data.scenes["scratch"].view_layers[0]
    layer.update()
    done = bpy.data.meshes.new_from_object(thing.evaluated_get(layer.depsgraph))
    bpy.data.objects.remove(thing)
    for face in done.polygons:
        face.use_smooth = True
    return done


PART = [""]


@contextmanager
def part(name):
    """Things made here become their own part of the piece, so that the app can move, hide or swap them."""
    before, PART[0] = PART[0], name
    try:
        yield
    finally:
        PART[0] = before


def tagging():
    link = base.link

    def tagged(thing):
        thing["part"] = PART[0]
        return link(thing)
    base.link = tagged


# ---- Materials

def swatch(color, rough, metal):
    key = (color.upper(), round(rough, 2), round(metal, 2))
    if key not in palette:
        assert len(palette) < GRID * GRID
        palette[key] = len(palette)
    cell = palette[key]
    return ((cell % GRID + 0.5) / GRID, 1 - (cell // GRID + 0.5) / GRID)


def blend(a, b, t):
    a, b = ([int(c[i: i + 2], 16) for i in (1, 3, 5)] for c in (a, b))
    return "#%02X%02X%02X" % tuple(round(x + (y - x) * t) for x, y in zip(a, b))


used = set()                  # the tiled surfaces that some piece really has


def sort(key):
    """What a material becomes in the app: (its name there, a palette spot or None, metres to a tile or None, the grain's direction)."""
    kind, *rest = key
    if kind == "plain":
        rest += [0.5, 0.0][len(rest) - 1:]
        return "palette", swatch(*rest[:3]), None, None
    if kind == "cloth":
        return "palette", swatch(blend(rest[0], "#1A1A1A", 0.07), 0.95, 0), None, None
    if kind == "leaf":
        return "palette", swatch(blend(rest[0], "#2E4A2C", 0.35), 0.45, 0), None, None
    if kind == "rug":
        return "palette", swatch(rest[0], 0.96, 0), None, None
    if kind == "glow":
        return "glow", swatch(rest[0], 0.5, 0), None, None
    if kind == "glass":
        return "glass", None, None, None
    if kind == "screen":
        return "screen", None, None, None
    if kind == "wood":
        tone, along = rest[0].lstrip("#").lower(), rest[2] if len(rest) > 2 and isinstance(rest[2], str) else "x"
        return f"wood_{tone}", None, 1.6, along
    if kind == "planks":
        return "planks", None, 2.4, "y"
    if kind == "old":
        return f"old_{rest[0].lstrip('#').lower()}", None, 3.0, None
    if kind == "tin":
        return "tin", None, 3.0, None
    if kind == "floor":
        return "concrete_deep" if rest and rest[0] else "concrete", None, 8.0, None
    if kind == "wall":
        return f"wall_{rest[0]}", None, {"brick": 2.3, "whitewash": 2.3}.get(rest[0], 4.0), None
    if kind in ("frosted", "water"):
        return kind, None, None, None
    if kind == "game":
        return f"game_{rest[0] % 4}", None, None, None
    raise KeyError(key)


def known():
    return {mat.name: key for key, mat in paint._made.items()}


# ---- Gathering

def corners(thing):
    """A mesh as loose triangles: places, normals and its own picture spots."""
    data = thing.to_mesh()
    if data is None or not len(data.polygons):
        thing.to_mesh_clear()
        return None
    data.calc_loop_triangles()
    n = len(data.loop_triangles)
    loops, verts, mats = np.empty(n * 3, np.int32), np.empty(n * 3, np.int32), np.empty(n, np.int32)
    data.loop_triangles.foreach_get("loops", loops), data.loop_triangles.foreach_get("vertices", verts)
    data.loop_triangles.foreach_get("material_index", mats)
    co = np.empty(len(data.vertices) * 3, np.float32)
    data.vertices.foreach_get("co", co)
    normals = np.empty(len(data.loops) * 3, np.float32)
    data.corner_normals.foreach_get("vector", normals)
    uv = None
    if data.uv_layers:
        uv = np.empty(len(data.loops) * 2, np.float32)
        data.uv_layers[0].uv.foreach_get("vector", uv)
        uv = uv.reshape(-1, 2)[loops]
    out = co.reshape(-1, 3)[verts], normals.reshape(-1, 3)[loops], uv, mats
    thing.to_mesh_clear()
    return out


def tiled(places, normals, metres, grain):
    """Box projection, with the wood's grain along the first way."""
    axis = np.abs(normals.reshape(-1, 3, 3).sum(1)).argmax(1).repeat(3)
    x, y, z = places.T
    along = {"x": 0, "y": 1, "z": 2}.get(grain)
    pairs = {0: (y, z), 1: (x, z), 2: (x, y)}
    uv = np.zeros((len(places), 2), np.float32)
    for k, (a, b) in pairs.items():
        first = {0: (1, 2), 1: (0, 2), 2: (0, 1)}[k]
        if along is not None and first[1] == along:
            a, b = b, a
        pick = axis == k
        uv[pick] = np.stack((a[pick], b[pick]), 1) / metres
    return uv


def gather(build):
    """Runs `build` on an empty spot and returns {part: {material: (places, normals, uvs)}}."""
    group = bpy.data.collections.new("piece")
    bpy.context.scene.collection.children.link(group)
    home, base._home[0] = base._home[0], group
    stack, base._stack[:] = base._stack[:], [Matrix.Identity(4)]
    build()
    base._home[0], base._stack[:] = home, stack
    bpy.context.view_layer.update()
    names, bins = known(), {}
    for one in bpy.context.evaluated_depsgraph_get().object_instances:
        thing = one.object
        owner = one.parent.original if one.is_instance else thing.original
        if owner.name not in group.objects or thing.type not in ("MESH", "CURVE"):
            continue
        found = corners(thing)
        if found is None:
            continue
        places, normals, uv, mats = found
        heavy[thing.data.name.split(".")[0]] = heavy.get(thing.data.name.split(".")[0], 0) + len(places) // 3
        move = np.array(one.matrix_world, np.float32)
        places = places @ move[:3, :3].T + move[:3, 3]
        turn = np.linalg.inv(move[:3, :3])
        normals = normals @ turn
        normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
        if np.linalg.det(move[:3, :3]) < 0:
            places, normals = (v.reshape(-1, 3, 3)[:, ::-1].reshape(-1, 3) for v in (places, normals))
            uv = uv.reshape(-1, 3, 2)[:, ::-1].reshape(-1, 2) if uv is not None else None
        part = owner.get("part", "") + ("" if owner.visible_camera else "_cut")
        slots = [s.material for s in thing.material_slots] or [None]
        for m in np.unique(mats):
            here = slots[min(m, len(slots) - 1)]
            if here is None:
                here = next(s for s in slots if s)
            name, spot, metres, grain = sort(names[here.name])
            used.add(name)
            pick = (mats == m).repeat(3)
            p, q = places[pick], normals[pick]
            if name.startswith("game_"):
                part_here, u = part, uv[pick]
            elif name == "screen":
                # every screen is its own part, so that the app can show the real state on it
                part_here, u = f"{part}_screen{sum('_screen' in k for k in bins)}", uv[pick]
            else:
                part_here = part
                u = np.tile(np.array(spot, np.float32), (len(p), 1)) if spot else tiled(p, q, metres, grain) if metres else np.zeros((len(p), 2), np.float32)
            bins.setdefault(part_here, {}).setdefault(name, []).append((p, q, u))
    for thing in list(group.objects):
        bpy.data.objects.remove(thing)
    bpy.data.collections.remove(group)
    return {part: {m: tuple(np.concatenate(v) for v in zip(*chunks)) for m, chunks in kinds.items()} for part, kinds in bins.items()}


LAST = [14.6]                 # east of this, a wall that the overview sees from behind


def shade(kinds):
    """What the cut-away roof and walls leave for the sun: only the sides that the overview sees from behind. Backs
    aren't drawn, so the hall is open to the eye and still shaded."""
    out = {}
    for name, (p, q, u) in kinds.items():
        if not (name == "tin" or name.startswith("wall_") or name.startswith("old_")):  # thin bars would only show as stray lines
            continue
        if name == "tin":  # a single sheet: always turned down
            p = p.copy()
            up = np.cross(p[1::3] - p[0::3], p[2::3] - p[0::3])[:, 2] > 0
            p.reshape(-1, 3, 3)[up] = p.reshape(-1, 3, 3)[up][:, ::-1]
        a, b, c = p[0::3], p[1::3], p[2::3]
        way = np.cross(b - a, c - a)
        size = np.linalg.norm(way, axis=1)
        way /= np.maximum(size[:, None], 1e-9)
        middle = (a + b + c) / 3
        high = middle[:, 2] > 7.3
        east, near = middle[:, 0] > LAST[0], middle[:, 1] < 0.2
        keep = ((way[:, 2] < -0.75) & high & ~east) | ((way[:, 0] > 0.6) & east) | ((way[:, 1] > 0.6) & near)
        pick = (keep & (size > 0.1)).repeat(3)  # slivers at the arches would show as white specks
        if pick.any():
            out[name] = (p[pick], q[pick], u[pick])
    return {"palette": tuple(np.concatenate(v) for v in zip(*out.values()))} if out else {}


def solid(name, kinds):
    """One object with a slot for each material, sharing corners that agree."""
    data = bpy.data.meshes.new(name)
    places, normals, uvs = (np.concatenate([v[i] for v in kinds.values()]) for i in range(3))
    stacked = np.round(np.concatenate((places * 2000, normals * 60, uvs * 4000), 1)).astype(np.int64)
    _, first, back = np.unique(stacked, axis=0, return_index=True, return_inverse=True)
    back = back.reshape(-1, 3)
    good = (back[:, 0] != back[:, 1]) & (back[:, 1] != back[:, 2]) & (back[:, 0] != back[:, 2])
    slots = np.concatenate([np.full(len(v[0]) // 3, i) for i, v in enumerate(kinds.values())])[good]
    back = back[good]
    data.vertices.add(len(first)), data.vertices.foreach_set("co", places[first].ravel())
    data.loops.add(back.size), data.loops.foreach_set("vertex_index", back.ravel().astype(np.int32))
    data.polygons.add(len(back)), data.polygons.foreach_set("loop_start", np.arange(0, back.size, 3, dtype=np.int32))
    data.polygons.foreach_set("material_index", slots.astype(np.int32))
    data.update(calc_edges=True)
    layer = data.uv_layers.new(name="st")
    layer.uv.foreach_set("vector", uvs[first][back.ravel()].ravel())
    data.polygons.foreach_set("use_smooth", np.ones(len(back), bool))
    data.normals_split_custom_set(normals[first][back.ravel()].tolist())
    for kind in kinds:
        data.materials.append(bpy.data.materials.get(kind) or stand_in(kind))
    return bpy.data.objects.new(name, data)


def stand_in(kind):
    mat = bpy.data.materials.new(kind)
    mat.use_nodes = True
    return mat


def save(name, parts, folder, extra=()):
    """One USDC file: an empty called `name` with a child for each part."""
    scene = bpy.context.scene
    for other in scene.objects:
        other.select_set(False)
    root = bpy.data.objects.new(name, None)
    scene.collection.objects.link(root)
    made = [root]
    for part, kinds in list(parts.items()):
        if part.endswith("_cut") and part != "walk_cut":
            parts[part[:-4] + "_shade"] = shade(kinds)
    for part, kinds in parts.items():
        if not kinds:
            continue
        thing = solid(part or "main", kinds)
        scene.collection.objects.link(thing)
        thing.parent = root
        made.append(thing)
    for thing in extra:
        scene.collection.objects.link(thing)
        thing.parent = thing.parent or root
        made.append(thing)
    report[name] = sum(len(o.data.polygons) for o in made if o.type == "MESH")
    for thing in made:
        thing.select_set(True)
    bpy.ops.wm.usd_export(
        filepath=str(folder / f"{name}.usdc"), selected_objects_only=True, export_animation=False, export_materials=True,
        generate_preview_surface=False, export_textures_mode="KEEP", convert_orientation=True, export_global_forward_selection="NEGATIVE_Z",
        export_global_up_selection="Y", root_prim_path="/root", export_lights=False, export_cameras=False,
        export_custom_properties=False, convert_world_material=False)
    for thing in made:
        bpy.data.objects.remove(thing)
    bpy.context.view_layer.update()


def picture(path, pixels, linear=False):
    h, w = pixels.shape[:2]
    image = bpy.data.images.new(path.stem, w, h, alpha=pixels.shape[2] == 4 and bool((pixels[..., 3] < 1).any()))
    if linear:
        image.colorspace_settings.name = "Non-Color"
    if pixels.shape[2] == 3:
        pixels = np.concatenate((pixels, np.ones((h, w, 1), np.float32)), 2)
    image.pixels.foreach_set(pixels.astype(np.float32).ravel())
    image.filepath_raw, image.file_format = str(path), "PNG"
    image.save()
    bpy.data.images.remove(image)


def save_games(folder):
    """The arcade's four made-up games."""
    import wing
    for k in range(4):
        image = next(n.image for n in wing.game(k).node_tree.nodes if n.type == "TEX_IMAGE")
        w, h = image.size
        pixels = np.empty(w * h * 4, np.float32)
        image.pixels.foreach_get(pixels)
        picture(folder / f"game_{k}.png", pixels.reshape(h, w, 4))


def save_palette(folder):
    side = GRID * SWATCH
    color, rough, metal = np.zeros((side, side, 3), np.float32), np.full((side, side, 3), 0.5, np.float32), np.zeros((side, side, 3), np.float32)
    for (tone, r, m), cell in palette.items():
        x, y = cell % GRID * SWATCH, side - (cell // GRID + 1) * SWATCH
        here = np.s_[y: y + SWATCH, x: x + SWATCH]
        color[here] = [int(tone[i: i + 2], 16) / 255 for i in (1, 3, 5)]
        rough[here], metal[here] = r, m
    picture(folder / "palette.png", color), picture(folder / "palette_rough.png", rough, True), picture(folder / "palette_metal.png", metal, True)
