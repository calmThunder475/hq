"""Renders one sample. Run: Blender -b --factory-startup -P Art/blender/render.py -- <a|b|c> <office|close|people> <day|night> <out.png> [width] [samples]"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
import garage  # noqa: E402
import kit  # noqa: E402

key, scene_name, time, out = sys.argv[sys.argv.index("--") + 1:][:4]
rest = sys.argv[sys.argv.index("--") + 5:]
width, samples = int(rest[0]) if rest else 2000, int(rest[1]) if len(rest) > 1 else 160
night, office = time == "night", scene_name != "people"

kit.start(key)
kit.LAMPS[0] = 13.0 if night else 1.0
kit.TOWARD[0] = garage.VIEW if office else 0
if office:
    garage.build("#22335C" if night else "#9CC7EA")
else:
    garage.sheet()

scene = bpy.context.scene
world = bpy.data.worlds.new("sky")
scene.world = world
world.use_nodes = True
sky = world.node_tree.nodes["Background"]
# The camera sees a plain backdrop; only the light comes from the sky
nodes, links = world.node_tree.nodes, world.node_tree.links
plain, pick, ray = nodes.new("ShaderNodeBackground"), nodes.new("ShaderNodeMixShader"), nodes.new("ShaderNodeLightPath")
plain.inputs["Color"].default_value = kit.linear("#0F1526" if night else "#DDE3EC")
links.new(ray.outputs["Is Camera Ray"], pick.inputs[0])
links.new(sky.outputs[0], pick.inputs[1])
links.new(plain.outputs[0], pick.inputs[2])
links.new(pick.outputs[0], nodes["World Output"].inputs["Surface"])
sky.inputs["Color"].default_value = kit.linear("#2A3A66" if night else "#A9C1E6")
sky.inputs["Strength"].default_value = 1.9 if night else (1.25 if office else 0.9)

sun = bpy.data.lights.new("sun", "SUN")
sun.energy = 2.2 if night else (4.2 if office else 1.4)
sun.color = kit.linear("#9FB4E8" if night else "#FFDDB0")[:3]
sun.angle = math.radians(7)
lamp = bpy.data.objects.new("sun", sun)
scene.collection.objects.link(lamp)
lamp.matrix_world = Vector((0.45, 0.62, -1.0)).to_track_quat("-Z", "Y").to_matrix().to_4x4()

view = bpy.data.cameras.new("view")
camera = bpy.data.objects.new("view", view)
scene.collection.objects.link(camera)
scene.camera = camera
if scene_name == "close":
    target, away, up, turn, view.lens = Vector((4.6, 5.0, 1.1)), 40, 33, garage.VIEW, 62
    scene.render.resolution_x, scene.render.resolution_y = width, int(width * 0.6)
elif office:
    target, away, up, turn, view.lens = Vector((0.3, -1.9, 0.2)), 112, 38, garage.VIEW, 78
    scene.render.resolution_x, scene.render.resolution_y = width, int(width * 0.68)
else:
    target, away, up, turn, view.lens = Vector((0, 1.1, 1.15)), 19, 13, 0, 58
    scene.render.resolution_x, scene.render.resolution_y = width, int(width * 0.5)
a, e = math.radians(turn), math.radians(up)
way = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
camera.location = target + way * away
camera.rotation_euler = (-way).to_track_quat("-Z", "Y").to_euler()
view.clip_end = 400

scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"
prefs.get_devices()
for device in prefs.devices:
    device.use = device.type == "METAL"
scene.cycles.device = "GPU"
scene.cycles.samples = samples
scene.cycles.use_adaptive_sampling = True
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 5
scene.cycles.sample_clamp_indirect = 4
scene.view_settings.view_transform = "Khronos PBR Neutral"
scene.view_settings.exposure = 0.0
scene.render.image_settings.file_format = "PNG"
scene.render.filepath = str(Path(out).resolve())
bpy.ops.render.render(write_still=True)
triangles = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == "MESH")
print("DONE", out, len(bpy.data.objects), "objects,", triangles, "triangles in meshes")
