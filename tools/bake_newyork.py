#!/usr/bin/env python3
"""Bake the New York level for the Godot test from the HD edition's game.html.

Ports makeCity() / REAL.STYLE.newyork from asas-de-pedal-hd so the Godot level
uses the same coastline, flight loop, landmark positions and street layout.
The phone then only loads flat arrays instead of generating the city.

Usage:  python3 tools/bake_newyork.py /path/to/asas-de-pedal-hd/game.html
Writes: data/newyork_level.json  (route, landmarks, sights, bridges, settings)
        data/newyork_terrain.bin (terrain grid: heights, colours, park weight)
        data/newyork_prims.bin   (every box, roof, cone, tree... as float32 rows)
"""
import base64, io, json, math, os, struct, sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'data')
KEY = 'newyork'


# ---------------------------------------------------------------- helpers (as in game.html)
def clamp(v, a, b):
    return a if v < a else b if v > b else v


def lerp(a, b, t):
    return a + (b - a) * t


def smooth(a, b, x):
    t = clamp((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def imul(a, b):
    return ((a & 0xFFFFFFFF) * (b & 0xFFFFFFFF)) & 0xFFFFFFFF


def mulberry32(seed):
    st = [seed & 0xFFFFFFFF]

    def r():
        a = (st[0] + 0x6D2B79F5) & 0xFFFFFFFF
        st[0] = a
        t = imul(a ^ (a >> 15), 1 | a)
        t = ((t + imul(t ^ (t >> 7), 61 | t)) & 0xFFFFFFFF) ^ t
        return ((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296
    return r


def pick(r, a):
    return a[int(math.floor(r() * len(a)))]


def hexcol(h):
    h = h.lstrip('#')
    return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]


# ---------------------------------------------------------------- load the HD data
def load_data(html_path):
    with open(html_path, encoding='utf-8') as f:
        for line in f:
            if 'const DATA={' in line and '"newyork"' in line:
                s = line
                break
        else:
            sys.exit('DATA block not found in game.html')
    i = s.index('const DATA=') + len('const DATA=')
    obj, _ = json.JSONDecoder().raw_decode(s[i:])
    return obj[KEY]


def main():
    html = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, '..', '..', 'asas-de-pedal-hd', 'game.html')
    D = load_data(html)
    GEO = D['geo']
    X0, Z0, RES, W, H = GEO['X0'], GEO['Z0'], GEO['RES'], GEO['W'], GEO['H']
    LON0, LAT0, KX, KZ, Q = GEO['LON0'], GEO['LAT0'], GEO['KX'], GEO['KZ'], GEO['Q']

    def P(la, lo):
        return ((lo - LON0) * KX, -(la - LAT0) * KZ)

    img = Image.open(io.BytesIO(base64.b64decode(D['sdf']))).convert('L')
    SDF = (np.asarray(img, dtype=np.float32) - 128.0) * Q          # metres, + on land
    assert SDF.shape == (H, W)
    # The map traced the old finger piers as land; at 20 m a pixel they came out as lumpy tongues.
    # A morphological opening (shrink the land by OPEN_R, grow it back) drops anything narrower than
    # about 2 x OPEN_R and leaves a clean bulkhead line; the piers are rebuilt properly further down.
    from scipy import ndimage
    OPEN_R = 55.0
    core = SDF > OPEN_R
    d_core = ndimage.distance_transform_edt(~core) * RES
    SDF = np.where(core, SDF, OPEN_R - d_core).astype(np.float32)
    SDF_SMOOTH = ndimage.gaussian_filter(SDF, 3.0)                  # for shore normals that line piers up

    def landS(x, z):
        fx = clamp((x - X0) / RES, 0, W - 1.001)
        fz = clamp((z - Z0) / RES, 0, H - 1.001)
        i, j = int(fx), int(fz)
        u, v = fx - i, fz - j
        return lerp(lerp(SDF[j, i], SDF[j, i + 1], u), lerp(SDF[j + 1, i], SDF[j + 1, i + 1], u), v)

    LAND = D['land']

    def terrainH(x, z):
        s = landS(x, z)
        if s < 0:
            return -3 - min(-s, 200) * .05
        h = LAND * smooth(0, 10, s)
        return max(h, LAND if s > 10 else h)

    def rect(p):
        la, lo, w, l, rot = p
        x, z = P(la, lo)
        c, s = math.cos(rot), math.sin(rot)

        def f(px, pz):
            dx, dz = px - x, pz - z
            u, v = dx * c - dz * s, dx * s + dz * c
            return abs(u) < w / 2 and abs(v) < l / 2
        return f
    PARKS = [rect(p) for p in D['parks']]

    def inPark(x, z):
        return any(f(x, z) for f in PARKS)

    # ---- Central Park in its own frame: u across (+ = Fifth Avenue side), v along (+ = 59th St, - = 110th St)
    _cp = D['parks'][0]
    CPX, CPZ = P(_cp[0], _cp[1]); CPW, CPL, CPR = _cp[2], _cp[3], _cp[4]
    CPC, CPS = math.cos(CPR), math.sin(CPR)
    def cp_uv(x, z):
        dx, dz = x - CPX, z - CPZ
        return dx * CPC - dz * CPS, dx * CPS + dz * CPC
    def cp_xz(u, v):
        return CPX + u * CPC + v * CPS, CPZ - u * CPS + v * CPC
    def st(n):  # street number -> v (51 blocks over the park's length)
        return CPL / 2 - (n - 59) * CPL / 51
    # water: (name, street, u, radius across, radius along); the Lake is two overlapping ovals
    CP_PONDS = [('pond', 61, 140, 95, 55), ('lake', 73.6, -70, 110, 120), ('lake', 76.8, -175, 85, 105),
                ('turtle', 79.6, 40, 95, 32), ('reservoir', 90.8, 0, 250, 400), ('meer', 108.2, 205, 165, 85)]
    CP_MEADOWS = [(67.5, -90, 170, 135), (82.5, 25, 190, 190), (99.5, -10, 250, 170)]  # Sheep, Great Lawn, North
    def in_oval(x, z, lst, grow=0.0):
        u, v = cp_uv(x, z)
        for n, ou, ra, rb in lst:
            if ((u - ou) / (ra + grow)) ** 2 + ((v - st(n)) / (rb + grow)) ** 2 < 1: return True
        return False
    def in_pond(x, z, grow=0.0):
        return in_oval(x, z, [p_[1:] for p_ in CP_PONDS], grow)
    def in_meadow(x, z):
        return in_oval(x, z, CP_MEADOWS)

    # ------------------------------------------------------------ the flight loop (three.js CatmullRomCurve3, closed, centripetal)
    pts = [(P(la, lo)[0], y, P(la, lo)[1]) for la, lo, y in D['route']]
    n = len(pts)

    def cr_point(t):
        p = n * t
        ip = math.floor(p)
        w = p - ip
        ip += 0 if ip > 0 else (math.floor(abs(ip) / n) + 1) * n
        p0, p1, p2, p3 = pts[(ip - 1) % n], pts[ip % n], pts[(ip + 1) % n], pts[(ip + 2) % n]
        d2 = lambda a, b: sum((a[k] - b[k]) ** 2 for k in range(3))
        dt0, dt1, dt2 = d2(p0, p1) ** .25, d2(p1, p2) ** .25, d2(p2, p3) ** .25
        if dt1 < 1e-4: dt1 = 1.0
        if dt0 < 1e-4: dt0 = dt1
        if dt2 < 1e-4: dt2 = dt1
        out = []
        for k in range(3):
            x0, x1, x2, x3 = p0[k], p1[k], p2[k], p3[k]
            t1 = (x1 - x0) / dt0 - (x2 - x0) / (dt0 + dt1) + (x2 - x1) / dt1
            t2 = (x2 - x1) / dt1 - (x3 - x1) / (dt1 + dt2) + (x3 - x2) / dt2
            t1 *= dt1; t2 *= dt1
            c0, c1, c2, c3 = x1, t1, -3 * x1 + 3 * x2 - 2 * t1 - t2, 2 * x1 - 2 * x2 + t1 + t2
            out.append(c0 + c1 * w + c2 * w * w + c3 * w * w * w)
        return out

    DIV = 200
    lens = [0.0]
    prev = cr_point(0)
    for i in range(1, DIV + 1):
        cur = cr_point(i / DIV)
        lens.append(lens[-1] + math.dist(prev, cur))
        prev = cur
    total = lens[-1]

    def u_to_t(u):
        target = u * total
        lo_, hi_ = 0, DIV
        while lo_ <= hi_:
            mid = (lo_ + hi_) // 2
            if lens[mid] < target: lo_ = mid + 1
            elif lens[mid] > target: hi_ = mid - 1
            else: hi_ = mid; break
        i = hi_
        if lens[i] == target:
            return i / DIV
        seg = lens[i + 1] - lens[i]
        return (i + (target - lens[i]) / seg) / DIV

    def tangent(t):
        dl = 1e-4
        a, b = cr_point(max(0, t - dl)), cr_point(min(1, t + dl))
        d = [b[k] - a[k] for k in range(3)]
        m = math.sqrt(sum(v * v for v in d)) or 1
        return [v / m for v in d]

    STEP = 5
    NS = math.ceil(total / STEP)
    LEN = NS * STEP
    RX, RZ, RH, RB, RY = (np.zeros(NS) for _ in range(5))
    for i in range(NS):
        t = u_to_t(i / NS)
        p, tg = cr_point(t), tangent(t)
        RX[i], RZ[i], RY[i] = p[0], p[2], p[1]
        RH[i] = math.atan2(tg[0], -tg[2])
        nx, nz = -tg[2], tg[0]
        tl = math.hypot(nx, nz) or 1
        g = -1e9
        for a, b in ((0, 0), (14, 0), (-14, 0), (0, 14), (0, -14)):
            g = max(g, terrainH(p[0] + nx / tl * a + tg[0] * b, p[2] + nz / tl * a + tg[2] * b))
        RB[i] = max(p[1], g + 6 if g > 0 else 0)

    def nearestI(x, z):
        d = (RX - x) ** 2 + (RZ - z) ** 2
        i = int(np.argmin(d))
        return i, math.sqrt(d[i])

    BR = {'brooklyn': [47, 650], 'manhattanbr': [47, 600], 'williamsburg': [47, 650], 'queensboro': [64, 500]}
    bridges = []
    for fn, la, lo, hd in D['lms']:
        if fn not in BR: continue
        bi, _ = nearestI(*P(la, lo))
        if hd == 'river':
            bi, _ = nearestI(RX[bi], RZ[bi])
        bridges.append({'s': bi * STEP, 'top': BR[fn][0], 'name': fn})
    for _ in range(3):
        for i in range(NS - 1, -1, -1): RB[i] = max(RB[i], RB[(i + 1) % NS] - STEP * .42)
        for i in range(NS): RB[i] = max(RB[i], RB[(i - 1) % NS] - STEP * .6)
    c = RB.copy()
    for i in range(NS): RB[i] = max(0, max(c[(i + k) % NS] for k in range(-6, 7)))
    c = RB.copy()
    for i in range(NS): RB[i] = sum(c[(i + k) % NS] for k in range(-5, 6)) / 11

    def wrap(d):
        return ((d % LEN) + LEN) % LEN

    def pathAt(d):
        d = wrap(d)
        f = d / STEP
        i = int(math.floor(f)) % NS
        j = (i + 1) % NS
        k = f - math.floor(f)
        dh = RH[j] - RH[i]
        if dh > math.pi: dh -= 2 * math.pi
        if dh < -math.pi: dh += 2 * math.pi
        return lerp(RX[i], RX[j], k), lerp(RZ[i], RZ[j], k), RH[i] + dh * k

    # ------------------------------------------------------------ output buckets
    # every primitive: kind, x, y(base), z, sx, sy, sz, ry, r, g, b, fac
    KINDS = ['box', 'fbox', 'pyr', 'gable', 'cyl', 'cone', 'ico', 'tree', 'far']
    prims = {k: [] for k in KINDS}
    # facade and roof slices (data/facades.json); a primitive's fac = facade + 32 * roof
    _fc = json.load(open(os.path.join(OUT, 'facades.json')))
    FI = {f['name']: i for i, f in enumerate(_fc['facades'])}
    RI = {r['name']: i for i, r in enumerate(_fc['roofs'])}
    def FAC(f, r='flat'): return FI[f] + 32 * RI[r]
    def hsh(x, z):  # position hash: picks a style without disturbing the HD layout's random sequence
        v = math.sin(x * 12.9898 + z * 78.233) * 43758.5453
        return v - math.floor(v)

    BEAMS = []
    def beam(p0, p1, th, col):
        BEAMS.append((p0, p1, th, hexcol(col)))

    def add(kind, col, x, y, z, sx, sy, sz, ry=0.0, fac=0):
        r, g, b = hexcol(col) if isinstance(col, str) else col
        prims[kind].append((x, y, z, sx, sy, sz, ry, r, g, b, fac))

    def lift(x, z):
        return max(0.0, terrainH(x, z))

    # ------------------------------------------------------------ landmarks
    landmarks = []
    LMXZ = []
    FULLBR = {'brooklyn', 'manhattanbr', 'williamsburg'}
    LMR = {'liberty': 260, 'brooklyn': 300, 'manhattanbr': 300, 'williamsburg': 300, 'queensboro': 280, 'ellis': 110}
    for fn, la, lo, hd in D['lms']:
        x, z = P(la, lo)
        bi, _ = nearestI(x, z)
        LMXZ.append((x, z, LMR.get(fn, 130)))
        if fn in FULLBR:
            h = RH[bi]; cx, cz = math.cos(h), math.sin(h)
            for q in range(-640, 641, 35): LMXZ.append((x + cx * q, z + cz * q, 34))
        if hd == 'river':
            h = RH[bi]; x, z = RX[bi], RZ[bi]
        else:
            h = hd * math.pi / 180
        qx, qz, _ = pathAt(bi * STEP)
        face = math.atan2(qx - x, qz - z)
        RYb = lambda B: math.pi / 2 - B
        g = lift(x, z)
        if fn == 'liberty':
            add('ico', '#6f8f4e', x, g, z, 45, 8, 45)
            landmarks.append({'model': 'liberty', 'x': x, 'z': z, 'ry': face, 'h': 93, 'y': g + 6})
        elif fn == 'ellis':
            landmarks.append({'model': 'ellis', 'x': x, 'z': z, 'ry': face, 'len': 115, 'y': g})
        elif fn == 'clinton':
            landmarks.append({'model': 'clinton', 'x': x, 'z': z, 'ry': face, 'len': 64, 'y': g})
        elif fn == 'woolworth':
            landmarks.append({'model': 'woolworth', 'x': x, 'z': z, 'ry': RYb(h), 'h': 241, 'y': g})
        elif fn in FULLBR:
            span, Wd, col = {'brooklyn': (486, 26, '#9c968a'), 'manhattanbr': (448, 37, '#8a9cb0'), 'williamsburg': (488, 36, '#a0705a')}[fn]
            landmarks.append({'model': 'gbr_meshy', 'bridge': fn, 'x': x, 'z': z, 'h_dir': h, 'ry': RYb(h + math.pi / 2),
                              'span': span, 'width': Wd, 'tint': col, 'y': -3})
        elif fn == 'queensboro':
            # Queensboro Bridge (1909): a steel cantilever truss, built member by member. Two trusses,
            # top chords rising to peaks over the stone piers at each bank, anchor arms out over the land,
            # pinnacles on the towers. Deck at the old model's height so the rings still thread under it.
            QB_DECK, QB_W = .49 * 110 - 8, 30
            ux, uz = math.cos(h), math.sin(h)
            qry = math.atan2(-uz, ux)
            nx_, nz_ = -uz, ux
            def shore(sd):
                t = 0
                while t < 1000:
                    if terrainH(x + ux * t * sd, z + uz * t * sd) > .8: return t
                    t += 4
                return 250
            p1, p2 = -shore(-1) - 8, shore(1) + 8
            S = p2 - p1; mid = (p1 + p2) / 2; A = .42 * S
            e1, e2 = p1 - A, p2 + A
            HT, HM, HE = 64, 14, 9
            def top(t):
                if t < p1: d = (p1 - t) / A; return HE + (HT - HE) * (1 - d) ** 1.25
                if t > p2: d = (t - p2) / A; return HE + (HT - HE) * (1 - d) ** 1.25
                d = min(t - p1, p2 - t) / (S / 2); return HM + (HT - HM) * (1 - d) ** 1.7
            STEEL, STEEL2, STONE = '#8a8578', '#77736a', '#a8a192'
            yb = QB_DECK - 1.0
            def pt(t, y, o):
                return (x + ux * t + nx_ * o, y, z + uz * t + nz_ * o)
            n_pan = max(8, round((e2 - e1) / 13.5))
            ts = [e1 + (e2 - e1) * k / n_pan for k in range(n_pan + 1)]
            # make sure a panel point lands on each pier
            ts = sorted(set(ts + [p1, p2]))
            ts = [q for k, q in enumerate(ts) if k == 0 or q - ts[k - 1] > 4]
            for o in (-QB_W / 2, QB_W / 2):
                for k in range(len(ts) - 1):
                    t0, t1 = ts[k], ts[k + 1]
                    h0, h1 = top(t0), top(t1)
                    beam(pt(t0, yb, o), pt(t1, yb, o), 1.5, STEEL2)                  # bottom chord
                    beam(pt(t0, yb + h0, o), pt(t1, yb + h1, o), 1.7, STEEL)         # top chord
                    beam(pt(t0, yb, o), pt(t0, yb + h0, o), .9, STEEL)               # post
                    if k % 2 == 0 or min(h0, h1) > 24:
                        beam(pt(t0, yb, o), pt(t1, yb + h1, o), .6, STEEL2)          # diagonals
                    if k % 2 == 1 or min(h0, h1) > 24:
                        beam(pt(t0, yb + h0, o), pt(t1, yb, o), .6, STEEL2)
                beam(pt(ts[-1], yb, o), pt(ts[-1], yb + top(ts[-1]), o), .9, STEEL)
            # cross bracing over the roadway where the trusses are tall enough to clear traffic
            for k in range(len(ts) - 1):
                t0, t1 = ts[k], ts[k + 1]
                h0 = top(t0)
                if h0 > 16:
                    beam(pt(t0, yb + h0, -QB_W / 2), pt(t0, yb + h0, QB_W / 2), .7, STEEL2)
                    beam(pt(t0, yb + h0, -QB_W / 2), pt(t1, yb + top(t1), QB_W / 2), .4, STEEL2)
            # deck along the whole truss
            cx_, cz_ = x + ux * (e1 + e2) / 2, z + uz * (e1 + e2) / 2
            add('box', '#3f3c37', cx_, yb - 1.6, cz_, e2 - e1, 1.6, QB_W + 2, qry)
            # tower legs at the piers, pinnacles on top, stone piers below
            for pp in (p1, p2):
                hp = top(pp)
                for o in (-QB_W / 2, QB_W / 2):
                    for dt in (-3.5, 3.5):
                        beam(pt(pp + dt, yb, o), pt(pp + dt, yb + hp + 6, o), 2.0, STEEL)
                        tx_, _, tz_ = pt(pp + dt, 0, o)
                        add('cone', STEEL, tx_, yb + hp + 6, tz_, 1.5, 11, 1.5)
                    beam(pt(pp - 3.5, yb + hp + 2, o), pt(pp + 3.5, yb + hp + 2, o), 1.4, STEEL)
                px_, _, pz_ = pt(pp, 0, 0)
                add('box', STONE, px_, -6, pz_, 18, yb + 4.5, QB_W + 8, qry)
                add('box', '#a39c8c', px_, yb - 1.8, pz_, 20, 1.2, QB_W + 10, qry)
            # stone anchor piers at the ends, then a masonry approach down to the street
            for sd, pe in ((-1, e1), (1, e2)):
                px_, _, pz_ = pt(pe, 0, 0)
                gq = terrainH(px_, pz_)
                add('box', STONE, px_, gq, pz_, 16, yb - gq + 1, QB_W + 6, qry)
                t = pe + sd * 8; te = pe + sd * 70
                ax, az = pt((pe + te) / 2, 0, 0)[0], pt((pe + te) / 2, 0, 0)[2]
                add('box', '#6e6a62', ax, yb - 3, az, abs(te - pe), 3.2, QB_W * .82, qry)
                tt = pe + sd * 30
                while (tt - te) * sd < 0:
                    qx, _, qz = pt(tt, 0, 0); gq = max(-6, terrainH(qx, qz) - 1)
                    add('box', '#8a8478', qx, gq, qz, 7, yb - 3 - gq, QB_W * .8, qry); tt += sd * 20
        elif fn == 'liner':
            ry = -h
            def rot(lx, lz):
                c_, s_ = math.cos(ry), math.sin(ry)
                return x + lx * c_ + lz * s_, z - lx * s_ + lz * c_
            add('box', '#1e1e1e', x, 0, z, 16, 9, 110, ry); add('box', '#8c2f1f', x, 0, z, 16.3, 2, 110.3, ry)
            add('box', '#efe9da', x, 9, z, 12, 5, 62, ry); add('box', '#efe9da', x, 14, z, 9, 4, 38, ry)
            for lz in (-24, -8, 8, 24):
                fx, fz = rot(0, lz)
                add('cyl', '#d9a040', fx, 18, fz, 2.6, 10, 2.6); add('cyl', '#1e1e1e', fx, 28, fz, 2.65, 2, 2.65)

    # ------------------------------------------------------------ distance to the flight line (coarse raster, two-pass chamfer)
    TW, TH = W * RES, H * RES
    DC = 40
    DW, DH = math.ceil(TW / DC) + 1, math.ceil(TH / DC) + 1
    DD = np.full((DH, DW), 1e9)
    for i in range(0, NS, 2):
        cx, cz = round((RX[i] - X0) / DC), round((RZ[i] - Z0) / DC)
        if 0 <= cx < DW and 0 <= cz < DH: DD[cz, cx] = 0
    s2 = DC * 1.414
    for _ in range(2):
        for zz in range(DH):
            for xx in range(DW):
                v = DD[zz, xx]
                if xx: v = min(v, DD[zz, xx - 1] + DC)
                if zz: v = min(v, DD[zz - 1, xx] + DC)
                if xx and zz: v = min(v, DD[zz - 1, xx - 1] + s2)
                if zz and xx < DW - 1: v = min(v, DD[zz - 1, xx + 1] + s2)
                DD[zz, xx] = v
        for zz in range(DH - 1, -1, -1):
            for xx in range(DW - 1, -1, -1):
                v = DD[zz, xx]
                if xx < DW - 1: v = min(v, DD[zz, xx + 1] + DC)
                if zz < DH - 1: v = min(v, DD[zz + 1, xx] + DC)
                if xx < DW - 1 and zz < DH - 1: v = min(v, DD[zz + 1, xx + 1] + s2)
                if zz < DH - 1 and xx: v = min(v, DD[zz + 1, xx - 1] + s2)
                DD[zz, xx] = v

    def rdist(x, z):
        return DD[clamp(round((z - Z0) / DC), 0, DH - 1), clamp(round((x - X0) / DC), 0, DW - 1)]

    # ------------------------------------------------------------ terrain mesh grid (baked for the phone)
    MSX, MSZ = 400, 480
    MDX, MDZ = TW / MSX, TH / MSZ
    hgrid = np.zeros((MSZ + 1, MSX + 1), np.float32)
    for j in range(MSZ + 1):
        for i in range(MSX + 1):
            hgrid[j, i] = terrainH(X0 + i * MDX, Z0 + j * MDZ)

    def meshH(x, z):
        fx, fz = (x - X0) / MDX, (z - Z0) / MDZ
        i, j = int(math.floor(fx)), int(math.floor(fz))
        u, v = fx - i, fz - j
        i = clamp(i, 0, MSX - 1); j = clamp(j, 0, MSZ - 1)
        return lerp(lerp(hgrid[j, i], hgrid[j, i + 1], u), lerp(hgrid[j + 1, i], hgrid[j + 1, i + 1], u), v)

    LANDC, PARKC, QUAY, BED, ROCK, MEADOWC, STREETC = (np.array(hexcol(c)) for c in ('#8a857a', '#5f7d45', '#a39b8a', '#2f4f52', '#7a7464', '#86a45a', '#6f6a61'))
    tcol = np.zeros((MSZ + 1, MSX + 1, 3), np.float32)
    tpark = np.zeros((MSZ + 1, MSX + 1), np.float32)
    for j in range(MSZ + 1):
        for i in range(MSX + 1):
            x, z = X0 + i * MDX, Z0 + j * MDZ
            s = landS(x, z)
            bare = rdist(x, z) > 2850
            if s < 0: c = BED
            elif s < 4: c = QUAY                                  # stone bulkhead
            elif bare:
                c = PARKC * .7 + LANDC * .3; tpark[j, i] = .8
            elif s < 18: c = STREETC                              # waterfront street (South St / West St)
            elif inPark(x, z):
                c = MEADOWC if in_meadow(x, z) else PARKC; tpark[j, i] = .5 if in_meadow(x, z) else .7
            else:
                c = LANDC * (1 + math.sin(x * .05) * math.cos(z * .043) * .025)
            tcol[j, i] = c

    # ------------------------------------------------------------ the streets (same rules and random stream as the HD build)
    rnd = mulberry32(1926)
    GRID, DENS, SETBACK, PORT = 34, .85, 16, 70
    MAN = [(40.700, -74.018), (40.710, -74.016), (40.740, -74.011), (40.770, -73.996), (40.802, -73.972), (40.802, -73.930),
           (40.776, -73.941), (40.752, -73.966), (40.733, -73.972), (40.712, -73.977), (40.706, -74.000)]
    MANP = [P(a, b) for a, b in MAN]

    def inManhattan(x, z):
        c_ = False
        j = len(MANP) - 1
        for i in range(len(MANP)):
            xi, zi = MANP[i]; xj, zj = MANP[j]
            if ((zi > z) != (zj > z)) and (x < (xj - xi) * (z - zi) / (zj - zi) + xi): c_ = not c_
            j = i
        return c_

    RS = [(RX[i], RZ[i]) for i in range(0, NS, 3)]

    def nearRoute(x, z, r):
        for a, c_ in RS:
            if abs(a - x) < r and abs(c_ - z) < r and math.hypot(a - x, c_ - z) < r: return True
        return False

    # the take-off strip (start at 60 m along the loop): nothing stands on it
    starts = [60]
    FH = {}
    for fa in [d - 170 for d in starts]:
        for o in range(0, 441, 10):
            px, pz, _ = pathAt(fa + o)
            FH.setdefault((math.floor(px / 60), math.floor(pz / 60)), []).append((px, pz))

    def nearStart(x, z):
        cx, cz = math.floor(x / 60), math.floor(z / 60)
        for i in range(-2, 3):
            for j in range(-2, 3):
                for a, c_ in FH.get((cx + i, cz + j), ()):
                    if math.hypot(a - x, c_ - z) < 82: return True
        return False

    CAND = []
    gx = X0
    while gx < X0 + TW:
        gz = Z0
        while gz < Z0 + TH:
            x = gx + (rnd() - .5) * GRID * .35
            z = gz + (rnd() - .5) * GRID * .35
            rd = rdist(x, z)
            k = rnd()
            gz += GRID
            if rd > 2800 or landS(x, z) < SETBACK or inPark(x, z) or k > DENS: continue
            g4 = GRID * .4
            if meshH(x, z) < 1.5 or meshH(x + g4, z) < 1.5 or meshH(x - g4, z) < 1.5 or meshH(x, z + g4) < 1.5 or meshH(x, z - g4) < 1.5: continue
            CAND.append((rd + rnd() * 120, x, z))
        gx += GRID
    CAND.sort(key=lambda a: a[0])

    def pBlock(x, y0, z, ry, w, h, d, col, fac):
        add('fbox', col, x, y0, z, w, h, d, ry, fac)
        add('fbox', col, x, y0 + h, z, w + .5, .8, d + .5, ry, fac)

    def pDeco(x, y0, z, ry, w, h, col, fac, c2='#c9a54a'):
        add('fbox', col, x, y0, z, w, h * .68, w, ry, fac)
        add('box', c2, x, y0 + h * .68, z, w * 1.04, h * .025, w * 1.04, ry)
        add('fbox', col, x, y0 + h * .7, z, w * .74, h * .17, w * .74, ry, fac)
        add('fbox', col, x, y0 + h * .87, z, w * .48, h * .1, w * .48, ry, fac)
        add('cone', c2, x, y0 + h * .97, z, w * .1, h * .16, w * .1)

    def pHouse(x, y0, z, ry, wall, roof, w, d, h, fac):
        add('fbox', wall, x, y0, z, w, h, d, ry, fac)
        add('pyr', roof, x, y0 + h, z, w * 1.15, h * .55, d * 1.15, ry)

    OBS = []
    MAXB = 3400
    nb = 0
    ci = 0
    LA0 = LAT0
    while ci < len(CAND):
        rd, x, z = CAND[ci]
        if nb >= MAXB: break
        ci += 1
        if rd < 90 and nearRoute(x, z, 42): continue
        if nearStart(x, z): continue
        if any(math.hypot(a - x, c_ - z) < r for a, c_, r in LMXZ): continue
        g = lift(x, z)
        s0 = landS(x, z)
        if s0 < SETBACK + 38:
            gx_ = landS(x + 6, z) - landS(x - 6, z); gz_ = landS(x, z + 6) - landS(x, z - 6)
            ry = math.atan2(-gx_, -gz_)
            w = 34 + rnd() * 26; h = 8 + rnd() * 7; d = 16 + rnd() * 8
            col = pick(rnd, ['#6a3a2e', '#7a4a3a', '#5a4a40', '#8a5a44'])
            add('fbox', col, x, g, z, w, h, d, ry, FAC('warehouse'))
            add('fbox', col, x, g + h, z, w + .5, .8, d + .5, ry, FAC('warehouse'))
            nb += 1
            continue
        ry = -.506
        if inManhattan(x, z):
            la = LA0 - z / KZ
            tall = la < 40.715 or (40.745 < la < 40.765)
            h = 40 + rnd() ** 1.4 * 170 if tall else 18 + rnd() * 30
            w = 16 + rnd() * 14
            col = pick(rnd, ['#c9bfae', '#b5a892', '#d8cbb0', '#9a8e7e', '#c4a890'])
            q = hsh(x, z)
            if h > 70 and rnd() < .55:
                pDeco(x, g, z, ry, w, h, col, FAC('ny_deco' if q < .5 else 'ny_deco_dark'))
            else:
                d = w * (.8 + rnd() * .4); rnd()
                if h > 70: f = 'ny_deco' if q < .35 else ('ny_deco_dark' if q < .7 else 'ny_brick')
                elif h > 36: f = 'ny_brick' if q < .55 else 'ny_castiron'
                else: f = ('ny_brick', 'ny_castiron', 'ny_brownstone')[int(q * 3)]
                pBlock(x, g, z, ry, w, h, d, col, FAC(f))
        else:
            wall = pick(rnd, ['#8a4a3a', '#94523e', '#7a4a3a'])
            w = 9 + rnd() * 5; h = 8 + rnd() * 5
            pHouse(x, g, z, ry, wall, '#4a4a50', w, 12, h, FAC('ny_brownstone' if hsh(x, z) < .6 else 'ny_brick', 'slate'))
        nb += 1

    # beyond the detailed streets, the cheap carpet of blocks out to the horizon
    MAXF = 16000
    nf = 0
    FARC = ['#8a5040', '#a89a86', '#9a8e7e', '#c9bfae']
    while ci < len(CAND) and nf < MAXF:
        rd, x, z = CAND[ci]
        ci += 1
        if rd < 90 and nearRoute(x, z, 42): continue
        if nearStart(x, z): continue
        if any(math.hypot(a - x, c_ - z) < r for a, c_, r in LMXZ): continue
        man = inManhattan(x, z)
        h = 25 + rnd() ** 1.5 * 140 if man else 10 + rnd() * 16
        w = GRID * (.55 + rnd() * .3)
        d = w * (.8 + rnd() * .4)
        col = [min(1, max(0, v * (1 + (rnd() - .5) * .16))) for v in hexcol(pick(rnd, FARC))]
        add('far', col, x, terrainH(x, z) - 1, z, w, h, d, -.506, FAC('ny_brick' if (not man or hsh(x, z) < .6) else 'ny_castiron') if man else FAC('ny_brownstone'))
        nf += 1

    # finger piers: regular rows square to the bulkhead, a deck, a long shed under a pitched roof and a
    # headhouse on the street end (the 1920s waterfront in the aerial photos)
    def landS_smooth(x, z):
        fx = clamp((x - X0) / RES, 0, W - 1.001); fz = clamp((z - Z0) / RES, 0, H - 1.001)
        i, j = int(fx), int(fz); u, v = fx - i, fz - j
        G = SDF_SMOOTH
        return lerp(lerp(G[j, i], G[j, i + 1], u), lerp(G[j + 1, i], G[j + 1, i + 1], u), v)
    RSH = [(RX[i], RZ[i], RY[i]) for i in range(0, NS, 3)]
    def route_low(x, z, r, hmax):
        for a, c_, hy in RSH:
            if abs(a - x) < r and abs(c_ - z) < r and hy < hmax and math.hypot(a - x, c_ - z) < r: return True
        return False
    BRS = ('brooklyn', 'manhattanbr', 'williamsburg', 'queensboro')
    BRXZ = [P(la, lo) for fn, la, lo, hd in D['lms'] if fn in BRS]
    LMNB = [P(la, lo) + (LMR.get(fn, 130) * .7,) for fn, la, lo, hd in D['lms'] if fn not in BRS]
    prng = mulberry32(1898)
    SHEDC = ['#b5ad9c', '#a39b8a', '#8c8778', '#7f8b7a', '#9c9282', '#b0a48c']
    ROOFC = ['#a39e92', '#8f8b82', '#b3ad9f', '#7d8580', '#9a948a']
    np_ = 0
    done = []
    cand = []
    for j in range(1, H - 1):
        for i in range(1, W - 1):
            if SDF[j, i] > 0 and min(SDF[j, i - 1], SDF[j, i + 1], SDF[j - 1, i], SDF[j + 1, i]) <= 0:
                x, z = X0 + i * RES, Z0 + j * RES
                if rdist(x, z) < 2600: cand.append((x, z))
    for x, z in cand:
        if np_ >= 900: break
        if any(abs(a - x) < 96 and abs(c_ - z) < 96 and math.hypot(a - x, c_ - z) < 96 for a, c_ in done): continue
        gx_ = landS_smooth(x + 10, z) - landS_smooth(x - 10, z); gz_ = landS_smooth(x, z + 10) - landS_smooth(x, z - 10)
        gl = math.hypot(gx_, gz_)
        if gl < 1e-3: continue
        dx, dz = -gx_ / gl, -gz_ / gl                                # out into the water
        k = 0
        while landS(x, z) > 0 and k < 12: x += dx * 3; z += dz * 3; k += 1   # walk out to the bulkhead
        x -= dx * 2; z -= dz * 2
        t = 8
        while t < 1400:
            if landS(x + dx * t, z + dz * t) > 0: break
            t += 10
        L = min(150 + prng() * 90, t * .3)                           # at most a third of the channel
        if L < 70: continue
        Wd = 24 + prng() * 9
        ok = True
        t = 4
        while t <= L and ok:
            px, pz = x + dx * t, z + dz * t
            if landS(px, pz) > (3 if t < 25 else -5) or nearStart(px, pz) or route_low(px, pz, 45, 22): ok = False; break
            for o in (-.5, .5):
                if landS(px - dz * Wd * o, pz + dx * Wd * o) > (4 if t < 25 else -4): ok = False
            t += 12
        if not ok: continue
        if any(math.hypot(a - x, c_ - z) < r for a, c_, r in LMNB): continue
        if any(math.hypot(a - x, c_ - z) < 110 for a, c_ in BRXZ): continue
        if inPark(x, z): continue
        ry = math.atan2(-dz, dx)
        cx, cz = x + dx * L / 2, z + dz * L / 2
        add('box', '#5b5047', cx, -1.6, cz, L, 3.3, Wd, ry)                            # deck on its piles
        col = SHEDC[int(prng() * len(SHEDC))]
        sh = L - 22; sx_, sz_ = x + dx * (20 + sh / 2), z + dz * (20 + sh / 2)
        hs = 8 + prng() * 3
        add('box', col, sx_, 1.7, sz_, sh, hs, Wd * .84, ry)                           # shed
        add('gable', ROOFC[int(prng() * len(ROOFC))], sx_, 1.7 + hs, sz_, sh, 2.6, Wd * .9, ry)  # roof
        hx, hz = x + dx * 12, z + dz * 12
        add('fbox', '#c9c1ae', hx, 1.7, hz, 16, hs + 6, Wd * .96, ry, FAC('lon_portland'))  # headhouse
        add('box', '#8a8476', hx, 7.7 + hs, hz, 17, .8, Wd, ry)
        done.append((x, z)); np_ += 1

    PONDS_OUT = []

    def build_central_park():
        """Drives, water, meadows, woods, edge rows and a couple of buildings, in the park's own frame."""
        prng = mulberry32(1857)
        g0 = LAND
        ry = CPR  # box x axis runs across the park, z along it
        def seg(u0, v0, u1, v1, wdt, col, lift=.12):
            x0, z0 = cp_xz(u0, v0); x1, z1 = cp_xz(u1, v1)
            L = math.hypot(x1 - x0, z1 - z0)
            add('box', col, (x0 + x1) / 2, g0 + lift - .3, (z0 + z1) / 2, L + 1, .3, wdt, math.atan2(-(z1 - z0), x1 - x0))
        # the loop drive: West Drive and East Drive joined at both ends, gently winding
        U, V0, V1, R = 325, CPL / 2 - 70, -CPL / 2 + 90, 230
        loop = []
        n = 360
        for k in range(n):
            a = k / n * 2 * math.pi
            # a rounded rectangle traced by angle
            cu, cv = math.cos(a), math.sin(a)
            u = max(-1, min(1, cu * 1.6)) * (U - R) + cu * R
            v = (V0 + V1) / 2 + (max(-1, min(1, cv * 1.6)) * ((V0 - V1) / 2 - R) + cv * R)
            u += 22 * math.sin(v / 170)
            loop.append((u, v))
        for k in range(n):
            (u0, v0), (u1, v1) = loop[k], loop[(k + 1) % n]
            seg(u0, v0, u1, v1, 8, '#c9bd9c')
        PATH = list(loop)
        # the four crosstown transverse roads
        for sn in (65, 79, 86, 97):
            v = st(sn)
            for k in range(16):
                u0, u1 = -CPW / 2 + k * CPW / 16, -CPW / 2 + (k + 1) * CPW / 16
                seg(u0, v + 8 * math.sin(k * .7), u1, v + 8 * math.sin((k + 1) * .7), 9, '#8f897c')
                PATH.append((u0, v))
        # water bodies (built in Godot as smooth ovals) with a stone rim for the Reservoir
        for name, sn, ou, ra, rb in CP_PONDS:
            x, z = cp_xz(ou, st(sn))
            PONDS_OUT.append({'x': x, 'z': z, 'rx': ra, 'rz': rb, 'ry': CPR, 'y': g0, 'rim': name == 'reservoir'})
        # Belvedere Castle on Vista Rock, Bethesda Terrace and fountain on the Lake
        bx, bz = cp_xz(25, st(79.1))
        add('box', '#8a8476', bx, g0, bz, 26, 6, 18, ry)                      # Vista Rock
        add('fbox', '#9a9486', bx, g0 + 6, bz, 16, 9, 11, ry, FAC('lon_portland', 'slate'))
        tx, tz = cp_xz(33, st(79.1) - 4)
        add('cyl', '#9a9486', tx, g0 + 6, tz, 3.2, 17, 3.2)
        add('cone', '#4f5560', tx, g0 + 23, tz, 3.8, 7, 3.8)
        fx, fz = cp_xz(-60, st(72.2))
        add('box', '#cfc6ae', fx, g0 - .2, fz, 70, .5, 44, ry)                  # terrace paving
        add('cyl', '#b9b09a', fx, g0 + .3, fz, 7, .9, 7)                        # fountain basin
        add('cyl', '#7a8a8a', fx, g0 + .3, fz, 1.2, 6, 1.2)                     # Angel of the Waters column
        # low stone wall and rows of elms all round the edge
        for side in (-1, 1):
            seg(side * CPW / 2, CPL / 2, side * CPW / 2, -CPL / 2, .8, '#9a9384', 1.1)
            seg(-CPW / 2, side * CPL / 2, CPW / 2, side * CPL / 2, .8, '#9a9384', 1.1)
        def near_path(u, v, d):
            return any(abs(u - pu) < d and abs(v - pv) < d * 1.6 for pu, pv in PATH)
        EDGE = '#3c6a33'
        v = -CPL / 2 + 6
        while v < CPL / 2 - 6:
            for side in (-1, 1):
                x, z = cp_xz(side * (CPW / 2 - 7), v)
                add('tree', EDGE, x, g0, z, 1.25 + prng() * .3, 0, 0)
            v += 11
        u = -CPW / 2 + 12
        while u < CPW / 2 - 12:
            for side in (-1, 1):
                x, z = cp_xz(u, side * (CPL / 2 - 7))
                add('tree', EDGE, x, g0, z, 1.25 + prng() * .3, 0, 0)
            u += 11
        # woods: clumps and glades, thickest in the Ramble and the North Woods
        GREENS = ['#2f5a2c', '#3a6a30', '#2a5028', '#46703a', '#557a35', '#4a6e2e', '#365f36', '#6a8a3a']
        STEP = 15
        u = -CPW / 2 + 20
        while u < CPW / 2 - 20:
            v = -CPL / 2 + 20
            while v < CPL / 2 - 20:
                ju, jv = u + (prng() - .5) * 12, v + (prng() - .5) * 12
                x, z = cp_xz(ju, jv)
                dens = .42 + .32 * math.sin(ju / 75 + 1.3) * math.cos(jv / 110) + .18 * math.sin(jv / 41 + ju / 57)
                if -abs(jv - st(76.5)) > -170 and ju < 60: dens += .45            # the Ramble
                if jv < st(101) and ju < 120: dens += .4                         # the North Woods
                if prng() < dens and not in_pond(x, z, 14) and not in_meadow(x, z) and not near_path(ju, jv, 9):
                    add('tree', GREENS[int(prng() * len(GREENS))], x, g0, z, .8 + prng() ** 1.5 * 1.2, 0, 0)
                # a few lone trees out on the meadows
                elif in_meadow(x, z) and prng() < .03:
                    add('tree', '#3f6a30', x, g0, z, 1.4 + prng() * .5, 0, 0)
                v += STEP
            u += STEP

    # field trees near the loop, and the parks
    TC = []
    gx = X0
    while gx < X0 + TW:
        gz = Z0
        while gz < Z0 + TH:
            x = gx + (rnd() - .5) * 11; z = gz + (rnd() - .5) * 11
            gz += 15
            rd = rdist(x, z)
            if rd > 1500: continue
            s = landS(x, z)
            if s < 6 or (rd < 60 and nearRoute(x, z, 30)) or meshH(x, z) < 1: continue
            u = rnd()
            if not u < .012 or inPark(x, z): continue
            TC.append((rd + rnd() * 150, x, z))
        gx += 15
    TC.sort(key=lambda a: a[0])
    TREEC = ['#2f5a2c', '#3a6a30', '#2a5028', '#46703a']
    for _, x, z in TC[:17000]:
        if nearStart(x, z): continue
        sz_ = 1.2 + rnd() * .9
        add('tree', pick(rnd, TREEC), x, terrainH(x, z), z, sz_, 0, 0)
    # the small parks keep the old scatter; Central Park gets its layout
    gx = X0
    while gx < X0 + TW:
        gz = Z0
        while gz < Z0 + TH:
            x = gx + (rnd() - .5) * 12; z = gz + (rnd() - .5) * 12
            gz += 20
            if not inPark(x, z) or landS(x, z) < 8 or rnd() < .35 or PARKS[0](x, z): continue
            add('tree', '#4f7a35', x, terrainH(x, z), z, .9 + rnd() * .5, 0, 0)
        gx += 20
    build_central_park()

    # a few tugs and ferries on the water by the loop
    nbt = 0
    for k in range(900):
        if nbt >= 24: break
        i = int(rnd() * NS); o = (rnd() - .5) * 700
        x, z = RX[i] + math.cos(RH[i]) * o, RZ[i] + math.sin(RH[i]) * o
        ferry = rnd() < .35
        big = 60 if ferry else 22
        if landS(x, z) > -big or abs(o) < 60: continue
        ry = -RH[i] + (0 if rnd() < .5 else math.pi) + (rnd() - .5) * 1.2
        if ferry:
            add('box', '#f2ead6', x, -.5, z, 9, 3, 30, ry); add('box', '#c9bfae', x, 2.5, z, 7, 2.6, 20, ry)
            add('cyl', '#b0402a', x, 5.1, z, 1.1, 4, 1.1)
        else:
            add('box', '#2a2a2a', x, -.5, z, 5, 2.2, 12, ry); add('box', '#b0402a', x, 1.7, z, 3.6, 2.4, 5, ry)
            add('cyl', '#1e1e1e', x, 4.1, z, .7, 3, .7)
        nbt += 1

    # ------------------------------------------------------------ sights, captions, write out
    sights = []
    for la, lo, name, sub in D['sights']:
        bi, _ = nearestI(*P(la, lo))
        sights.append({'s': bi * STEP, 'name': name, 'sub': sub})

    os.makedirs(OUT, exist_ok=True)

    # MultiMesh buffers, ready for MultiMesh.buffer: 12 floats of transform (basis rows + origin),
    # 4 of colour, then (city blocks only) 4 of custom data: r = London brick facade, g = slate roof
    def xform(x, y, z, sx, sy, sz, ry):
        c_, s_ = math.cos(ry), math.sin(ry)
        return [c_ * sx, 0, s_ * sz, x, 0, sy, 0, y, -s_ * sx, 0, c_ * sz, z]

    bufs, counts = {}, {}
    for k in KINDS:
        rows = []
        if k == 'tree':
            trunk, crown = [], []
            for x, y, z, sc, _, _, _, r, g, b, _ in prims[k]:
                ry = (x * 7.31 + z * 3.7) % 6.283
                trunk.append(xform(x, y, z, sc, sc, sc, ry) + [.357, .263, .188, 1])
                crown.append(xform(x, y, z, sc, sc, sc, ry) + [r, g, b, 1])
            bufs['trunk'], bufs['crown'] = trunk, crown
            continue
        for x, y, z, sx, sy, sz, ry, r, g, b, fac in prims[k]:
            row = xform(x, y, z, sx, sy, sz, ry) + [r, g, b, 1]
            if k in ('fbox', 'far'):
                row += [float(int(fac) % 32), float(int(fac) // 32), 0, 0]
            rows.append(row)
        bufs[k] = rows
    # beams: unit boxes stretched from p0 to p1 (local y), th thick, any slope
    rows = []
    for (ax, ay, az), (bx_, by_, bz_), th, (r, g, b) in BEAMS:
        Y = np.array([bx_ - ax, by_ - ay, bz_ - az]); L = np.linalg.norm(Y)
        if L < .01: continue
        yd = Y / L
        ref = np.array([0, 1, 0]) if abs(yd[1]) < .9 else np.array([1, 0, 0])
        X = np.cross(ref, yd); X /= np.linalg.norm(X); Z = np.cross(X, yd)
        X *= th; Z *= th
        # the unit box spans y 0..1 and x, z -0.5..0.5, so the origin is p0
        rows.append([X[0], Y[0], Z[0], ax, X[1], Y[1], Z[1], ay, X[2], Y[2], Z[2], az, r, g, b, 1])
    if rows: bufs['beam'] = rows
    layout = []
    with open(os.path.join(OUT, 'newyork_prims.bin'), 'wb') as f:
        off = 0
        for k, rows in bufs.items():
            if not rows: continue
            a = np.asarray(rows, dtype='<f4')
            f.write(a.tobytes())
            layout.append({'kind': k, 'count': len(rows), 'stride': a.shape[1], 'offset': off})
            off += a.nbytes

    # terrain: positions, normals, colours (alpha = park texture weight), row-major nz x nx
    xs = X0 + np.arange(MSX + 1) * MDX
    zs = Z0 + np.arange(MSZ + 1) * MDZ
    XX, ZZ = np.meshgrid(xs, zs)
    pos = np.stack([XX, hgrid, ZZ], -1).astype('<f4')
    gx_ = np.gradient(hgrid, MDX, axis=1); gz_ = np.gradient(hgrid, MDZ, axis=0)
    nrm = np.stack([-gx_, np.ones_like(hgrid), -gz_], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    col = np.concatenate([tcol, tpark[..., None]], -1).astype('<f4')
    with open(os.path.join(OUT, 'newyork_terrain.bin'), 'wb') as f:
        f.write(pos.tobytes()); f.write(nrm.astype('<f4').tobytes()); f.write(col.tobytes())

    level = {
        'city': KEY, 'name': 'Nova York', 'region': 'Estados Unidos', 'deck': True,
        # postcards: the city's first three named landmarks, with the HD CARD_SWAP applied
        'cards': ['Estátua da Liberdade', 'Brooklyn Bridge', 'Ellis Island'],
        'geo': {k: GEO[k] for k in ('X0', 'Z0', 'RES', 'W', 'H', 'LON0', 'LAT0', 'KX', 'KZ')},
        'step': STEP, 'len': LEN, 'start': 60,
        'route_x': [round(float(v), 2) for v in RX], 'route_z': [round(float(v), 2) for v in RZ],
        'route_h': [round(float(v), 5) for v in RH], 'route_b': [round(float(v), 2) for v in RB],
        'bridges': bridges, 'sights': sights, 'landmarks': landmarks,
        'ponds': PONDS_OUT,
        'sky': ['#5f90bf', '#efe0c4'], 'fog': '#e2dacb', 'fog_far': 4000, 'water': '#3d6f86',
        'music': {'tune': 'rag', 'extra': ['newyork2', 'newyork3'],
                  'titles': {'rag': 'Nova York Rag', 'newyork2': 'Speakeasy on Second Avenue', 'newyork3': 'Skyline Stomp'}},
        'terrain': {'nx': MSX + 1, 'nz': MSZ + 1, 'x0': X0, 'z0': Z0, 'dx': MDX, 'dz': MDZ},
        'prims': layout,
    }
    with open(os.path.join(OUT, 'newyork_level.json'), 'w') as f:
        json.dump(level, f, separators=(',', ':'))
    print('loop %.0f m (%d samples), %.1f min per lap' % (LEN, NS, LEN / 34 / 60))
    print('buildings %d, far blocks %d, piers %d, trees %d' % (nb, nf, np_, len(prims['tree'])))
    print({k: len(v) for k, v in prims.items()})


if __name__ == '__main__':
    main()
