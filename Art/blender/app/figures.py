"""People for the app: a body for each outfit that bends at its joints, and heads and hair that go on top. The app sets the
joints from the same poses as the approved pictures, and the colours from each employee's look.

Materials: skin, top, leg, shoe, sole, tee, collar, hair, ink, lips. Joint names: see BONES."""
import json
import math

import bpy
import numpy as np
from mathutils import Vector

import base
import gather
import paint
import people

# A standing pose with everything apart, so that nothing melts together.
REST = dict(hip=(0, 0, 0.95), chest=(0, 0, 1.30), head=(0, 0.03, 1.62), look=0,
            legs=[((-0.12, 0.0, 0.5), (-0.13, 0.0, 0.09)), ((0.12, 0.0, 0.5), (0.13, 0.0, 0.09))],
            arms=[((-0.372, 0, 1.225), (-0.545, 0, 1.03)), ((0.372, 0, 1.225), (0.545, 0, 1.03))])
OUTFITS = {"shirt": "shirt", "knit": "knit", "jacket": "jacket", "tee": None}
CUTS = ("short", "quiff", "bob", "long", "bun", "curly")
SOFT = 0.045   # metres over which one bone hands over to the next
KEEP = {"shirt": 0.55, "legs": 0.4, "hands": 0.4, "head": 0.35, "hair": 0.35, "tee": 0.3}  # the share of triangles that stays


def joints():
    hip, chest, head = (Vector(REST[k]) for k in ("hip", "chest", "head"))
    out = {"hip": (hip, None), "chest": (chest, "hip"), "head": (head, "chest")}
    for side, s, (elbow, hand), (knee, ankle) in (("left", -1, *(REST[k][0] for k in ("arms", "legs"))), ("right", 1, *(REST[k][1] for k in ("arms", "legs")))):
        out[f"{side}_upper"] = (chest + Vector((s * 0.172, 0, 0.11)), "chest")
        out[f"{side}_fore"] = (Vector(elbow), f"{side}_upper")
        out[f"{side}_hand"] = (Vector(hand), f"{side}_fore")
        out[f"{side}_thigh"] = (hip + Vector((s * 0.082, 0, -0.04)), "hip")
        out[f"{side}_shin"] = (Vector(knee), f"{side}_thigh")
        out[f"{side}_foot"] = (Vector(ankle), f"{side}_shin")
    return out


BONES = joints()
NAMES = list(BONES)


def smooth(x):
    t = np.clip(x, 0, 1)
    return t * t * (3 - 2 * t)


