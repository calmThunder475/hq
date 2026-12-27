"""Every material, made from noise and arithmetic. No image files: the screens are drawn here too."""
import random

import bpy
import numpy as np

from base import linear

LOOK = ["a"]  # the direction being made
_made = {}


def start(look):
    LOOK[0] = look
    _made.clear()


class Paint:
    """A material under construction. Sockets and plain values mix freely."""

    def __init__(self, name):
        self.mat = bpy.data.materials.new(name)
        self.mat.use_nodes = True
        self.tree = self.mat.node_tree
        self.shader = self.tree.nodes["Principled BSDF"]

    def node(self, kind, **settings):
        made = self.tree.nodes.new("ShaderNode" + kind)
        for k, v in settings.items():
            setattr(made, k, v)
        return made

    def feed(self, socket, value):
        if isinstance(value, bpy.types.NodeSocket):
            self.tree.links.new(value, socket)
        elif isinstance(value, str):
            socket.default_value = linear(value)
        else:
            socket.default_value = value

    def set(self, **values):
        for k, v in values.items():
            self.feed(self.shader.inputs[k.replace("_", " ")], v)
        return self

    def where(self, stretch=(1, 1, 1), world=True, turn=(0, 0, 0)):
        spot = self.node("NewGeometry").outputs["Position"] if world else self.node("TexCoord").outputs["Object"]
        move = self.node("Mapping")
        move.inputs["Scale"].default_value, move.inputs["Rotation"].default_value = stretch, turn
        self.tree.links.new(spot, move.inputs["Vector"])
        return move.outputs["Vector"]

    def noise(self, scale, detail=5, vec=None, rough=0.55):
        made = self.node("TexNoise")
        for k, v in (("Scale", scale), ("Detail", detail), ("Roughness", rough)):
            made.inputs[k].default_value = v
        self.feed(made.inputs["Vector"], vec if vec is not None else self.where())
        return made.outputs[0]

    def ramp(self, value, lo, hi, to_lo=0.0, to_hi=1.0):
        made = self.node("MapRange")
        for i, v in enumerate((value, lo, hi, to_lo, to_hi)):
            self.feed(made.inputs[i], v)
        return made.outputs[0]

    def mix(self, share, a, b, way="MIX"):
        made = self.node("Mix", data_type="RGBA", blend_type=way)
        self.feed(made.inputs[0], share)
        self.feed(made.inputs[6], a)
        self.feed(made.inputs[7], b)
        return made.outputs[2]

    def maths(self, kind, a, b=0.0):
        made = self.node("Math", operation=kind)
        self.feed(made.inputs[0], a)
        self.feed(made.inputs[1], b)
        return made.outputs[0]

    def split(self, vec):
        made = self.node("SeparateXYZ")
        self.feed(made.inputs[0], vec)
        return made.outputs

    def bump(self, height, strength=0.3, far=0.01):
        made = self.node("Bump")
        made.inputs["Strength"].default_value, made.inputs["Distance"].default_value = strength, far
        self.feed(made.inputs["Height"], height)
        self.feed(self.shader.inputs["Normal"], made.outputs[0])
        return self

    def bricks(self, vec, wide, high, gap, a, b, mortar, squash=0.5):
        made = self.node("TexBrick", offset=squash)
        for k, v in (("Scale", 1.0), ("Brick Width", wide), ("Row Height", high), ("Mortar Size", gap),
                     ("Mortar Smooth", 0.3)):
            made.inputs[k].default_value = v
        for k, v in (("Vector", vec), ("Color1", a), ("Color2", b), ("Mortar", mortar)):
            self.feed(made.inputs[k], v)
        return made.outputs


def once(build):
    def get(*key, **more):
        name = (build.__name__, *key, *sorted(more.items()))
        if name not in _made:
            _made[name] = build(*key, **more)
        return _made[name]
    return get


@once
def plain(color, rough=0.5, metal=0.0):
    return Paint("plain").set(Base_Color=color, Roughness=rough, Metallic=metal).mat


@once
def glow(color, power):
    return Paint("glow").set(Base_Color="#000000", Emission_Color=color, Emission_Strength=power).mat


