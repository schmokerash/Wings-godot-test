#!/usr/bin/env python3
"""Bake a real-map city level for the Godot game from the HD edition's game.html.

Ports makeCity() and REAL.STYLE from asas-de-pedal-hd: coastline, relief, flight loop,
landmarks at their real addresses, each city's streets, the wild beyond the towns,
and the Godot edition's own additions (New York's waterfront, Central Park, Queensboro).
The phone only loads flat arrays instead of generating the city.

Usage:  python3 tools/bake_city.py <city> [/path/to/asas-de-pedal-hd/game.html]
        python3 tools/bake_city.py all
Writes: data/<city>_level.json  (route, landmarks, sights, bridges, fields, settings)
        data/<city>_terrain.bin (terrain grid: heights, normals, colours + texture weights)
        data/<city>_prims.bin   (every box, roof, cone, tree... as float32 rows)
"""
import base64, io, json, math, os, re, struct, sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'data')
KEY = 'newyork'
CITIES = ['newyork', 'paris', 'london', 'venice', 'lisboa', 'salvador', 'manaus', 'cairo',
          'saopaulo', 'petropolis', 'ouropreto', 'palmira', 'rio']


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
def load_rio(html_path):
    """Rio was hand-built in the HD game (makeRio); its data comes out in the shape of the other cities' DATA entries."""
    src = open(html_path, encoding='utf-8').read()
    a = src.index('function makeRio(){'); b = src.index('function makeCity(', a)
    t = src[a:b]
    geo = json.loads(re.search(r'const GEO=(\{.*?\})', t).group(1)); geo['Q'] = 4
    num = lambda name: json.loads(re.search(r'const ' + name + r'=(\[\[.*?\]\])', t).group(1))
    sdf = re.search(r"img\.src='data:image/png;base64,([A-Za-z0-9+/=]+)'", t).group(1)
    sights = [[float(la), float(lo), n, sub] for la, lo, n, sub in
              re.findall(r"\[(-22\.\d+),(-43\.\d+),'([^']+)','([^']+)'\]", t[t.index('const SIGHTS'):])]
    return {'geo': geo, 'sdf': sdf, 'shore': 'beach', 'land': 2, 'peaks': num('PEAKS'), 'route': num('ROUTE'),
            'parks': [[-22.9330, -43.1745, 260, 1500, -.55],          # Aterro do Flamengo, along the bay
                      [-22.9675, -43.2225, 500, 650, 0]],             # Jardim Botânico
            'sights': sights, 'palms': 1, 'rio': True, 'wild': 'forest',
            'lms': [['cristo', -22.9519, -43.2105, 0], ['copacabana', -22.9668, -43.1782, 0]]}


class RioNoise:
    """makeRio's gradient noise (seeded 1926), fractal and ridged sums."""
    def __init__(self):
        s = 1926; p = list(range(256))
        for i in range(255, 0, -1):
            s = (s * 16807) % 2147483647; j = s % (i + 1); p[i], p[j] = p[j], p[i]
        self.P = p + p

    def nz(self, x, y):
        P = self.P
        X, Y = int(math.floor(x)) & 255, int(math.floor(y)) & 255
        x -= math.floor(x); y -= math.floor(y)
        u = x * x * x * (x * (x * 6 - 15) + 10); v = y * y * y * (y * (y * 6 - 15) + 10)

        def g(h, x, y):
            h &= 7; a = x if h < 4 else y; b = y if h < 4 else x
            return (-a if h & 1 else a) + (-b if h & 2 else b)
        aa, ab, ba, bb = P[P[X] + Y], P[P[X] + Y + 1], P[P[X + 1] + Y], P[P[X + 1] + Y + 1]
        return lerp(lerp(g(aa, x, y), g(ba, x - 1, y), u), lerp(g(ab, x, y - 1), g(bb, x - 1, y - 1), u), v) * .7

    def fb(self, x, y, o=5):
        a, f, m = 0.0, 1.0, .5
        for _ in range(o):
            a += self.nz(x * f, y * f) * m; f *= 2.03; m *= .5
        return a

    def rg(self, x, y, o=5):
        a, f, m, w = 0.0, 1.0, .55, 1.0
        for _ in range(o):
            n = 1 - abs(self.nz(x * f, y * f) * 1.4); n *= n; a += n * m * w; w = clamp(n * 1.2, 0, 1); f *= 2.1; m *= .5
        return a


def load_data(html_path):
    if KEY == 'rio': return load_rio(html_path)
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


# REAL.STYLE: each city's streets (grid spacing, density, setback from the water, far-carpet heights and colours)
STYLE = {
    'paris': {'far': [12, 22, ['#d8ccb2', '#cfc2a6', '#e0d6c0', '#c8bca4']], 'land': '#b9ae98', 'quay': '#cfc4ac', 'grid': 25, 'dens': .86, 'setback': 16, 'tree': '#5d7a3e'},
    'london': {'port': 40, 'far': [10, 22, ['#8a5040', '#9a6a50', '#7a4232', '#a06048']], 'land': '#8f8a7c', 'quay': '#a8a090', 'grid': 22, 'dens': .9, 'setback': 14, 'tree': '#3f6a34'},
    'venice': {'far': [8, 16, ['#c9805a', '#d9a070', '#b86a50', '#e0b890']], 'land': '#a89a86', 'quay': '#b5aa94', 'grid': 19, 'dens': .88, 'setback': 6, 'tree': '#3f5f34'},
    'newyork': {'port': 70, 'far': [10, 26, ['#8a5040', '#a89a86', '#9a8e7e', '#c9bfae']], 'land': '#8a857a', 'quay': '#a39b8a', 'grid': 34, 'dens': .85, 'setback': 16, 'tree': '#4f7a35'},
    'lisboa': {'port': 26, 'far': [8, 15, ['#f0ece0', '#e8d8b0', '#d89070', '#f2e6cc']], 'land': '#b8a888', 'quay': '#d2c6ac', 'grid': 15, 'dens': .9, 'setback': 12, 'tree': '#5a7a3a'},
    'salvador': {'port': 18, 'far': [7, 14, ['#f2c84a', '#5a9ad8', '#e8786a', '#7ac07a', '#f2f0e8']], 'land': '#b0a080', 'quay': '#cfc2a4', 'grid': 16, 'dens': .85, 'setback': 10, 'forest': '#3f7a35'},
    'manaus': {'port': 16, 'far': [6, 12, ['#f2eee4', '#e8d8b0', '#d8c8a8']], 'land': '#a89a7a', 'quay': '#b8aa8a', 'grid': 18, 'dens': .72, 'setback': 14, 'forest': '#2c5a28', 'trees': ['#2c5a28', '#3a6a2e', '#24502a', '#4a7a34']},
    'cairo': {'far': [8, 20, ['#d8c8a0', '#c8b088', '#e0d4b4', '#b8a080']], 'land': '#c8b48a', 'quay': '#bca880', 'grid': 16, 'dens': .85, 'setback': 12, 'forest': '#4a7a3a'},
    'saopaulo': {'far': [8, 22, ['#c9bfae', '#b8a890', '#d8cbb0', '#a89a86']], 'land': '#9a9080', 'quay': '#a89c88', 'grid': 22, 'dens': .85, 'setback': 12},
    'petropolis': {'far': [7, 13, ['#f2eee4', '#e8d8c0', '#d8c0b0']], 'land': '#8a9a6a', 'grid': 20, 'dens': .7, 'setback': 6, 'forest': '#2f5a2c', 'trees': ['#2f5a2c', '#365f30', '#3f6a34', '#2a5028']},
    'ouropreto': {'far': [6, 10, ['#f2eee4', '#ece4d0', '#e8d8b0']], 'land': '#9a8a68', 'grid': 15, 'dens': .75, 'setback': 6, 'forest': '#41632e', 'trees': ['#41632e', '#4c6e34', '#567a3a']},
    'rio': {'far': [7, 16, ['#f1ebdc', '#e8cf9e', '#e9c2a6', '#b7c9d9', '#f2e2d0']], 'land': '#a89a80', 'quay': '#e3cf9e', 'grid': 16, 'dens': .85, 'setback': 10, 'forest': '#2f5a2c', 'trees': ['#2f5a2c', '#3f6a34', '#2a5028', '#456f36']},
    'palmira': {'far': [6, 10, ['#f2eee4', '#ece4d0', '#e8d8b0']], 'land': '#9aa070', 'grid': 18, 'dens': .72, 'setback': 6, 'forest': '#4f7a35', 'trees': ['#4f7a35', '#5d8a3c', '#46703a', '#557f3a']},
}
# the ground map's streets and squares, city by city
GROUND_COL = {'venice': ('#aea490', '#c6bba4'), 'paris': ('#9c968a', '#d2c8b2'), 'london': ('#817d76', '#c8c0b0'),
              'newyork': ('#7a756c', '#c9c0ae'), 'lisboa': ('#cfc6b2', '#e6dcc6'), 'cairo': ('#c4a87e', '#dccaa4'),
              'saopaulo': ('#8c867a', '#cfc4ac'), 'salvador': ('#b3a283', '#d6c8a8'), 'rio': ('#b9aa8c', '#e2d4b4'), 'manaus': ('#a99878', '#cfc0a0'),
              'petropolis': ('#9a8f7a', '#cfc4ac'), 'ouropreto': ('#a8987a', '#cdbf9f'), 'palmira': ('#ac9a76', '#cdbf9f')}


def _dk(h, k):
    r, g, b = hexcol(h)
    return '#%02x%02x%02x' % tuple(int(round(c * k * 255)) for c in (r, g, b))


# the ground ran pale beside the buildings: land, quays and paving a step darker everywhere
for _c in STYLE.values():
    for _k in ('land', 'quay'):
        if _k in _c: _c[_k] = _dk(_c[_k], .88)
GROUND_COL = {k: (_dk(a, .9), _dk(b, .84)) for k, (a, b) in GROUND_COL.items()}
# detail tiles for the terrain shader: city streets (where the ground map says paving) and countryside,
# with the metres one tile covers
TSTREET = {'venice': ('gnd_ven_masegni', 7.0), 'paris': ('gnd_setts', 5.0), 'london': ('gnd_setts', 5.0),
           'lisboa': ('gnd_calcada', 6.0), 'rio': ('gnd_calcada', 6.0), 'cairo': ('gnd_cairo_dust', 14.0),
           'ouropreto': ('gnd_pedemoleque', 5.0), 'salvador': ('gnd_pedemoleque', 5.0), 'palmira': ('gnd_pedemoleque', 5.0),
           'petropolis': ('gnd_pedemoleque', 5.0), 'manaus': ('gnd_pedemoleque', 5.0),
           'newyork': ('gnd_ny_street', 8.0), 'saopaulo': ('gnd_sp_paralelepipedo', 6.0)}