def apart(p, a, b):
    """How far each corner is from the line between two joints."""
    t = np.clip(((p - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1)
    return np.linalg.norm(p - a - t[:, None] * (b - a), axis=1)


def weights(kind, p):
    """How much each bone moves each corner: a chain hands over at its joints, softly."""
    w = np.zeros((len(p), len(NAMES)), np.float32)

    def chain(names, share):
        left = share.copy()
        for upper, lower in zip(names, names[1:]):
            a, j = np.array(BONES[upper][0]), np.array(BONES[lower][0])
            way = (j - a) / np.linalg.norm(j - a)
            past = smooth(((p - j) @ way) / (2 * SOFT) + 0.5)
            w[:, NAMES.index(upper)] += left * (1 - past)
            left = left * past
        w[:, NAMES.index(names[-1])] += left

    up = smooth((p[:, 2] - 1.0) / 0.24)
    if kind in ("legs", "shoe"):
        hip = smooth((p[:, 2] - 0.86) / 0.10)
        right = smooth(p[:, 0] / 0.05 + 0.5)
        w[:, NAMES.index("hip")] += hip
        for side, s in (("left", 1 - right), ("right", right)):
            if kind == "shoe":
                w[:, NAMES.index(f"{side}_foot")] += s
            else:
                chain([f"{side}_thigh", f"{side}_shin", f"{side}_foot"], s * (1 - hip))
        if kind == "shoe":
            w[:, NAMES.index("hip")] = 0
        return w
    arm = np.zeros(len(p), np.float32)
    for side, s in (("left", -1), ("right", 1)):
        a, e = np.array(BONES[f"{side}_upper"][0]), np.array(BONES[f"{side}_fore"][0])
        way = (e - a) / np.linalg.norm(e - a)
        h = np.array(BONES[f"{side}_hand"][0])
        far = np.minimum(apart(p, a, e), apart(p, e, h))
        out = smooth(((p - a) @ way + 0.02) / 0.09) * smooth((0.098 - far) / 0.032) * (p[:, 0] * s > 0.1)
        if kind == "hands":
            out = (p[:, 0] * s > 0.3).astype(np.float32)
        chain([f"{side}_upper", f"{side}_fore", f"{side}_hand"], out)
        arm += out
    body = 1 - arm
    w[:, NAMES.index("chest")] += body * up
    w[:, NAMES.index("hip")] += body * (1 - up)
    return w


def rig(name):
    data = bpy.data.armatures.new(name)
    thing = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(thing)
    bpy.context.view_layer.objects.active = thing
    bpy.ops.object.mode_set(mode="EDIT")
    for bone, (spot, parent) in BONES.items():
        made = data.edit_bones.new(bone)
        made.head, made.tail = spot, spot + Vector((0, 0.1, 0))  # all point the same way: no turn at rest
        if parent:
            made.parent = data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return thing


TONES = {"#EFEBE1": "collar", "#E9E4D8": "tee", "#E9E6DF": "sole", "#101010": "top", "#202020": "leg", "#303030": "skin", "#404040": "hair",
         "#2A2422": "ink", "#9A5A4C": "lips", "#26262A": "shoe"}


def collect(build):
    """The meshes that `build` puts down, in place: [(mesh name, material name, corners, faces)]."""
    group = bpy.data.collections.new("figure")
    bpy.context.scene.collection.children.link(group)
    home, base._home[0] = base._home[0], group
    build()
    base._home[0] = home
    bpy.context.view_layer.update()
    names, out = gather.known(), []
    for one in bpy.context.evaluated_depsgraph_get().object_instances:
        thing = one.object
        owner = one.parent.original if one.is_instance else thing.original
        if owner.name not in group.objects or thing.type not in ("MESH", "CURVE"):
            continue
        kind = thing.data.name.split(".")[0]
        slot = next(s.material for s in thing.material_slots if s.material)
        data = bpy.data.meshes.new_from_object(thing)
        if KEEP.get(MESHES.get(kind, kind)):
            data = gather.thinned(data, KEEP[MESHES.get(kind, kind)])
        data.calc_loop_triangles()
        move = one.matrix_world.copy()
        out.append((MESHES.get(kind, kind), TONES[names[slot.name][1].upper()], np.array([move @ v.co for v in data.vertices], np.float32),
                    np.array([t.vertices for t in data.loop_triangles], np.int32)))
    for thing in list(group.objects):
        bpy.data.objects.remove(thing)
    bpy.data.collections.remove(group)
    return out


MESHES = {}


def naming():
    """`fused` meshes get the name of what they are."""
    make = base.fused

    def named(key, *a, **k):
        done = make(key, *a, **k)
        done.name = key[0]
        return done
    people.fused = named


def shape(name, found, bend):
    order = list(dict.fromkeys(m for _, m, _, _ in found))
    data = bpy.data.meshes.new(name)
    verts, faces, slots, w, n = [], [], [], [], 0
    for kind, mat, p, f in found:
        verts.append(p), faces.append(f + n), slots.append(np.full(len(f), order.index(mat)))
        if bend:
            w.append(weights("shoe" if mat in ("shoe", "sole") else "legs" if mat == "leg" else "hands" if kind == "hands" else "shirt", p))
        n += len(p)
    data.from_pydata(np.concatenate(verts).tolist(), [], np.concatenate(faces).tolist())
    data.polygons.foreach_set("material_index", np.concatenate(slots).astype(np.int32))
    data.polygons.foreach_set("use_smooth", np.ones(len(data.polygons), bool))
    data.uv_layers.new(name="st")
    for mat in order:
        data.materials.append(bpy.data.materials.get(mat) or gather.stand_in(mat))
    thing = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(thing)
    if bend:
        w = np.concatenate(w)
        w /= w.sum(1, keepdims=True)
        for i, bone in enumerate(NAMES):
            group = thing.vertex_groups.new(name=bone)
            for v in np.nonzero(w[:, i] > 0.004)[0]:
                group.add([int(v)], float(w[v, i]), "REPLACE")
    return thing


def write(name, things, folder):
    for other in bpy.context.scene.objects:
        other.select_set(False)
    for thing in things:
        thing.select_set(True)
    gather.report[name] = sum(len(t.data.polygons) for t in things if t.type == "MESH")
    bpy.ops.wm.usd_export(
        filepath=str(folder / f"{name}.usdc"), selected_objects_only=True, export_animation=False, export_materials=True,
        generate_preview_surface=False, export_textures_mode="KEEP", convert_orientation=True, export_global_forward_selection="NEGATIVE_Z",
        export_global_up_selection="Y", root_prim_path="/root", export_lights=False, export_cameras=False, export_armatures=True, only_deform_bones=False,
        export_custom_properties=False, convert_world_material=False)
    for thing in things:
        bpy.data.objects.remove(thing)


def make(folder):
    naming()
    people.POSE["rest"] = REST
    people.SKIN, people.HAIR, people.LEG = ["#303030"], ["#404040"], ["#202020"]
    head = people._head
    people._head = lambda *a: None
    for outfit, wear in OUTFITS.items():
        found = collect(lambda: people.person("rest", 0, 0, "short", "#101010", 1, wear=wear))
        body, bones = shape("body", found, True), rig(f"figure_{outfit}")
        body.parent = bones
        body.modifiers.new("bones", "ARMATURE").object = bones
        write(f"figure_{outfit}", [bones, body], folder)
    skin, hair = paint.plain("#303030"), paint.plain("#404040")
    for cut in CUTS:
        found = collect(lambda: head(skin, hair, cut))
        write(f"head_{cut}", [shape(f"head_{cut}", found, False)], folder)
    poses = {k: {j: v for j, v in p.items()} for k, p in people.POSE.items()}
    (folder / "poses.json").write_text(json.dumps(poses, indent=1, sort_keys=True) + "\n")
