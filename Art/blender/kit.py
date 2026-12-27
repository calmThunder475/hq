"""HQ's modelling kit: primitives with cached meshes, a transform stack, materials and three style directions."""
import math
from contextlib import contextmanager

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

# The palette. Department glows avoid lamp amber and brick red, which mean "waiting for you" and "stuck".
C = {
    "floor": "#38435C", "floor_line": "#4A5774", "brick": "#B4634A", "mortar": "#8C5242", "steel": "#3C4656",
    "steel_light": "#7C8798", "corrugated": "#46566B", "wood": "#C48748", "wood_dark": "#8A5730", "deck": "#94643C",
    "cream": "#F0E2CB", "orange": "#DE7A35", "ink": "#1B202C", "white": "#F4EFE6", "leaf": "#4F9456",
    "leaf_dark": "#2F6B43", "pot": "#E9DCC6", "leather": "#8B4A2C", "rug": "#D9A066", "skin1": "#F2C6A0",
    "skin2": "#C98B62", "skin3": "#8A5638", "skin4": "#5E3A28", "denim": "#3E5475", "trouser": "#343B4C",
    "lamp": "#FFB65C", "amber": "#FFAE2E", "red": "#F0523E", "ok": "#6FD08A", "glass": "#A9C8E0",
    "yellow": "#E9B63B", "container": "#C8552F",
}
DEPT = {
    "Leadership": "#FFE2B0", "Product": "#6BD66E", "Design": "#A98BFF", "Engineering": "#46A6FF", "Data": "#2FD6C3",
    "Business": "#C4E04B", "Marketing & sales": "#FF62AE", "People & admin": "#BFDFFF",
}
SHIRT = {
    "Leadership": "#F0E2CB", "Product": "#4FA257", "Design": "#8468D8", "Engineering": "#3478C4", "Data": "#209C90",
    "Business": "#97AD35", "Marketing & sales": "#D9478C", "People & admin": "#84A8CE",
}


# What each direction changes in the palette. A keeps the base: honey wood, orange desks, candy-bright tops.
BASE, BASE_SHIRT = dict(C), dict(SHIRT)
OWN = {
    "a": {"plank1": "#D69A55", "plank2": "#DEA461", "plank3": "#CC8F4B", "floor": "#3D4C6E", "orange": "#EF8238"},
    "b": {
        "plank1": "#7E5232", "plank2": "#8B5C39", "plank3": "#70472A", "floor": "#262E3E", "floor_line": "#323C50",
        "brick": "#8F4B39", "mortar": "#5E4139", "wood": "#8A5A36", "wood_dark": "#523420", "deck": "#6A4529",
        "corrugated": "#333E4E", "rib": "#3B4759", "orange": "#B9602E", "container": "#96402A", "yellow": "#C2932F",
        "cream": "#DDCDB2", "trouser": "#2B3040", "rug": "#9A6B43", "steel_light": "#8A93A0",
    },
    "c": {
        "plank1": "#E8C594", "plank2": "#F0D0A2", "plank3": "#DFB984", "floor": "#5A6B8C", "floor_line": "#6D7FA2",
        "brick": "#D58A6C", "mortar": "#E3A78B", "wood": "#E9C595", "wood_dark": "#B98A5A", "deck": "#D9B07C",
        "corrugated": "#7286A6", "rib": "#7F94B6", "steel": "#56657F", "orange": "#F59A57", "container": "#E9704A",
        "leaf": "#6DB56F", "leaf_dark": "#4A9162", "cream": "#FFF3DF", "yellow": "#F5CB55", "trouser": "#4B5876",
    },
}


def dress(key):
    """Sets the palette for one direction; B's tops are washed workwear, C's are paler."""
    C.clear()
    C.update(BASE, rib="#50617A", **{k: v for k, v in OWN[key].items() if k != "rib"})
    C["rib"] = OWN[key].get("rib", "#50617A")
    toward, share = {"a": ("#FFFFFF", 0.0), "b": ("#4A4B52", 0.34), "c": ("#FFF3DF", 0.24)}[key]
    for name, code in BASE_SHIRT.items():
        pair = [[int(v[i: i + 2], 16) for i in (1, 3, 5)] for v in (code, toward)]
        SHIRT[name] = "#" + "".join(f"{round(p + (q - p) * share):02X}" for p, q in zip(*pair))


class Style:
    """What differs between the three directions; the garage itself is the same."""

    def __init__(self, key):
        self.key = key
        self.faceted = key == "c"
        self.bevel = {"a": 2.0, "b": 0.9, "c": 0.55}[key]
        self.segments = {"a": 4, "b": 2, "c": 1}[key]
        self.round = {"a": 40, "b": 32, "c": 6}[key]
        self.detail = key == "b"
        self.rough = {"a": 0.5, "b": 0.62, "c": 0.85}[key]
        # people: head size, body height and width
        self.head = {"a": 1.16, "b": 0.6, "c": 0.86}[key]
        self.tall = {"a": 0.86, "b": 1.36, "c": 1.04}[key]
        self.wide = {"a": 1.06, "b": 0.8, "c": 1.0}[key]


