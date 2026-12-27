"""All 32 roles, each as a human and as a toolbot, on four long steps.
Blender -b --factory-startup -P Art/blender/warehouse/lineup.py -- out.png [width] [samples] [first] [count]
Also writes out.json: where each label goes, for `overlay.swift lineup`."""
import json
import math
import sys
from pathlib import Path

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
import base  # noqa: E402
import paint  # noqa: E402
import team  # noqa: E402
from base import at, box, lamp  # noqa: E402

args = sys.argv[sys.argv.index("--") + 1:]
out, wide, samples = args[0], int(args[1]) if len(args) > 1 else 1200, int(args[2]) if len(args) > 2 else 32
roles = list(team.TEAM)
if len(args) > 4:
    roles = roles[int(args[3]): int(args[3]) + int(args[4])]
base.start()
paint.start("a")
ACROSS, PAIR, STEP = min(8, len(roles)), 1.72, 2.62
rows = math.ceil(len(roles) / ACROSS)
long, high = PAIR * ACROSS + 0.3, STEP * rows
wall, stone = paint.plain("#D9D5CB", 0.95), paint.plain("#BDB8AC", 0.85)
box((long + 30, 0.2, high + 30), (0, 1.3, -12), wall, bevel=0)
spots = []
for i, role in enumerate(roles):
    x, z = (i % ACROSS - (ACROSS - 1) / 2) * PAIR, (rows - 1 - i // ACROSS) * STEP
    with at(x - 0.4, 0, z, 176):
        team.human(role)
    with at(x + 0.4, 0, z, 192):
        team.bot(role)
    spots.append({"name": team.TEAM[role][0], "default": team.TEAM[role][2], "spots": [(x, -0.62, z), (x - 0.4, -0.62, z), (x + 0.4, -0.62, z)]})
for r in range(rows):
    box((long + 1, 1.9, 0.42), (0, 0.33, r * STEP - 0.42), stone, bevel=0.012)
scene = bpy.context.scene
world = scene.world = bpy.data.worlds.new("sky")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = base.linear("#E9EEF2")
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.75
lamp("AREA", (-7, -11, high + 5), 2600, "#FFF3E0", aim=(0.45, 0.8, -0.5), spread=(5, 5))
lamp("AREA", (9, -12, high / 2), 700, "#E4EDF7", aim=(-0.6, 0.8, 0), spread=(6, 6))
view = bpy.data.cameras.new("view")
view.type, view.ortho_scale, view.clip_end = "ORTHO", long, 200
camera = bpy.data.objects.new("view", view)
scene.collection.objects.link(camera)
scene.camera = camera
middle = Vector((0, 0, high / 2 - 0.52))
camera.location = middle + Vector((0, -30, 4.2))  # a little from above, as in the hall
camera.rotation_euler = (middle - camera.location).to_track_quat("-Z", "Y").to_euler()
scene.render.resolution_x, scene.render.resolution_y = wide, int(wide * (high + 0.05) / long)
scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"
prefs.get_devices()
for device in prefs.devices:
    device.use = device.type == "METAL"
c = scene.cycles
c.device, c.samples, c.use_adaptive_sampling, c.adaptive_threshold, c.use_denoising = "GPU", samples, True, 0.015, True
c.transparent_max_bounces, c.caustics_reflective, c.caustics_refractive = 24, False, False
scene.view_settings.view_transform, scene.view_settings.look = "AgX", "AgX - Medium High Contrast"
scene.view_settings.exposure = 0.35
scene.render.filepath = str(Path(out).resolve())
bpy.context.view_layer.update()


def seen(p):
    v = world_to_camera_view(scene, camera, Vector(p))
    return [round(v.x, 4), round(1 - v.y, 4)]


Path(out).with_suffix(".json").write_text(json.dumps([{**s, "spots": [seen(p) for p in s["spots"]]} for s in spots]))
bpy.ops.render.render(write_still=True)
print("DONE", out)
