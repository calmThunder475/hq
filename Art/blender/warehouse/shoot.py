"""Renders one picture of the warehouse.
Blender -b --factory-startup -P Art/blender/warehouse/shoot.py -- <level1..level5|together|both|best|raw|golden|a|b|c> <overview|walk|close|bay|door|garage|noses|play|arcade|gym> <day|night> out.png [width] [samples]
Also writes out.json: where the badges and marks of the overlay go."""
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
import both  # noqa: E402
import hall  # noqa: E402
import hive  # noqa: E402
import paint  # noqa: E402
import together  # noqa: E402
import wing  # noqa: E402
import wingplan  # noqa: E402

args = sys.argv[sys.argv.index("--") + 1:]
key, shot, time, out = args[:4]
wide, samples = int(args[4]) if len(args) > 4 else 1200, int(args[5]) if len(args) > 5 else 64
night = time == "night"

base.start()
level = int(key[5:]) if key.startswith("level") else 0  # round 6: owner change 15, the wing and an office level
key = "together" if level else key
laid = key == "together"  # round 4: owner change 11's layout
mixed = laid or key == "both"  # the hall for humans and toolbots, round 3
own = key in ("together", "both", "best", "raw", "golden")  # HQ's own hall; a, b and c are the first round, nearer the photos
key = {"together": "a", "both": "a", "best": "a", "raw": "b", "golden": "c"}.get(key, key)
paint.start(key)
if level:
    wing.build(shot == "overview", night, level)
else:
    (together if laid else both if mixed else hive if own else hall).build(shot == "overview", night)
MIDDLE = (hive.MID, hive.LONG / 2) if own else (0, hall.LONG / 2)
SPREAD, LOW, HIGH = ((26, 36), 6.9, 8.3) if own else ((13, 46), 7.5, 9.2)
MORE = 1.0  # a larger hall needs as much more light
if laid:
    SPREAD, MORE = (hive.WIDE - 4, hive.LONG - 5), hive.WIDE * hive.LONG / (30.2 * 40.8)

if level:
    MIDDLE = ((hive.WEST + wingplan.EAST) / 2, hive.LONG / 2)
    SPREAD, MORE = (wingplan.EAST - hive.WEST - 4, hive.LONG - 5), (wingplan.EAST - hive.WEST) * hive.LONG / (30.2 * 40.8)

scene = bpy.context.scene
world = scene.world = bpy.data.worlds.new("sky")
world.use_nodes = True
nodes, links = world.node_tree.nodes, world.node_tree.links
sky = nodes["Background"]
# Light: sky colour and strength, sun colour, strength, direction (the way it travels) and softness, exposure
SKY, POWER, SUN, HEAT, WAY, SOFT, OPEN, SEEN = {
    "a": ("#D3E2F2", 5.2, "#FFF1DC", 15.0, (-0.15, -0.42, -1.0), 0.8, 0.45, "#EEF3F6"),
    "b": ("#CFDCE8", 7.5, "#F2F1EA", 11.0, (-0.2, -0.3, -1.0), 4.0, 0.75, "#E6EBEE"),
    "c": ("#C3CDE2", 4.2, "#FFAE62", 105.0, (0.52, -0.80, -0.33), 0.7, 0.85, "#FFE1B8"),
}[key]
if own and not night:  # the sun comes over the far wall, through the glass of each tooth
    WAY = {"a": (0.40, -0.72, -0.86), "b": (0.3, -0.6, -1.0), "c": (0.80, -0.62, -0.44)}[key]
    SEEN = {"a": "#CFE0EC", "b": "#DDE3E6", "c": "#FFDDAE"}[key]
    OPEN, HEAT = {"a": (0.0, 10.5), "b": (0.25, 10.0), "c": (0.45, 70.0)}[key]
if mixed:
    OPEN = -0.15
if night:
    SKY, POWER, SUN, HEAT, WAY, SOFT, OPEN, SEEN = "#25406E", 0.7, "#8FA8D8", 0.8, (0.3, -0.4, -1.0), 2.0, 0.8, "#16294D"
plain, pick, ray = nodes.new("ShaderNodeBackground"), nodes.new("ShaderNodeMixShader"), nodes.new("ShaderNodeLightPath")
plain.inputs["Color"].default_value = base.linear(SEEN)
plain.inputs["Strength"].default_value = 0.9 if night else 1.25 if own else 2.0
links.new(ray.outputs["Is Camera Ray"], pick.inputs[0])
links.new(sky.outputs[0], pick.inputs[1])
links.new(plain.outputs[0], pick.inputs[2])
links.new(pick.outputs[0], nodes["World Output"].inputs["Surface"])
sky.inputs["Color"].default_value = base.linear(SKY)
sky.inputs["Strength"].default_value = POWER

