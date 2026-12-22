"""World models: farm, base walls, crates, raid pieces, islands. modelz build tools/models/props.py
Built from modelz primitives; exported flat-shaded with vertex colours to assets/models/props.glb."""
import json
import os
import sys

import numpy as np

ROOT = os.environ.get("ISLES", os.path.expanduser("~/Code/scalebound-isles"))
sys.path.insert(0, os.path.join(ROOT, "tools", "models"))
from kit import Buf, unit, vec, write_glb  # noqa: E402
from modelz import *  # noqa: E402,F403
from modelz import mesh, star2d  # noqa: E402

rng = np.random.default_rng(4)
PROPS = {}
COL = {"wood": "#b5764a", "wood2": "#8d5638", "plank": "#d49a62", "stone": "#a9adc4", "stone2": "#7f84a3", "roof": "#ef5d60", "roof2": "#c9404f",
       "gold": "#ffc83d", "leaf": "#4fbf5a", "leaf2": "#37a05a", "leaf3": "#8bdc5c", "grass": "#86d858", "grass2": "#6cc750", "dirt": "#a86f4a", "dirt2": "#7f5038",
       "rock": "#8b7fa6", "rock2": "#6b6190", "water": "#4cc8f4", "white": "#ffffff", "cream": "#fff1d0", "red": "#ff4f64", "straw": "#f3cf63",
       "purple": "#7a5bd6", "purple2": "#5a3fae", "cyan": "#5ff0ff", "pink": "#ff8fc6", "iron": "#5b5f7d", "teal": "#2fc7b0"}


def rgb(c):
    h = COL.get(c, c)
    return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))


