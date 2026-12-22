"""All dragon breeds: one skinned, flat-shaded mesh each, plus rig metadata.

modelz build tools/models/dragons.py            -> preview sheet of every breed (or DRAGONS=id,id)
Writes assets/models/dragons/<id>.glb and data/rigs.json.
"""
import json
import os
import sys

import numpy as np

ROOT = os.environ.get("ISLES", os.path.expanduser("~/Code/scalebound-isles"))
sys.path.insert(0, os.path.join(ROOT, "tools", "models"))
from kit import Buf, ball, blade, catmull, frame, smoothstep, tube, unit, vec, write_glb  # noqa: E402

BODY, BELLY, ACCENT, WING, HORN, GLOW, EYE, PUPIL, WHITE, MOUTH, EXTRA = range(11)

SHAPES = {
    "chonk": dict(
        spine=[(-1.52, .56, .03, .03), (-1.24, .42, .07, .07), (-.96, .40, .13, .13), (-.68, .48, .24, .23),
               (-.36, .58, .38, .35), (0, .62, .44, .40), (.33, .69, .40, .38), (.54, .88, .30, .30),
               (.63, 1.08, .25, .25)],
        tail=[3.45, 2.75, 2.1, 1.5, .95, .45], mid=[4.3, 4.8, 5.25, 5.9], neck=[6.7, 7.25, 7.7],
        rings=25, n=10, head=(1.20, .64), hs=1.2, head_kind="cute",
        hind=[(.27, .52, -.38), (.36, .31, -.22), (.32, .13, -.36)], hr=(.20, .15, .105),
        front=[(.28, .56, .36), (.35, .34, .27), (.32, .12, .36)], fr=(.17, .125, .10), paw=.135,
        shoulder=(.24, .95, .16), wing=(.30, .32, .66, .62, .50), attach=(.27, .80, -.42), crest=(1.6, 6.6, 7), cs=.21),
    "drake": dict(
        spine=[(-2.35, .84, .025, .025), (-1.95, .66, .055, .055), (-1.5, .62, .095, .10), (-1.05, .74, .16, .17),
               (-.6, .92, .26, .29), (-.1, .95, .27, .32), (.42, 1.02, .31, .37), (.78, 1.30, .205, .25),
               (.97, 1.62, .15, .18), (1.06, 1.92, .135, .15)],
        tail=[3.5, 2.8, 2.15, 1.55, 1.0, .5], mid=[4.15, 4.7, 5.25, 5.85], neck=[6.6, 7.4, 8.2],
        rings=32, n=10, head=(2.02, 1.10), hs=.80, head_kind="sleek",
        hind=[(.20, .88, -.58), (.29, .53, -.36), (.26, .20, -.62)], hr=(.20, .12, .062),
        front=[(.22, .92, .44), (.30, .55, .30), (.27, .15, .42)], fr=(.155, .095, .062), paw=.10,
        shoulder=(.22, 1.28, .34), wing=(.46, .58, 1.28, 1.18, .95), attach=(.20, 1.02, -.62), crest=(1.2, 8.4, 11), cs=.20),
    "serpent": dict(
        spine=[(-2.75, .52, .02, .02), (-2.3, .38, .055, .055), (-1.85, .36, .095, .095), (-1.4, .38, .135, .135),
               (-.8, .42, .17, .17), (-.1, .44, .19, .19), (.55, .52, .195, .20), (.98, .82, .18, .19),
               (1.2, 1.18, .155, .165), (1.3, 1.46, .145, .15)],
        tail=[3.7, 3.1, 2.45, 1.8, 1.15, .55], mid=[4.3, 4.85, 5.4, 6.0], neck=[6.6, 7.35, 8.2],
        rings=38, n=8, head=(1.56, 1.32), hs=.82, head_kind="noodle",
        hind=[(.13, .40, -.80), (.24, .27, -.68), (.21, .10, -.78)], hr=(.10, .07, .05),
        front=[(.15, .50, .52), (.27, .32, .44), (.24, .11, .52)], fr=(.09, .065, .05), paw=.08,
        shoulder=(.13, .68, .50), wing=(.24, .28, .62, .56, .44), attach=(.14, .56, -.05), crest=(.8, 8.4, 15), cs=.15),
}

HEADS = {
    "cute": dict(rows=[(-.32, .12, .14, .02, .05), (-.22, .30, .33, -.01, .11), (-.03, .385, .42, -.04, .16),
                       (.14, .37, .365, -.065, .16), (.27, .295, .225, -.075, .14), (.40, .25, .15, -.07, .12),
                       (.49, .185, .105, -.06, .08), (.53, .09, .03, -.05, .03)],
                 eye=(.262, .150, .185), er=.148, yaw=40, pupil=(.62, .70), horn=(.15, .36, -.08), ear=(.33, .20, -.12)),
    "sleek": dict(rows=[(-.36, .11, .12, .02, .05), (-.24, .235, .26, -.01, .10), (-.04, .28, .33, -.03, .13),
                        (.15, .255, .28, -.05, .125), (.33, .195, .175, -.065, .105), (.52, .155, .125, -.065, .085),
                        (.68, .14, .115, -.055, .07), (.76, .07, .04, -.05, .03)],
                  eye=(.196, .135, .15), er=.118, yaw=48, pupil=(.34, .78), horn=(.13, .28, -.10), ear=(.24, .13, -.16)),
    "noodle": dict(rows=[(-.34, .11, .12, .02, .05), (-.23, .25, .27, -.01, .10), (-.03, .31, .35, -.035, .14),
                         (.14, .295, .30, -.055, .14), (.30, .225, .185, -.07, .12), (.46, .185, .13, -.065, .10),
                         (.58, .155, .11, -.055, .075), (.64, .08, .035, -.05, .03)],
                   eye=(.215, .145, .16), er=.135, yaw=44, pupil=(.46, .76), horn=(.13, .31, -.09), ear=(.27, .16, -.15)),
}


