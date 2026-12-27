"""The few surfaces that need a picture: concrete, brick, wood, old paint and tin. Each becomes a square tile that repeats without
a seam, photographed from the same materials as the approved pictures. Colour and roughness; no image files go in."""
import bpy
import numpy as np

import gather
import paint

SIZE = {"concrete": 2048, "concrete_deep": 1024, "wall_brick": 1024, "wall_whitewash": 1024}
EDGE = 0.2  # the share of a tile that fades into its neighbour


def plainfloor(deep):
    """`paint.floor` without its joints: the app draws those, at every bay."""
    p = paint.Paint("floor tile")
    big, small = p.noise(0.22, 9), p.noise(3.5, 8, rough=0.7)
    tone = p.mix(p.ramp(big, 0.32, 0.68), "#97958F", "#B3B0A9")
    tone = p.mix(p.ramp(small, 0.35, 0.75, 0.0, 0.3), tone, "#6B6964", "MULTIPLY")
    if deep:
        tone = p.mix(1.0, tone, "#8F8D89", "MULTIPLY")
    return p.set(Base_Color=tone, Roughness=p.ramp(p.noise(0.7, 7), 0.3, 0.7, 0.16, 0.36)).mat


def photograph(mat, metres, upright, pixels, what):
    """Looks straight at a flat piece of the material, a bit larger than the tile, and returns its colour or roughness."""
    scene = bpy.data.scenes.new("tile")
    wide = metres * (1 + EDGE)
    data = bpy.data.meshes.new("tile")
    c = [(0, 0), (wide, 0), (wide, wide), (0, wide)]
    data.from_pydata([(x, 0.0, y) if upright else (x, y, 0.0) for x, y in c], [], [(0, 1, 2, 3)])
    thing = bpy.data.objects.new("tile", data)
    copy = mat.copy()
    tree = copy.node_tree
    shader, out = tree.nodes["Principled BSDF"], next(n for n in tree.nodes if n.type == "OUTPUT_MATERIAL")
    source, light = shader.inputs[what], tree.nodes.new("ShaderNodeEmission")
    if source.links:
        tree.links.new(source.links[0].from_socket, light.inputs["Color"])
    else:
        v = source.default_value
        light.inputs["Color"].default_value = tuple(v) if what == "Base Color" else (v, v, v, 1)
    tree.links.new(light.outputs[0], out.inputs["Surface"])
    data.materials.append(copy)
    scene.collection.objects.link(thing)
    eye = bpy.data.cameras.new("tile")
    eye.type, eye.ortho_scale = "ORTHO", wide
    camera = bpy.data.objects.new("tile", eye)
    camera.location = (wide / 2, -2, wide / 2) if upright else (wide / 2, wide / 2, 2)
    camera.rotation_euler = (1.5707963, 0, 0) if upright else (0, 0, 0)
    scene.collection.objects.link(camera)
    scene.camera, scene.render.engine = camera, "CYCLES"
    scene.cycles.samples, scene.cycles.use_denoising, scene.cycles.device = 4, False, "CPU"
    side = round(pixels * (1 + EDGE))
    scene.render.resolution_x = scene.render.resolution_y = side
    scene.view_settings.view_transform = "Standard" if what == "Base Color" else "Raw"
    path = bpy.app.tempdir + "tile.png"
    scene.render.filepath, scene.render.image_settings.file_format = path, "PNG"
    bpy.ops.render.render(write_still=True, scene=scene.name)
    image = bpy.data.images.load(path, check_existing=False)
    image.colorspace_settings.name = "Non-Color"
    shot = np.empty(side * side * 4, np.float32)
    image.pixels.foreach_get(shot)
    bpy.data.images.remove(image), bpy.data.scenes.remove(scene), bpy.data.objects.remove(thing), bpy.data.objects.remove(camera)
    return shot.reshape(side, side, 4)[..., :3]


def seamless(shot, pixels):
    """The extra strip fades over the opposite edge, both ways."""
    for _ in range(2):
        extra = shot.shape[1] - pixels
        t = np.linspace(0, 1, extra, dtype=np.float32)[None, :, None]
        shot = np.concatenate((shot[:, pixels:] * (1 - t) + shot[:, :extra] * t, shot[:, extra:pixels]), 1).swapaxes(0, 1)
    return shot


def make(folder):
    done = {}
    for key, mat in list(paint._made.items()):
        name, spot, metres, grain = gather.sort(key)
        if not metres or name in done or not (name in gather.used or name.startswith("concrete")):
            continue
        if key[0] in ("wood", "planks") and grain and grain != "x":
            mat = paint.wood(key[1], key[2], "x") if key[0] == "wood" else mat
        if key[0] == "wood":  # its noise follows the object; the tile is one object
            mat = paint.wood(key[1], key[2], "x", True)
        if key[0] == "floor":
            mat = plainfloor(name.endswith("deep"))
        pixels = SIZE.get(name, 512)
        color, rough = (seamless(photograph(mat, metres, key[0] == "wall" or key[0] == "old", pixels, w), pixels) for w in ("Base Color", "Roughness"))
        if key[0] == "planks":  # laid along y; the app's grain runs along the first way
            color, rough = color.swapaxes(0, 1), rough.swapaxes(0, 1)
        gather.picture(folder / f"{name}.png", color)
        done[name] = (metres, round(float(rough.mean()), 3))
        if rough.std() > 0.02:
            gather.picture(folder / f"{name}_rough.png", rough, True)
    return done
