"""Flat-shaded low-poly mesh kit and a small glTF writer, used inside modelz scripts.

Vertex data (read by shaders/dragon.gdshader and shaders/world.gdshader):
  dragons: COLOR = (zone, shade, glow, ao), UV = (accent mix, wing flag), skinned
           UV2 = rest-pose surface position in metres, so mud sticks to the skin as it moves
  props:   COLOR = (r, g, b, ao) sRGB, UV = (glow, sway)
"""
import json
import struct

import numpy as np


def vec(*a):
    return np.array(a, float)


def unit(v):
    v = np.asarray(v, float)
    n = np.linalg.norm(v)
    return v / n if n > 1e-9 else v


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def catmull(keys, u):
    """Catmull-Rom through rows of `keys` at parameter u (0..len-1)."""
    k = np.asarray(keys, float)
    n = len(k) - 1
    u = min(max(u, 0.0), n)
    i = min(int(u), n - 1)
    t = u - i
    p1, p2 = k[i], k[i + 1]
    p0 = k[i - 1] if i > 0 else 2 * p1 - p2
    p3 = k[i + 2] if i + 2 <= n else 2 * p2 - p1
    return 0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                  + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3)


def seq(v, n):
    return list(v) if isinstance(v, (list, tuple, np.ndarray)) else [v] * n


class Buf:
    """Collects flat-shaded polygons."""

    def __init__(self):
        self.pos, self.nor, self.col, self.uv, self.w, self.idx = [], [], [], [], [], []
        self.skin_uv = []
        self.zones = []  # zone per triangle, for previews

    def face(self, pts, ws=None, zone=0, shade=0.5, glow=0.0, ao=1.0, acc=0.0, wing=0.0,
             out=None, normals=None, rgb=None, sway=0.0):
        pts = [np.asarray(p, float) for p in pts]
        n = len(pts)
        nrm = np.zeros(3)
        for i in range(n):  # Newell normal
            a, b = pts[i], pts[(i + 1) % n]
            nrm += np.cross(a, b)
        if np.linalg.norm(nrm) < 1e-10:
            return
        nrm = unit(nrm)
        ws = list(ws) if isinstance(ws, (list, tuple)) else [ws] * n
        shade, glow, ao, acc = seq(shade, n), seq(glow, n), seq(ao, n), seq(acc, n)
        order = list(range(n))
        if out is not None and np.dot(nrm, out) < 0:
            order.reverse()
            nrm = -nrm
        base = len(self.pos)
        k = int(np.argmax(np.abs(nrm)))  # box projection, one side per face
        u, v = [(2, 1), (0, 2), (0, 1)][k]
        side = k * 7.3 + (3.1 if nrm[k] < 0 else 0)
        for i in order:
            self.pos.append(pts[i])
            self.skin_uv.append((pts[i][u] + side, pts[i][v] + side))
            self.nor.append(unit(normals[i]) if normals is not None else nrm)
            if rgb is not None:
                f = 0.72 + 0.56 * shade[i]
                c = [min(1.0, x * f) for x in rgb]
                self.col.append((c[0], c[1], c[2], ao[i]))
                self.uv.append((glow[i], sway if not isinstance(sway, (list, tuple)) else sway[i]))
            else:
                self.col.append(((zone + 0.5) / 16.0, shade[i], glow[i], ao[i]))
                self.uv.append((acc[i], wing))
            self.w.append(ws[i])
        for i in range(1, n - 1):
            self.idx += [base, base + i, base + i + 1]
            self.zones.append(zone)

    def arrays(self):
        return (np.array(self.pos, np.float32), np.array(self.nor, np.float32),
                np.array(self.col, np.float32), np.array(self.uv, np.float32),
                np.array(self.idx, np.uint32))


def frame(t, up):
    """right, up vectors perpendicular to tangent t."""
    t = unit(t)
    r = np.cross(up, t)
    if np.linalg.norm(r) < 1e-5:
        r = np.cross(vec(0, 0, 1), t)
    r = unit(r)
    return r, np.cross(t, r)


def ring(c, r, u, rx, ry, n, power=1.0, phase=0.5, flat=0.0):
    out = []
    for j in range(n):
        a = 2 * np.pi * (j + phase) / n - np.pi / 2  # j=0 starts next to straight down
        ca, sa = np.cos(a), np.sin(a)
        x = np.sign(ca) * abs(ca) ** power * rx
        y = np.sign(sa) * abs(sa) ** power * ry
        if y < 0:
            y *= 1.0 - flat
        out.append(c + r * x + u * y)
    return out


