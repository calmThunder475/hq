"""Primitives, instancing and a transform stack, in real metres. z is up, the hall runs along y."""
import math
from contextlib import contextmanager

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

_mesh, _props = {}, {}
_stack = [Matrix.Identity(4)]
_home = [None]  # the collection new things go into
HIDE = [False]  # True: seen by light and reflections, not by the camera (the cut-away in the overview)


def start():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _mesh.clear()
    _props.clear()
    _home[0] = bpy.context.scene.collection


def linear(code):
    code = code.lstrip("#")
    rgb = [int(code[i: i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in rgb) + (1,)


@contextmanager
def at(x=0, y=0, z=0, turn=0, scale=1):
    _stack.append(_stack[-1] @ Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(turn), 4, "Z")
                  @ Matrix.Scale(scale, 4))
    try:
        yield
    finally:
        _stack.pop()


@contextmanager
def hidden(on=True):
    before = HIDE[0]
    HIDE[0] = on or before
    try:
        yield
    finally:
        HIDE[0] = before


def here(x=0, y=0, z=0):
    return _stack[-1] @ Vector((x, y, z))


def link(thing):
    _home[0].objects.link(thing)
    if HIDE[0]:
        thing.visible_camera = False
    return thing


def put(data, material=None, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    thing = bpy.data.objects.new(data.name, data)
    turn = Euler([math.radians(v) for v in rot]).to_matrix().to_4x4()
    thing.matrix_world = _stack[-1] @ Matrix.Translation(loc) @ turn @ Matrix.Diagonal((*scale, 1))
    if material:
        if not data.materials:
            data.materials.append(None)
        thing.material_slots[0].link = "OBJECT"
        thing.material_slots[0].material = material
    return link(thing)


def prop(key, build):
    """Builds a piece of furniture once, then places it as an instance on the current spot."""
    if key not in _props:
        group = bpy.data.collections.new(str(key))
        _props[key] = group
        home, stack, hide = _home[0], _stack[:], HIDE[0]
        _home[0], _stack[:], HIDE[0] = group, [Matrix.Identity(4)], False
        build()
        _home[0], _stack[:], HIDE[0] = home, stack, hide
    thing = bpy.data.objects.new(str(key), None)
    thing.instance_type, thing.instance_collection = "COLLECTION", _props[key]
    thing.matrix_world = _stack[-1]
    return link(thing)


def cached(key, build, smooth=40):
    if key not in _mesh:
        data, shape = bpy.data.meshes.new(str(key[0])), bmesh.new()
        build(shape)
        for face in shape.faces:
            face.smooth = bool(smooth)
        shape.to_mesh(data)
        shape.free()
        if smooth:
            data.set_sharp_from_angle(angle=math.radians(smooth))
        _mesh[key] = data
    return _mesh[key]


def box(size, loc, material, rot=(0, 0, 0), bevel=0.004, segments=2):
    """Stands on `loc`, its base centre."""
    size = tuple(round(v, 4) for v in size)
    edge = min(bevel, min(size) * 0.48)

    def build(shape):
        bmesh.ops.create_cube(shape, size=1)
        bmesh.ops.scale(shape, vec=size, verts=shape.verts)
        if edge > 0.0005:
            bmesh.ops.bevel(shape, geom=shape.edges[:], offset=edge, segments=segments, profile=0.5, affect="EDGES")

    return put(cached(("box", size, round(edge, 4), segments), build), material,
               (loc[0], loc[1], loc[2] + size[2] / 2), rot)


def cyl(r, h, loc, material, rot=(0, 0, 0), top=None, sides=28, bevel=0.0):
    top = r if top is None else top

    def build(shape):
        bmesh.ops.create_cone(shape, cap_ends=True, segments=sides, radius1=r, radius2=top, depth=h)
        if bevel:
            rims = [e for e in shape.edges if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-5]
            bmesh.ops.bevel(shape, geom=rims, offset=bevel, segments=3, profile=0.5, affect="EDGES")

    return put(cached(("cyl", r, h, top, sides, bevel), build), material, (loc[0], loc[1], loc[2] + h / 2), rot)


def ball(r, loc, material, scale=(1, 1, 1), rot=(0, 0, 0)):
    data = cached(("ball",), lambda s: bmesh.ops.create_uvsphere(s, u_segments=28, v_segments=18, radius=1), 180)
    return put(data, material, loc, rot, tuple(r * v for v in scale))


def bar(a, b, r, material, sides=8):
    """A round or square bar from a to b (sides=4 is square)."""
    a, b = Vector(a), Vector(b)
    way = b - a
    data = cached(("bar", sides), lambda s: bmesh.ops.create_cone(
        s, cap_ends=True, segments=sides, radius1=1, radius2=1, depth=1))
    thing = put(data, material)
    square = Matrix.Rotation(math.pi / 4, 4, "Z") if sides == 4 else Matrix.Identity(4)
    k = r * (math.sqrt(2) if sides == 4 else 1)
    thing.matrix_world = (_stack[-1] @ Matrix.Translation((a + b) / 2) @ way.to_track_quat("Z", "Y").to_matrix().to_4x4()
                          @ Matrix.Diagonal((k, k, way.length, 1)) @ square)
    return thing


def beam(a, b, w, d, material):
    """An I-beam from a to b: w wide, d deep, standing upright."""
    a, b = Vector(a), Vector(b)
    way = b - a

    def build(shape):
        t = 0.09
        for x, y, sx, sy in ((0, 0.5 - t / 2, 1, t), (0, t / 2 - 0.5, 1, t), (0, 0, 0.12, 1 - 2 * t)):
            made = bmesh.ops.create_cube(shape, size=1)["verts"]
            bmesh.ops.scale(shape, vec=(sx, sy, 1), verts=made)
            bmesh.ops.translate(shape, vec=(x, y, 0), verts=made)

    thing = put(cached(("ibeam",), build, 0), material)
    thing.matrix_world = (_stack[-1] @ Matrix.Translation((a + b) / 2) @ way.to_track_quat("Z", "Y").to_matrix().to_4x4()
                          @ Matrix.Diagonal((w, d, way.length, 1)))
    return thing


def tube(lines, r, material, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1), closed=False):
    data = bpy.data.curves.new("tube", "CURVE")
    data.dimensions, data.bevel_depth, data.bevel_resolution, data.use_fill_caps = "3D", r, 2, True
    for line in lines if isinstance(lines[0][0], (tuple, list, Vector)) else [lines]:
        spline = data.splines.new("POLY")
        spline.points.add(len(line) - 1)
        for point, target in zip(spline.points, line):
            point.co = (*target, 1)
        spline.use_cyclic_u = closed
    return put(data, material, loc, rot, scale)


def mesh(key, verts, faces, material, smooth=40, **where):
    def build(shape):
        made = [shape.verts.new(v) for v in verts]
        for f in faces:
            shape.faces.new([made[i] for i in f])
        bmesh.ops.recalc_face_normals(shape, faces=shape.faces)

    return put(cached(key, build, smooth), material, **where)


def slab(outline, holes, thick, material, loc=(0, 0, 0), rot=(0, 0, 0)):
    """A flat plate with holes in it, `thick` deep and centred: walls with windows, stair sides."""
    data = bpy.data.curves.new("slab", "CURVE")
    data.dimensions, data.fill_mode, data.extrude = "2D", "BOTH", thick / 2
    for line in [outline, *holes]:
        spline = data.splines.new("POLY")
        spline.points.add(len(line) - 1)
        for point, target in zip(spline.points, line):
            point.co = (target[0], target[1], 0, 1)
        spline.use_cyclic_u = True
    return put(data, material, loc, rot)


def fused(key, parts, voxel=0.012, smooth=6, step=0.45):
    """One soft skin over many blobs, as if modelled in clay. A part is (a, b, r1, r2) or (centre, (rx, ry, rz), rot)."""
    if key in _mesh:
        return _mesh[key]
    shape = bmesh.new()
    for part in parts:
        if len(part) == 4:
            a, b, r1, r2 = Vector(part[0]), Vector(part[1]), part[2], part[3]
            n = max(int((b - a).length / (min(r1, r2) * step)), 1)
            for i in range(n + 1):
                t = i / n
                move = Matrix.Translation(a.lerp(b, t)) @ Matrix.Scale(r1 + (r2 - r1) * t, 4)
                bmesh.ops.create_icosphere(shape, subdivisions=2, radius=1, matrix=move)
        else:
            turn = Euler([math.radians(v) for v in part[2]]).to_matrix().to_4x4()
            move = Matrix.Translation(part[0]) @ turn @ Matrix.Diagonal((*part[1], 1))
            bmesh.ops.create_icosphere(shape, subdivisions=3, radius=1, matrix=move)
    raw = bpy.data.meshes.new("raw")
    shape.to_mesh(raw)
    shape.free()
    thing = bpy.data.objects.new("raw", raw)
    if "scratch" not in bpy.data.scenes:  # its own small scene, so the hall isn't re-evaluated each time
        bpy.data.scenes.new("scratch")
    layer = bpy.data.scenes["scratch"].view_layers[0]
    bpy.data.scenes["scratch"].collection.objects.link(thing)
    join = thing.modifiers.new("join", "REMESH")
    join.mode, join.voxel_size, join.use_smooth_shade = "VOXEL", voxel, True
    if smooth:
        soft = thing.modifiers.new("soft", "SMOOTH")
        soft.factor, soft.iterations = 0.5, smooth
    layer.update()
    done = bpy.data.meshes.new_from_object(thing.evaluated_get(layer.depsgraph))
    bpy.data.objects.remove(thing)
    done.materials.clear()
    _mesh[key] = done
    return done


def lamp(kind, loc, power, color, size=0.1, angle=120, aim=(0, 0, -1), spread=(1, 1)):
    data = bpy.data.lights.new(kind, kind)
    data.energy, data.color = power, linear(color)[:3]
    if kind == "AREA":
        data.shape, data.size, data.size_y = "RECTANGLE", *spread
    else:
        data.shadow_soft_size = size
    if kind == "SPOT":
        data.spot_size, data.spot_blend = math.radians(angle), 0.8
    thing = bpy.data.objects.new(kind, data)
    thing.matrix_world = Matrix.Translation(here(*loc)) @ Vector(aim).to_track_quat("-Z", "Y").to_matrix().to_4x4()
    _home[0].objects.link(thing)
    thing.visible_camera = False
    return thing
