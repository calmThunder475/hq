"""One quick picture of the four cars.  Blender -b --factory-startup -P lookcars.py -- out.png [width]"""
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parent))
import base  # noqa: E402
import cars  # noqa: E402
import paint  # noqa: E402

args = sys.argv[sys.argv.index("--") + 1:]
base.start()
paint.start("a")
base.box((60, 60, 0.1), (0, 0, -0.1), paint.plain("#8E8C86", 0.6), bevel=0)
for k, name in enumerate(cars.CARS):
    with base.at((k - 1.5) * 3.1, 0, 0, 28):
        cars.CARS[name]()
base.lamp("AREA", (0, -4, 9), 1600, "#FFFFFF", spread=(16, 10))
scene = bpy.context.scene
world = scene.world = bpy.data.worlds.new("sky")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = base.linear("#C9D4DE")
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.7
view = bpy.data.cameras.new("view")
camera = bpy.data.objects.new("view", view)
scene.collection.objects.link(camera)
scene.camera, view.lens = camera, 40
camera.location = (0, -13.0, 4.2)
camera.rotation_euler = (Vector((0, 0, 0.5)) - camera.location).to_track_quat("-Z", "Y").to_euler()
scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"
prefs.get_devices()
for device in prefs.devices:
    device.use = device.type == "METAL"
scene.cycles.device, scene.cycles.samples, scene.cycles.use_denoising = "GPU", 32, True
scene.view_settings.view_transform = "AgX"
scene.render.resolution_x = int(args[1]) if len(args) > 1 else 1400
scene.render.resolution_y = scene.render.resolution_x * 45 // 100
scene.render.filepath = args[0]
bpy.ops.render.render(write_still=True)