S = Style("a")
TOWARD = [30]  # the camera's angle, which signs turn to
LAMPS = [1.0]  # how hard the lamps work; render.py turns them up at night
_mesh, _mat = {}, {}
_stack = [Matrix.Identity(4)]


def start(key):
    global S
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _mesh.clear()
    _mat.clear()
    S = Style(key)
    dress(key)
    return S


def style():
    return S


def linear(code):
    code = code.lstrip("#")
    rgb = [int(code[i: i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in rgb) + (1,)


def mat(color, glow=0.0, rough=None, metal=0.0, glass=0.0, pattern=None):
    color = C.get(color, color)
    key = (color, glow, rough, metal, glass, pattern)
    if key in _mat:
        return _mat[key]
    material = bpy.data.materials.new(f"m{len(_mat)}")
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    shader = nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = linear(color)
    shader.inputs["Roughness"].default_value = S.rough if rough is None else rough
    shader.inputs["Metallic"].default_value = metal
    if glow:
        shader.inputs["Emission Color"].default_value = linear(color)
        shader.inputs["Emission Strength"].default_value = glow
    if glass:
        shader.inputs["Alpha"].default_value = 1 - glass
    if pattern == "brick":
        where, bricks = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeTexBrick")
        turn = nodes.new("ShaderNodeMapping")
        turn.inputs["Rotation"].default_value = (math.radians(90), 0, 0)
        bricks.inputs["Scale"].default_value = 1.0
        bricks.inputs["Brick Width"].default_value = 0.62 if not S.detail else 0.42
        bricks.inputs["Row Height"].default_value = 0.26 if not S.detail else 0.17
        bricks.inputs["Mortar Size"].default_value = 0.018
        bricks.inputs["Color1"].default_value = linear(color)
        bricks.inputs["Color2"].default_value = tuple(v * 0.72 for v in linear(color)[:3]) + (1,)
        bricks.inputs["Mortar"].default_value = linear(C["mortar"])
        links.new(where.outputs["Object"], turn.inputs["Vector"])
        links.new(turn.outputs["Vector"], bricks.inputs["Vector"])
        links.new(bricks.outputs["Color"], shader.inputs["Base Color"])
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.35
        bump.invert = True
        links.new(bricks.outputs["Fac"], bump.inputs["Height"])
        links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    if pattern == "concrete":
        noise, ramp = nodes.new("ShaderNodeTexNoise"), nodes.new("ShaderNodeMapRange")
        noise.inputs["Scale"].default_value = 0.35
        noise.inputs["Detail"].default_value = 8 if S.detail else 2
        ramp.inputs["To Min"].default_value, ramp.inputs["To Max"].default_value = (
            {"a": (0.35, 0.6), "b": (0.08, 0.34), "c": (0.85, 0.95)}[S.key])
        links.new(noise.outputs["Fac"], ramp.inputs["Value"])
        links.new(ramp.outputs["Result"], shader.inputs["Roughness"])
    _mat[key] = material
    return material


@contextmanager
def at(x=0, y=0, z=0, turn=0, scale=1):
    """Everything placed inside is relative to this spot; `turn` is degrees about the vertical."""
    _stack.append(
        _stack[-1] @ Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(turn), 4, "Z")
        @ Matrix.Scale(scale, 4))
    try:
        yield
    finally:
        _stack.pop()


def facing(turn):
    """The turn that undoes this spot's own, so signs always face the camera."""
    return turn - math.degrees(_stack[-1].to_euler().z)


def here(x=0, y=0, z=0):
    return _stack[-1] @ Vector((x, y, z))


def put(data, material, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    thing = bpy.data.objects.new(data.name, data)
    bpy.context.scene.collection.objects.link(thing)
    turn = Euler([math.radians(v) for v in rot]).to_matrix().to_4x4()
    thing.matrix_world = _stack[-1] @ Matrix.Translation(loc) @ turn @ Matrix.Diagonal((*scale, 1))
    if not data.materials:
        data.materials.append(None)
    thing.material_slots[0].link = "OBJECT"
    thing.material_slots[0].material = material
    return thing


def _cached(key, build, smooth=True):
    if key not in _mesh:
        data, shape = bpy.data.meshes.new(str(key[0])), bmesh.new()
        build(shape)
        for face in shape.faces:
            face.smooth = smooth and not S.faceted
        shape.to_mesh(data)
        shape.free()
        if smooth and not S.faceted:
            data.set_sharp_from_angle(angle=math.radians(50))
        _mesh[key] = data
    return _mesh[key]


def box(size, loc, material, rot=(0, 0, 0), bevel=0.03):
    """A box standing on `loc` (its base centre), softened by the direction's bevel."""
    size = tuple(round(v, 3) for v in size)
    edge = round(min(bevel * S.bevel, min(size) * 0.45), 4)

    def build(shape):
        bmesh.ops.create_cube(shape, size=1)
        bmesh.ops.scale(shape, vec=size, verts=shape.verts)
        if edge > 0.001:
            bmesh.ops.bevel(
                shape, geom=shape.edges[:], offset=edge, segments=S.segments, profile=0.5, affect="EDGES")

    return put(_cached(("box", size, edge), build), material, (loc[0], loc[1], loc[2] + size[2] / 2), rot)


def cyl(r, h, loc, material, rot=(0, 0, 0), top=None, sides=None, bevel=0.0):
    top = r if top is None else top
    sides = sides or S.round

    def build(shape):
        bmesh.ops.create_cone(shape, cap_ends=True, segments=sides, radius1=r, radius2=top, depth=h)
        if bevel:
            rims = [e for e in shape.edges if abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-5]
            bmesh.ops.bevel(shape, geom=rims, offset=bevel, segments=S.segments, profile=0.5, affect="EDGES")

    return put(
        _cached(("cyl", r, h, top, sides, bevel), build), material, (loc[0], loc[1], loc[2] + h / 2), rot)


def ball(r, loc, material, scale=(1, 1, 1), rot=(0, 0, 0)):
    def build(shape):
        if S.faceted:
            bmesh.ops.create_icosphere(shape, subdivisions=2, radius=1)
        else:
            bmesh.ops.create_uvsphere(shape, u_segments=32, v_segments=20, radius=1)

    return put(_cached(("ball",), build), material, loc, rot, tuple(r * v for v in scale))


def limb(a, b, r, material, r2=None):
    """A capsule from joint `a` to joint `b`."""
    a, b, r2 = Vector(a), Vector(b), r if r2 is None else r2
    way = b - a
    length = max(way.length, 0.001)

    def build(shape):
        bmesh.ops.create_cone(
            shape, cap_ends=True, segments=6 if S.faceted else 20, radius1=1, radius2=round(r2 / r, 2), depth=1)

    thing = put(_cached(("limb", round(r2 / r, 2)), build), material)
    thing.matrix_world = (
        _stack[-1] @ Matrix.Translation((a + b) / 2) @ way.to_track_quat("Z", "Y").to_matrix().to_4x4()
        @ Matrix.Diagonal((r, r, length, 1)))
    ball(r, a, material)
    ball(r2, b, material)


def tube(points, r, material, closed=False, rot=(0, 0, 0), loc=(0, 0, 0), scale=1):
    """A bent tube through `points`: neon, cables, chair frames."""
    data = bpy.data.curves.new("tube", "CURVE")
    data.dimensions = "3D"
    data.bevel_depth = r / scale
    data.bevel_resolution = 1 if S.faceted else 3
    data.use_fill_caps = True
    for line in points if isinstance(points[0][0], (tuple, list)) else [points]:
        spline = data.splines.new("POLY")
        spline.points.add(len(line) - 1)
        for point, target in zip(spline.points, line):
            point.co = (*target, 1)
        spline.use_cyclic_u = closed
    return put(data, material, loc, rot, (scale,) * 3)


def ring(r, thick, loc, material, a0=0, a1=360, rot=(0, 0, 0)):
    full = a1 - a0 >= 360
    steps = max(int((a1 - a0) / 5), 6)
    line = [
        (r * math.cos(math.radians(a0 + (a1 - a0) * i / steps)), r * math.sin(math.radians(a0 + (a1 - a0) * i / steps)), 0)
        for i in range(steps + (0 if full else 1))]
    return tube(line, thick, material, closed=full, loc=loc, rot=rot)


def spot(loc, power, color="lamp", size=0.35, angle=95, aim=(0, 0, -1)):
    data = bpy.data.lights.new("spot", "SPOT")
    data.energy, data.color, data.shadow_soft_size = power * LAMPS[0], linear(C.get(color, color))[:3], size
    data.spot_size, data.spot_blend = math.radians(angle), 0.9
    thing = bpy.data.objects.new("spot", data)
    bpy.context.scene.collection.objects.link(thing)
    thing.matrix_world = Matrix.Translation(here(*loc)) @ Vector(aim).to_track_quat("-Z", "Y").to_matrix().to_4x4()


def area(loc, size, power, color, aim=(0, 0, -1)):
    data = bpy.data.lights.new("area", "AREA")
    data.shape, data.size, data.size_y = "RECTANGLE", size[0], size[1]
    data.energy, data.color = power, linear(C.get(color, color))[:3]
    thing = bpy.data.objects.new("area", data)
    bpy.context.scene.collection.objects.link(thing)
    thing.matrix_world = Matrix.Translation(here(*loc)) @ Vector(aim).to_track_quat("-Z", "Y").to_matrix().to_4x4()