TBASE = {'saopaulo': 'paving', 'venice': 'paving', 'newyork': 'paving', 'cairo': 'desert', 'manaus': 'forest'}
FOG_FAR = {'petropolis': 1250, 'saopaulo': 1300}
CITY_TUNE = {'lisboa': 'corridinho', 'paris': 'musette', 'london': 'musichall', 'venice': 'tarantella', 'cairo': 'caravana', 'newyork': 'rag',
             'palmira': 'choro', 'ouropreto': 'maxixe', 'petropolis': 'valsa', 'rio': 'samba', 'saopaulo': 'frevo', 'salvador': 'samba', 'manaus': 'marcha'}
TUNE_TITLES = {'rag': 'Manhattan Rag', 'musette': 'Musette de Montmartre', 'musichall': 'Music Hall Stroll', 'tarantella': 'Tarantella da Laguna',
               'corridinho': 'Corridinho do Tejo', 'samba': 'Samba do Aviador', 'choro': 'Choro do Céu', 'maxixe': 'Maxixe Voador',
               'valsa': 'Valsa da Libélula', 'marcha': 'Marcha de Carnaval', 'frevo': 'Frevo do Recife', 'caravana': 'Caravana do Nilo',
               'london2': 'Fog on the Embankment', 'london3': 'Piccadilly Lights', 'venice2': 'Lanterne sulla Laguna', 'venice3': 'Serenata di San Marco',
               'paris2': 'Un Soir à Pigalle', 'paris3': 'Valse des Quais', 'newyork2': 'Speakeasy on Second Avenue', 'newyork3': 'Skyline Stomp',
               'lisboa2': 'Fado da Alfama', 'lisboa3': 'Elétrico 28', 'cairo2': 'Moonrise over Giza', 'cairo3': 'The Khan el-Khalili Shuffle',
               'palmira2': 'Choro da Fazenda', 'palmira3': 'Saudade de Santos-Dumont', 'ouropreto2': 'Maxixe das Ladeiras', 'ouropreto3': 'Baile no Solar',
               'samba2': 'Batucada na Lapa', 'samba3': 'Morro ao Luar', 'saopaulo2': 'Frevo da Paulista', 'saopaulo3': 'Garoa no Viaduto',
               'petropolis2': 'Valsa Imperial', 'petropolis3': 'Noite no Palácio de Cristal', 'manaus2': 'Marcha da Borracha', 'manaus3': 'Carnaval no Rio Negro'}


def street(x, z):
    """REAL.street: the slowly turning street grid of the old towns."""
    return .6 * math.sin(x * .00061 + 1.3) + .5 * math.cos(z * .00083) + .3 * math.sin((x + z) * .0011)


def hills(x, z):
    return ((math.sin(x * .0021 + 1.3) * math.cos(z * .0017) + .6 * math.sin(x * .0047 + z * .0031 + .7)
             + .35 * math.cos(x * .0093 - z * .0081) + .2 * math.sin(x * .019 + z * .013)) / 2.15) * .5 + .5


def main():
    global KEY
    html = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, '..', '..', 'asas-de-pedal-hd', 'game.html')
    keys = CITIES if len(sys.argv) > 1 and sys.argv[1] == 'all' else [sys.argv[1] if len(sys.argv) > 1 else 'newyork']
    for k in keys:
        KEY = k
        print('==', KEY)
        bake(html)