@once
def floor(deep=False):
    """Polished concrete; `deep` is the darker floor under the galleries."""
    p = Paint("concrete")
    raw = LOOK[0] == "b"
    big, small = p.noise(0.22, 9), p.noise(3.5, 8, rough=0.7)
    a, b = ("#7F7D78", "#A7A49D") if raw else ("#97958F", "#B3B0A9")
    tone = p.mix(p.ramp(big, 0.32, 0.68), a, b)
    tone = p.mix(p.ramp(small, 0.35, 0.75, 0.0, 0.3), tone, "#6B6964", "MULTIPLY")
    x, y, _ = p.split(p.where())
    cuts = []
    for axis, step in ((x, 3.8), (y, 6.0)):
        near = p.maths("ABSOLUTE", p.maths("SUBTRACT", p.maths("PINGPONG", axis, step / 2), 0.0))
        cuts.append(p.ramp(near, 0.004, 0.010, 1.0, 0.0))
    joint = p.maths("MAXIMUM", *cuts)
    tone = p.mix(p.maths("MULTIPLY", joint, 0.65), tone, "#4A4946")
    if raw:  # old patches and stains from the machines that stood here
        stain = p.ramp(p.noise(0.55, 6), 0.56, 0.62, 0.0, 0.55)
        tone = p.mix(stain, tone, "#5E5B56")
    if deep:
        tone = p.mix(1.0, tone, "#8F8D89", "MULTIPLY")
    shine = p.ramp(p.noise(0.7, 7), 0.3, 0.7, *((0.36, 0.6) if raw else (0.07, 0.26)))
    p.set(Base_Color=tone, Roughness=shine)
    return p.bump(p.maths("SUBTRACT", p.maths("MULTIPLY", small, 0.15), joint), 0.25, 0.004).mat


@once
def yard(night):
    p = Paint("asphalt")
    tone = p.mix(p.ramp(p.noise(0.12, 9), 0.35, 0.7), "#262625", "#2A2A28")
    if night:
        p.set(Emission_Color="#141B2A", Emission_Strength=0.9)
    return p.set(Base_Color=tone, Roughness=0.95, Specular_IOR_Level=0.0).mat


@once
def wall(kind, axis):
    """kind: white, brick, block or whitewash; axis: the wall's own direction, 'x' or 'y'."""
    p = Paint("wall")
    x, y, z = p.split(p.where())
    join = p.node("CombineXYZ")
    p.feed(join.inputs[0], x if axis == "x" else y)
    p.feed(join.inputs[1], z)
    flat = join.outputs[0]
    age = p.noise(0.6, 8)
    if kind == "white":
        tone = p.mix(p.ramp(age, 0.4, 0.8, 0, 0.35), "#F1EFEA", "#DAD6CD")
        return p.set(Base_Color=tone, Roughness=0.62).mat
    if kind == "block":
        out = p.bricks(flat, 0.8, 0.4, 0.008, "#A09D96", "#8E8B85", "#77746F")
        tone = p.mix(p.ramp(age, 0.35, 0.75, 0, 0.6), out[0], "#6F6C67", "MULTIPLY")
    else:
        out = p.bricks(flat, 0.23, 0.078, 0.007, "#A2614A", "#7F4736", "#A39A8E")
        fleck = p.noise(6, 3)
        tone = p.mix(p.ramp(fleck, 0.35, 0.7, 0, 0.55), out[0], "#6E3F33")
        tone = p.mix(p.ramp(age, 0.5, 0.78, 0, 0.4), tone, "#B7A898")
        if kind == "whitewash":
            tone = p.mix(p.ramp(p.noise(1.3, 9, rough=0.7), 0.42, 0.62, 0.99, 0.84), tone, "#F4F3EF")
    p.set(Base_Color=tone, Roughness=0.86)
    return p.bump(p.maths("SUBTRACT", 1.0, out[1]), 0.5, 0.008).mat