def tube(b, pts, rad, n=6, w=None, style=None, up=(0, 1, 0), cap0=True, cap1=True, power=1.0,
         phase=0.5, flat=0.0):
    """Ring loft through pts. rad = [(rx, ry)], w(i) -> weights, style(i, j, k) -> face kwargs.
    Returns the rings."""
    pts = [np.asarray(p, float) for p in pts]
    m = len(pts)
    up = np.asarray(up, float)
    rings = []
    for i in range(m):
        t = pts[min(i + 1, m - 1)] - pts[max(i - 1, 0)]
        r, u = frame(t, up)
        rx, ry = rad[i] if isinstance(rad[i], (tuple, list, np.ndarray)) else (rad[i], rad[i])
        rings.append(ring(pts[i], r, u, rx, ry, n, power, phase, flat))
    W = [w(i) if callable(w) else w for i in range(m)]
    style = style or (lambda i, j, k: {})
    for i in range(m - 1):
        c = (pts[i] + pts[i + 1]) / 2
        for j in range(n):
            k = (j + 1) % n
            q = [rings[i][j], rings[i][k], rings[i + 1][k], rings[i + 1][j]]
            ctr = sum(q) / 4
            ww = [W[i], W[i], W[i + 1], W[i + 1]]
            if np.linalg.norm(q[0] - q[1]) < 1e-6:
                q, ww = q[1:], ww[1:]
            elif np.linalg.norm(q[2] - q[3]) < 1e-6:
                q, ww = q[:3], ww[:3]
            s = dict(style(i, j, n))
            if len(q) == 3:
                for key in ("shade", "glow", "acc", "ao"):
                    if isinstance(s.get(key), (list, tuple)):
                        s[key] = list(s[key])[:3]
            b.face(q, ww, out=ctr - c, **s)
    for end, do in ((0, cap0), (m - 1, cap1)):
        if do and np.linalg.norm(rings[end][0] - rings[end][n // 2]) > 1e-5:
            nb = 1 if end == 0 else m - 2
            s = dict(style(0 if end == 0 else m - 2, n // 2, n))
            for key in ("shade", "glow", "acc", "ao"):
                if isinstance(s.get(key), (list, tuple)):
                    s[key] = s[key][0 if end == 0 else 2]
            b.face(rings[end], [W[end]] * n, out=pts[end] - pts[nb], **s)
    return rings


def blade(b, base, d, side, length, width, thick=0.25, curve=0.0, w=None, zone=4, n=4, segs=4,
          glow=(0.0, 0.0), shade=(0.4, 0.65), profile="spike", acc=0.0, bend=None, **kw):
    """Tapered 4- or 6-sided spike/leaf/flame along direction d, flat towards `side`."""
    d, side = unit(d), unit(side)
    side = unit(side - d * np.dot(side, d))
    nrm = np.cross(d, side)
    bend = unit(bend) if bend is not None else side
    pts, rad = [], []
    for i in range(segs + 1):
        t = i / segs
        pts.append(np.asarray(base, float) + d * length * t + bend * curve * length * t * t)
        if profile == "spike":
            r = 1 - t
        elif profile == "leaf":
            r = np.interp(t, [0, 0.15, 0.4, 0.75, 1], [0.35, 0.75, 1.0, 0.6, 0.0])
        elif profile == "flame":
            r = np.interp(t, [0, 0.25, 0.55, 1], [0.7, 1.0, 0.62, 0.0])
        elif profile == "crystal":
            r = np.interp(t, [0, 0.62, 0.72, 1], [0.8, 1.0, 0.92, 0.0])
        else:
            r = 1.0
        rad.append((max(width * r, 1e-7), max(width * r * thick, 1e-7)))

    def st(i, j, k):
        g0 = glow[0] + (glow[1] - glow[0]) * i / segs
        g1 = glow[0] + (glow[1] - glow[0]) * (i + 1) / segs
        s0 = shade[0] + (shade[1] - shade[0]) * i / segs
        s1 = shade[0] + (shade[1] - shade[0]) * (i + 1) / segs
        return dict(zone=zone, glow=[g0, g0, g1, g1], shade=[s0, s0, s1, s1], acc=acc, **kw)

    tube(b, pts, rad, n, w, st, up=nrm, phase=0.0)
    return pts[-1]


def ball(b, c, r, n=8, m=5, w=None, squash=(1, 1, 1), smooth=False, **s):
    """Low-poly ellipsoid."""
    c = np.asarray(c, float)
    sq = np.asarray(squash, float)
    rows = []
    for i in range(m + 1):
        th = np.pi * i / m
        rows.append([c + r * sq * vec(np.sin(th) * np.cos(2 * np.pi * (j + 0.5 * (i % 2)) / n), np.cos(th),
                                      np.sin(th) * np.sin(2 * np.pi * (j + 0.5 * (i % 2)) / n)) for j in range(n)])
    for i in range(m):
        for j in range(n):
            k = (j + 1) % n
            q = [rows[i][j], rows[i][k], rows[i + 1][k], rows[i + 1][j]]
            if i == 0:
                q = [rows[0][0], rows[1][k], rows[1][j]]
            elif i == m - 1:
                q = [rows[i][j], rows[i][k], rows[m][0]]
            nn = [(p - c) / (sq * sq) for p in q] if smooth else None
            ctr = sum(q) / len(q)
            b.face(q, w, out=ctr - c, normals=nn, **s)


def _pack_glb(gltf, blob):
    while len(blob) % 4:
        blob += b"\0"
    gltf["buffers"] = [{"byteLength": len(blob)}]
    js = json.dumps(gltf, separators=(",", ":")).encode()
    while len(js) % 4:
        js += b" "
    total = 12 + 8 + len(js) + 8 + len(blob)
    return (struct.pack("<III", 0x46546C67, 2, total) + struct.pack("<II", len(js), 0x4E4F534A) + js
            + struct.pack("<II", len(blob), 0x004E4942) + blob)


def write_glb(path, meshes, bones=None):
    """meshes = {name: Buf}. bones = [(name, parent index or -1, global rest position)] skins every mesh."""
    g = {"asset": {"version": "2.0", "generator": "scalebound kit"}, "scene": 0, "nodes": [], "meshes": [],
         "accessors": [], "bufferViews": [], "materials": [{"name": "m", "doubleSided": True}]}
    blob = b""

    def acc(arr, ctype, kind, norm=False, mm=False, target=34962):
        nonlocal blob
        while len(blob) % 4:
            blob += b"\0"
        raw = arr.tobytes()
        g["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(raw)})
        if target:
            g["bufferViews"][-1]["target"] = target
        blob += raw
        a = {"bufferView": len(g["bufferViews"]) - 1, "componentType": ctype, "count": len(arr), "type": kind}
        if norm:
            a["normalized"] = True
        if mm:
            a["min"] = [float(x) for x in arr.min(0)]
            a["max"] = [float(x) for x in arr.max(0)]
        g["accessors"].append(a)
        return len(g["accessors"]) - 1

    roots = []
    skin = None
    if bones:
        names = {n: i for i, (n, _, _) in enumerate(bones)}
        for n, par, p in bones:
            o = np.asarray(p) - (np.asarray(bones[par][2]) if par >= 0 else 0)
            g["nodes"].append({"name": n, "translation": [float(x) for x in o]})
        for i, (n, par, p) in enumerate(bones):
            if par >= 0:
                g["nodes"][par].setdefault("children", []).append(i)
            else:
                roots.append(i)
        ibm = np.zeros((len(bones), 16), np.float32)
        for i, (_, _, p) in enumerate(bones):
            ibm[i] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, -p[0], -p[1], -p[2], 1]
        g["skins"] = [{"joints": list(range(len(bones))), "inverseBindMatrices": acc(ibm, 5126, "MAT4", target=None),
                       "skeleton": roots[0]}]
        skin = 0
    for name, b in meshes.items():
        pos, nor, col, uv, idx = b.arrays()
        at = {"POSITION": acc(pos, 5126, "VEC3", mm=True), "NORMAL": acc(nor, 5126, "VEC3"),
              "COLOR_0": acc(np.round(np.clip(col, 0, 1) * 255).astype(np.uint8), 5121, "VEC4", norm=True),
              "TEXCOORD_0": acc(uv, 5126, "VEC2")}
        if bones:
            at["TEXCOORD_1"] = acc(np.array(b.skin_uv, np.float32), 5126, "VEC2")
            J = np.zeros((len(pos), 4), np.uint8)
            Wt = np.zeros((len(pos), 4), np.float32)
            for i, w in enumerate(b.w):
                items = sorted(((v, k) for k, v in w.items() if v > 1e-4), reverse=True)[:4]
                s = sum(v for v, _ in items)
                for k, (v, bn) in enumerate(items):
                    J[i, k] = names[bn]
                    Wt[i, k] = v / s
            at["JOINTS_0"] = acc(J, 5121, "VEC4")
            at["WEIGHTS_0"] = acc(Wt, 5126, "VEC4")
        g["meshes"].append({"name": name, "primitives": [{"attributes": at, "indices": acc(idx, 5125, "SCALAR", target=34963),
                                                          "material": 0}]})
        node = {"name": name, "mesh": len(g["meshes"]) - 1}
        if skin is not None:
            node["skin"] = skin
        g["nodes"].append(node)
        roots.append(len(g["nodes"]) - 1)
    g["scenes"] = [{"nodes": roots}]
    with open(path, "wb") as f:
        f.write(_pack_glb(g, blob))