data = bpy.data.lights.new("sun", "SUN")
data.energy, data.color, data.angle = HEAT, base.linear(SUN)[:3], math.radians(SOFT)
sun = bpy.data.objects.new("sun", data)
scene.collection.objects.link(sun)
sun.matrix_world = Vector(WAY).to_track_quat("-Z", "Y").to_matrix().to_4x4()
if not night:  # sky light that the skylight would bounce around the roof
    base.lamp("AREA", (*MIDDLE, HIGH), {"a": 900, "b": 900, "c": 260}[key] * MORE, {"a": "#F3F3EF", "b": "#E8EDF1", "c": "#EFE0D0"}[key], spread=SPREAD)
else:
    base.lamp("AREA", (*MIDDLE, HIGH), 130 * MORE, "#5F7FB8", spread=SPREAD)
# What the floor would bounce up to the roof
base.lamp("AREA", (*MIDDLE, LOW), (110 if night else {"a": 1100, "b": 700, "c": 380}[key]) * MORE,
          "#FFC58F" if night else {"a": "#F6F1E8", "b": "#E8EDF1", "c": "#F2D2AE"}[key], aim=(0, 0, 1), spread=SPREAD)
if own and night:
    OPEN = 1.1
air = {"a": 0.0006, "b": 0.0, "c": 0.003}[key] if shot == "walk" and not night else 0
if air:  # a little dust in the air, which the sun shows
    haze = bpy.data.materials.new("air")
    haze.use_nodes = True
    haze.node_tree.nodes.clear()
    fog, end = haze.node_tree.nodes.new("ShaderNodeVolumeScatter"), haze.node_tree.nodes.new("ShaderNodeOutputMaterial")
    fog.inputs["Density"].default_value, fog.inputs["Anisotropy"].default_value = air, 0.55
    haze.node_tree.links.new(fog.outputs[0], end.inputs["Volume"])
    base.box((hive.WIDE - 0.4, hive.LONG - 0.4, 12.4) if own else (25.8, 47.8, 14.6), (*MIDDLE, 0.02), haze, bevel=0)

view = bpy.data.cameras.new("view")
camera = bpy.data.objects.new("view", view)
scene.collection.objects.link(camera)
scene.camera = camera
spot, target, view.lens, tall = {
    "overview": ((4.0, -7.4, 18.2), (-0.9, 16.8, 0.6), 25.5, 0.66),
    "walk": ((-1.15, 0.55, 1.72), (-0.35, 20.0, 3.75), 19, 0.72),
    "close": ((-0.35, 5.0, 1.72), (-4.0, 9.6, 1.32), 26.5, 0.66),
}[shot if shot in ("overview", "walk", "close") else "walk"] if not own else {
    "overview": ((5.6, -26.5, 36.0), (-1.75, 19.3, 1.2), 43, 0.72),
    "walk": ((0.9, 0.7, 1.72), (-3.2, 26.0, 4.3), 19, 0.66),
    "close": ((-1.25, 9.5, 1.72), (-6.0, 14.9, 1.5), 23, 0.66),
}[shot if shot in ("overview", "walk", "close") else "walk"]
if mixed:
    spot, target, view.lens, tall = {
        "overview": ((5.9, -27.6, 37.6), (-1.05, 20.0, 1.2), 42.5, 0.72),
        "walk": ((-1.05, 0.5, 1.66), (1.1, 26.0, 3.2), 21, 0.66),
        "close": both.CLOSE,
        "bay": both.BEDTIME,
        "door": together.DOOR, **(wing.SHOTS if level else {}),
    }[shot]
if laid and shot == "overview":
    spot, target = wing.OVERVIEW if level else together.OVERVIEW
camera.location = spot
camera.rotation_euler = (Vector(target) - Vector(spot)).to_track_quat("-Z", "Y").to_euler()
view.clip_start, view.clip_end = 0.05, 600
if shot == "close":
    view.dof.use_dof, view.dof.focus_distance, view.dof.aperture_fstop = True, 5.0, 5.6
scene.render.resolution_x, scene.render.resolution_y = wide, int(wide * tall)

scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"
prefs.get_devices()
for device in prefs.devices:
    device.use = device.type == "METAL"
c = scene.cycles
c.device, c.samples, c.use_adaptive_sampling, c.adaptive_threshold, c.use_denoising = "GPU", samples, True, 0.015, True
c.max_bounces, c.diffuse_bounces, c.glossy_bounces, c.transparent_max_bounces = 9, 5, 4, 24
c.sample_clamp_indirect, c.caustics_reflective, c.caustics_refractive = 6, False, False
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
scene.view_settings.exposure = OPEN + (0.55 if key == "c" and shot == "close" and not night else 0)
scene.render.image_settings.file_format = "PNG"
scene.render.filepath = str(Path(out).resolve())

bpy.context.view_layer.update()


def seen(p):
    v = world_to_camera_view(scene, camera, Vector(p))
    return [round(v.x, 4), round(1 - v.y, 4), round(v.z, 2)]


Path(out).with_suffix(".json").write_text(json.dumps({
    "badges": [{"name": k, "at": seen(p), "working": n, "waiting": w} for k, (p, n, w) in hall.BADGES.items()],
    "marks": [{"kind": k, "at": seen(p)} for k, p in hall.MARKS]}))
bpy.ops.render.render(write_still=True)
print("DONE", out, len(bpy.data.objects), "objects")