@once
def old(paint, bare, amount=0.5, scale=2.2):
    """Old paint coming off steel: `amount` is how much is left."""
    p = Paint("old paint")
    vec = p.where((1, 1, 0.45))
    chip = p.ramp(p.noise(scale, 12, vec, 0.68), amount - 0.02, amount + 0.02)
    grime = p.noise(0.9, 6)
    top = p.mix(p.ramp(grime, 0.35, 0.8, 0, 0.55), paint, "#6D5E49", "MULTIPLY")
    rust = p.mix(p.noise(9, 6), bare, "#3E2A22")
    p.set(Base_Color=p.mix(chip, top, rust), Roughness=p.ramp(chip, 0, 1, 0.45, 0.85))
    return p.bump(p.maths("SUBTRACT", 1.0, chip), 0.35, 0.003).mat


@once
def tin(shade):
    p = Paint("corrugated")
    streak = p.noise(1.4, 9, p.where((0.35, 2.2, 0.35)), 0.62)
    base = {"light": "#A7A7A2", "dark": "#4C4D4E"}[shade]
    tone = p.mix(p.ramp(streak, 0.35, 0.7, 0, 0.7), base, "#77756F" if shade == "light" else "#343536")
    tone = p.mix(p.ramp(p.noise(0.8, 10, rough=0.7), 0.56, 0.66, 0, 0.75), tone, "#7C5140")
    return p.set(Base_Color=tone, Roughness=0.62, Metallic=0.25).mat


@once
def wood(tone="#B98754", dark="#8E6137", along="x", world=False):
    p = Paint("wood")
    long = {"x": (0.7, 9, 9), "y": (9, 0.7, 9), "z": (9, 9, 0.7)}[along]
    grain = p.noise(2.4, 8, p.where(long, world), 0.62)
    fine = p.noise(9, 4, p.where(long, world), 0.6)
    color = p.mix(p.ramp(grain, 0.36, 0.66), tone, dark)
    color = p.mix(p.ramp(fine, 0.45, 0.7, 0, 0.3), color, dark, "MULTIPLY")
    return p.set(Base_Color=color, Roughness=0.42).bump(fine, 0.06, 0.002).mat


@once
def planks(tone="#B88A5C", dark="#94683F", along="y", wide=0.16):
    p = Paint("planks")
    x, y, _ = p.split(p.where())
    join = p.node("CombineXYZ")
    p.feed(join.inputs[0], y if along == "y" else x)
    p.feed(join.inputs[1], x if along == "y" else y)
    out = p.bricks(join.outputs[0], 2.4, wide, 0.003, tone, dark, "#3B2A1C", 0.37)
    grain = p.noise(2.0, 7, p.where((8, 0.6, 1) if along == "y" else (0.6, 8, 1)))
    color = p.mix(p.ramp(grain, 0.35, 0.75, 0, 0.45), out[0], dark, "MULTIPLY")
    p.set(Base_Color=color, Roughness=p.ramp(grain, 0.3, 0.7, 0.3, 0.5))
    return p.bump(p.maths("SUBTRACT", 1.0, out[1]), 0.3, 0.003).mat


@once
def cloth(color, scale=260.0, shade=0.18):
    p = Paint("cloth")
    weave = p.noise(scale, 2, p.where(world=False))
    soft = p.noise(5, 4, p.where(world=False))
    tone = p.mix(p.ramp(weave, 0.3, 0.7, 0, shade), color, "#1A1A1A")
    tone = p.mix(p.ramp(soft, 0.3, 0.8, 0, 0.06), tone, "#FFFFFF")
    p.set(Base_Color=tone, Roughness=0.92, Sheen_Weight=0.25)
    return p.bump(weave, 0.25, 0.002).mat


