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
            HQ, WQ = 110, 36
            landmarks.append({'model': 'queensboro', 'bridge': fn, 'x': x, 'z': z, 'h_dir': h, 'ry': RYb(h + math.pi / 2),
                              'H': HQ, 'width': WQ, 'y': -8})
            # stone approach viaducts carry the deck on to each bank (the HD bridgeLM); queensboro.glb is 62381 x 22192 units
            sq = HQ / 22192.43; L = 62381.36 * sq; dy = .49 * HQ - 8
            ux, uz = math.cos(h), math.sin(h)
            for sd in (-1, 1):
                t0 = L / 2 - 3; t1 = -1; t = t0
                while t < t0 + 450:
                    if terrainH(x + ux * t * sd, z + uz * t * sd) > .8: t1 = t; break
                    t += 5
                if t1 < 0 or t1 <= t0 + 4: continue
                te = t1 + 45; dx, dz = ux * sd, uz * sd; ry = math.atan2(-dz, dx)
                mx, mz = x + dx * (t0 + te) / 2, z + dz * (t0 + te) / 2
                add('box', '#6e6a62', mx, dy - 3.2, mz, te - t0, 3.2, WQ * .82, ry)
                for o in (-1, 1): add('box', '#57544e', mx - dz * o * WQ * .39, dy, mz + dx * o * WQ * .39, te - t0, 1.3, .7, ry)
                t = t0 + 38
                while t < te:
                    qx, qz = x + dx * t, z + dz * t; gq = max(-6, terrainH(qx, qz) - 1)
                    add('box', '#8a8478', qx, gq, qz, 7, dy - 3.2 - gq, WQ * .9, ry); t += 42
                ex, ez = x + dx * te, z + dz * te; ge = max(0, terrainH(ex, ez) - 1)
                add('box', '#7d776c', ex, ge, ez, 14, dy - ge, WQ * .95, ry)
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

    LANDC, PARKC, QUAY, BED, ROCK = (np.array(hexcol(c)) for c in ('#8a857a', '#5f7d45', '#9a9282', '#2f4f52', '#7a7464'))
    tcol = np.zeros((MSZ + 1, MSX + 1, 3), np.float32)
    tpark = np.zeros((MSZ + 1, MSX + 1), np.float32)
    for j in range(MSZ + 1):
        for i in range(MSX + 1):
            x, z = X0 + i * MDX, Z0 + j * MDZ
            s = landS(x, z)
            bare = rdist(x, z) > 2850
            if s < 0: c = BED
            elif s < 9: c = QUAY * .5 + ROCK * .5
            elif bare or s < 60:
                c = PARKC * .7 + LANDC * .3; tpark[j, i] = .8
            elif inPark(x, z):
                c = PARKC; tpark[j, i] = .7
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

    # finger piers with their sheds
    np_ = 0
    done = []
    gx = X0
    while gx < X0 + TW and np_ < PORT:
        gz = Z0
        while gz < Z0 + TH and np_ < PORT:
            x = gx + (rnd() - .5) * 20; z = gz + (rnd() - .5) * 20
            gz += 45
            s0 = landS(x, z)
            if abs(s0) > 10 or rdist(x, z) > 1800: continue
            dx = -(landS(x + 6, z) - landS(x - 6, z)); dz = -(landS(x, z + 6) - landS(x, z - 6))
            dl = math.hypot(dx, dz) or 1; dx /= dl; dz /= dl
            L = 90 + rnd() * 60
            if any(math.hypot(a - x, c_ - z) < 70 for a, c_ in done): continue
            ok = landS(x + dx * L, z + dz * L) < -30
            t = 0
            while t <= L and ok:
                px, pz = x + dx * t, z + dz * t
                if nearRoute(px, pz, 70) or nearStart(px, pz) or (t > 20 and landS(px, pz) > -6): ok = False
                t += 15
            if not ok: continue
            cx, cz = x + dx * L / 2, z + dz * L / 2
            ry = math.atan2(-dz, dx)
            add('box', '#4a3c30', cx, -1, cz, L, 2.6, 15, ry)
            sh = L * .78; scx, scz = x + dx * L * .55, z + dz * L * .55
            add('box', pick(rnd, ['#7a4a3a', '#6a6a60', '#8a7a60']), scx, 1.6, scz, sh, 6.5, 11, ry)
            add('gable', '#4a4a4a', scx, 8.1, scz, sh, 2.4, 11.5, ry)
            done.append((x, z)); np_ += 1
        gx += 45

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
    gx = X0
    while gx < X0 + TW:
        gz = Z0
        while gz < Z0 + TH:
            x = gx + (rnd() - .5) * 12; z = gz + (rnd() - .5) * 12
            gz += 20
            if not inPark(x, z) or landS(x, z) < 8 or rnd() < .35: continue
            add('tree', '#4f7a35', x, terrainH(x, z), z, .9 + rnd() * .5, 0, 0)
        gx += 20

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