class Prop:
    """Collects modelz parts, then bakes them flat-shaded with per-part colour, glow and sway."""
    n = 0

    def __init__(self, name):
        self.name, self.items = name, []

    def add(self, part, color, glow=0.0, sway=0.0, jitter=.05, grad=.16):
        self.items.append((part, color, glow, sway, jitter, grad))
        return part

    def id(self):
        Prop.n += 1
        return f"{self.name}_{Prop.n}"

    def box(self, size, at, color, bevel=.03, rot=None, **k):
        p = box(self.id(), size, bevel=bevel if bevel > .02 else 0, bevel_segments=1, at=at)
        if rot:
            p.rotate(*rot)
        return self.add(p, color, **k)

    def cyl(self, r, h, at, color, r2=None, seg=8, axis="y", rot=None, bevel=0, **k):
        p = cylinder(self.id(), r=r, h=h, r2=r2, segments=seg, axis=axis, at=at, bevel=bevel)
        if rot:
            p.rotate(*rot)
        return self.add(p, color, **k)

    def ball(self, r, at, color, seg=8, size=None, **k):
        return self.add(sphere(self.id(), r=r, size=size, segments=seg, at=at), color, **k)

    def rev(self, prof, at, color, seg=10, **k):
        return self.add(revolve(self.id(), prof, segments=seg).move(*at), color, **k)

    def crystal(self, h, r, at, color, rot=(0, 0, 0), glow=.7, seg=6):
        p = revolve(self.id(), [(0, 0), (r * .8, 0), (r, h * .62), (0, h)], segments=seg).rotate(*rot, about="bottom").move(*at)
        return self.add(p, color, glow=glow, grad=.5)

    def done(self):
        b = Buf()
        lo = min(p.min[1] for p, *_ in self.items)
        hi = max(p.max[1] for p, *_ in self.items)
        for part, color, glow, sway, jit, grad in self.items:
            V, F = part.mesh
            V, F = np.asarray(V, float), np.asarray(F)
            c = rgb(color)
            y0, y1 = V[:, 1].min(), V[:, 1].max()
            nrm = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
            jm = {}
            for f, n in zip(F, nrm):
                if np.linalg.norm(n) < 1e-12:
                    continue
                key = tuple(np.round(unit(n), 2))
                j = jm.setdefault(key, rng.uniform(-jit, jit))  # coplanar faces share a tint, so quads stay whole
                P = V[f]
                sh = [.5 + j + grad * ((p[1] - y0) / max(y1 - y0, 1e-3) - .5) for p in P]
                ao = [min(1, .72 + .28 * (p[1] - lo) / .35) if hi - lo > .3 else 1 for p in P]
                sw = max(0.0, (P[:, 1].mean() - lo) / max(hi - lo, .01)) * sway
                b.face(list(P), None, shade=sh, glow=glow, ao=ao, rgb=c, sway=sw)
        PROPS[self.name] = b
        for i, (p, color, glow, *_) in enumerate(self.items):
            p.material(COL.get(color, color))
        g = getattr(Prop, "col", 0)
        Prop.col = g + 1
        for p, *_ in self.items:
            p.move((g % 9) * 4.0, 0, -(g // 9) * 5.0)


# ------------------------------------------------------------------------------- farm and base
p = Prop("crate")
p.box((.72, .72, .72), (0, .37, 0), "plank", bevel=.02)
for x in (-.34, .34):
    for z in (-.34, .34):
        p.box((.12, .78, .12), (x, .39, z), "wood2", bevel=.02)
for y in (.06, .70):
    for s in (-.35, .35):
        p.box((.80, .11, .09), (0, y, s), "wood", bevel=.02)
        p.box((.09, .11, .80), (s, y, 0), "wood", bevel=.02)
for s in (-1, 1):
    p.box((.86, .09, .05), (0, .38, s * .365), "wood", bevel=.015, rot=(0, 0, 38))
p.done()

p = Prop("crate_open")
p.box((.72, .10, .72), (0, .06, 0), "plank", bevel=.02)
for s in (-1, 1):
    p.box((.72, .60, .07), (0, .34, s * .33), "plank", bevel=.02)
    p.box((.07, .60, .72), (s * .33, .34, 0), "plank", bevel=.02)
    p.box((.80, .10, .09), (0, .62, s * .35), "wood", bevel=.02)
    p.box((.09, .10, .80), (s * .35, .62, 0), "wood", bevel=.02)
for i in range(9):
    a = i * 2.4
    p.ball(.12, (.17 * np.cos(a) * (i / 5), .52 + .03 * (i % 3), .17 * np.sin(a) * (i / 5)), ["#ff9d3c", "#ffd25a", "#ff7a5a"][i % 3], seg=6, glow=.25)
p.done()

p = Prop("barrel")
p.rev([(0, 0), (.25, 0), (.33, .22), (.34, .42), (.33, .62), (.25, .84), (0, .84)], (0, 0, 0), "wood", seg=10)
for y in (.20, .62):
    p.cyl(.345, .07, (0, y, 0), "iron", seg=10)
p.cyl(.22, .03, (0, .85, 0), "plank", seg=10)
p.done()

p = Prop("sack")
p.rev([(0, 0), (.24, .02), (.31, .16), (.29, .34), (.14, .50), (.10, .55), (.17, .66), (0, .62)], (0, 0, 0), "#d9b27a", seg=9)
p.cyl(.115, .05, (0, .54, 0), "red", seg=9)
p.done()

p = Prop("haybale")
p.cyl(.42, .70, (0, .42, 0), "straw", seg=10, axis="x", jitter=.09)
for x in (-.2, .2):
    p.cyl(.43, .05, (x, .42, 0), "wood2", seg=10, axis="x")
p.done()

p = Prop("wall")
p.box((3.0, 1.15, .62), (0, .57, 0), "stone", bevel=.05)
for i, (x, y, w) in enumerate(((-1.1, .30, .7), (-.2, .32, .8), (.85, .28, .9), (-.75, .78, .8), (.25, .80, .75), (1.1, .76, .62))):
    for s in (-1, 1):
        p.box((w, .34, .06), (x, y, s * .315), "stone2" if i % 2 else "#b9bdd2", bevel=.02)
p.box((3.06, .16, .80), (0, 1.20, 0), "cream", bevel=.04)
for i in range(4):
    p.box((.46, .34, .70), (-1.125 + i * .75, 1.42, 0), "stone", bevel=.05)
p.done()

p = Prop("tower")
p.cyl(.86, 2.1, (0, 1.05, 0), "stone", r2=.72, seg=8)
for y in (.35, 1.0, 1.6):
    for a in range(4):
        an = a * np.pi / 2 + y * 2
        p.box((.36, .22, .08), (.80 * np.sin(an) * (1 - y * .06), y, .80 * np.cos(an) * (1 - y * .06)), "stone2", bevel=.02, rot=(0, np.degrees(an), 0))
p.cyl(.98, .20, (0, 2.16, 0), "cream", seg=8)
for a in range(8):
    an = (a + .5) * np.pi / 4
    p.box((.30, .30, .20), (.84 * np.sin(an), 2.38, .84 * np.cos(an)), "stone", bevel=.04, rot=(0, np.degrees(an), 0))
p.cyl(.05, 1.3, (0, 2.8, 0), "wood2", seg=6)
p.done()

p = Prop("banner")
p.box((.04, .62, .70), (0, 3.05, .36), "red", bevel=.01, sway=1.4)
p.box((.05, .22, .22), (0, 3.05, .36), "gold", bevel=.01, rot=(45, 0, 0), sway=1.2, glow=.3)
p.done()

p = Prop("gate_l")
for i in range(4):
    p.box((.36, 1.9 + .10 * i, .16), (.20 + i * .38, .95 + .05 * i, 0), "plank" if i % 2 else "wood", bevel=.03)
for y in (.45, 1.45):
    p.box((1.56, .16, .24), (.77, y, 0), "iron", bevel=.03)
p.add(torus(p.id(), R=.13, r=.03, axis="z", segments=8, ring_segments=5, at=(1.36, .95, .16)), "gold", glow=.2)
p.done()

p = Prop("barn")
p.box((3.2, 1.7, 2.6), (0, .85, 0), "#e8644f", bevel=.04)
p.add(extrude(p.id(), [(-1.6, 1.7), (1.6, 1.7), (.95, 2.75), (0, 3.15), (-.95, 2.75)], depth=2.5, plane="xy").move(0, 0, -1.25), "#e8644f")
for s in (-1, 1):
    p.box((1.35, .16, 3.0), (s * 1.42, 2.22, 0), "roof2", bevel=.04, rot=(0, 0, -s * 58))
    p.box((1.15, .16, 3.0), (s * .48, 3.02, 0), "roof2", bevel=.04, rot=(0, 0, -s * 23))
    for z in (-1.3, 1.3):
        p.box((.16, 1.75, .12), (s * 1.55, .87, z), "cream", bevel=.02)
p.box((1.3, 1.45, .10), (0, .75, 1.30), "#7a3a3a", bevel=.02)
for s in (-1, 1):
    p.box((.10, 1.55, .14), (s * .70, .78, 1.33), "cream", bevel=.02)
    p.box((.12, 1.80, .10), (0, .76, 1.36), "cream", bevel=.02, rot=(0, 0, s * 41))
p.box((1.5, .12, .16), (0, 1.52, 1.34), "cream", bevel=.02)
p.cyl(.30, .10, (0, 2.32, 1.27), "cream", seg=10, axis="z")
p.cyl(.22, .12, (0, 2.32, 1.28), "#ffd96b", seg=10, axis="z", glow=.6)
p.done()

p = Prop("nest")
p.add(torus(p.id(), R=.72, r=.26, axis="y", segments=12, ring_segments=6, at=(0, .24, 0)), "straw", jitter=.14)
p.cyl(.70, .14, (0, .12, 0), "#d9a94c", seg=12, jitter=.1)
for i in range(16):
    a = i * 2 * np.pi / 16
    p.box((.52, .06, .06), (.78 * np.cos(a), .32 + .08 * (i % 3), .78 * np.sin(a)), ["wood", "plank", "straw"][i % 3], bevel=.01, rot=(rng.uniform(-14, 14), -np.degrees(a) + 90 + rng.uniform(-28, 28), rng.uniform(-12, 12)))
for i in range(5):
    a = i * 1.257 + .3
    p.crystal(.42, .10, (1.12 * np.cos(a), 0, 1.12 * np.sin(a)), "cyan", rot=(rng.uniform(-14, 14), 0, rng.uniform(-14, 14)), glow=.8)
p.done()

p = Prop("egg")
p.rev([(0, 0), (.16, .015), (.29, .12), (.34, .28), (.31, .46), (.21, .64), (.10, .74), (0, .77)], (0, 0, 0), "white", seg=10, jitter=.03, grad=.1)
p.done()
p = Prop("egg_spots")
for i in range(9):
    a, y = i * 2.4, .14 + .055 * i
    r = np.interp(y, [0, .12, .28, .46, .64, .77], [.02, .29, .34, .31, .21, 0])
    p.ball(.075 - .003 * i, (r * .97 * np.cos(a), y, r * .97 * np.sin(a)), "white", seg=6, glow=.9)
p.done()
p = Prop("shell")
p.add(trim(revolve(p.id(), [(0, 0), (.16, .015), (.29, .12), (.34, .28), (.31, .30), (.26, .14), (.14, .05), (0, .04)], segments=10), "y", .29, "below"), "white")
p.done()

p = Prop("plot")
p.box((1.9, .22, 1.9), (0, .08, 0), "wood", bevel=.05)
p.box((1.66, .14, 1.66), (0, .16, 0), "dirt2", bevel=.03)
for i in range(3):
    p.box((1.55, .12, .34), (0, .24, -.5 + i * .5), "dirt", bevel=.05)
p.done()


def stalk(p, x, z, h, col="leaf2"):
    p.cyl(.035, h, (x, .28 + h / 2, z), col, seg=5, sway=.7)


POS = [(-.45, -.5), (.45, -.5), (0, 0), (-.45, .5), (.45, .5)]
p = Prop("sprout")
for x, z in POS:
    stalk(p, x, z, .14, "leaf3")
    for s in (-1, 1):
        p.ball(.1, (x + s * .09, .46, z), "leaf3", seg=6, size=(.20, .06, .12), sway=1)
p.done()
p = Prop("crop_berry")
for x, z in POS:
    p.ball(.24, (x, .48, z), "leaf2", seg=7, sway=.6)
    for i in range(5):
        a = i * 1.257
        p.ball(.075, (x + .20 * np.cos(a), .50 + .10 * (i % 2), z + .20 * np.sin(a)), "#ff4f7b", seg=6, glow=.35, sway=.8)
p.done()
p = Prop("crop_melon")
for i, (x, z) in enumerate(POS):
    p.ball(.24, (x, .44, z), "#7fe35c", seg=8, size=(.46, .38, .46), glow=.45)
    p.cyl(.03, .14, (x, .68, z), "wood2", seg=5)
    p.ball(.1, (x + .14, .68, z), "leaf2", seg=6, size=(.26, .05, .16), sway=1)
p.done()
p = Prop("crop_pepper")
for x, z in POS:
    stalk(p, x, z, .42)
    p.ball(.16, (x, .72, z), "leaf", seg=6, size=(.36, .16, .36), sway=.8)
    for a in (0, 2.1, 4.2):
        p.add(cone(p.id(), r=.07, h=.26, segments=6).rotate(x=180).move(x + .15 * np.cos(a), .54, z + .15 * np.sin(a)), "#ff5a2b", glow=.45, sway=.8)
p.done()
p = Prop("crop_root")
for x, z in POS:
    p.rev([(0, 0), (.10, .02), (.17, .16), (.13, .28), (0, .32)], (x, .20, z), "#a884ff", seg=7, glow=.55)
    for a in range(4):
        p.ball(.1, (x + .10 * np.cos(a * 1.57), .64, z + .10 * np.sin(a * 1.57)), "teal", seg=6, size=(.09, .34, .09), sway=1.2)
p.done()

# Food you drag to the dragon
p = Prop("food_berry")
for i, (x, y, z) in enumerate(((0, .10, .09), (.10, .10, -.05), (-.10, .10, -.05), (0, .23, 0))):
    p.ball(.105, (x, y, z), "#ff4f7b", seg=8, glow=.2)
p.ball(.1, (.02, .33, 0), "leaf", seg=6, size=(.24, .05, .12))
p.done()
p = Prop("food_melon")
p.ball(.24, (0, .20, 0), "#7fe35c", seg=9, size=(.46, .40, .46), glow=.3)
p.cyl(.03, .12, (0, .44, 0), "wood2", seg=5)
p.done()
p = Prop("food_pepper")
p.add(revolve(p.id(), [(0, 0), (.05, .08), (.11, .28), (.10, .38), (0, .42)], segments=7), "#ff5a2b", glow=.35)
p.cyl(.03, .12, (0, .46, 0), "leaf2", seg=5, rot=(0, 0, 14))
p.done()
p = Prop("food_root")
p.rev([(0, 0), (.04, .02), (.15, .20), (.13, .34), (0, .38)], (0, 0, 0), "#a884ff", seg=7, glow=.45)
for s in (-1, 1):
    p.ball(.1, (s * .06, .46, 0), "teal", seg=6, size=(.08, .28, .08))
p.done()
p = Prop("food_fish")
p.ball(.2, (0, .15, .02), "#58c8ff", seg=8, size=(.17, .24, .46), glow=.15)
p.add(wedge(p.id(), (.05, .26, .20)).rotate(y=180).move(0, .16, -.28), "#2f8fe0")
for s in (-1, 1):
    p.ball(.028, (s * .075, .19, .16), "#1a1430", seg=6)
p.done()
p = Prop("food_honey")
for i in range(4):
    a = i * np.pi / 3
    p.cyl(.11, .15, ((0 if i == 3 else .17 * np.cos(a * 2)), .09 if i != 3 else .22, (0 if i == 3 else .17 * np.sin(a * 2))), "#ffc02e", seg=6, glow=.35)
p.done()

p = Prop("ball")
p.ball(.20, (0, .20, 0), "red", seg=12, jitter=0)
p.cyl(.206, .07, (0, .20, 0), "white", seg=12)
p.cyl(.07, .42, (0, .20, 0), "gold", seg=8, axis="z")
p.done()
p = Prop("sponge")
p.box((.42, .18, .28), (0, .10, 0), "#ffe15a", bevel=.05)
p.box((.42, .07, .28), (0, .22, 0), "#4fc3ff", bevel=.03)
p.done()

p = Prop("trough")
p.box((1.5, .12, .60), (0, .14, 0), "wood", bevel=.03)
for s in (-1, 1):
    p.box((1.6, .36, .10), (0, .30, s * .30), "plank", bevel=.03, rot=(s * 14, 0, 0))
    p.box((.10, .40, .66), (s * .76, .28, 0), "wood2", bevel=.03)
p.box((1.42, .06, .50), (0, .33, 0), "water", glow=.25)
p.done()

p = Prop("lantern")
p.cyl(.06, 1.5, (0, .75, 0), "wood2", seg=6)
p.box((.42, .07, .07), (.16, 1.46, 0), "wood2", bevel=.02)
p.box((.24, .28, .24), (.34, 1.22, 0), "#ffe08a", bevel=.03, glow=1.0)
p.box((.30, .07, .30), (.34, 1.39, 0), "iron", bevel=.02)
p.box((.30, .05, .30), (.34, 1.06, 0), "iron", bevel=.02)
p.done()

p = Prop("sign")
p.box((.12, 1.0, .12), (0, .5, 0), "wood2", bevel=.02)
p.box((.90, .50, .10), (0, .95, .05), "plank", bevel=.04)
p.done()

p = Prop("bench_target")
p.cyl(.55, .16, (0, .08, 0), "stone", seg=10)
p.cyl(.42, .10, (0, .20, 0), "purple", seg=10, glow=.3)
p.done()

p = Prop("pond")
p.cyl(1.9, .16, (0, .02, 0), "stone", seg=14)
p.cyl(1.62, .10, (0, .08, 0), "water", seg=14, glow=.35, jitter=0)
for i in range(9):
    a = i * .698
    p.ball(.3, (1.78 * np.cos(a), .10, 1.78 * np.sin(a)), "stone2" if i % 2 else "stone", seg=6, size=(rng.uniform(.5, .8), rng.uniform(.3, .5), rng.uniform(.4, .7)))
for a in (.6, 2.8, 4.4):
    p.cyl(.26, .04, (.95 * np.cos(a), .15, .95 * np.sin(a)), "leaf", seg=8)
    p.ball(.09, (.95 * np.cos(a) + .08, .20, .95 * np.sin(a)), "pink", seg=6, glow=.3)
p.done()

# ------------------------------------------------------------------------------- nature
for k, (c1, c2, c3) in enumerate((("leaf2", "leaf", "leaf3"), ("#ff8fb8", "#ffa9c8", "#ffc6da"), ("#f2a23a", "#ffbf4d", "#ffd977"))):
    p = Prop(f"tree_{k}")
    p.cyl(.20, 1.1, (0, .55, 0), "wood2", r2=.13, seg=7)
    p.cyl(.07, .5, (.18, .95, 0), "wood2", seg=5, rot=(0, 0, -38))
    p.ball(.85, (0, 1.75, 0), c1, seg=8, size=(1.75, 1.35, 1.7), sway=.5)
    p.ball(.6, (.45, 2.15, .25), c2, seg=7, size=(1.15, 1.0, 1.1), sway=.7)
    p.ball(.5, (-.42, 2.20, -.15), c3, seg=7, size=(1.05, .95, 1.0), sway=.8)
    p.done()
p = Prop("pine")
p.cyl(.15, .7, (0, .35, 0), "wood2", seg=6)
for i, (r, y) in enumerate(((.85, .95), (.66, 1.55), (.44, 2.1))):
    p.add(cone(p.id(), r=r, h=.95, segments=8, at=(0, y, 0)), ["leaf2", "leaf2", "leaf"][i], sway=.3 * i)
p.done()
p = Prop("bush")
for x, y, z, r in ((0, .30, 0, .38), (.32, .24, .10, .28), (-.30, .24, -.06, .30)):
    p.ball(r, (x, y, z), "leaf" if x else "leaf3", seg=7, sway=.4)
p.done()
p = Prop("berrybush")
for x, y, z, r in ((0, .32, 0, .42), (.34, .26, .10, .30), (-.32, .26, -.06, .32)):
    p.ball(r, (x, y, z), "leaf2", seg=7, sway=.4)
for i in range(9):
    a = i * 2.4
    p.ball(.085, (.44 * np.cos(a), .34 + .05 * (i % 4), .40 * np.sin(a)), "#ffd23f", seg=6, glow=.9)
p.done()
p = Prop("grass")
for i in range(6):
    a = i * 1.05
    p.add(cone(p.id(), r=.035, h=.30 + .06 * (i % 3), segments=3).rotate(x=np.cos(a) * 20, z=np.sin(a) * 20).move(.08 * np.sin(a), .15, .08 * np.cos(a)), "grass2" if i % 2 else "leaf3", sway=1.5)
p.done()
for k, c in enumerate(("#ff7fb0", "#ffe05a", "#8fb8ff")):
    p = Prop(f"flower_{k}")
    p.cyl(.02, .30, (0, .15, 0), "leaf2", seg=4, sway=1.2)
    for a in range(5):
        an = a * 1.257
        p.ball(.06, (.075 * np.cos(an), .32, .075 * np.sin(an)), c, seg=5, size=(.11, .05, .11), sway=1.4)
    p.ball(.05, (0, .34, 0), "gold", seg=5, glow=.4, sway=1.4)
    p.done()
p = Prop("mushroom")
p.cyl(.08, .28, (0, .14, 0), "cream", seg=7)
p.rev([(0, 0), (.26, 0), (.22, .14), (.10, .22), (0, .23)], (0, .24, 0), "#6be0ff", seg=9, glow=.6)
p.done()
p = Prop("rock_a")
p.add(hull(p.id(), *[tuple(vec(np.cos(a) * r, y, np.sin(a) * r)) for a, r, y in ((0, .6, 0), (1.1, .5, 0), (2.2, .62, 0), (3.3, .55, 0), (4.4, .6, 0), (5.4, .5, 0), (.5, .42, .5), (1.9, .40, .62), (3.4, .36, .44), (5.0, .38, .56))]), "rock")
p.add(hull(p.id(), *[tuple(vec(.62 + np.cos(a) * r, y, .2 + np.sin(a) * r)) for a, r, y in ((0, .3, 0), (1.6, .28, 0), (3.1, .3, 0), (4.7, .3, 0), (.8, .18, .28), (3.9, .2, .3))]), "rock2")
p.done()

# ------------------------------------------------------------------------------- trip things
p = Prop("ore")
p.add(hull(p.id(), *[tuple(vec(np.cos(a) * r, y, np.sin(a) * r)) for a, r, y in ((0, .55, 0), (1.2, .5, 0), (2.4, .55, 0), (3.6, .5, 0), (4.8, .55, 0), (.6, .36, .3), (2.8, .36, .34), (4.6, .34, .28))]), "rock2")
for i, (x, z, h, rx, rz) in enumerate(((0, 0, .85, 4, -6), (.24, .10, .60, 10, -24), (-.24, .06, .66, 6, 22), (.05, -.24, .50, -24, 0), (-.04, .27, .46, 26, 4))):
    p.crystal(h, .13, (x, .18, z), "cyan" if i % 2 else "#a58bff", rot=(rx, 0, rz), glow=.75)
p.done()
p = Prop("logs")
for x, y, z in ((-.24, .17, 0), (.24, .17, 0), (0, .50, 0)):
    p.cyl(.18, 1.1, (x, y, z), "wood", seg=8, axis="z")
    p.cyl(.13, 1.12, (x, y, z), "plank", seg=8, axis="z")
p.done()
p = Prop("scalepile")
for i in range(18):
    a, r = i * 2.4, .055 * i ** .75
    p.add(cylinder(p.id(), r=.14, r2=.10, h=.05, segments=6).rotate(x=rng.uniform(-30, 30), z=rng.uniform(-30, 30)).move(r * np.cos(a), .05 + .24 * (1 - i / 18), r * np.sin(a)), ["gold", "#ffdf6b", "teal"][i % 3], glow=.45)
p.done()
p = Prop("scale")
p.add(extrude(p.id(), [(0, -.17), (.13, -.02), (.12, .10), (0, .17), (-.12, .10), (-.13, -.02)], depth=.05).move(0, .17, -.025), "gold", glow=.5)
p.add(extrude(p.id(), [(0, -.09), (.07, 0), (0, .09), (-.07, 0)], depth=.08).move(0, .18, -.04), "#fff3b0", glow=.8)
p.done()
p = Prop("thorns")
for i in range(7):
    a = i * .9
    x = -1.2 + i * .4
    q = add = p.add(torus(p.id(), R=.42, r=.085, axis="z", segments=9, ring_segments=5, at=(x, .32, .10 * np.sin(i * 2))).rotate(y=30 * np.sin(i * 1.7)), "#7d3f8c" if i % 2 else "#5f2f78")
    for k in range(4):
        an = k * 1.4 + i
        p.add(cone(p.id(), r=.06, h=.26, segments=4).rotate(z=np.degrees(an) - 90).move(x + .52 * np.cos(an), .34 + .52 * np.sin(an) if np.sin(an) > -.3 else .3, 0), "#ff7ab0", glow=.35)
p.done()
p = Prop("boulder")
p.add(hull(p.id(), *[tuple(vec(np.cos(a) * r, y, np.sin(a) * r)) for a, r, y in [(k * .785, .95 + .1 * (k % 2), .35) for k in range(8)] + [(k * .785 + .3, .75, 1.0 + .1 * (k % 3)) for k in range(8)] + [(k * 1.57, .55, 0) for k in range(4)] + [(k * 2.1, .35, 1.42) for k in range(3)]]), "rock", jitter=.1)
for x, y, z, r in ((.5, 1.1, .5, 20), (-.6, .9, .4, -30), (.1, .7, -.95, 0)):
    p.crystal(.34, .10, (x, y, z), "#ff7af0", rot=(r, 0, -r), glow=.8)
p.done()
p = Prop("rune_gate")
for s in (-1, 1):
    p.box((.44, 2.3, .44), (s * 1.35, 1.15, 0), "stone2", bevel=.05)
    for y in (.5, 1.1, 1.7):
        p.box((.20, .20, .48), (s * 1.35, y, 0), "#ffe45a", bevel=.03, rot=(0, 0, 45), glow=.7)
    p.crystal(.55, .16, (s * 1.35, 2.3, 0), "#ffe45a", glow=.9)
p.done()
p = Prop("rune_bars")
for i in range(5):
    p.box((.08, 1.7, .08), (-.9 + i * .45, .9, 0), "#7df3ff", bevel=.02, glow=1.0)
p.box((2.2, .10, .10), (0, .35, 0), "#7df3ff", bevel=.02, glow=1.0)
p.box((2.2, .10, .10), (0, 1.45, 0), "#7df3ff", bevel=.02, glow=1.0)
p.done()
p = Prop("chest")
p.box((.95, .48, .62), (0, .26, 0), "wood", bevel=.04)
p.cyl(.31, .95, (0, .50, 0), "wood2", seg=10, axis="x")
for x in (-.36, 0, .36):
    p.cyl(.325, .10, (x, .50, 0), "gold", seg=10, axis="x", glow=.2)
    p.box((.10, .52, .66), (x, .26, 0), "gold", bevel=.02, glow=.2)
p.box((.18, .22, .08), (0, .46, .35), "#ff5d8f", bevel=.03, glow=.8)
p.done()
p = Prop("tent")
p.add(cone(p.id(), r=1.45, h=1.9, segments=7, at=(0, .95, 0)), "purple", jitter=.12)
p.cyl(1.5, .14, (0, .08, 0), "purple2", seg=7)
p.add(cone(p.id(), r=.5, h=1.15, segments=4).rotate(x=-14).move(0, .56, 1.02), "#ffd98a", glow=.5)
p.cyl(.05, .6, (0, 2.1, 0), "wood2", seg=5)
p.ball(.12, (0, 2.42, 0), "gold", seg=7, glow=.6)
p.done()
p = Prop("palisade")
for i in range(6):
    x = -1.25 + i * .5
    h = 1.35 + .12 * (i % 2)
    p.cyl(.24, h, (x, h / 2, 0), "wood" if i % 2 else "wood2", seg=7)
    p.add(cone(p.id(), r=.24, h=.36, segments=7, at=(x, h + .18, 0)), "plank")
p.box((3.0, .14, .12), (0, .85, .24), "iron", bevel=.02)
p.done()
p = Prop("home_ring")
p.add(torus(p.id(), R=1.7, r=.10, axis="y", segments=24, ring_segments=5, at=(0, .10, 0)), "#7df3ff", glow=1.0)
p.cyl(1.55, .05, (0, .04, 0), "#5a7be8", seg=24, glow=.25)
for a in range(6):
    an = a * np.pi / 3
    p.crystal(.55, .12, (1.7 * np.cos(an), .05, 1.7 * np.sin(an)), "cyan", glow=.9)
p.done()
p = Prop("wildnest")
p.add(torus(p.id(), R=.55, r=.20, axis="y", segments=11, ring_segments=6, at=(0, .20, 0)), "#a9754a", jitter=.16)
p.cyl(.52, .10, (0, .10, 0), "wood2", seg=11)
for i in range(6):
    a = i * 1.05
    p.ball(.12, (.62 * np.cos(a), .38, .62 * np.sin(a)), "leaf", seg=6, size=(.30, .07, .18))
p.done()
p = Prop("path")
for i, (x, z, r) in enumerate(((-.75, -.55, .52), (.35, -.62, .60), (1.0, .10, .42), (-.15, .42, .62), (-1.05, .50, .40), (.72, .85, .36))):
    p.cyl(r, .09, (x, .02, z), ["#cfbd97", "#bfab84", "#d8c8a4"][i % 3], seg=7, rot=(0, 30 * i, 0), jitter=.03)
p.done()
p = Prop("plaza")
p.cyl(3.1, .06, (0, .01, 0), "#a8946c", seg=20)
for ring, n, rr in ((2.45, 14, .50), (1.45, 9, .46), (0, 1, .85)):
    for i in range(n):
        a = i * 2 * np.pi / n
        p.cyl(rr, .10, (ring * np.cos(a), .03, ring * np.sin(a)), ["#d3c29d", "#c4b18b", "#dccdab"][i % 3], seg=7, rot=(0, 40 * i, 0), jitter=.03)
p.done()
p = Prop("cloud")
for x, y, z, r in ((0, 0, 0, 1.3), (1.2, -.1, .3, .95), (-1.25, -.15, -.1, 1.0), (.4, .45, -.3, .9), (-.5, .35, .4, .85)):
    p.ball(r, (x, y, z), "white", seg=8, size=(r * 2.1, r * 1.35, r * 1.9), glow=.28, jitter=.03)
p.done()
p = Prop("bridge_plank")
p.box((1.6, .12, .42), (0, 0, 0), "plank", bevel=.03)
p.done()


# ------------------------------------------------------------------------------- breath patches
p = Prop("fx_ember")
for i, (x, z, h) in enumerate(((0, 0, .95), (.24, .10, .60), (-.22, .14, .66), (.02, -.24, .56))):
    p.rev([(0, 0), (.15, .10 * h), (.17, .28 * h), (.08, .66 * h), (0, h)], (x, 0, z), ["#ff6a2b", "#ff8f2e", "#ff4f3a", "#ffb52e"][i], seg=6, glow=1.0, sway=2.0)
p.rev([(0, 0), (.08, .08), (.09, .22), (0, .52)], (0, .02, .12), "#fff07a", seg=6, glow=1.0, sway=2.0)
p.done()
p = Prop("fx_frost")
for x, z, h, rx, rz in ((0, 0, .80, 0, 0), (.26, .08, .50, 12, -26), (-.24, .10, .55, 8, 24), (.05, -.26, .46, -26, 0), (-.08, .28, .40, 28, 0)):
    p.crystal(h, .11, (x, 0, z), "#a8f4ff", rot=(rx, 0, rz), glow=.8)
p.done()
p = Prop("fx_leaf")
for i in range(7):
    a = i * .9
    p.ball(.1, (.24 * np.cos(a), .18 + .10 * (i % 3), .24 * np.sin(a)), ["leaf3", "leaf", "#ffd6f0"][i % 3], seg=6, size=(.30, .08, .18), glow=.5, sway=2)
p.ball(.12, (0, .40, 0), "#e9ff6a", seg=7, glow=1.0, sway=2)
p.done()
p = Prop("fx_storm")
for a in (0, 2.1, 4.2):
    x, z = .20 * np.cos(a), .20 * np.sin(a)
    p.box((.09, .42, .05), (x, .22, z), "#ffe94d", bevel=0, rot=(0, np.degrees(a), 24), glow=1.0)
    p.box((.09, .42, .05), (x * 1.5, .52, z * 1.5), "#fff8b0", bevel=0, rot=(0, np.degrees(a), -24), glow=1.0)
p.done()
p = Prop("fx_stone")
for i in range(5):
    a = i * 1.257
    p.add(cone(p.id(), r=.17, h=.55 + .12 * (i % 2), segments=5).rotate(x=16 * np.sin(a), z=-16 * np.cos(a)).move(.22 * np.cos(a), .26, .22 * np.sin(a)), "rock" if i % 2 else "rock2")
p.crystal(.5, .10, (0, .1, 0), "#ff7af0", glow=1.0)
p.done()
p = Prop("fx_moon")
for i in range(5):
    a = i * 1.257
    p.add(extrude(p.id(), star2d(.16, .06, 4), depth=.05).rotate(y=np.degrees(a)).move(.26 * np.cos(a), .28 + .14 * (i % 3), .26 * np.sin(a)), "#d8b8ff" if i % 2 else "#fff3ff", glow=1.0, sway=2)
p.done()


# ------------------------------------------------------------------------------- islands
def island(name, R, seed, top="#83d356", rim="#a5e368", flat=None):
    """Flat-topped floating island: grassy facets on top, layered rock tapering below."""
    r = np.random.default_rng(seed)
    ph = r.uniform(0, 6.28, 4)

    def edge(a):
        return R * (1 + .07 * np.sin(2 * a + ph[0]) + .05 * np.sin(3 * a + ph[1]) + .035 * np.sin(5 * a + ph[2]))

    b = Buf()
    n = max(26, int(R * 1.9))
    rr = [0, .16, .32, .48, .64, .80, .93, 1.0]
    rows = []
    for i, q in enumerate(rr):
        row = []
        for j in range(n):
            a = 2 * np.pi * (j + (.5 if i % 2 else 0)) / n
            jr = 1 + (r.uniform(-.02, .02) if 0 < i < 7 else 0)
            row.append(vec(np.cos(a) * edge(a) * q * jr, 0 if i < 7 else -.18, np.sin(a) * edge(a) * q * jr))
        rows.append(row)
    ca, cb, cr = rgb(top), rgb("#74c74e"), rgb(rim)

    def grass(P):
        c = sum(P) / len(P)
        v = np.sin(c[0] * .35 + ph[3]) * np.cos(c[2] * .31 + ph[0]) + .5 * np.sin(c[0] * .9 + c[2] * .7)
        t = np.clip(.5 + .5 * v, 0, 1)
        d = np.linalg.norm(c[[0, 2]]) / edge(np.arctan2(c[2], c[0]))
        col = np.array(ca) * t + np.array(cb) * (1 - t)
        if d > .93:
            col = np.array(cr)
        b.face(P, None, rgb=tuple(col), shade=.5 + r.uniform(-.025, .025), ao=1, out=vec(0, 1, 0))

    for i in range(len(rows) - 1):
        for j in range(n):
            k = (j + 1) % n
            A, B, C, D = rows[i][j], rows[i][k], rows[i + 1][k], rows[i + 1][j]
            if i == 0:
                grass([A, C, D])
            elif i % 2:
                grass([A, B, C]) if False else None
                grass([A, C, D]) if False else None
                grass([A, B, rows[i + 1][k]])
                grass([A, rows[i + 1][k], rows[i + 1][j]])
            else:
                grass([A, B, D])
                grass([B, C, D])
    # cliffs
    prev = rows[-1]
    layers = ((-.9, 1.02, "#7ccf52"), (-1.5, .97, "dirt"), (-3.0, .90, "dirt2"), (-R * .34 - 2, .66, "rock"), (-R * .55 - 2, .40, "rock2"), (-R * .82 - 2, .12, "rock2"))
    for li, (y, q, c) in enumerate(layers):
        row = []
        off = .5 if li % 2 == 0 else 0
        off = .5
        for j in range(n):
            a = 2 * np.pi * (j + off) / n
            row.append(vec(np.cos(a) * edge(a) * q * (1 + r.uniform(-.05, .05) * (li > 1)), y + r.uniform(-.06, .06) * R * (li > 1) * .5, np.sin(a) * edge(a) * q * (1 + r.uniform(-.05, .05) * (li > 1))))
        for j in range(n):
            k = (j + 1) % n
            for P in ([prev[j], prev[k], row[k]], [prev[j], row[k], row[j]]):
                m = sum(P) / 3
                b.face(P, None, rgb=rgb(c), shade=.5 + r.uniform(-.09, .09), ao=[1 - .06 * li] * 3, out=vec(m[0], -.2 * abs(y), m[2]))
        prev = row
    for j in range(1, n - 1):
        b.face([prev[0], prev[j], prev[j + 1]], None, rgb=rgb("rock2"), shade=.35, out=vec(0, -1, 0))
    PROPS[name] = b
    ISL[name] = dict(r=R, ph=[float(x) for x in ph])
    used = np.array(b.pos)
    mesh(name, used, np.array(b.idx).reshape(-1, 3), mat=top).move({"isle_home": 0, "isle_a": 45, "isle_b": 85, "isle_c": 118}[name], 0, 55)


# ------------------------------------------------------------------------------- fishing and gathering
def fish(name, size, body, fin, glow=.15):
    """Side-flattened fish facing +z. size = (thickness, height, length)."""
    w, h, l = size
    p = Prop(name)
    p.ball(.2, (0, h * .62, .02), body, seg=9, size=size, glow=glow)
    p.add(wedge(p.id(), (w * .3, h * 1.05, l * .42)).rotate(y=180).move(0, h * .66, -l * .60), fin, glow=glow)
    p.add(wedge(p.id(), (w * .22, h * .34, l * .44)).move(0, h * 1.24, -.02), fin, glow=glow)
    for s in (-1, 1):
        p.ball(.05, (s * w * .52, h * .48, l * .06), fin, seg=6, size=(w * .16, h * .22, l * .30), glow=glow)
        p.ball(.05, (s * w * .37, h * .74, l * .32), "white", seg=7, size=(w * .26, h * .26, h * .26))
        p.ball(.03, (s * w * .46, h * .74, l * .345), "#1a1430", seg=6, size=(w * .18, h * .16, h * .16))
    p.done()


fish("food_bigfish", (.24, .32, .62), "#ff8a5c", "#e0503f")
fish("food_goldfish", (.26, .36, .60), "#ffd23f", "#ff9d1f", glow=.6)
fish("fish_white", (.22, .30, .58), "white", "#cfd6ee")
p = Prop("fish_shadow")
p.ball(.2, (0, .01, .04), "#12608c", seg=10, size=(.24, .03, .62), jitter=0, grad=0)
p.add(extrude(p.id(), [(-.13, -.44), (0, -.36), (.13, -.44), (.03, -.18), (-.03, -.18)], depth=.02, plane="xz"), "#12608c", jitter=0, grad=0)
p.done()
p = Prop("food_nut")
for x, z, y in ((-.10, .04, 0), (.11, .02, 0), (.01, -.12, 0), (.01, .02, .15)):
    p.rev([(0, 0), (.05, .03), (.09, .09), (.085, .14), (0, .15)], (x, y, z), "#d8924a", seg=7, glow=.12)
    p.rev([(0, 0), (.105, 0), (.09, .05), (.02, .08), (0, .11)], (x, y + .13, z), "wood2", seg=7)
p.done()
p = Prop("food_shroom")
for x, z, k in ((-.09, .03, 1.0), (.11, .02, .75), (.02, -.12, .6)):
    p.cyl(.05 * k, .22 * k, (x, .11 * k, z), "cream", seg=6)
    p.rev([(0, 0), (.16 * k, 0), (.13 * k, .09 * k), (.06 * k, .14 * k), (0, .15 * k)], (x, .19 * k, z), "#5ff0ff", seg=8, glow=.8)
p.done()
p = Prop("nut")
p.rev([(0, 0), (.08, .05), (.15, .15), (.14, .23), (0, .25)], (0, 0, 0), "#d8924a", seg=7, glow=.3)
p.rev([(0, 0), (.17, 0), (.15, .08), (.03, .13), (0, .18)], (0, .21, 0), "wood2", seg=7)
p.done()
p = Prop("nuttree")
p.cyl(.30, 1.5, (0, .75, 0), "wood2", r2=.19, seg=8)
p.cyl(.10, .8, (.32, 1.30, 0), "wood2", seg=5, rot=(0, 0, -44))
p.cyl(.09, .7, (-.28, 1.38, .06), "wood2", seg=5, rot=(0, 0, 42))
for x, y, z, r, c in ((0, 2.35, 0, 1.15, "#c9742f"), (.72, 2.15, .25, .72, "#e08f3a"), (-.70, 2.20, .10, .74, "#e08f3a"), (.05, 2.90, -.10, .72, "#f2ac4a")):
    p.ball(r, (x, y, z), c, seg=8, size=(r * 1.75, r * 1.35, r * 1.7), sway=.35)
for i in range(11):
    a = i * 2.4
    p.ball(.10, (1.05 * np.cos(a), 1.85 + .11 * (i % 5), .98 * np.sin(a)), "#ffd98a", seg=6, size=(.17, .23, .17), glow=.55, sway=.35)
p.done()
p = Prop("hive")
p.cyl(.34, .55, (0, .27, 0), "wood2", r2=.28, seg=8)
p.cyl(.36, .07, (0, .57, 0), "plank", seg=8)
for i, (r, y) in enumerate(((.36, .70), (.45, .88), (.44, 1.07), (.34, 1.25), (.19, 1.40))):
    p.cyl(r, .19, (0, y, 0), "#ffc02e" if i % 2 else "#f2a51f", seg=10, bevel=0, glow=.18)
p.cyl(.12, .10, (0, .90, .43), "#4a2a22", seg=8, axis="z")
p.ball(.06, (.14, .66, .36), "#ffd76a", seg=6, size=(.10, .22, .08), glow=.7)
p.done()
p = Prop("bee")
p.ball(.1, (0, .1, 0), "#ffd23f", seg=7, size=(.15, .15, .22), glow=.4)
p.cyl(.079, .05, (0, .1, -.02), "#2b2350", seg=7, axis="z")
for s in (-1, 1):
    p.ball(.05, (s * .09, .19, 0), "white", seg=5, size=(.15, .02, .10), glow=.5)
p.done()
p = Prop("glowcap")
for x, z, k in ((0, 0, 1.0), (.26, .12, .62), (-.22, .16, .52)):
    p.cyl(.10 * k, .42 * k, (x, .21 * k, z), "cream", seg=7, glow=.3)
    p.rev([(0, 0), (.34 * k, 0), (.28 * k, .18 * k), (.13 * k, .29 * k), (0, .31 * k)], (x, .36 * k, z), "#5ff0ff", seg=9, glow=1.0)
p.done()
p = Prop("bobber")
p.rev([(0, 0), (.09, .03), (.13, .12), (0, .12)], (0, -.10, 0), "white", seg=9)
p.rev([(0, 0), (.13, 0), (.10, .09), (0, .13)], (0, .02, 0), "red", seg=9, glow=.35)
p.cyl(.02, .16, (0, .20, 0), "gold", seg=5, glow=.3)
p.done()
p = Prop("rod")
p.cyl(.055, .50, (0, .25, 0), "wood2", seg=7)
p.cyl(.036, 1.1, (0, 1.05, 0), "plank", r2=.026, seg=6)
p.cyl(.024, 1.1, (0, 2.15, 0), "wood", r2=.012, seg=5)
p.cyl(.11, .09, (.09, .42, 0), "iron", seg=9, axis="x")
p.cyl(.03, .10, (.18, .47, 0), "gold", seg=6, axis="x")
p.done()

ISL = {}
island("isle_home", 17.0, 1)
island("isle_a", 20.0, 2)
island("isle_b", 15.0, 3, "#8edb5b", "#c1ec6c")
island("isle_c", 10.0, 5, "#79d06a", "#aee87a")
write_glb(os.path.join(ROOT, "assets", "models", "props.glb"), PROPS)
json.dump(ISL, open(os.path.join(ROOT, "data", "isles.json"), "w"))
print("props", len(PROPS), "tris", sum(len(b.idx) // 3 for b in PROPS.values()))
for n, b in PROPS.items():
    t = len(b.idx) // 3
    if t > 900:
        print("heavy prop", n, t)
ground_plane(False)