@once
def rug(color, band, style):
    """A wool rug on the object's own x and y: plain with an end band, or a patchwork of warm squares."""
    p = Paint("rug")
    x, y, _ = p.split(p.where(world=False))
    tuft = p.noise(120, 3, p.where((1, 2.2, 1), world=False))
    if style == "patch":
        cell = p.node("CombineXYZ")
        p.feed(cell.inputs[0], p.maths("FLOOR", p.maths("DIVIDE", x, 1.14)))
        p.feed(cell.inputs[1], p.maths("FLOOR", p.maths("DIVIDE", y, 0.98)))
        dice = p.node("TexWhiteNoise")
        p.feed(dice.inputs["Vector"], cell.outputs[0])
        tone = "#E4DBCB"
        for over, patch in ((0.38, "#CBB899"), (0.6, "#8A4334"), (0.76, "#B9805A"), (0.9, "#5B5F66")):
            tone = p.mix(p.maths("GREATER_THAN", dice.outputs[0], over), tone, patch)
        tone = p.mix(p.ramp(p.maths("SINE", p.maths("MULTIPLY", y, 60.0)), 0.6, 0.7, 0, 0.18), tone, "#3A2A24")
    else:
        lines = p.maths("SINE", p.maths("MULTIPLY", x, 42.0))
        tone = p.mix(p.ramp(lines, 0.80, 0.95, 0, 0.10), color, "#8B8478")
        # `band` is a department's accent: two woven stripes near each end, and nothing else
        edge = p.maths("ABSOLUTE", x)
        for a, b in ((2.52, 2.62), (2.30, 2.33)):
            inside = p.maths("MULTIPLY", p.maths("GREATER_THAN", edge, a), p.maths("LESS_THAN", edge, b))
            tone = p.mix(inside, tone, band)
    tone = p.mix(p.ramp(tuft, 0.3, 0.7, 0, 0.28), tone, "#4A4038", "MULTIPLY")
    return p.set(Base_Color=tone, Roughness=0.96, Sheen_Weight=0.3).bump(tuft, 0.6, 0.006).mat


@once
def leaf(color):
    p = Paint("leaf")
    tone = p.mix(p.noise(4, 2, p.where(world=False)), color, "#2E4A2C")
    p.set(Base_Color=tone, Roughness=0.38)
    through = p.node("BsdfTranslucent")
    p.feed(through.inputs["Color"], "#7FA04A")
    both = p.node("MixShader")
    both.inputs[0].default_value = 0.22
    p.tree.links.new(p.shader.outputs[0], both.inputs[1])
    p.tree.links.new(through.outputs[0], both.inputs[2])
    p.tree.links.new(both.outputs[0], p.tree.nodes["Material Output"].inputs["Surface"])
    return p.mat


@once
def glass(tint="#EEF4F3", mirror=1.0):
    """Clear building glass: lets light and shadows through, and reflects at a glance."""
    p = Paint("glass")
    clear, shine, edge, both = (p.node("BsdfTransparent"), p.node("BsdfGlossy"), p.node("Fresnel"), p.node("MixShader"))
    p.feed(clear.inputs["Color"], tint)
    shine.inputs["Roughness"].default_value = 0.02
    edge.inputs["IOR"].default_value = 1.45
    p.feed(both.inputs[0], p.maths("MULTIPLY", edge.outputs[0], mirror))
    p.tree.links.new(clear.outputs[0], both.inputs[1])
    p.tree.links.new(shine.outputs[0], both.inputs[2])
    p.tree.links.new(both.outputs[0], p.tree.nodes["Material Output"].inputs["Surface"])
    return p.mat


# ---- Screens: simple pictures of real kinds of work, drawn in numpy

def _rgb(code):
    return [int(code[i: i + 2], 16) / 255 for i in (1, 3, 5)]