def build(breed):
    S, H = SHAPES[breed["shape"]], HEADS[SHAPES[breed["shape"]]["head_kind"]]
    b = Buf()
    keys = np.array(S["spine"], float)
    nk = len(keys) - 1
    rare = breed["rarity"]

    def spine_pt(u):
        k = catmull(keys, u)
        return vec(0, k[1], k[0]), max(k[2], .004), max(k[3], .004)

    # --- skeleton -------------------------------------------------------------------------------
    bones = [("root", -1, vec(0, 0, 0))]
    index = {"root": 0}

    def bone(name, parent, p):
        index[name] = len(bones)
        bones.append((name, index[parent], np.asarray(p, float)))

    bone("pelvis", "root", spine_pt(S["mid"][0])[0])
    chain = ["pelvis", "spine1", "spine2", "chest", "neck1", "neck2", "neck3"]
    us = S["mid"] + S["neck"]
    for i in range(1, 7):
        bone(chain[i], chain[i - 1], spine_pt(us[i])[0])
    for i, u in enumerate(S["tail"]):
        bone(f"tail{i + 1}", "pelvis" if i == 0 else f"tail{i}", spine_pt(u)[0])
    hp = vec(0, *S["head"])
    hs = S["hs"]

    def h(x, y, z):
        return hp + hs * vec(x, y, z)

    bone("head", "neck3", hp)
    bone("jaw", "head", h(0, -.03, -.04))
    ex, ey, ez = H["eye"]
    for s, sx in (("l", 1), ("r", -1)):
        bone(f"eye_{s}", "head", h(sx * ex, ey, ez))
        bone(f"lidu_{s}", "head", h(sx * ex, ey, ez))
        bone(f"lidd_{s}", "head", h(sx * ex, ey, ez))
        bone(f"ear_{s}", "head", h(sx * H["ear"][0], H["ear"][1], H["ear"][2]))
        for leg, par in (("hind", "pelvis"), ("front", "chest")):
            pts = [vec(sx * p[0], p[1], p[2]) for p in S[leg]]
            bone(f"{leg}_a_{s}", par, pts[0])
            bone(f"{leg}_b_{s}", f"{leg}_a_{s}", pts[1])
            bone(f"{leg}_c_{s}", f"{leg}_b_{s}", pts[2])

    def wspine(u):
        """Smooth bone weights at spine parameter u."""
        out = {}
        d = .38
        prev = 1.0
        if u >= us[0] - .25:
            for i in range(1, 7):
                s = smoothstep(us[i] - d, us[i] + d, u)
                out[chain[i - 1]] = prev - s
                prev = s
            out[chain[6]] = prev
        else:
            name = "pelvis"
            for i, ut in enumerate(S["tail"]):
                s = 1 - smoothstep(ut - .3, ut + .3, u)
                out[name] = prev - s
                prev = s
                name = f"tail{i + 1}"
            out[name] = prev
        return {k: v for k, v in out.items() if v > 1e-4}

    # --- body -----------------------------------------------------------------------------------
    nr, n = S["rings"], S["n"]
    ulist = [nk * (i / (nr - 1)) ** .93 for i in range(nr)]
    pts, rad = [], []
    for u in ulist:
        p, rx, ry = spine_pt(u)
        pts.append(p)
        rad.append((rx, ry))
    half = n // 2

    def body_style(i, j, k):
        d = min((j + 1) % n, n - (j + 1) % n)  # 0 = straight down, half = spine line
        if d <= 1:
            return dict(zone=BELLY, shade=(.52 if i % 2 else .40) - .05 * d, ao=.9, glow=.10 if breed["element"] in ("ember",) and rare else 0)
        t = (d - 1) / (half - 1)
        acc = 1.0 if d == half else (.45 if d == half - 1 else 0.0)
        return dict(zone=BODY, shade=.40 + .14 * t + (.03 if (i + j) % 2 else 0), acc=acc, ao=.85 + .15 * t)

    rings = tube(b, pts, rad, n, lambda i: wspine(ulist[i]), body_style, cap0=False, cap1=False, power=.94, flat=.06)

    # Glowing scale gems along the flanks.
    side_j = [half // 2 + (1 if n == 10 else 0), n - 2 - (half // 2 + (1 if n == 10 else 0))]
    cand = [i for i, u in enumerate(ulist[:-1]) if 2.4 < u < us[3] + .6]
    for q in range(breed["gems"]):
        i = cand[int((q + .5) / breed["gems"] * len(cand))]
        for j in side_j:
            k = (j + 1) % n
            quad = [rings[i][j], rings[i][k], rings[i + 1][k], rings[i + 1][j]]
            c = sum(quad) / 4
            nn = unit(c - (pts[i] + pts[i + 1]) / 2)
            hw = min(np.linalg.norm(quad[0] - quad[1]), np.linalg.norm(quad[1] - quad[2])) * (.42 if q % 2 else .52)
            du, dv = unit(quad[1] - quad[0]), unit(quad[2] - quad[1])
            tip = c + nn * hw * .42
            w = wspine((ulist[i] + ulist[i + 1]) / 2)
            cs = [c + du * hw - nn * .01, c + dv * hw * 1.25 - nn * .01, c - du * hw - nn * .01, c - dv * hw * 1.25 - nn * .01]
            for a in range(4):
                b.face([cs[a], cs[(a + 1) % 4], tip], w, zone=GLOW, glow=[.75, .75, 1.0], shade=[.4, .4, .7], out=nn)

    # --- legs -----------------------------------------------------------------------------------
    for s, sx in (("l", 1), ("r", -1)):
        for leg, rr, par in (("hind", S["hr"], "pelvis"), ("front", S["fr"], "chest")):
            A, K, C = [vec(sx * p[0], p[1], p[2]) for p in S[leg]]
            path, rd, ws = [], [], []
            up0 = vec(-sx * rr[0] * .45, rr[0] * .75, 0)
            stops = [(A + up0, rr[0] * .45, 0, 0), (A + up0 * .45, rr[0] * .92, 0, 0), (A * .72 + K * .28, rr[0], 0, 0),
                     (A * .3 + K * .7, rr[0] * .45 + rr[1] * .55, .12, 0), (K, rr[1], .5, 0),
                     (K * .65 + C * .35, rr[1] * .55 + rr[2] * .45, .9, 0), (K * .25 + C * .75, rr[2] * .95, 1, .15),
                     (C, rr[2] * 1.02, 1, .6), (C - vec(0, C[1] * .45, -.01), rr[2] * 1.1, 1, 1)]
            for p, r, wb, wc in stops:
                path.append(p)
                rd.append((r * (.86 if leg == "hind" else .9), r * 1.05))
                w = {f"{leg}_a_{s}": 1 - wb, f"{leg}_b_{s}": wb * (1 - wc), f"{leg}_c_{s}": wb * wc}
                ws.append(w)
            m = len(path)
            tube(b, path, rd, 8, lambda i: ws[i],
                 lambda i, j, k: dict(zone=BODY, shade=.52 - .02 * i + (.03 if (i + j) % 2 else 0), acc=max(0, (i - 4) / m) * .8), up=(0, 0, 1))
            # paw: rounded pad, three toes, claws
            pw = S["paw"]
            wf = {f"{leg}_c_{s}": 1.0}
            base = vec(C[0], 0, C[2])
            tube(b, [base + vec(0, pw * .50, z * pw) for z in (-1.0, -.7, .1, .8, 1.15)],
                 [(pw * .5, pw * .32), (pw * .95, pw * .5), (pw * 1.12, pw * .56), (pw * .98, pw * .46), (pw * .6, pw * .26)],
                 8, wf, lambda i, j, k: dict(zone=BODY, shade=.46, acc=.35), power=.85)
            for q in (-1, 0, 1):
                t0 = base + vec(q * pw * .66, pw * .36, pw * (.95 if q == 0 else .78))
                dr = unit(vec(q * .22, 0, 1))
                tube(b, [t0 - dr * pw * .35, t0, t0 + dr * pw * .42, t0 + dr * pw * .66],
                     [pw * .28, pw * .37, pw * .32, pw * .14], 6, wf, lambda i, j, k: dict(zone=BODY, shade=.52, acc=.35))
                blade(b, t0 + dr * pw * .55 + vec(0, -.02 * pw, 0), dr + vec(0, -.25, 0), vec(1, 0, 0), pw * .52, pw * .15, .9, 0,
                      wf, HORN, 4, 2)

    # --- wings ----------------------------------------------------------------------------------
    la, lf, l1, l2, l3 = S["wing"]
    wing_boost = 1.0 + .06 * rare
    la, lf, l1, l2, l3 = [x * wing_boost for x in (la, lf, l1, l2, l3)]
    for s, sx in (("l", 1), ("r", -1)):
        P0 = vec(sx * S["shoulder"][0], S["shoulder"][1], S["shoulder"][2])
        P1 = P0 + la * unit(vec(sx * .82, .30, -.48))
        P2 = P1 + lf * unit(vec(sx * .86, .12, .50))
        dirs = [unit(vec(sx * .955, .03, -.29)), unit(vec(sx * .70, .0, -.72)), unit(vec(sx * .26, -.02, -.97))]
        lens = [l1, l2, l3]
        bone(f"wing_a_{s}", "chest", P0)
        bone(f"wing_b_{s}", f"wing_a_{s}", P1)
        for q in range(3):
            bone(f"wing_{q + 1}_{s}", f"wing_b_{s}", P2)
        wa, wb = {f"wing_a_{s}": 1.0}, {f"wing_b_{s}": 1.0}
        th = .055 * (la + lf) / .62 ** 1
        th = min(th, .062)
        base_in = P0 - vec(sx * .10, .04, 0)
        arm = lambda i, j, k: dict(zone=BODY, shade=.52, acc=.6)
        tube(b, [base_in, P0, P0 * .5 + P1 * .5, P1], [th * 1.5, th * 1.35, th * 1.05, th * .95], 6,
             lambda i: ({"chest": .7, f"wing_a_{s}": .3} if i == 0 else wa if i < 3 else {f"wing_a_{s}": .5, f"wing_b_{s}": .5}), arm)
        tube(b, [P1, P1 * .5 + P2 * .5, P2], [th * .95, th * .8, th * .85], 6,
             lambda i: ({f"wing_a_{s}": .5, f"wing_b_{s}": .5} if i == 0 else wb), arm)
        blade(b, P2, vec(sx * .35, .45, .9), vec(1, 0, 0), th * 2.6, th * .6, .9, -.2, wb, HORN, 4, 2)

        def fpt(q, t):
            return P2 + dirs[q] * lens[q] * t + vec(0, .10 * lens[q] * np.sin(np.pi * t * .8) - .07 * lens[q] * t * t, 0)

        for q in range(3):
            tube(b, [fpt(q, t) for t in (0, .33, .67, 1.02)], [th * .7, th * .5, th * .36, th * .1], 5,
                 {f"wing_{q + 1}_{s}": 1.0}, lambda i, j, k: dict(zone=BODY, shade=.5, acc=.7))
        att = vec(sx * S["attach"][0], S["attach"][1], S["attach"][2])

        def edge(q, v):
            """Point and weights along panel edge q (3 = body side)."""
            if q < 3:
                return fpt(q, v), {f"wing_{q + 1}_{s}": 1.0}
            p = P1 + (att - P1) * v + vec(0, .05 * np.sin(np.pi * v), 0)
            sv = smoothstep(.35, .95, v)
            return p, {f"wing_a_{s}": (1 - sv), "chest": sv * .35, "spine1": sv * .65}

        nu, nv = 4, 4
        glow_edge = [0, 0, .12, .28, .4][rare]
        for q in range(3):
            def grid(iu, iv):
                u = iu / nu
                scal = 1 - (.24 if q < 2 else .20) * np.sin(np.pi * u) ** .8
                v = iv / nv * scal
                pa, wwa = edge(q, v)
                pb, wwb = edge(q + 1, v)
                p = pa * (1 - u) + pb * u
                p = p - vec(0, .05 * lens[1] * np.sin(np.pi * u) * v, 0)
                w = {k: x * (1 - u) for k, x in wwa.items()}
                for k, x in wwb.items():
                    w[k] = w.get(k, 0) + x * u
                return p, w, iv / nv

            for iu in range(nu):
                for iv in range(nv):
                    cs = [grid(iu, iv), grid(iu + 1, iv), grid(iu + 1, iv + 1), grid(iu, iv + 1)]
                    if np.linalg.norm(cs[0][0] - cs[1][0]) < 1e-5:
                        cs = cs[1:]
                    v = [c[2] for c in cs]
                    b.face([c[0] for c in cs], [c[1] for c in cs], zone=WING, wing=1.0, out=vec(0, 1, 0),
                           shade=[.62 - .16 * x + (.04 if (iu + q) % 2 else 0) for x in v], acc=[x * x * .55 for x in v],
                           glow=[glow_edge * x ** 3 for x in v])

    head(b, breed, S, H, h, hs, rare)
    crest(b, breed, S, spine_pt, wspine)
    glows = tail_tip(b, breed, S, spine_pt)
    for i, u in enumerate((S["crest"][1] - .6, (S["crest"][0] + S["crest"][1]) / 2)):
        p, _, ry = spine_pt(u)
        w = wspine(u)
        glows.append([max(w, key=w.get), list(map(float, p + vec(0, ry * 1.25, 0))), S["cs"] * 2.4])
    er, yaw = H["er"] * hs, np.radians(H["yaw"])
    meta = dict(shape=breed["shape"], eye_r=er, yaw=float(yaw), glows=glows, hs=hs,
                bones={nm: [float(x) for x in p] for nm, _, p in bones}, paw=S["paw"],
                length=float(keys[-1][0] - keys[0][0]), height=float(hp[1] + .4 * hs),
                mouth=[float(x) for x in h(0, -.08, H["rows"][-2][0])],
                spots={"head": list(map(float, h(0, H["rows"][2][2], .0))), "chin": list(map(float, h(0, -.22, .3))),
                       "back": list(map(float, spine_pt(us[1])[0] + vec(0, spine_pt(us[1])[2], 0))),
                       "belly": list(map(float, spine_pt(us[2])[0] - vec(0, spine_pt(us[2])[2], 0))),
                       "tail": list(map(float, spine_pt(S["tail"][1])[0]))})
    return b, bones, meta


def head(b, breed, S, H, h, hs, rare):
    W = {"head": 1.0}
    rows = H["rows"]
    na = 8
    # upper head: arch rings closed by the roof of the mouth
    arch = []
    for z, hw, top, my, jd in rows:
        r = []
        for j in range(na + 1):
            a = np.pi * j / na
            x = np.sign(np.cos(a)) * abs(np.cos(a)) ** .82 * hw
            y = my + (top - my) * np.sin(a) ** .86
            r.append(h(x, y, z))
        arch.append(r)
    m = len(rows)
    for i in range(m - 1):
        c = h(0, (rows[i][2] + rows[i][3] + rows[i + 1][2] + rows[i + 1][3]) / 4, (rows[i][0] + rows[i + 1][0]) / 2)
        for j in range(na):
            q = [arch[i][j], arch[i][j + 1], arch[i + 1][j + 1], arch[i + 1][j]]
            top = j in (na // 2 - 1, na // 2)
            snout = i >= m - 4
            b.face(q, W, zone=BODY, shade=.50 + (.05 if top else 0) + (.03 if (i + j) % 2 else 0),
                   acc=(.85 if top and not snout else (.35 if top else 0)), out=sum(q) / 4 - c)
        q = [arch[i][0], arch[i][-1], arch[i + 1][-1], arch[i + 1][0]]
        b.face(q, W, zone=MOUTH if i > 1 else BODY, shade=.42, out=vec(0, -1, 0))
    b.face(arch[0], W, zone=BODY, shade=.45, out=vec(0, 0, -1))
    b.face(arch[-1], W, zone=BODY, shade=.55, out=vec(0, 0, 1))

    # lower jaw
    J = {"jaw": 1.0}
    jr = []
    start = 1
    for i, (z, hw, top, my, jd) in enumerate(rows[start:]):
        r = []
        for j in range(7):
            a = np.pi * j / 6
            r.append(h(np.sign(np.cos(a)) * abs(np.cos(a)) ** .8 * hw * .93, my - .008 - jd * np.sin(a) ** .8, z - .012))
        jr.append(r)
    for i in range(len(jr) - 1):
        wj = J if i else {"head": .5, "jaw": .5}
        ww = [wj, wj, J, J]
        for j in range(6):
            q = [jr[i][j], jr[i][j + 1], jr[i + 1][j + 1], jr[i + 1][j]]
            b.face(q, ww, zone=BELLY, shade=.5 - (.05 if (i + j) % 2 else 0), out=sum(q) / 4 - h(0, -.04, rows[i + start][0] + .05))
        b.face([jr[i][0], jr[i][-1], jr[i + 1][-1], jr[i + 1][0]], ww, zone=MOUTH, shade=.36, out=vec(0, 1, 0))
    b.face(jr[-1], J, zone=BELLY, shade=.5, out=vec(0, 0, 1))
    b.face(jr[0], {"head": 1.0}, zone=BELLY, shade=.4, out=vec(0, 0, -1))
    # tongue
    tz = rows[-3][0]
    tube(b, [h(0, -.075, .06), h(0, -.07, tz * .6), h(0, -.065, tz)], [(.10 * hs, .018 * hs), (.10 * hs, .022 * hs), (.05 * hs, .012 * hs)],
         6, J, lambda i, j, k: dict(zone=EXTRA, shade=.45))
    # two small upper fangs
    fz = rows[-3][0]
    for sx in (1, -1):
        blade(b, h(sx * rows[-3][1] * .74, rows[-3][3] + .015, fz), vec(0, -1, 0), vec(1, 0, 0), .075 * hs, .022 * hs, .9, 0, W, WHITE, 4, 1)
        # nostrils
        nz, ntop = rows[-2][0], rows[-2][2]
        ball(b, h(sx * rows[-2][1] * .55, ntop * .80, nz + .012), .024 * hs, 6, 3, W, (1, .7, .8), zone=PUPIL, shade=.6)

    # eyes
    ex, ey, ez = H["eye"]
    R = H["er"] * hs
    yaw = np.radians(H["yaw"])
    for s, sx in (("l", 1), ("r", -1)):
        c = h(sx * ex, ey, ez)
        f = unit(vec(sx * np.sin(yaw), .06, np.cos(yaw)))
        r = unit(np.cross(vec(0, 1, 0), f))
        u = np.cross(f, r)
        EW = {f"eye_{s}": 1.0}
        ball(b, c, R, 14, 9, W, smooth=True, zone=WHITE, shade=.52)
        # iris looks slightly forward so both eyes read from the front
        g = unit(f + vec(-sx * .20, 0, .16))
        gr = unit(np.cross(vec(0, 1, 0), g))
        gu = np.cross(g, gr)

        def cap(ctr_dir, ax, ay, rr, zone, seg=14, glow=(0., 0.), shade=(.5, .5), ring0=0.0):
            cr = unit(np.cross(vec(0, 1, 0), ctr_dir))
            cu = np.cross(ctr_dir, cr)
            rows_ = []
            for t in (ring0, .55, 1.0) if ring0 == 0 else (ring0, 1.0):
                row = []
                for a in range(seg):
                    an = 2 * np.pi * a / seg
                    d = unit(ctr_dir + cr * np.tan(ax * t) * np.cos(an) + cu * np.tan(ay * t) * np.sin(an))
                    row.append(d)
                rows_.append(row)
            for i in range(len(rows_) - 1):
                for a in range(seg):
                    k = (a + 1) % seg
                    ds = [rows_[i][a], rows_[i][k], rows_[i + 1][k], rows_[i + 1][a]]
                    gs = [glow[i], glow[i], glow[min(i + 1, 1)], glow[min(i + 1, 1)]]
                    ss = [shade[min(i, 1)], shade[min(i, 1)], shade[1], shade[1]]
                    if i == 0 and ring0 == 0:
                        ds, gs, ss = ds[1:], gs[1:], ss[1:]
                    b.face([c + d * R * rr for d in ds], EW, zone=zone, glow=gs, shade=ss, normals=ds, out=ds[0])

        ir = .80
        cap(g, ir, ir, 1.012, PUPIL, shade=(.6, .6))
        cap(g, ir * .90, ir * .90, 1.02, EYE, glow=(.30, .12), shade=(.75, .38))
        pw, ph = H["pupil"]
        cap(g, ir * pw * .82, ir * ph * .86, 1.03, PUPIL, shade=(.5, .5))
        cap(unit(g + gu * .34 + gr * .26 * 1), .21, .23, 1.04, WHITE, 8, glow=(.55, .55), shade=(.7, .7))
        cap(unit(g - gu * .30 - gr * .24 * 1), .10, .10, 1.04, WHITE, 6, glow=(.35, .35), shade=(.7, .7))
        # lids: lunes around the eye's horizontal axis, resting open
        for lid, e0, e1, zone in ((f"lidu_{s}", 50, 250, BODY), (f"lidd_{s}", -52, -170, BODY)):
            LW = {lid: 1.0}
            nt, ne = 10, 8
            for a in range(nt):
                for k in range(ne):
                    ds = []
                    for (ta, ke) in ((a, k), (a + 1, k), (a + 1, k + 1), (a, k + 1)):
                        t = np.pi * ta / nt
                        e = np.radians(e0 + (e1 - e0) * (0 if ke == 0 else .045 if ke == 1 else (ke - 1) / (ne - 1)))
                        ds.append(np.cos(t) * r + np.sin(t) * (np.cos(e) * f + np.sin(e) * u))
                    if a == 0:
                        ds = ds[1:3] + [ds[0]]
                    elif a == nt - 1:
                        ds = [ds[0], ds[1], ds[3]]
                    b.face([c + d * R * 1.075 for d in ds], LW, zone=PUPIL if k == 0 and lid[3] == "u" else zone, acc=0 if k == 0 else .22, shade=.6 if k == 0 else .5, normals=ds, out=sum(ds))
        # cheek blush
        if S["head_kind"] != "sleek":
            cx = h(sx * (rows[4][1] * .97), .005, rows[4][0] - .035)
            ball(b, cx, .062 * hs, 8, 4, W, (.35, .62, 1), zone=EXTRA, shade=.55)
        ears(b, breed, H, h, hs, s, sx)
        horns(b, breed, H, h, hs, s, sx, W)


def ears(b, breed, H, h, hs, s, sx):
    E = {f"ear_{s}": 1.0}
    base = h(sx * H["ear"][0] * .86, H["ear"][1], H["ear"][2])
    kind = breed["ears"]
    if kind == "round":
        blade(b, base, vec(sx, .55, -.25), vec(0, .5, 1), .34 * hs, .15 * hs, .28, .0, E, BODY, 6, 5, profile="leaf", acc=.5)
        blade(b, base + vec(sx * .02, .0, .022) * hs, vec(sx, .55, -.22), vec(0, .5, 1), .27 * hs, .09 * hs, .30, .0, E, EXTRA, 6, 4, profile="leaf")
    elif kind == "leaf":
        blade(b, base, vec(sx, .35, -.5), vec(0, 1, .2), .50 * hs, .15 * hs, .16, -.18, E, ACCENT, 4, 5, profile="leaf", bend=vec(0, 1, 0), shade=(.4, .8), glow=(0, .25))
    elif kind == "long":
        for k, (ln, up) in enumerate(((.95, .30), (.6, -.05))):
            blade(b, base - vec(0, .05 * k, 0), vec(sx * .8, up + .25, -1), vec(0, 1, 0), ln * hs, .09 * hs, .22, .22, E, WING, 4, 6,
                  profile="leaf", bend=vec(0, 1, 0), glow=(0, .9), shade=(.45, .7))
    elif kind == "mane":
        for k, (ln, up, bk) in enumerate(((.46, .75, -.6), (.56, .30, -.8), (.50, -.15, -.9), (.36, -.6, -.8))):
            blade(b, base + vec(0, -.05 * k, -.02 * k) * hs, vec(sx * .75, up, bk), vec(0, 1, .4), ln * hs, .10 * hs, .3, -.12, E,
                  ACCENT if k % 2 else WING, 4, 4, profile="leaf", glow=(0, .55), shade=(.45, .75))
    else:  # fin: three webbed spines
        dirs = [vec(sx * .8, .85, -.55), vec(sx * .95, .30, -.75), vec(sx * .8, -.25, -.75)]
        ln = [.46, .44, .30]
        tips = [base + unit(d) * l * hs for d, l in zip(dirs, ln)]
        for d, l in zip(dirs, ln):
            blade(b, base, d, vec(0, 0, 1), l * hs * 1.04, .028 * hs, .9, 0, E, BODY, 4, 2, acc=.8)
        for a, c in ((0, 1), (1, 2)):
            mid = (tips[a] + tips[c]) / 2 * .80 + base * .20
            for q in ([base, tips[a], mid], [base, mid, tips[c]]):
                b.face(q, E, zone=WING, shade=[.4, .62, .55], glow=[0, .15, .08], wing=1.0, out=vec(sx * .4, 0, 1))


def horns(b, breed, H, h, hs, s, sx, W):
    x, y, z = H["horn"]
    p = h(sx * x, y * .90, z)
    k = breed["horns"]
    glow = [0, .1, .35, .6, .6][breed["rarity"]]
    X = vec(sx, 0, 0)
    if k == "nub":
        blade(b, p, vec(sx * .35, 1, -.35), X, .24 * hs, .070 * hs, 1, -.15, W, HORN, 6, 4, shade=(.38, .62))
    elif k == "antler":
        d = vec(sx * .55, 1, -.55)
        tip = blade(b, p, d, X, .44 * hs, .048 * hs, 1, .22, W, HORN, 5, 5, bend=vec(sx, .2, 0))
        blade(b, p + unit(d) * .17 * hs, vec(sx * .1, .8, .7), X, .20 * hs, .034 * hs, 1, 0, W, HORN, 5, 2)
        blade(b, p + unit(d) * .27 * hs + X * .02, vec(sx * 1, .5, -.2), X, .18 * hs, .030 * hs, 1, 0, W, HORN, 5, 2)
        ball(b, tip, .045 * hs, 6, 4, W, zone=GLOW, glow=.9, shade=.6)
    elif k == "rock":
        blade(b, p, vec(sx * .5, 1, -.2), X, .24 * hs, .11 * hs, .9, 0, W, HORN, 5, 2, shade=(.35, .55))
        blade(b, p + vec(sx * .10, -.05, -.05) * hs, vec(sx * 1, .7, -.3), X, .15 * hs, .08 * hs, .9, 0, W, GLOW, 5, 2, glow=(.3, .9))
    elif k == "bolt":
        pts = [p, p + vec(sx * .10, .20, -.10) * hs, p + vec(sx * .04, .24, -.22) * hs, p + vec(sx * .20, .52, -.40) * hs]
        tube(b, [pts[0], pts[0] * .5 + pts[1] * .5, pts[1], pts[2], pts[2] * .5 + pts[3] * .5, pts[3]],
             [.055 * hs, .05 * hs, .045 * hs, .05 * hs, .03 * hs, 1e-7], 4, W,
             lambda i, j, k_: dict(zone=HORN if i < 2 else GLOW, glow=0 if i < 2 else .85, shade=.5), up=(0, 0, 1), phase=0)
    elif k == "swept":
        blade(b, p, vec(sx * .35, .55, -1), X, .72 * hs, .062 * hs, 1, .30, W, HORN, 6, 7, bend=vec(sx * .1, 1, .1), shade=(.32, .66))
        blade(b, p + vec(sx * .07, -.09, -.03) * hs, vec(sx * .7, .1, -1), X, .34 * hs, .038 * hs, 1, .2, W, HORN, 5, 4, bend=vec(0, 1, 0))
    elif k == "crystal":
        for ln, w, d in ((.56, .060, vec(sx * .35, .9, -.8)), (.34, .046, vec(sx * .75, .8, -.5)), (.26, .040, vec(sx * .15, 1, -.1))):
            blade(b, p, d, X, ln * hs, w * hs, 1, 0, W, GLOW if ln > .5 else HORN, 6, 5, profile="crystal", glow=(.05, .95 if ln > .5 else .5), shade=(.3, .7))
    elif k == "moon":
        c = h(0, y + .30, z - .04)
        pts, rd = [], []
        for i in range(8):
            a = np.radians(-88 + 100 * i / 7)
            pts.append(c + .25 * hs * vec(sx * np.cos(a), np.sin(a), 0))
            rd.append((.008 + .058 * hs * np.cos((i / 7) * np.pi / 2) ** .8, .045 * hs * np.cos((i / 7) * np.pi / 2) ** .8 + .001))
        tube(b, pts, rd, 6, W, lambda i, j, k_: dict(zone=GLOW, glow=.75, shade=.6), up=(0, 0, 1))
    elif k == "crown":
        blade(b, p, vec(sx * .5, .6, -1), X, .74 * hs, .066 * hs, 1, .34, W, HORN, 6, 7, bend=vec(0, 1, .25), shade=(.4, .72), glow=(0, .35))
        for q, (dx, ln) in enumerate(((.0, .38), (.5, .30), (.95, .22))):
            if q == 0 and sx < 0:
                continue
            blade(b, h(sx * (.02 + dx * .14), y * .97 - .03 * q, z + .06), vec(sx * dx * .7, 1, -.25), X, ln * hs, .042 * hs, .6, 0, W,
                  GLOW, 4, 4, profile="crystal", glow=(.35, 1.0))


def crest(b, breed, S, spine_pt, wspine):
    u0, u1, cnt = S["crest"]
    kind = breed["crest"]
    g = .55 + .1 * breed["rarity"]
    for q in range(cnt):
        t = q / (cnt - 1)
        u = u0 + (u1 - u0) * t
        p, rx, ry = spine_pt(u)
        q0, q1 = spine_pt(u - .05)[0], spine_pt(u + .05)[0]
        fwd = unit(q1 - q0)
        up = unit(np.cross(fwd, vec(1, 0, 0)))
        base = p + up * ry * .90
        size = S["cs"] * (.55 + .75 * np.sin(np.pi * (t * .8 + .12)))
        w = wspine(u)
        if kind == "flame":
            blade(b, base, up * 1 - fwd * .75, fwd, size * 1.45, size * .36, .55, .32, w, GLOW, 4, 5, profile="flame",
                  glow=(.35, 1.0), shade=(.25, .75), bend=up)
        elif kind == "leaf":
            blade(b, base, up - fwd * .7, vec(1, 0, 0) if q % 2 else fwd, size * 1.35, size * .42, .2, .18, w,
                  WING if q % 2 else ACCENT, 4, 4, profile="leaf", shade=(.4, .8), glow=(0, .2), bend=up)
            if q in (cnt // 2, cnt - 3) or (breed["shape"] == "drake" and q % 3 == 0):
                fc = base + vec((.10 if q % 2 else -.10) * (rx / .3), -.01, .02)
                for a in range(5):
                    an = 2 * np.pi * a / 5
                    blade(b, fc, up * .45 + vec(np.cos(an), 0, np.sin(an)), np.cross(up, vec(np.cos(an), 0, np.sin(an))), size * .55,
                          size * .24, .3, 0, w, EXTRA, 4, 3, profile="leaf", shade=(.5, .75))
                ball(b, fc + up * size * .16, size * .16, 6, 4, w, zone=GLOW, glow=.8)
        elif kind == "crystal":
            blade(b, base - up * .02, up - fwd * .55, fwd, size * 1.4, size * .26, .85, 0, w, GLOW, 6, 5, profile="crystal", glow=(.10, g + .2), shade=(.3, .7))
            if q % 2 and breed["rarity"] >= 2:
                for sx in (1, -1):
                    blade(b, base + vec(sx * rx * .35, -.03, 0), up - fwd * .4 + vec(sx * .8, 0, 0), fwd, size * .8, size * .18, .85, 0, w,
                          HORN, 6, 5, profile="crystal", glow=(0, .45), shade=(.35, .65))
        elif kind == "bolt":
            blade(b, base, up - fwd * (1.0 if q % 2 else .45), fwd, size * (1.35 if q % 2 else 1.0), size * .34, .35, 0, w,
                  GLOW if q % 2 else ACCENT, 4, 2, glow=(.3, 1.0) if q % 2 else (0, 0), shade=(.4, .7))
        elif kind == "rock":
            blade(b, base - up * .04, up - fwd * .3, fwd, size * 1.0, size * .52, .8, 0, w, HORN, 5, 2, shade=(.32, .58))
            if q % 2 == 0:
                sx = 1 if q % 4 == 0 else -1
                blade(b, base + vec(sx * rx * .4, -.03, 0), up + vec(sx * .7, 0, .2), fwd, size * .75, size * .2, .9, 0, w, GLOW, 6, 5,
                      profile="crystal", glow=(.2, .95), shade=(.35, .7))
        elif kind == "star":
            blade(b, base, up - fwd * .9, fwd, size * 1.0, size * .30, .3, .2, w, WING, 4, 3, glow=(0, .5), bend=up)
            if q % 2:
                c = base + up * size * 1.25
                for d in (up, -up, fwd, -fwd):
                    blade(b, c, d, vec(1, 0, 0) if abs(np.dot(d, up)) > .5 else up, size * .42, size * .13, .8, 0, w, GLOW, 4, 1, glow=(1, 1), shade=(.7, .6))


def tail_tip(b, breed, S, spine_pt):
    p, _, _ = spine_pt(0)
    d = unit(p - spine_pt(.35)[0])
    W = {"tail6": 1.0}
    up = vec(0, 1, 0)
    X = vec(1, 0, 0)
    k = breed["tail"]
    c = S["cs"] * (1.25 if S["n"] == 10 else 1.5)
    base = p - d * .05
    if k == "flame":
        for ln, w, tilt, x in ((2.1, .52, .5, 0), (1.35, .36, .1, .5), (1.35, .36, .1, -.5), (1.0, .32, 1.2, 0)):
            blade(b, base, d + up * tilt + X * x, X if x == 0 else up, c * ln, c * w, .75, .25, W, GLOW, 5, 5, profile="flame",
                  glow=(.55, 1.0), shade=(.25, .8), bend=up)
    elif k == "leaf":
        for ln, w, x, y in ((2.0, .55, 0, .2), (1.5, .42, .8, .15), (1.5, .42, -.8, .15)):
            blade(b, base, d + X * x + up * y, X if x == 0 else unit(np.cross(d + X * x, up)), c * ln, c * w, .16, .15, W, WING if x else ACCENT, 4, 5,
                  profile="leaf", shade=(.4, .85), glow=(0, .35), bend=up)
        ball(b, base + d * c * .2 + up * c * .22, c * .22, 6, 4, W, zone=GLOW, glow=.9)
    elif k == "crystal":
        for ln, w, x, y in ((2.0, .34, 0, .15), (1.25, .25, .7, .2), (1.25, .25, -.7, .2), (1.1, .24, 0, 1.0), (.95, .22, 0, -.6)):
            blade(b, base, d + X * x + up * y, X, c * ln, c * w, 1, 0, W, GLOW if ln > 1.2 else HORN, 6, 5, profile="crystal", glow=(.15, 1.0), shade=(.3, .7))
    elif k == "bolt":
        r = unit(np.cross(d, X))
        pts = [base, base + d * c * .75 + r * c * .35, base + d * c * .65 - r * c * .15, base + d * c * 1.5 + r * c * .3, base + d * c * 1.38 - r * c * .12,
               base + d * c * 2.4 + r * c * .1]
        tube(b, pts, [c * .12, c * .30, c * .30, c * .22, c * .22, 1e-7], 4, W, lambda i, j, q: dict(zone=GLOW, glow=.9, shade=.6), up=(1, 0, 0), phase=0)
    elif k == "rock":
        ball(b, base + d * c * .55, c * .80, 7, 4, W, (1, .92, 1.05), zone=HORN, shade=.45)
        for v in ((1, .4, 0), (-1, .4, 0), (0, 1, .3), (.5, .5, -1), (-.5, .5, -1), (0, -.6, -.8)):
            blade(b, base + d * c * .55 + unit(vec(*v)) * c * .55, vec(*v), up if abs(v[1]) < .9 else X, c * .75, c * .22, 1, 0, W, GLOW, 6, 5,
                  profile="crystal", glow=(.2, 1.0), shade=(.35, .7))
    elif k == "moon":
        ctr = base + d * c * 1.0
        pts, rd = [], []
        for i in range(13):
            a = np.radians(-60 + 300 * i / 12)
            pts.append(ctr + c * .85 * (-d * np.cos(a) * -1 + up * np.sin(a)))
            s = np.sin(np.pi * i / 12) ** .7 if 0 < i < 12 else 0
            rd.append((max(c * .22 * s, 1e-7), max(c * .30 * s, 1e-7)))
        tube(b, pts, rd, 6, W, lambda i, j, q: dict(zone=GLOW, glow=.85, shade=.65), up=(1, 0, 0))
    elif k == "sun":
        ctr = base + d * c * .8
        ball(b, ctr, c * .55, 10, 6, W, (.6, 1, 1), zone=GLOW, glow=1.0, shade=.7)
        r = unit(np.cross(d, X))
        for a in range(10):
            an = 2 * np.pi * a / 10
            v = d * np.cos(an) + r * np.sin(an)
            blade(b, ctr + v * c * .5, v, X, c * (1.0 if a % 2 == 0 else .6), c * .2, .7, 0, W, GLOW if a % 2 == 0 else HORN, 4, 3, profile="flame",
                  glow=(.7, 1.0), shade=(.5, .8))
    return [["tail6", [float(x) for x in base + d * c * .8], c * 5.0]]


def srgb(hx):
    return tuple(int(hx[i:i + 2], 16) / 255 for i in (1, 3, 5))


def main():
    from modelz import ground_plane, material, mesh
    breeds = json.load(open(os.path.join(ROOT, "data", "breeds.json")))
    only = [x for x in os.environ.get("DRAGONS", "").split(",") if x]
    rigs = {}
    show = 0
    names = ["body", "belly", "accent", "wing", "horn", "glow", "eye", "pupil", "white", "mouth", "extra"]
    for br in breeds:
        b, bones, meta = build(br)
        meta["order"] = [[n, p] for n, p, _ in bones]
        rigs[br["id"]] = meta
        write_glb(os.path.join(ROOT, "assets", "models", "dragons", br["id"] + ".glb"), {"dragon": b}, bones)
        print(br["id"], "tris", len(b.idx) // 3, "bones", len(bones))
        if only and br["id"] not in only:
            continue
        V, F = np.array(b.pos), np.array(b.idx).reshape(-1, 3)
        off = vec((show % 4) * 3.4, 0, -(show // 4) * 5.0) if not only else vec(show * 3.4, 0, 0)
        show += 1
        z = np.array(b.zones)
        for q, nm in enumerate(names):
            f = F[z == q]
            if len(f):
                hx = br["pal"].get(nm, {"pupil": "#17131f", "white": "#ffffff", "mouth": "#8c2f4a"}.get(nm, "#ffffff"))
                material(f"{br['id']}_{nm}", hx, rough=.7, emissive=hx if nm == "glow" else None)
                used, inv = np.unique(f, return_inverse=True)
                mesh(f"{br['id']}_{nm}", V[used] + off, inv.reshape(-1, 3), mat=f"{br['id']}_{nm}")
    ground_plane(False)
    json.dump(rigs, open(os.path.join(ROOT, "data", "rigs.json"), "w"), separators=(",", ":"))


main()