def bake(html):
    D = load_data(html)
    NY = KEY == 'newyork'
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
    if NY:
        OPEN_R = 55.0
        core = SDF > OPEN_R
        d_core = ndimage.distance_transform_edt(~core) * RES
        SDF = np.where(core, SDF, OPEN_R - d_core).astype(np.float32)
    import osm_city
    OSMD = osm_city.load(KEY, os.path.join(HERE, '..'))
    if OSMD: SDF = osm_city.refine_sdf(SDF, X0, Z0, RES, OSMD)
    SDF_SMOOTH = ndimage.gaussian_filter(SDF, 3.0)                  # for shore normals that line piers up

    def landS(x, z):
        fx = clamp((x - X0) / RES, 0, W - 1.001)
        fz = clamp((z - Z0) / RES, 0, H - 1.001)
        i, j = int(fx), int(fz)
        u, v = fx - i, fz - j
        return lerp(lerp(SDF[j, i], SDF[j, i + 1], u), lerp(SDF[j + 1, i], SDF[j + 1, i + 1], u), v)

    LAND = D['land']
    PEAKS = [(*P(la, lo), h, r) for la, lo, h, r in D['peaks']]
    DIPS = [(*P(la, lo), h, r) for la, lo, h, r in D.get('dips', [])]
    FLD = None
    if D.get('field'):
        fx_, fz_ = P(D['field'][0], D['field'][1]); FLD = [fx_, fz_, D['field'][2], None]
    TOWNS = [(*P(la, lo), r) for la, lo, r in D.get('towns', [])]

    def inTown(x, z):
        return not TOWNS or any(math.hypot(x - a, z - c_) < r for a, c_, r in TOWNS)

    RIO = KEY == 'rio'
    if RIO:
        RN = RioNoise()
        _P = lambda la, lo: P(la, lo)
        MASSIF = _P(-22.9520, -43.2330)
        CORC = (*_P(-22.9519, -43.2105), 710.0)
        DOMES = [dict(zip(('x', 'z'), _P(-22.9510, -43.1640)), R=220, H=220, sx=1.15, sz=.9, lean=.12, seed=3),
                 dict(zip(('x', 'z'), _P(-22.9486, -43.1566)), R=240, H=396, sx=.92, sz=1.18, lean=.2, seed=9)]

        def domeH(x, z, k=1.0):
            h = -999.0
            for Dm in DOMES:
                d = math.hypot((x - Dm['x']) / Dm['sx'], (z - Dm['z']) / Dm['sz']) / (Dm['R'] * k)
                if d < 1: h = max(h, Dm['H'] * (1 - d ** (1 / .55)) ** (1 / 1.8))
            return h

        def rioH(x, z):
            s = landS(x, z)
            if s < 0: return -2 - min(-s, 300) * .09
            h = -.6 + 5.5 * smooth(0, 45, s) + 6 * smooth(45, 300, s)
            inland = smooth(40, 160, s)
            for kx, kz, kh, kr in PEAKS:
                d = math.hypot(x - kx, z - kz) / kr
                if d < 2.2: h = max(h, kh * math.exp(-d * d * 1.7) * (1 + .22 * RN.fb(x * .008, z * .008, 3)) * inland)
            dm = math.hypot((x - MASSIF[0]) / 2300, (z - MASSIF[1]) / 1700)
            if dm < 1.4: h = max(h, smooth(1.3, .3, dm) * (180 + 320 * RN.rg(x * .0011 + 3.1, z * .0011 - 1.7)) * smooth(150, 500, s))
            dc = math.hypot(x - CORC[0], z - CORC[1])
            # a level summit platform for the Christ (about 34 m across), then the cone and its crags
            h = max(h, CORC[2] * max(0, 1 - max(0, dc - 34) / 760) ** 1.9 + RN.fb(x * .02, z * .02, 3) * 14 * smooth(34, 60, dc))
            for Dm in DOMES:
                d = math.hypot((x - Dm['x']) / Dm['sx'], (z - Dm['z']) / Dm['sz']) / Dm['R']
                if d < 1.15: h = min(h, lerp(4, h, smooth(.85, 1.15, d)))
            # the domes' cores, well inside the lathe meshes Godot draws round them (so route and houses keep clear)
            return max(h, domeH(x, z, .78) * .92)

    if RIO:
        # the morros: forest above ~45 m and on steep ground, granite on the domes; the city keeps to the flats
        HM_R = 40.0
        hx = np.arange(X0, X0 + W * RES, HM_R); hz = np.arange(Z0, Z0 + H * RES, HM_R)
        HG = np.array([[rioH(x, z) for x in hx] for z in hz], np.float32)
        gzz, gxx = np.gradient(HG, HM_R)
        HILL = (HG > 45) | (np.hypot(gxx, gzz) > .2)
        HILL = ndimage.binary_dilation(HILL, iterations=1)

        def on_hill(x, z):
            i = int(round((x - X0) / HM_R)); j = int(round((z - Z0) / HM_R))
            if i < 0 or j < 0 or i >= HILL.shape[1] or j >= HILL.shape[0]: return False
            return bool(HILL[j, i]) or domeH(x, z) > -999

        _inTown0 = inTown

        def inTown(x, z):
            return _inTown0(x, z) and not on_hill(x, z)

    COPA = [P(a, b) for a, b in ((-22.9644, -43.1680), (-22.9688, -43.1770), (-22.9728, -43.1830), (-22.9820, -43.1890))]

    def rawH(x, z):
        if RIO: return rioH(x, z)
        s = landS(x, z)
        if s < 0:
            return -3 - min(-s, 200) * .05
        edge = smooth(0, 60, s)
        h = LAND * smooth(0, 10, s)
        if D.get('plateau'): h += D['plateau'][0] * smooth(D['plateau'][1], D['plateau'][2], s)
        if D.get('ramp'):
            la = LAT0 - z / KZ
            h += D['ramp'][2] * smooth(D['ramp'][0], D['ramp'][1], la)
        if D.get('noise'): h += D['noise'] * hills(x, z) * edge
        h0 = h
        for kx, kz, kh, kr in PEAKS:
            d = math.hypot(x - kx, z - kz) / kr
            if d < 2.2: h = max(h, h0 + kh * math.exp(-d * d * 1.7) * (1 + .12 * math.sin(x * .013) * math.cos(z * .011)) * edge)
        for kx, kz, kh, kr in DIPS:
            d = math.hypot(x - kx, z - kz) / kr
            if d < 2.2: h -= kh * math.exp(-d * d * 1.7)
        return max(h, LAND if s > 10 else h)

    def terrainH0(x, z):
        h = rawH(x, z)
        if not FLD: return h
        d = math.hypot(x - FLD[0], z - FLD[1])
        if d >= FLD[2] + 320: return h
        if FLD[3] is None: FLD[3] = rawH(FLD[0], FLD[1])
        return lerp(FLD[3], h, smooth(FLD[2], FLD[2] + 320, d))

    FLAT = [None]

    def terrainH(x, z):
        h = terrainH0(x, z)
        return FLAT[0](x, z, h) if FLAT[0] else h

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
    PLAZA = [rect(p) for p in D.get('plaza', [])]

    def inPark(x, z):
        return any(f(x, z) for f in PARKS)

    def inPlaza(x, z):
        return any(f(x, z) for f in PLAZA)

    if NY:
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
    else:
        def in_pond(x, z, grow=0.0): return False
        def in_meadow(x, z): return False

    # ------------------------------------------------------------ the flight loop (three.js CatmullRomCurve3, closed, centripetal)
    pts = [(P(la, lo)[0], y, P(la, lo)[1]) for la, lo, y in D['route']]
    # the showpieces: the loop swings round the Eiffel Tower (and the pyramids), and passes close by the others
    SHOW = {'paris': [('eiffel', 'orbit', 300), ('notredame', 'pass', 160), ('sacrecoeur', 'pass', 230)],
            'newyork': [('liberty', 'pass', 170)], 'london': [('stpauls', 'pass', 190)],
            'venice': [('campanile', 'pass', 150)], 'cairo': [('pyr', 'orbit', 430)],
            'salvador': [('lacerda', 'pass', 170)], 'lisboa': [('belem', 'pass', 160)]}.get(KEY, [])
    for fn, mode, r_ in SHOW:
        cands = [l for l in D['lms'] if l[0] == fn]
        if not cands: continue
        lm = max(cands, key=lambda l: (l[4] if len(l) > 4 and l[4] else 0))     # the Great Pyramid among the pyramids
        Lx, Lz = P(lm[1], lm[2])
        best = None
        for i in range(len(pts)):
            a, b_ = pts[i], pts[(i + 1) % len(pts)]
            ex, ez = b_[0] - a[0], b_[2] - a[2]
            ll = ex * ex + ez * ez or 1.0
            t = max(0.0, min(1.0, ((Lx - a[0]) * ex + (Lz - a[2]) * ez) / ll))
            qx, qz = a[0] + t * ex, a[2] + t * ez
            d = math.hypot(qx - Lx, qz - Lz)
            if best is None or d < best[0]: best = (d, i, t, qx, qz, ex, ez, a[1] + t * (b_[1] - a[1]))
        d, i, t, qx, qz, ex, ez, y = best
        if d > 1.0:
            nx_, nz_ = (qx - Lx) / d, (qz - Lz) / d
        else:
            L_ = math.hypot(ex, ez); nx_, nz_ = -ez / L_, ex / L_
        L_ = math.hypot(ex, ez) or 1.0
        tx, tz = ex / L_, ez / L_
        if mode == 'pass':
            new = [(Lx + nx_ * r_, y, Lz + nz_ * r_)]
            keep_r = r_ + 60
        else:
            sgn = 1.0 if nx_ * tz - nz_ * tx > 0 else -1.0
            a0 = math.atan2(nz_, nx_)
            new = [(Lx + math.cos(a0 + sgn * k * math.pi / 4) * r_, y, Lz + math.sin(a0 + sgn * k * math.pi / 4) * r_) for k in range(9)]
            keep_r = r_ + 140
        # drop the old control points that would cut across the new swing, then put the swing in at the nearest leg
        seq = pts[i + 1:] + pts[:i + 1]          # rotate so the leg's end point leads
        seq = [q for q in seq if math.hypot(q[0] - Lx, q[2] - Lz) > keep_r]
        pts = new + seq
        print('route: %s %s at %d m (was %d m)' % (mode, fn, r_, d))
    # take off a little before a showpiece, so the climb-out faces it (and a 10-minute flight sees the rest)
    START_BEFORE = {'newyork': ('liberty', 3200), 'cairo': ('citadel', 900)}.get(KEY)
    if START_BEFORE:
        fn, back = START_BEFORE
        lm = [l for l in D['lms'] if l[0] == fn][0]
        Lx, Lz = P(lm[1], lm[2])
        k0 = min(range(len(pts)), key=lambda i: math.hypot(pts[i][0] - Lx, pts[i][2] - Lz))
        pts = pts[k0:] + pts[:k0]
        acc, k = 0.0, len(pts)
        while k > 1 and acc < back:
            k -= 1
            acc += math.hypot(pts[k][0] - pts[k - 1][0], pts[k][2] - pts[k - 1][2])
        pts = pts[k:] + pts[:k]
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

    BR = {'towerbridge': [47, 200], 'rialto': [40, 90], 'brooklyn': [47, 650], 'manhattanbr': [47, 600], 'williamsburg': [47, 650], 'queensboro': [64, 500]}
    bridges = []
    for fn, la, lo, hd, *_ in D['lms']:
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

    def baseAt(d):
        d = wrap(d)
        f = d / STEP
        i = int(math.floor(f)) % NS
        j = (i + 1) % NS
        return lerp(RB[i], RB[j], f - math.floor(f))

    # take-off points: 60 m along the loop, and (Manaus) a second one by the Meeting of the Waters
    starts = [60]
    if D.get('start2'):
        bi2, _ = nearestI(*P(D['start2'][0], D['start2'][1]))
        starts.append(bi2 * STEP)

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
    KINDS = ['box', 'fbox', 'pyr', 'gable', 'cyl', 'cone', 'ico', 'tree', 'palm', 'far']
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
    LAWNS = []            # open ground round the landmarks: lawn (a paved square in Venice)
    FULLBR = {'brooklyn', 'manhattanbr', 'williamsburg'}
    LMR = {'eiffel': 190, 'liberty': 260, 'pyramids': 420, 'sphinx': 120, 'brooklyn': 300, 'manhattanbr': 300, 'williamsburg': 300,
           'queensboro': 280, 'ellis': 110, 'notredame': 110, 'stpauls': 110, 'parliament': 150, 'rialto': 60}
    # the HD models, sized as its lmPut calls them: (orientation, size); orientation 'face' turns them to the
    # flight line, 'bear' uses the compass bearing in the data, a number is added to minus the bearing
    MODEL_LM = {
        'eiffel': ('eiffel', 'eiffel', {'h': 312}), 'bigben': ('bigben', 'face', {'h': 96}),
        'towerbridge': ('towerbridge', 'neg', {'fxz': 244, 'fy': 65}), 'campanile': ('campanile', 'face', {'h': 99}),
        'belem': ('belem', 'face', {'h': 32}), 'teatro': ('teatro', 'face', {'h': 46}),
        'palace': ('palace', 'bear', {'fx': 85, 'fy': 19}), 'castelo': ('castelo', 'face', {'fx': 190, 'fy': 28}),
        'parliament': ('parliament', 'bear', {'fx': 265, 'fy': 98}),
        'sphinx': ('sphinx', 'bear', {'h': 20}), 'notredame': ('notredame', 'bear', {'h': 96}),
        'stpauls': ('stpauls', 'bear', {'h': 111}), 'martinelli': ('martinelli', 'bear', {'h': 105}),
        'lacerda': ('lacerda', 'bear', {'h': 72}), 'sacrecoeur': ('sacrecoeur', 'bear', {'h': 83}),
        'basilica': ('basilica', 'bear', {'h': 43}), 'citadel': ('citadel', 'bear', {'h': 82}), 'arc': ('arc', 'bear', {'h': 50}),
        'sfrancisco': ('sfrancisco', 'face', {'h': 28}), 'luz': ('luz', 'face', {'h': 50}), 'farol': ('farol', 'face', {'h': 38}),
        'fort': ('fort', 'face', {'len': 50, 'dy': -.6}),
        'cristo': ('cristo', 'bear', {'h': 38, 'dy': -1.2}), 'copacabana': ('copacabana', 'face', {'h': 34}),
    }
    for fn, la, lo, hd, *rest in D['lms']:
        sg = rest[0] if rest else None
        x, z = P(la, lo)
        bi, _ = nearestI(x, z)
        _sz = MODEL_LM.get(fn, (None, None, {}))[2]
        _h = _sz.get('h') or _sz.get('fy') or 0
        _r = (sg or 100) * .85 + 40 if fn == 'pyr' else (LMR.get(fn, 130) if fn in FULLBR or fn in ('queensboro', 'towerbridge', 'rialto', 'liner', 'gbr_meshy')
                                                        else max(LMR.get(fn, 130), .9 * _h + 70))
        LMXZ.append((x, z, _r))
        if fn not in FULLBR and fn not in ('queensboro', 'towerbridge', 'rialto', 'liner', 'pyr', 'sphinx') and not D.get('dry'):
            LAWNS.append((x, z, _r * .8))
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
        # a bridge over the flight line: measure the water it spans, bank to bank
        if hd == 'river' and not sg:
            ux_, uz_ = math.cos(RH[bi]), math.sin(RH[bi]); sg = 0
            for sd in (-1, 1):
                for t in range(0, 400, 2):
                    if landS(x + ux_ * t * sd, z + uz_ * t * sd) > 0: sg += t; break

        def rot(lx, lz, ry_):
            c_, s_ = math.cos(ry_), math.sin(ry_)
            return x + lx * c_ + lz * s_, z - lx * s_ + lz * c_
        if fn in MODEL_LM:
            model, how, o = MODEL_LM[fn]
            ry = {'face': face, 'bear': RYb(h), 'neg': -h, 'eiffel': -h + math.pi / 4}[how]
            L = {'model': model, 'x': x, 'z': z, 'ry': ry, 'y': g + o.get('dy', 0)}
            L.update({k: v for k, v in o.items() if k != 'dy'})
            if fn == 'belem': L['y'] = max(-.4, g)
            landmarks.append(L)
            continue
        if fn == 'rialto':
            landmarks.append({'model': 'rialto', 'x': x, 'z': z, 'ry': RYb(h + math.pi / 2), 'len': max(48, (sg or 0) + 22), 'y': 0})
            continue
        if fn == 'pyr':
            base = sg or 100
            landmarks.append({'model': 'pyramid', 'x': x, 'z': z, 'ry': -h, 'fxz': base, 'fy': base * .64, 'y': g})
            continue
        if fn == 'station':
            ry = -h; sd_ = sg or 1
            add('box', '#d9b24a', x, g, z, 22, 6, 9, ry); add('pyr', '#8a3b2a', x, g + 6, z, 24, 3, 11, ry)
            lx, lz = rot(-sd_ * 14, 0, ry)
            add('box', '#222222', lx, g, lz, 3.4, 4.5, 9, ry); add('cyl', '#222222', lx, g + 3.5, lz, .6, 3.5, .6)
            add('ico', '#e8e2d6', lx, g + 8, lz, 2.5, 2, 2.5); add('ico', '#e8e2d6', lx + 3, g + 10.5, lz - 2, 3.4, 2.4, 3.4)
            continue
        if fn == 'farm':
            ry = -h
            add('fbox', '#f3efe4', x, g, z, 26, 6, 12, ry, FAC('palmira', 'terracotta'))
            add('pyr', '#a8553a', x, g + 6, z, 26 * 1.15, 6 * .55, 12 * 1.15, ry)
            for o_ in (-40, 40):
                fx_, fz_ = rot(o_, 10, ry)
                for k in range(7):
                    tx, tz = rot(-12 + k * 4, 0, ry)
                    add('box', '#2f5a2c', fx_ + (tx - x), lift(fx_, fz_), fz_ + (tz - z), 2.2, 1.7, 32, ry)
            continue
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

    # ------------------------------------------------------------ landing fields
    # every ~1.2 km along the loop the most open stretch (water first, away from landmarks) is kept clear for a
    # strip; the take-off strips are the first of them. Fields on land are levelled to their threshold height.
    def lmNear(x, z):
        return any(math.hypot(a - x, c_ - z) < r * .5 + 70 for a, c_, r in LMXZ)

    def fieldScore(a):
        sc = 0
        for o in range(0, 321, 40):
            px, pz, _ = pathAt(a + o)
            sc += (3 if terrainH(px, pz) > -1 else 0) + (60 if lmNear(px, pz) else 0)
        px, pz, _ = pathAt(a + 160)
        return sc + max(0, baseAt(a + 160) - max(0, terrainH(px, pz))) * .05

    def isStart(fa):
        return any(d - 170 == fa for d in starts)
    fields = [d - 170 for d in starts]
    w_ = 1200
    while w_ < LEN - 900:
        ba, bs = w_, 1e9
        for a in range(w_, w_ + 1200, 50):
            sc = fieldScore(a)
            if sc < bs: bs, ba = sc, a
        if not any(abs(ba - (d - 170)) < 700 for d in starts): fields.append(ba)
        w_ += 1200
    FP = {}
    for fa in fields:
        p0x, p0z, _ = pathAt(fa)
        hf = terrainH0(p0x, p0z)
        if hf < .6: continue
        for o in range(-40, (480 if isStart(fa) else 380) + 1, 10):
            px, pz, _ = pathAt(fa + o)
            FP.setdefault((math.floor(px / 80), math.floor(pz / 80)), []).append((px, pz, hf))
    if FP:
        def flat(x, z, h0):
            bd, bh = 1e9, 0
            cx, cz = math.floor(x / 80), math.floor(z / 80)
            for i in range(-2, 3):
                for j in range(-2, 3):
                    for a, c_, hh in FP.get((cx + i, cz + j), ()):
                        d = math.hypot(a - x, c_ - z)
                        if d < bd: bd, bh = d, hh
            if bd > 140 or h0 < 0: return h0
            return lerp(bh, h0, smooth(48, 140, bd))
        FLAT[0] = flat

    # ------------------------------------------------------------ terrain mesh grid (baked for the phone)
    if NY:
        MSX, MSZ = 400, 480
    else:
        # HD's cell size, rounded to whole 50 x 60 terrain tiles (the phone draws the ground in tiles)
        MC = max(RES * 1.6, TW / 560)
        MSX, MSZ = max(50, round(TW / MC / 50) * 50), max(60, round(TH / MC / 60) * 60)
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

    # ground colours: the city's own land, quays, parks and squares, then forest, fields or desert beyond the towns
    # (alpha of the terrain colour = park/forest texture weight, as in the HD splat)
    STY = STYLE[KEY]

    # ---- the block grid: streets between perimeter blocks (houses round a courtyard), some blocks left as parks.
    # The city is cut into superblocks; each keeps its own street angle, so the grid turns gently across town.
    # u-block, v-block, street width, park share, house depth, house frontage (min, max)
    BU, BV, BS, BPARK, BDEP, BSEG = {
        'paris': (116, 116, 20, .07, 15, (16, 26)), 'london': (98, 74, 15, .08, 12, (12, 22)),
        'newyork': (76, 250, 20, .03, 40, (18, 30)), 'venice': (46, 46, 7, .03, 11, (9, 15)),
        'lisboa': (60, 60, 11, .05, 11, (10, 15)), 'cairo': (56, 56, 10, .04, 13, (11, 18)),
        'saopaulo': (92, 92, 15, .06, 14, (14, 24)), 'salvador': (52, 64, 11, .05, 10, (9, 13)),
        'manaus': (58, 58, 12, .06, 10, (9, 14)), 'petropolis': (58, 72, 12, .08, 10, (10, 15)),
        'ouropreto': (48, 60, 10, .04, 9, (8, 12)), 'rio': (64, 84, 12, .05, 12, (10, 16)), 'palmira': (58, 58, 12, .06, 10, (9, 13))}[KEY]
    SBK = 8 if KEY == 'venice' else 75 if KEY == 'rio' else max(STY['setback'], 24)     # houses keep a quay and a road back from the water
    SBS = 720.0

    def sb_frame(x, z):
        i_, j_ = math.floor((x - X0) / SBS), math.floor((z - Z0) / SBS)
        cx, cz = X0 + (i_ + .5) * SBS, Z0 + (j_ + .5) * SBS
        th = -.506 if NY else street(cx + (400 if KEY == 'london' else 0), cz + (300 if KEY == 'lisboa' else 0))
        return i_, j_, cx, cz, th

    def bhash(*a):
        v = math.sin(sum(k * m for k, m in zip(a, (12.9898, 78.233, 37.719, 4.581)))) * 43758.5453
        return v - math.floor(v)

    def block_at(x, z):
        """(superblock i, j, block bu, bv, inside-the-block?) for a point"""
        i_, j_, cx, cz, th = sb_frame(x, z)
        c_, s_ = math.cos(th), math.sin(th)
        dx, dz = x - cx, z - cz
        u, v = dx * c_ - dz * s_, dx * s_ + dz * c_
        bu, bv = math.floor(u / BU), math.floor(v / BV)
        fu, fv = u - bu * BU, v - bv * BV
        inside = BS / 2 < fu < BU - BS / 2 and BS / 2 < fv < BV - BS / 2
        return i_, j_, bu, bv, inside, cx, cz, th

    def block_centre(i_, j_, bu, bv):
        cx, cz = X0 + (i_ + .5) * SBS, Z0 + (j_ + .5) * SBS
        th = -.506 if NY else street(cx + (400 if KEY == 'london' else 0), cz + (300 if KEY == 'lisboa' else 0))
        u, v = (bu + .5) * BU, (bv + .5) * BV
        c_, s_ = math.cos(th), math.sin(th)
        return cx + u * c_ + v * s_, cz - u * s_ + v * c_, th

    _bp_cache = {}

    def block_is_park(i_, j_, bu, bv):
        k = (i_, j_, bu, bv)
        if k not in _bp_cache:
            x, z, _ = block_centre(i_, j_, bu, bv)
            _bp_cache[k] = (bhash(i_, j_, bu, bv) < BPARK and landS(x, z) > SBK + BV * .5 and inTown(x, z)
                            and rdist(x, z) < 2600 and not (NY and PARKS[0](x, z)))
        return _bp_cache[k]

    def block_park(x, z):
        i_, j_, bu, bv, inside, *_ = block_at(x, z)
        return inside and block_is_park(i_, j_, bu, bv)

    _inPark0 = inPark

    def in_lawn(x, z):
        return KEY != 'venice' and any(math.hypot(x - a, z - c_) < r for a, c_, r in LAWNS) and landS(x, z) > 4

    def inPark(x, z):
        return _inPark0(x, z) or block_park(x, z) or in_lawn(x, z)
    LANDC = np.array(hexcol(STY['land'])); QUAY = np.array(hexcol(STY.get('quay', '#b8ad96')))
    PARKC, BED, ROCK, PLAZAC = (np.array(hexcol(c)) for c in ('#5f7d45', '#2f4f52', '#7a7464', '#cfc4ac'))
    MEADOWC, STREETC = np.array(hexcol('#86a45a')), np.array(hexcol('#6f6a61'))
    FOREST = np.array(hexcol(STY.get('forest', '#3d6630'))) * .72
    SAND = np.array(hexcol('#d2b98a'))
    FIELDS = [np.array(hexcol(c)) for c in ('#8fae5c', '#9bb866', '#7f9c4c', '#b3a463', '#a39a55', '#6f8f43')]
    PAVED = TBASE.get(KEY) == 'paving' and KEY != 'venice'
    DRY = bool(D.get('dry'))

    def wildAt(x, z, s):
        if inTown(x, z) or not D.get('wild'): return None
        if D.get('sand'):
            lo = LON0 + x / KX
            return 'desert' if lo < D['sand'][0] or lo > D['sand'][1] else 'fields'
        if D.get('band') and s < D['band']: return 'fields'
        return D['wild']

    def hsl_l(c, dl):
        """Offset lightness the way THREE.Color.offsetHSL(0, 0, dl) does, roughly: add dl to every channel."""
        return np.clip(c + dl, 0, 1)

    gxh = np.gradient(hgrid, MDX, axis=1); gzh = np.gradient(hgrid, MDZ, axis=0)
    NYG = 1 / np.sqrt(1 + gxh * gxh + gzh * gzh)          # y of the terrain normal
    tcol = np.zeros((MSZ + 1, MSX + 1, 3), np.float32)
    tpark = np.zeros((MSZ + 1, MSX + 1), np.float32)
    for j in range(MSZ + 1):
        for i in range(MSX + 1):
            x, z = X0 + i * MDX, Z0 + j * MDZ
            s = landS(x, z)
            f = 0.0
            if NY:
                bare = rdist(x, z) > 2850
                if s < 0: c = BED
                elif s < 4: c = QUAY                                  # stone bulkhead
                elif bare: c = PARKC * .7 + LANDC * .3; f = .8
                elif s < 18: c = STREETC                              # waterfront street (South St / West St)
                elif inPark(x, z):
                    c = MEADOWC if in_meadow(x, z) else PARKC; f = .5 if in_meadow(x, z) else .7
                else: c = LANDC * (1 + math.sin(x * .05) * math.cos(z * .043) * .025)
            else:
                wz = wildAt(x, z, s)
                bare = PAVED and (not inTown(x, z) or rdist(x, z) > 2850)
                if s < 0: c = BED
                elif RIO and s < 70 and not wz: c = hexcol('#e3cf9e')       # the beaches
                elif s < 9 and not DRY and not bare and not PAVED: c = QUAY
                elif PAVED and s < 9: c = QUAY * .5 + ROCK * .5
                elif (bare or (PAVED and s < 60)) and wz != 'forest':
                    c = hsl_l(PARKC * .7 + LANDC * .3, (hills(x * 2, z * 2) - .5) * .08); f = .8
                elif inPark(x, z): c = PARKC; f = .7
                elif inPlaza(x, z): c = PLAZAC
                elif wz == 'forest': c = hsl_l(FOREST, (hills(x * 3, z * 3) - .5) * .06); f = 1
                elif wz == 'fields':
                    hc = abs(math.sin(math.floor(x / 150) * 12.9898 + math.floor(z / 120) * 78.233) * 43758.5) % 1
                    c = FIELDS[int(hc * len(FIELDS))]; f = .6 if hc > .8 else 0
                elif wz == 'desert': c = hsl_l(SAND, (hills(x * 2, z * 2) - .5) * .06)
                else: c = hsl_l(LANDC, math.sin(x * .05) * math.cos(z * .043) * .025)
                ny_ = NYG[j, i]
                if ny_ < .8 and s > 0:
                    rk = smooth(.8, .6, ny_); c = c * (1 - rk * .6) + ROCK * rk * .6
            tcol[j, i] = c
            tpark[j, i] = f

    # ------------------------------------------------------------ the streets (same rules and random stream as the HD build)
    rnd = mulberry32(1926)
    GRID, DENS, SETBACK, PORT = STY['grid'], STY['dens'], STY['setback'], STY.get('port', 0)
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

    # the take-off and landing strips: nothing stands on them
    FH = {}
    for fa in fields:
        for o in range(0, (440 if isStart(fa) else 330) + 1, 10):
            px, pz, _ = pathAt(fa + o)
            FH.setdefault((math.floor(px / 60), math.floor(pz / 60)), []).append((px, pz))

    def nearStart(x, z):
        cx, cz = math.floor(x / 60), math.floor(z / 60)
        for i in range(-2, 3):
            for j in range(-2, 3):
                for a, c_ in FH.get((cx + i, cz + j), ()):
                    if math.hypot(a - x, c_ - z) < 82: return True
        return False

    # ---- real buildings from OpenStreetMap inside the flight corridor (tools/osm_city.py), when the city has an extract
    import osm_city
    from shapely.geometry import Point as SPoint
    OSM_R = 1000.0
    OSM_BUILDINGS = set()     # cities drawn with the mapped houses; the rest keep our own, less crowded blocks
    OSMB = None
    if OSMD:
        fcfg = _fc['cities'][KEY]
        combos = [(FI[f], RI[r]) for f in fcfg['facades'] if f not in ('ny_deco', 'ny_deco_dark', 'ny_gothic') for r in fcfg['roofs'][:1]]
        if NY: combos = [(FI[f], RI['flat']) for f in ('ny_brick', 'ny_tenement', 'ny_brownstone', 'ny_castiron', 'ny_limestone', 'ny_yellowbrick')]
        def keep_out(x, z):
            if nearStart(x, z): return True
            if any(math.hypot(a - x, c_ - z) < r * .45 for a, c_, r in LMXZ): return True
            return False
        OSMB = osm_city.build({
            'buildings': KEY in OSM_BUILDINGS,
            'key': KEY, 'osm': OSMD, 'terrainH': terrainH, 'landS': landS,
            'in_corridor': lambda x, z: rdist(x, z) < OSM_R, 'keep_out': keep_out,
            'facades': combos,
            'grand_facades': [(FI[f], RI[fcfg['roofs'][0]]) for f in fcfg.get('grand', [])] or None,
            'tall_facades': [(FI['ny_deco'], RI['flat']), (FI['ny_deco_dark'], RI['flat']), (FI['ny_gothic'], RI['flat'])] if NY else None,
            'walls': STY['far'][2], 'out_dir': os.path.join(OUT, 'osm_raw')})
        print('osm: %d buildings, %d triangles in %d chunks' % (OSMB['buildings'], OSMB['tris'], len(OSMB['chunks'])))

    # the map's grand avenues: no house on them, plane trees down both sides (planted further on)
    AVE_PREP, AVE_LINES = None, []
    if OSMB is not None and OSMB.get('avenues') and KEY not in OSM_BUILDINGS:
        from shapely.geometry import LineString as _LS
        from shapely.ops import unary_union as _uu
        from shapely.prepared import prep as _prep
        AVW = osm_city.AVENUE
        AVE_LINES = [(r['l'], AVW[r['k']]) for r in OSMB['avenues']]
        AVE_PREP = _prep(_uu([_LS(l).buffer(w / 2, cap_style=2) for l, w in AVE_LINES]))

    def osm_here(x, z):
        return OSMB is not None and OSMB['buildings'] > 0 and rdist(x, z) < OSM_R

    # lots round each block: two long rows facing the long streets and two short rows closing the ends, leaving a
    # courtyard. Each lot is checked against the water (with the quay set-back), the landmarks and the open ground.
    def lot_ok(x, z, ry, w, d):
        c_, s_ = math.cos(ry), math.sin(ry)
        for a_, b_ in ((0, 0), (.5, .5), (.5, -.5), (-.5, .5), (-.5, -.5)):
            px = x + a_ * w * c_ + b_ * d * s_; pz = z - a_ * w * s_ + b_ * d * c_
            if landS(px, pz) < SBK or meshH(px, pz) < 1.5: return False
        if AVE_PREP is not None:
            from shapely.geometry import box as _sbox
            from shapely import affinity as _aff
            if AVE_PREP.intersects(_aff.rotate(_sbox(x - w / 2, z - d / 2, x + w / 2, z + d / 2), -ry, use_radians=True)):
                return False
        if OSMB is not None and OSMB.get('water_prep') is not None:
            from shapely.geometry import box as _sbox
            from shapely import affinity as _aff
            if OSMB['water_prep'].intersects(_aff.rotate(_sbox(x - w / 2, z - d / 2, x + w / 2, z + d / 2), -ry, use_radians=True)):
                return False
        return not (inPlaza(x, z) or _inPark0(x, z)) and inTown(x, z)

    LOTS, BLOCKS = [], {}
    hu, hv = (BU - BS) / 2, (BV - BS) / 2
    dep = min(BDEP, hv)
    for i_ in range(int(TW // SBS) + 1):
        for j_ in range(int(TH // SBS) + 1):
            cx0, cz0 = X0 + (i_ + .5) * SBS, Z0 + (j_ + .5) * SBS
            if rdist(cx0, cz0) > 2800 + SBS: continue
            nbu = int(SBS * .75 / BU) + 2; nbv = int(SBS * .75 / BV) + 2
            for bu in range(-nbu, nbu):
                for bv in range(-nbv, nbv):
                    x, z, th = block_centre(i_, j_, bu, bv)
                    if sb_frame(x, z)[:2] != (i_, j_): continue        # each block belongs to one superblock
                    rd = rdist(x, z)
                    if rd > 2800 or not inTown(x, z) or landS(x, z) < 0: continue
                    if block_is_park(i_, j_, bu, bv): continue
                    c_, s_ = math.cos(th), math.sin(th)
                    W_ = lambda u, v: (x + u * c_ + v * s_, z - u * s_ + v * c_)
                    key = (i_, j_, bu, bv)
                    lots = []
                    # the long rows (along u), facing the streets at v = +-hv
                    for side in (-1, 1):
                        u = -hu
                        while u < hu - 4:
                            L = BSEG[0] + bhash(i_, j_, bu, bv, u * side) * (BSEG[1] - BSEG[0])
                            L = min(L, hu - u)
                            if hu - u - L < BSEG[0] * .6: L = hu - u
                            lx, lz = W_(u + L / 2, side * (hv - dep / 2))
                            lots.append((lx, lz, th, L - .6, dep - .4))
                            u += L
                    # the short rows (along v) closing the ends, between the long rows
                    span = 2 * hv - 2 * dep
                    if span > 6:
                        for side in (-1, 1):
                            v = -hv + dep
                            while v < hv - dep - 3:
                                L = min(BSEG[0] + bhash(i_, j_, bu, bv, v * side + 7) * (BSEG[1] - BSEG[0]), hv - dep - v)
                                lx, lz = W_(side * (hu - dep / 2), v + L / 2)
                                lots.append((lx, lz, th, dep - .4, L - .6))
                                v += L
                    good = [lt for lt in lots if lot_ok(*lt)]
                    if not good: continue
                    BLOCKS[key] = (rd, x, z, th, 2 * hu, 2 * hv, len(good) == len(lots))
                    for lt in good:
                        LOTS.append((rdist(lt[0], lt[1]) + rnd() * 60, key) + lt)
    LOTS.sort(key=lambda a: a[0])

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

    def pHaus(x, y0, z, ry, w, h, d, col, fac):
        """A Paris apartment block: stone walls, a grey zinc mansard and a chimney stack."""
        pBlock(x, y0, z, ry, w, h, d, col, fac)
        add('pyr', '#7f8a96', x, y0 + h + .8, z, w * 1.05, h * .22, d * 1.05, ry)
        c_, s_ = math.cos(ry), math.sin(ry)
        add('box', '#8a5a4a', x + w * .3 * c_, y0 + h + .8, z - w * .3 * s_, 1.2, h * .22 + 2, 1.2, ry)

    # occasional model buildings among the streets (Paris corners, Cairo mosques, colonial churches), capped per city
    EX, EXN = [], {}

    def extra(n, cap, prob, x, z, ry, h):
        if rnd() > prob: return False
        if EXN.get(n, 0) >= cap: return False
        EXN[n] = EXN.get(n, 0) + 1
        landmarks.append({'model': n, 'x': x, 'z': z, 'ry': ry, 'h': h, 'y': lift(x, z), 'extra': True})
        EX.append((x, z, h * .75))
        return True

    def B(name, roof='flat'):
        return FAC(name, roof)

    def hp(x, z, names, salt=0.0):
        # one of several facades by position, without touching the HD layout's random sequence
        return names[int(hsh(x + salt * 13.1, z - salt * 7.7) * len(names)) % len(names)]

    def hpick(x, z, a, b_, k=.5):
        return a if hsh(x, z) < k else b_

    def put(x, z, g, LRY, LW, LD):
        """One house on its lot: the city's style (REAL.STYLE[key].put) on the block grid's frontage and depth."""
        r = rnd
        if KEY == 'paris':
            ry = LRY
            if extra('haussmann', 40, .015, x, z, ry, 25): return
            w, h, d = LW, 17 + r() * 7, LD
            pHaus(x, g, z, ry, w, h, d, pick(r, ['#e8dcc4', '#efe4cc', '#ddd0b6', '#e4d8bc']), B(hp(x, z, ['par_haussmann', 'par_haussmann', 'par_plaster', 'par_brick', 'par_grey', 'par_nouveau']), 'zinc'))
        elif KEY == 'london':
            ry = LRY
            if r() < .72:
                w, h, d = LW, 10 + r() * 5, LD
                c_ = pick(r, ['#8a4a3a', '#7a4232', '#94523e', '#a0604a', '#9a5a44'])
                pBlock(x, g, z, ry, w, h, d, c_, B(hp(x, z, ['lon_stock', 'lon_redbrick', 'lon_stucco', 'lon_terrace', 'lon_stock']), 'slate'))
                add('pyr', pick(r, ['#4a4a50', '#5a5048']), x, g + h + 1.1, z, w, 2.2, d, ry)
            else:
                w, h, d = LW, 18 + r() * 16, LD
                pBlock(x, g, z, ry, w, h, d, pick(r, ['#c8c0b0', '#b8b0a0', '#d4ccb8']), B(hp(x, z, ['lon_portland', 'lon_office', 'lon_redbrick'])))
        elif KEY == 'venice':
            ry = LRY; w = LW; h = 8 + r() * 9
            d = LD
            pBlock(x, g, z, ry, w, h, d, pick(r, ['#d9a070', '#c9705a', '#e8c890', '#e0b0a0', '#f0e0c8', '#b86a50']),
                   B(['ven_plaster_ochre', 'ven_plaster_rose', 'ven_balcony', 'ven_brick', 'ven_gothic', 'ven_renaissance'][int(r() * 6)], 'coppi')); r()
            add('pyr', '#b05a3a', x, g + h + .8, z, w, 1.6, d, ry)
        elif KEY == 'lisboa':
            ry0 = LRY
            if extra('lisbon_house', 70, .04, x, z, ry0, 16): return
            fac = B('lis_azulejo' if r() < .45 else 'lis_pombaline', 'terracotta')
            ry = ry0
            pHouse(x, g, z, ry, pick(r, ['#f3efe4', '#f2d68a', '#e8b0a0', '#a8c8d8', '#f0e2c4']), '#a8553a', LW, LD, 8 + r() * 6, fac)
        elif KEY == 'rio':
            # Copacabana's beachfront: tall pale apartment blocks; behind them pastel houses, a church now and then
            ry = LRY
            if landS(x, z) < 260 and min(math.hypot(x - a, z - c_) for a, c_ in COPA) < 900:
                pBlock(x, g, z, ry, LW, 14 + r() * 20, LD, pick(r, ['#f1ebdc', '#eee2c4', '#e8cf9e', '#f2e2d0', '#d9d2c4']), B(hpick(x, z, 'rio_eclectic', 'sp_commercial', .6)))
            elif not extra('church', 5, .01, x, z, ry, 28):
                pHouse(x, g, z, ry, pick(r, ['#f1ebdc', '#eee2c4', '#e8cf9e', '#e9c2a6', '#d9a88a', '#c8d4d0', '#b7c9d9', '#f2e2d0', '#e0b9b0', '#d4c08a']),
                       '#a8553a', LW, LD, 7 + r() * 7, B(hpick(x, z, 'rio_eclectic', 'colonial', .6), 'terracotta'))
        elif KEY in ('salvador', 'manaus', 'petropolis', 'ouropreto', 'palmira'):
            cfg = {'salvador': (6, .012, .3, ['#f2c84a', '#5a9ad8', '#e8786a', '#7ac07a', '#f2f0e8', '#e8a050', '#c87ab0'], '#a8553a', (9, 4, 9, 3, 7, 6)),
                   'manaus': (4, .015, .2, ['#f2eee4', '#f2e0b0', '#e8c8a0', '#d8e0c8', '#f0d0b8'], '#a8553a', (9, 5, 9, 3, 6, 6)),
                   'petropolis': (3, .012, .4, ['#f2eee4', '#e8c8a8', '#d8e0e8', '#f0d8c0', '#c8d8c0'], '#4a4a50', (10, 5, 10, 4, 7, 6)),
                   'ouropreto': (9, .03, .5, ['#f4f2ea', '#f4f2ea', '#f2eee4', '#e8d8a8', '#d8e4f0'], '#a8553a', (8, 4, 8, 3, 6, 4)),
                   'palmira': (2, .02, .4, ['#f3efe4', '#f2e0b0', '#e8c8a0', '#d8e4c8'], '#a8553a', (9, 4, 9, 3, 6, 5))}[KEY]
            cap, prob, jit, walls, roofc, (w0, wr, d0, dr, h0, hr) = cfg
            ry0 = LRY
            if extra('church', cap, prob, x, z, ry0, 28): return
            if KEY == 'petropolis':
                fac = B(hpick(x, z, 'petropolis', 'colonial', .6), 'slate' if r() < .6 else 'terracotta')
            else:
                fac = B({'salvador': hpick(x, z, 'salvador_pastel', 'colonial', .55), 'manaus': hpick(x, z, 'manaus', 'colonial', .6),
                         'ouropreto': 'colonial', 'palmira': hpick(x, z, 'palmira', 'colonial', .6)}[KEY], 'terracotta')
            ry = ry0
            pHouse(x, g, z, ry, pick(r, walls), roofc, LW, LD, h0 + r() * hr, fac)
        elif KEY == 'cairo':
            ry0 = LRY
            if extra('mosque', 24, .01, x, z, ry0, 38): return
            if extra('cairo_house', 80, .04, x, z, ry0, 15): return
            ry = ry0; h = 8 + r() * 14; w = LW
            c_ = pick(r, ['#d8c8a0', '#c8b088', '#e0d4b4', '#b8a080', '#e8dcc0'])
            d = LD
            pBlock(x, g, z, ry, w, h, d, c_, B(hpick(x, z, 'cai_belle', 'cai_mashrabiya', .6), 'flat_plaster'))
            if r() < .035:   # a minaret on the roof
                add('cyl', '#e8dcc0', x, g + h, z, 1.5, 16, 1.5); add('cyl', '#e8dcc0', x, g + h + 12, z, 2.1, 1, 2.1)
                add('cone', '#c8b088', x, g + h + 16, z, 1.6, 4, 1.6)
        elif KEY == 'saopaulo':
            a, c_ = P(-23.5456, -46.6346); dc = math.hypot(x - a, z - c_)
            ry = LRY
            if dc < 1500 and r() < 1 - dc / 1700:
                h = 18 + r() ** 1.6 * 42 * (1 - dc / 1800); w = LW
                d = LD
                pBlock(x, g, z, ry, w, h, d, pick(r, ['#d8cbb0', '#c9bfae', '#e0d4bc', '#b5a892']), B('sp_commercial'))
            elif not extra('church', 4, .01, x, z, ry, 28):
                pHouse(x, g, z, ry, pick(r, ['#f2eee4', '#e8d0b0', '#d8b8a0', '#c8d0c0', '#f0e0c0']), '#a8553a',
                       LW, LD, 7 + r() * 5, B(hpick(x, z, 'rio_eclectic', 'colonial', .55), 'terracotta'))

    def far_fac(x, z):
        if KEY == 'paris': return B(hp(x, z, ['par_haussmann', 'par_plaster', 'par_grey', 'par_brick']), 'zinc')
        if KEY == 'london': return B(hp(x, z, ['lon_stock', 'lon_terrace', 'lon_redbrick', 'lon_stucco']), 'slate')
        if KEY == 'venice':
            k = int(abs(x * 7.3 + z * 3.1)) % 6
            return B(['ven_plaster_ochre', 'ven_plaster_rose', 'ven_balcony', 'ven_brick', 'ven_gothic', 'ven_plaster_rose'][k], 'coppi')
        if KEY == 'lisboa': return B('lis_azulejo' if int(x * 7.3 + z * 3.1) & 1 else 'lis_pombaline', 'terracotta')
        if KEY == 'cairo': return B(hpick(x, z, 'cai_belle', 'cai_mashrabiya', .6), 'flat_plaster')
        if KEY == 'saopaulo':
            a, c_ = P(-23.5456, -46.6346)
            return B('sp_commercial') if math.hypot(x - a, z - c_) < 1500 else B('rio_eclectic', 'terracotta')
        if KEY == 'rio': return B(hpick(x, z, 'rio_eclectic', 'colonial', .6), 'terracotta')
        return B({'salvador': 'salvador_pastel', 'manaus': 'manaus', 'petropolis': 'petropolis',
                  'ouropreto': 'colonial', 'palmira': 'palmira'}[KEY], 'slate' if KEY == 'petropolis' else 'terracotta')

    OBS = []
    MAXB = 5200
    nb = 0
    ci = 0
    LA0 = LAT0
    used = set()
    while ci < len(LOTS):
        rd, key, x, z, ry, w, d = LOTS[ci]
        if nb >= MAXB: break
        ci += 1
        if rd < 90 and nearRoute(x, z, 42): continue
        if nearStart(x, z): continue
        if osm_here(x, z): continue
        if any(math.hypot(a - x, c_ - z) < r for a, c_, r in LMXZ): continue
        if any(abs(a - x) < r and abs(c_ - z) < r for a, c_, r in EX): continue
        used.add(key)
        g = lift(x, z)
        if PORT and not DRY and min(landS(x + w * .5, z), landS(x - w * .5, z), landS(x, z + d * .5), landS(x, z - d * .5)) < SBK + 30:
            h = 8 + rnd() * 7
            col = pick(rnd, ['#6a3a2e', '#7a4a3a', '#5a4a40', '#8a5a44'])
            add('fbox', col, x, g, z, w, h, d, ry, FAC('warehouse'))
            add('fbox', col, x, g + h, z, w + .5, .8, d + .5, ry, FAC('warehouse'))
            nb += 1
            continue
        if not NY:
            put(x, z, g, ry, w, d)
            nb += 1
            continue
        if inManhattan(x, z):
            la = LA0 - z / KZ
            tall = la < 40.715 or (40.745 < la < 40.765)
            h = 40 + rnd() ** 1.4 * 170 if tall else 18 + rnd() * 30
            col = pick(rnd, ['#c9bfae', '#b5a892', '#d8cbb0', '#9a8e7e', '#c4a890'])
            q = hsh(x, z)
            if h > 70 and rnd() < .55:
                pDeco(x, g, z, ry, min(w, d), h, col, FAC('ny_deco' if q < .4 else ('ny_deco_dark' if q < .75 else 'ny_gothic')))
            else:
                rnd()
                if h > 70: f = 'ny_deco' if q < .3 else ('ny_deco_dark' if q < .55 else ('ny_gothic' if q < .8 else 'ny_limestone'))
                elif h > 36: f = ('ny_brick', 'ny_castiron', 'ny_limestone', 'ny_yellowbrick')[int(q * 4)]
                else: f = ('ny_brick', 'ny_castiron', 'ny_brownstone', 'ny_tenement', 'ny_tenement', 'ny_yellowbrick')[int(q * 6)]
                pBlock(x, g, z, ry, w, h, d, col, FAC(f))
        else:
            wall = pick(rnd, ['#8a4a3a', '#94523e', '#7a4a3a'])
            h = 8 + rnd() * 5
            pHouse(x, g, z, ry, wall, '#4a4a50', w, d, h, FAC(hp(x, z, ['ny_brownstone', 'ny_brownstone', 'ny_brick', 'ny_tenement']), 'slate'))
        nb += 1

    # beyond the detailed streets: one low block per city block (the streets still show between them)
    MAXF = 16000
    nf = 0
    FARC = ['#8a5040', '#a89a86', '#9a8e7e', '#c9bfae']
    F = STY['far']
    fars = sorted((v + (k,) for k, v in BLOCKS.items() if k not in used), key=lambda a: a[0])
    for rd, x, z, th, bw, bd, whole, key in fars:
        if nf >= MAXF: break
        if rd < 90 and nearRoute(x, z, 42): continue
        if nearStart(x, z) or osm_here(x, z): continue
        if any(math.hypot(a - x, c_ - z) < r + max(bw, bd) * .5 for a, c_, r in LMXZ): continue
        if whole:
            # the block's ring of houses in four long boxes round an open courtyard
            c_, s_ = math.cos(th), math.sin(th)
            W_ = lambda u, v: (x + u * c_ + v * s_, z - u * s_ + v * c_)
            boxes = [(*W_(0, sd * (bd / 2 - dep / 2)), th, bw, dep) for sd in (-1, 1)]
            if bd - 2 * dep > 6:
                boxes += [(*W_(sd * (bw / 2 - dep / 2), 0), th, dep, bd - 2 * dep) for sd in (-1, 1)]
        else:
            boxes = [lt[2:] for lt in LOTS if lt[1] == key]
        for bx, bz, bry, w, d in boxes:
            if NY:
                man = inManhattan(bx, bz)
                h = 25 + rnd() ** 1.5 * 140 if man else 10 + rnd() * 16
                col = [min(1, max(0, v * (1 + (rnd() - .5) * .16))) for v in hexcol(pick(rnd, FARC))]
                fac = FAC(hp(bx, bz, ['ny_brick', 'ny_castiron', 'ny_limestone', 'ny_yellowbrick', 'ny_tenement'])) if man else FAC(hp(bx, bz, ['ny_brownstone', 'ny_tenement', 'ny_brick']))
            else:
                h = F[0] + rnd() * (F[1] - F[0])
                col = [min(1, max(0, v + (rnd() - .5) * .08)) for v in hexcol(pick(rnd, F[2]))]
                fac = far_fac(bx, bz)
            add('far', col, bx, terrainH(bx, bz) - 1, bz, w, h, d, bry, fac)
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
    BRS = BRS + ('towerbridge', 'rialto')
    BRXZ = [P(L_[1], L_[2]) for L_ in D['lms'] if L_[0] in BRS]
    LMNB = [P(L_[1], L_[2]) + (LMR.get(L_[0], 130) * .7,) for L_ in D['lms'] if L_[0] not in BRS]
    # New York gets the 1920s finger piers; the other ports smaller wharves with a shed
    if NY: PCAP, PSP, PL, PW, PRD = 900, 96, (150, 90), (24, 9), 2600
    elif PORT and not DRY: PCAP, PSP, PL, PW, PRD = PORT, 70, (90, 60), (15, 0), 1800
    else: PCAP, PSP, PL, PW, PRD = 0, 70, (90, 60), (15, 0), 1800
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
                if rdist(x, z) < PRD: cand.append((x, z))
    for x, z in (cand if PCAP else []):
        if np_ >= PCAP: break
        if any(abs(a - x) < PSP and abs(c_ - z) < PSP and math.hypot(a - x, c_ - z) < PSP for a, c_ in done): continue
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
        L = min(PL[0] + prng() * PL[1], t * .3)                     # at most a third of the channel
        if L < 70 if NY else L < 45: continue
        Wd = PW[0] + prng() * PW[1]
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
        if NY:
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
    PALMS = D.get('palms', 0)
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
            wz = wildAt(x, z, s)
            u = rnd()
            palm = bool(PALMS) and wz != 'forest' and (s < 260 or wz == 'fields') and u < PALMS * .3
            want = u < .8 if wz == 'forest' else u < .035 if wz == 'fields' else (u < .012 if not wz and not TOWNS else False)
            if not (want or palm) or inPark(x, z) or inPlaza(x, z): continue
            if RIO and domeH(x, z, 1.1) > -999: continue
            if OSMB and OSMB['covered'] is not None and osm_here(x, z) and OSMB['covered'].contains(SPoint(x, z)): continue
            TC.append((rd + rnd() * 150, x, z, palm, wz))
        gx += 15
    TC.sort(key=lambda a: a[0])
    TREEC = STY.get('trees', ['#2f5a2c', '#3a6a30', '#2a5028', '#46703a'])
    for _, x, z, palm, wz in TC[:17000]:
        if nearStart(x, z): continue
        if palm:
            sc = 1 + rnd() * .5
            add('palm', pick(rnd, ['#3f7a35', '#4a8a3c', '#367030']), x, terrainH(x, z), z, sc, sc, sc, rnd() * 6.283)
            continue
        sz_ = (1.8 if wz == 'forest' else 1.2) + rnd() * .9
        add('tree', pick(rnd, TREEC), x, terrainH(x, z), z, sz_, 0, 0)
    # plane trees down both sides of the avenues, every ~12 m
    for l_, w_ in AVE_LINES:
        if w_ < 20: continue
        for (ax, az), (bx, bz) in zip(l_, l_[1:]):
            L_ = math.hypot(bx - ax, bz - az)
            if L_ < 1: continue
            ux, uz = (bx - ax) / L_, (bz - az) / L_
            k = 6.0
            while k < L_:
                for sd in (-1, 1):
                    x = ax + ux * k - uz * sd * (w_ / 2 - 2.5); z = az + uz * k + ux * sd * (w_ / 2 - 2.5)
                    if landS(x, z) > SBK and inTown(x, z) and rdist(x, z) < 2600 and not nearStart(x, z):
                        add('tree', STY.get('tree', '#4f7a35'), x, terrainH(x, z), z, .75 + rnd() * .25, 0, 0)
                k += 12
    # plane trees along the embankments: one row on the quay road, in town, every ~13 m
    if KEY != 'venice' and not DRY:
        gx = X0
        while gx < X0 + TW:
            gz = Z0
            while gz < Z0 + TH:
                x, z = gx, gz
                gz += 13
                s_ = landS(x, z)
                if not (SBK - 11 < s_ < SBK - 6) or not inTown(x, z) or rdist(x, z) > 2400 or meshH(x, z) < 1: continue
                if nearStart(x, z) or any(math.hypot(a - x, c_ - z) < r for a, c_, r in LMXZ): continue
                add('tree', STY.get('tree', '#4f7a35'), x, terrainH(x, z), z, .8 + rnd() * .3, 0, 0)
            gx += 13
    # the small parks keep the old scatter; Central Park gets its layout
    gx = X0
    while gx < X0 + TW:
        gz = Z0
        while gz < Z0 + TH:
            x = gx + (rnd() - .5) * 12; z = gz + (rnd() - .5) * 12
            gz += 20
            if not inPark(x, z) or landS(x, z) < 8 or rnd() < .35 or (NY and PARKS[0](x, z)): continue
            add('tree', STY.get('tree', '#4f7a35'), x, terrainH(x, z), z, .9 + rnd() * .5, 0, 0)
        gx += 20
    if NY: build_central_park()

    # boats on the water near the loop: the city's own kinds
    def boat(x, z, ry, t):
        def at(lx, lz):
            c_, s_ = math.cos(ry), math.sin(ry)
            return x + lx * c_ + lz * s_, z - lx * s_ + lz * c_
        if t == 'ferry':
            add('box', '#f2ead6', x, -.5, z, 9, 3, 30, ry); add('box', '#c9bfae', x, 2.5, z, 7, 2.6, 20, ry)
            add('cyl', '#b0402a', x, 5.1, z, 1.1, 4, 1.1)
        elif t == 'tug':
            add('box', '#2a2a2a', x, -.5, z, 5, 2.2, 12, ry); add('box', '#b0402a', x, 1.7, z, 3.6, 2.4, 5, ry)
            add('cyl', '#1e1e1e', x, 4.1, z, .7, 3, .7)
        elif t in ('barge', 'peniche'):
            add('box', '#2e2a26' if t == 'barge' else '#3a3a44', x, -.6, z, 6, 2, 32 if t == 'barge' else 26, ry)
            if t == 'peniche':
                cx_, cz_ = at(0, 9); add('box', '#e8e0cc', cx_, 1.4, cz_, 4.6, 2.2, 5, ry)
            else:
                add('box', '#6a5a44', x, 1.4, z, 5, 1.2, 24, ry)
        elif t == 'bateau':   # the Seine's glass-roofed tour boats
            add('box', '#f2f0e8', x, -.5, z, 6, 1.8, 28, ry); add('box', '#9fb4b8', x, 1.3, z, 5, 1.8, 22, ry)
        elif t == 'vaporetto':
            add('box', '#e6e0d0', x, -.5, z, 5, 1.8, 20, ry); add('box', '#4a6a7a', x, 1.3, z, 4.4, 2, 14, ry)
        elif t == 'gaiola':   # the Amazon's two-deck river boats
            add('box', '#f2eee4', x, -.5, z, 7, 2.2, 22, ry); add('box', '#f2eee4', x, 1.7, z, 6.4, 2.2, 16, ry)
            add('box', '#3a6a9a', x, 3.9, z, 6.8, .3, 17, ry)
        elif t in ('sail', 'saveiro', 'fragata', 'felucca'):
            hull = {'sail': ('#f2ead6', 3, 9), 'saveiro': ('#c8a070', 3.4, 11), 'fragata': ('#2a2622', 4.5, 16), 'felucca': ('#e8dcc0', 3.2, 10)}[t]
            add('box', hull[0], x, -.4, z, hull[1], 1.4, hull[2], ry)
            sail = {'sail': '#f6f2e6', 'saveiro': '#f2ead6', 'fragata': '#a8483a', 'felucca': '#f4efe2'}[t]
            hs = {'sail': 9, 'saveiro': 10, 'fragata': 12, 'felucca': 13}[t]
            add('cyl', '#5a4a3a', x, 1, z, .18, hs, .18)
            add('cone', sail, x, 1.6, z, hull[2] * .32, hs * .95, .12, ry)
        elif t == 'gondola':
            add('box', '#141414', x, -.3, z, 1.4, .9, 11, ry)
        elif t == 'motor':
            add('box', '#7a4a2a', x, -.4, z, 2.4, 1.2, 7, ry); cx_, cz_ = at(0, 1); add('box', '#e8e2d6', cx_, .8, cz_, 2, 1, 2.2, ry)
        else:   # fishing
            add('box', pick(rnd, ['#3a6a9a', '#b0402a', '#2f6a4a', '#e8d8b0']), x, -.4, z, 3, 1.4, 8, ry)
            cx_, cz_ = at(0, 1.5); add('box', '#f2ead6', cx_, 1, cz_, 2.2, 1.6, 2.4, ry)

    BOATS = {'venice': ['gondola', 'gondola', 'gondola', 'vaporetto', 'motor'], 'paris': ['bateau', 'bateau', 'peniche'],
             'london': ['barge', 'tug', 'barge', 'peniche'], 'newyork': ['tug', 'tug', 'ferry', 'sail'],
             'lisboa': ['fragata', 'fragata', 'fishing'], 'salvador': ['saveiro', 'saveiro', 'fishing'], 'rio': ['fishing', 'sail', 'saveiro', 'ferry'],
             'manaus': ['gaiola', 'gaiola', 'fishing'], 'cairo': ['felucca']}
    TY = BOATS.get(KEY, ['fishing', 'sail', 'fishing'])
    BIG = {'ferry': 60, 'peniche': 22, 'bateau': 22, 'tug': 22, 'vaporetto': 22, 'barge': 22, 'fragata': 22, 'gaiola': 22}
    NB = 44 if KEY == 'venice' else 30
    nbt = 0
    for k in range(900):
        if nbt >= NB: break
        i = int(rnd() * NS); o = (rnd() - .5) * 700
        x, z = RX[i] + math.cos(RH[i]) * o, RZ[i] + math.sin(RH[i]) * o
        t = TY[int(rnd() * len(TY))]
        if landS(x, z) > -BIG.get(t, 10) or abs(o) < (22 if KEY == 'venice' else 60): continue
        ry = -RH[i] + (0 if rnd() < .5 else math.pi) + (rnd() - .5) * 1.2
        boat(x, z, ry, t)
        nbt += 1

    # ------------------------------------------------------------ sights, captions, write out
    sights = []
    if KEY == 'cairo':      # the Pyramids postcard rides on the first good view of the three
        D['sights'] = D['sights'] + [[*[(l[1], l[2]) for l in D['lms'] if l[0] == 'pyr'][2], 'Pirâmides de Gizé', 'the last wonder of the ancient world']]
        # the greetings card (feluccas on the Nile) where the loop crosses the river north of Gezira
        D['sights'] = D['sights'] + [[LAT0 - 2650 / KZ, LON0 + 150 / KX, 'Saudações de Cairo', 'feluccas on the Nile']]
    for la, lo, name, sub in D['sights']:
        bi, _ = nearestI(*P(la, lo))
        sights.append({'s': bi * STEP, 'name': name, 'sub': sub})

    os.makedirs(OUT, exist_ok=True)

    # MultiMesh buffers, ready for MultiMesh.buffer: 12 floats of transform (basis rows + origin),
    # 4 of colour, then (city blocks only) 4 of custom data: r = London brick facade, g = slate roof
    def xform(x, y, z, sx, sy, sz, ry):
        c_, s_ = math.cos(ry), math.sin(ry)
        return [c_ * sx, 0, s_ * sz, x, 0, sy, 0, y, -s_ * sx, 0, c_ * sz, z]

    def roof_slice(r, g, b):
        if r > g * 1.35 and r > b * 1.6: return RI['terracotta']
        if b > r * 1.08: return RI['zinc']
        return RI['slate']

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
        if k == 'palm':
            pt, fr = [], []
            for x, y, z, sx, sy, sz, ry, r, g, b, _ in prims[k]:
                pt.append(xform(x, y, z, sx, sy, sz, ry) + [.478, .376, .251, 1])
                fr.append(xform(x, y, z, sx, sy, sz, ry) + [r, g, b, 1])
            if pt: bufs['ptrunk'], bufs['fronds'] = pt, fr
            continue
        for x, y, z, sx, sy, sz, ry, r, g, b, fac in prims[k]:
            row = xform(x, y, z, sx, sy, sz, ry) + [r, g, b, 1]
            if k in ('fbox', 'far'):
                row += [float(int(fac) % 32), float(int(fac) // 32), 0, 0]
            elif k == 'pyr':
                # pitched roofs take the roof textures too: terracotta, slate or zinc by their colour
                row += [0.0, float(roof_slice(r, g, b)), 1.0, 0]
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
    with open(os.path.join(OUT, KEY + '_prims.bin'), 'wb') as f:
        off = 0
        for k, rows in bufs.items():
            if not rows: continue
            a = np.asarray(rows, dtype='<f4')
            f.write(a.tobytes())
            layout.append({'kind': k, 'count': len(rows), 'stride': a.shape[1], 'offset': off})
            off += a.nbytes

    # terrain: heights (float32), then colours RGBA8 (alpha = park/forest texture weight), row-major nz x nx;
    # x and z follow the grid and the phone works out the normals
    col = np.concatenate([tcol, tpark[..., None]], -1)
    col8 = np.clip(np.round(col * 255), 0, 255).astype(np.uint8)
    with open(os.path.join(OUT, KEY + '_terrain.bin'), 'wb') as f:
        f.write(hgrid.astype('<f4').tobytes()); f.write(col8.tobytes())

    # the Meeting of the Waters (Manaus): the golden-brown Solimões beside the black Negro, a soft wavering seam;
    # baked as an alpha grid laid over the water (uint8, base64)
    MEET = None
    if D.get('meet'):
        Mt = D['meet']
        mx0, mz0 = P(-3.125, -60.035); mx1, mz1 = P(-3.245, -59.86)
        cs = 45
        mnx, mnz = math.ceil((mx1 - mx0) / cs), math.ceil((mz1 - mz0) / cs)
        al = np.zeros((mnz + 1, mnx + 1), np.uint8)
        for j in range(mnz + 1):
            for i in range(mnx + 1):
                x, z = mx0 + i * (mx1 - mx0) / mnx, mz0 + j * (mz1 - mz0) / mnz
                sv = landS(x, z)
                if sv > 0: continue
                lo, la = LON0 + x / KX, LAT0 - z / KZ
                wig = (hills(x * .9, z * .9) - .5) * .0016
                b_ = 0.0
                if lo > Mt['lon'] - .004:
                    dv = Mt['lat'] + (lo - Mt['lon']) * Mt['slope'] + wig
                    b_ = smooth(dv + .0007, dv - .0009, la) * smooth(Mt['lon'] - .004, Mt['lon'] + .004, lo)
                b_ = max(b_, smooth(Mt['solimoes_lat'] + .0006, Mt['solimoes_lat'] - .0012, la + wig * .5) if lo < Mt['lon'] + .002 else 0)
                b_ *= smooth(0, -35, sv)
                al[j, i] = int(round(b_ * .78 * 255))
        import base64 as _b64
        MEET = {'x0': mx0, 'z0': mz0, 'x1': mx1, 'z1': mz1, 'nx': mnx + 1, 'nz': mnz + 1, 'color': '#a8773e',
                'alpha': _b64.b64encode(al.tobytes()).decode()}
    # ---- the ground map over the flight corridor (tools/ground_paint.py)
    import ground_paint
    def fields_mask(Xa, Za, Sa):
        out = np.zeros(Xa.shape, np.int8)
        if not D.get('wild') or not TOWNS: return out
        intown = np.zeros(Xa.shape, bool)
        for a, c_, r in TOWNS: intown |= (Xa - a) ** 2 + (Za - c_) ** 2 < r * r
        wild = {'forest': 2, 'fields': 1}.get(D['wild'], 1)
        if D.get('sand'):
            lo = LON0 + Xa / KX
            out[:] = np.where((lo < D['sand'][0]) | (lo > D['sand'][1]), 3, 1)
        else:
            out[:] = wild
            if D.get('band'): out[Sa < D['band']] = 1
        out[intown | (Sa <= 0)] = 0
        return out
    fp = []
    for k in ('fbox', 'far'):
        for x, y, z, sx, sy, sz, ry, *_ in prims.get(k, []): fp.append((x, y, z, sx, sy, sz, ry))
    trees_ = [(x, z, 2.8 * sx) for x, y, z, sx, *_ in prims.get('tree', [])] + [(x, z, 2.6 * sx) for x, y, z, sx, *_ in prims.get('palm', [])]
    rp = lambda p_: (*P(p_[0], p_[1]), p_[2], p_[3], p_[4])
    sd = np.array([-.6, -.35]); sd /= np.linalg.norm(sd)
    GROUND = ground_paint.paint({
        'key': KEY, 'RX': RX, 'RZ': RZ, 'terrain_rect': (X0, Z0, TW, TH),
        'sdf': SDF, 'sdf_x0': X0, 'sdf_z0': Z0, 'sdf_res': RES,
        'tcol': np.concatenate([tcol, tpark[..., None]], -1), 'tcol_x0': X0, 'tcol_z0': Z0, 'tcol_dx': MDX, 'tcol_dz': MDZ,
        'footprints': fp, 'trees': trees_, 'plazas': [rp(p_) for p_ in D.get('plaza', [])], 'parks': [rp(p_) for p_ in D['parks']] + [
            (*block_centre(*k)[:2], BU - BS, BV - BS, block_centre(*k)[2]) for k, v in _bp_cache.items() if v] + (
            [(a, c_, r * 1.5, r * 1.5, .785) for a, c_, r in LAWNS] + [(a, c_, r * 1.5, r * 1.5, 0.0) for a, c_, r in LAWNS]
            if KEY != 'venice' else []),
        'fields_mask': fields_mask, 'shadow_dir': (float(sd[0]), float(sd[1])), 'dry': DRY,
        'osm': OSMB,
        'street': GROUND_COL[KEY][0], 'plaza_col': GROUND_COL[KEY][1], 'quay': STY.get('quay', '#b8ad96'),
        'out_png': os.path.join(OUT, '..', 'assets', 'ground', KEY + '.png')})
    meta = json.load(open(os.path.join(OUT, 'game.json')))['cities'][KEY]
    tune = CITY_TUNE[KEY]
    extra = {'rio': ['samba2', 'samba3'], 'salvador': ['samba2', 'samba3']}.get(KEY, [KEY + '2', KEY + '3'])
    titles = {tune: TUNE_TITLES[tune], **{e: TUNE_TITLES[e] for e in extra}}
    if NY: titles['rag'] = 'Nova York Rag'
    s0x, s0z, _ = pathAt(starts[0])
    level = {
        'city': KEY, 'name': meta['name'], 'region': meta['region'],
        # a wooden take-off pier when the first strip starts on the water
        'deck': bool(terrainH(s0x, s0z) < 0),
        'cards': meta['cards'],
        'geo': {k: GEO[k] for k in ('X0', 'Z0', 'RES', 'W', 'H', 'LON0', 'LAT0', 'KX', 'KZ')},
        'step': STEP, 'len': LEN, 'start': starts[0], 'starts': starts, 'fields': fields,
        'route_x': [round(float(v), 2) for v in RX], 'route_z': [round(float(v), 2) for v in RZ],
        'route_h': [round(float(v), 5) for v in RH], 'route_b': [round(float(v), 2) for v in RB],
        'bridges': bridges, 'sights': sights, 'landmarks': landmarks,
        'ponds': PONDS_OUT,
        'sky': meta['sky'], 'fog': meta['fog'], 'fog_far': FOG_FAR.get(KEY, 4000), 'water': meta['ground'],
        'dry': DRY, 'tbase': {'grass': 'gnd_fields'}.get(TBASE.get(KEY, 'grass'), TBASE.get(KEY, 'grass')),
        'tbase_m': 16.0 if TBASE.get(KEY, 'grass') == 'grass' else 22.0,
        'tstreet': TSTREET.get(KEY, ('paving', 22.0))[0], 'tstreet_m': TSTREET.get(KEY, ('paving', 22.0))[1],
        'park_tex': 'gnd_meadow' if KEY in ('paris', 'london', 'venice', 'newyork', 'lisboa') else 'forest',
        'sand_tex': 'desert' if KEY == 'cairo' else 'beach',
        'music': {'tune': tune, 'extra': extra, 'titles': titles},
        'terrain': {'nx': MSX + 1, 'nz': MSZ + 1, 'x0': X0, 'z0': Z0, 'dx': MDX, 'dz': MDZ},
        'prims': layout,
        'ground': GROUND,
    }
    if OSMB:
        level['osm'] = {'chunks': OSMB['chunks'], 'water': OSMB['water'], 'land': OSMB['land'], 'street': GROUND_COL[KEY][0],
                        'credit': '© OpenStreetMap contributors'}
    if D.get('meet'):
        level['meet'] = MEET
    if RIO:
        # the Sugarloaf and Urca as sculpted domes (Godot lathes them), and the bondinho's two spans
        level['domes'] = [{k: float(Dm[k]) if k != 'seed' else Dm[k] for k in ('x', 'z', 'R', 'H', 'sx', 'sz', 'lean', 'seed')} for Dm in DOMES]
        Uc = DOMES[0]; Sc = DOMES[1]
        a_ = [Uc['x'] + .12 * 220 * 1.15, 224.0, Uc['z']]
        b_ = [Sc['x'] + .2 * 240 * .92 - 20, 398.0, Sc['z'] - 10]
        sp = P(-22.9553, -43.1654)
        level['cables'] = [[[sp[0], terrainH(*sp) + 8, sp[1]], a_], [a_, b_]]
    with open(os.path.join(OUT, KEY + '_level.json'), 'w') as f:
        json.dump(level, f, separators=(',', ':'), default=float)
    print('loop %.0f m (%d samples), %.1f min per lap' % (LEN, NS, LEN / 34 / 60))
    print('buildings %d, far blocks %d, piers %d, trees %d' % (nb, nf, np_, len(prims['tree'])))
    print({k: len(v) for k, v in prims.items()})


if __name__ == '__main__':
    main()