def _draw(kind, seed, w=320, h=190):
    pick = random.Random(seed)
    dark = kind in ("code", "terminal")
    img = np.ones((h, w, 4), dtype=np.float32)
    img[..., :3] = _rgb("#1F2329" if dark else "#F7F6F3")

    def rect(x, y, rw, rh, color):
        img[int(y): int(y + rh), int(x): int(x + rw), :3] = _rgb(color)

    if kind in ("code", "terminal"):
        rect(0, 0, w, 11, "#2B3038")
        if kind == "code":
            rect(0, 11, 56, h, "#262B32")
            for i in range(12):
                rect(8, 20 + i * 11, pick.randint(18, 40), 3, "#5B6470")
        left, indent = (66 if kind == "code" else 10), 0
        for i in range(19):
            indent = max(0, min(4, indent + pick.choice((-1, 0, 0, 1))))
            x = left + indent * 12
            for _ in range(pick.randint(1, 4)):
                run = pick.randint(10, 44)
                rect(x, 19 + i * 9, min(run, w - x - 6), 3.4, pick.choice(
                    ("#C9D1D9", "#C9D1D9", "#7FB0D8", "#9CC08B", "#D3A774", "#8A93A0")))
                x += run + 5
                if x > w - 50:
                    break
    elif kind == "doc":
        rect(0, 0, w, h, "#DEDCD6")
        rect(60, 12, 200, h, "#FFFFFF")
        rect(78, 28, 104, 7, "#2A2B2E")
        for i in range(17):
            rect(78, 46 + i * 8, pick.randint(110, 164) if i % 5 != 4 else 0, 2.6, "#8D8E90")
    elif kind == "chart":
        rect(0, 0, w, 12, "#E6E3DC")
        for i in range(9):
            tall = pick.randint(16, 84)
            rect(22 + i * 17, 118 - tall, 11, tall, "#4E8C86" if i % 3 else "#9AB8B4")
        last = 60
        for i in range(120):
            last = max(26, min(112, last + pick.uniform(-4, 3.6)))
            rect(188 + i, last, 1.6, 2.6, "#33415C")
        for i in range(5):
            rect(22, 134 + i * 10, 270, 1, "#D6D2C8")
            rect(22, 138 + i * 10, pick.randint(40, 90), 3, "#8D8E90")
            rect(150, 138 + i * 10, pick.randint(20, 60), 3, "#8D8E90")
    elif kind == "canvas":
        rect(0, 0, w, h, "#E7E5E0")
        rect(0, 0, 44, h, "#FFFFFF")
        rect(w - 52, 0, 52, h, "#FFFFFF")
        for i, c in enumerate(("#D9C3A5", "#82639E", "#33415C")):
            rect(58 + i * 70, 30, 58, 118, "#FFFFFF")
            rect(63 + i * 70, 36, 48, 42, c)
            for j in range(4):
                rect(63 + i * 70, 88 + j * 10, pick.randint(20, 46), 3.4, "#A7A7A5")
    elif kind == "board":
        tones = ("#D8D4CB", "#C7D3DE", "#E9D5AE", "#C9DBC6")
        for c in range(4):
            x = 14 + c * 75
            rect(x, 44, 40, 5, "#5D5E61")
            for i in range((3, 4, 2, 4)[c]):
                rect(x, 58 + i * 31, 66, 26, tones[c])
                rect(x + 6, 65 + i * 31, pick.randint(26, 50), 3.4, "#4A4B4E")
                rect(x + 6, 73 + i * 31, pick.randint(16, 40), 3, "#8D8E90")
    elif kind == "activity":
        for i in range(7):
            rect(16, 48 + i * 19, 9, 9, ("#3F7A47", "#3F6C94", "#82639E", "#3F7A47", "#B2587A", "#3C8983", "#85873F")[i])
            rect(34, 49 + i * 19, pick.randint(70, 180), 4, "#4A4B4E")
            rect(34, 57 + i * 19, pick.randint(50, 130), 3, "#A5A5A3")
            rect(276, 49 + i * 19, 28, 3, "#A5A5A3")
            rect(16, 63 + i * 19, 288, 1, "#E2DDD5")
    elif kind == "usage":
        for i, tall in enumerate((46, 70, 38, 88, 64, 30, 52)):
            rect(24 + i * 40, 166 - tall, 26, tall, "#3F7A47" if i != 3 else "#7FA784")
        for i in range(4):
            rect(16, 166 - i * 30, 288, 1, "#D9D5CC")
    return img


@once
def screen(kind, seed=0, power=1.0):
    pixels = _draw(kind, seed)[::-1]
    h, w = pixels.shape[:2]
    image = bpy.data.images.new(f"{kind}{seed}", w, h)
    image.pixels.foreach_set(pixels.ravel())
    image.pack()
    p = Paint("screen")
    show = p.node("TexImage", interpolation="Cubic", extension="EXTEND")
    show.image = image
    p.feed(show.inputs["Vector"], p.node("TexCoord").outputs["UV"])
    return p.set(Base_Color="#050505", Emission_Color=show.outputs[0], Emission_Strength=power, Roughness=0.25).mat
