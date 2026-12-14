"""Build a city's real buildings and canals from its OpenStreetMap extract (osm/<city>.json.gz).

Called by bake_city.py. Inside the flight corridor every OSM building outline is raised to a 1920s height
(the city's era cap, tags where present, the city's usual storeys otherwise), clad in one of the city's
facades and roofed: small convex buildings get a hipped roof up to their centroid, the rest a flat roof
(courtyards stay open). Water areas that the coarse HD coastline misses (Venice's canals, docks, basins)
become water surfaces. Streets, squares and parks go to the ground painter.

Meshes are written as raw float chunks (data/osm_raw/<city>_<n>.bin, ~500 m cells) and turned into compressed
Godot meshes by tools/osm_to_res.gd (run headless after the bake).
Vertex layout of a raw chunk (float32 rows): x y z  nx ny nz  u v  facade roof  r g b  is_roof
  u, v: metres along the wall and up from the building's base (walls); roofs ignore them
"""
import gzip, json, math, os
import numpy as np

CELL = 500.0

# the tallest a building may stand in each city's 1920s (landmarks are models and keep their own height)
ERA_CAP = {'venice': 24, 'paris': 30, 'london': 36, 'newyork': 200, 'lisboa': 22, 'cairo': 28, 'salvador': 22,
           'manaus': 18, 'saopaulo': 48, 'petropolis': 14, 'ouropreto': 13, 'palmira': 10}
# usual storeys when OSM gives no height: (min, max) floors, metres per floor
STOREYS = {'venice': (3, 5, 3.4), 'paris': (5, 7, 3.2), 'london': (3, 5, 3.3), 'newyork': (4, 7, 3.4),
           'lisboa': (3, 5, 3.2), 'cairo': (3, 6, 3.3), 'salvador': (2, 4, 3.6), 'manaus': (1, 3, 3.8),
           'saopaulo': (2, 5, 3.5), 'petropolis': (1, 3, 3.8), 'ouropreto': (1, 3, 3.8), 'palmira': (1, 2, 3.8)}
SMALL = {'garage', 'garages', 'shed', 'hut', 'kiosk', 'carport', 'toilets', 'cabin', 'service', 'transformer_tower'}
TALL_KINDS = {'church', 'cathedral', 'chapel', 'basilica'}


def _hash(i, k=0.0):
    v = math.sin(i * 12.9898 + k * 78.233) * 43758.5453
    return v - math.floor(v)


def _area(r):
    return sum(r[i][0] * r[i - 1][1] - r[i - 1][0] * r[i][1] for i in range(len(r))) / 2


def load(city, root):
    p = os.path.join(root, 'osm', city + '.json.gz')
    if not os.path.exists(p): return None
    with gzip.open(p, 'rt', encoding='utf-8') as f:
        return json.load(f)


def build(ctx):
    """ctx: key, osm, terrainH, landS, in_corridor(x, z), keep_out(x, z), facades (list of (facade slice, roof slice)),
    tall_facades (for NY's towers), walls (hex tints), out_dir. Returns what the rest of the bake needs."""
    import mapbox_earcut as earcut
    from shapely.geometry import Polygon, LineString
    from shapely.ops import unary_union
    from shapely.prepared import prep

    key, osm = ctx['key'], ctx['osm']
    th, landS = ctx['terrainH'], ctx['landS']
    cap = ERA_CAP.get(key, 30)
    fmin, fmax, fh = STOREYS.get(key, (2, 4, 3.4))
    walls = [np.array([int(c[i:i + 2], 16) / 255 for i in (1, 3, 5)], np.float32) for c in ctx['walls']]
    chunks = {}
    footprints = []
    nb = 0

    def emit(cell, rows):
        chunks.setdefault(cell, []).append(rows)

    for b in osm['buildings']:
        if b.get('part'): continue
        ring = b['p'][:-1] if b['p'][0] == b['p'][-1] else b['p']
        if len(ring) < 3: continue
        a = _area(ring)
        if abs(a) < 14: continue
        cx = sum(p[0] for p in ring) / len(ring); cz = sum(p[1] for p in ring) / len(ring)
        if not ctx['in_corridor'](cx, cz) or ctx['keep_out'](cx, cz): continue
        # height: tags, then storeys, era cap
        oid = b['id']
        h = b.get('h')
        if not h and b.get('lv'): h = b['lv'] * fh + 1.0
        kind = b.get('k') or 'yes'
        if not h:
            if kind in SMALL: h = 3.5
            else:
                lv = fmin + int(_hash(oid) * (fmax - fmin + 1))
                h = lv * fh + .8
                if kind in TALL_KINDS: h = max(h, 18)
        h = max(3.0, min(h, cap * (0.92 + 0.08 * _hash(oid, 3.1))))
        # clad: the city's facades by building id, NY's tall ones in deco
        if ctx.get('tall_facades') and h > 60:
            fac, roof = ctx['tall_facades'][int(_hash(oid, 1.7) * len(ctx['tall_facades']))]
        else:
            fac, roof = ctx['facades'][int(_hash(oid, 1.7) * len(ctx['facades']))]
        tint = walls[int(_hash(oid, 5.3) * len(walls))] * (0.93 + 0.14 * _hash(oid, 7.7))
        holes = [r[:-1] if r[0] == r[-1] else r for r in b.get('holes', []) if len(r) >= 4]
        if a < 0: ring = ring[::-1]                          # outer ring anticlockwise in (x, z): area > 0
        holes = [hh[::-1] if _area(hh) > 0 else hh for hh in holes]   # holes clockwise
        # an OSM outline is land even where the coarse HD coastline has sea: stand it on the water line
        base = max(min(th(p[0], p[1]) for p in ring), .2) - .4
        top = base + h + .4
        rows = []

        def wall(r, solid_left):
            u = 0.0
            n_ = len(r)
            for i in range(n_):
                x0, z0 = r[i]; x1, z1 = r[(i + 1) % n_]
                dx, dz = x1 - x0, z1 - z0
                L = math.hypot(dx, dz)
                if L < .05: continue
                # outward normal: the solid lies to the left of an anticlockwise outer ring
                nx, nz = (dz / L, -dx / L)
                if not solid_left: nx, nz = -nx, -nz
                p00, p10 = (x0, base, z0), (x1, base, z1)
                p01, p11 = (x0, top, z0), (x1, top, z1)
                uv = {p00: (u, 0), p10: (u + L, 0), p01: (u, h + .4), p11: (u + L, h + .4)}
                for tri in ((p00, p01, p11), (p00, p11, p10)):
                    a_, b_, c_ = (np.array(t) for t in tri)
                    cr = np.cross(b_ - a_, c_ - a_)
                    if cr[0] * nx + cr[2] * nz < 0: tri = (tri[0], tri[2], tri[1])
                    for pnt in tri:
                        rows.append([*pnt, nx, 0, nz, *uv[pnt], fac, roof, *tint, 0])
                u += L

        wall(ring, True)
        for hh in holes: wall(hh, True)
        # roof: a hipped roof up to the centroid for small, nearly convex buildings without courtyards; flat otherwise
        poly = Polygon(ring, holes)
        if not poly.is_valid: poly = poly.buffer(0)
        convexity = poly.area / max(poly.convex_hull.area, 1e-6)
        pitched = not holes and convexity > .9 and 30 < abs(a) < 900 and len(ring) <= 8 and key not in ('cairo', 'newyork')
        if pitched:
            span = math.sqrt(abs(a))
            apex = (cx, top + max(1.2, min(4.0, span * .28)), cz)
            n_ = len(ring)
            for i in range(n_):
                p0 = (ring[i][0], top, ring[i][1]); p1 = (ring[(i + 1) % n_][0], top, ring[(i + 1) % n_][1])
                a_, b_, c_ = np.array(p0), np.array(apex), np.array(p1)
                cr = np.cross(b_ - a_, c_ - a_)
                tri = (p0, apex, p1)
                if cr[1] < 0: tri = (p0, p1, apex); cr = -cr
                nrm = cr / (np.linalg.norm(cr) + 1e-9)
                for pnt in tri:
                    rows.append([*pnt, *nrm, 0, 0, fac, roof, *tint, 1])
        else:
            verts = np.array(ring + [p for hh in holes for p in hh], np.float64)
            ends = [len(ring)]
            for hh in holes: ends.append(ends[-1] + len(hh))
            try:
                idx = earcut.triangulate_float64(verts, np.array(ends, np.uint32))
            except Exception:
                idx = []
            for t in range(0, len(idx), 3):
                tri = [verts[idx[t + k]] for k in range(3)]
                ps = [(p[0], top, p[1]) for p in tri]
                a_, b_, c_ = (np.array(p) for p in ps)
                if np.cross(b_ - a_, c_ - a_)[1] < 0: ps = [ps[0], ps[2], ps[1]]
                for pnt in ps:
                    rows.append([*pnt, 0, 1, 0, 0, 0, fac, roof, *tint, 1])
        if rows:
            emit((math.floor(cx / CELL), math.floor(cz / CELL)), rows)
            footprints.append((ring, holes, h))
            nb += 1

    # ---- water the coarse coastline misses: canals, docks, basins (flat surfaces just above the ground)
    water_rows = []
    wpolys = []
    for w in osm['water']:
        ring = w['p']
        if len(ring) < 4: continue
        try:
            pg = Polygon(ring, [hh for hh in w.get('holes', []) if len(hh) >= 4])
            if not pg.is_valid: pg = pg.buffer(0)
        except Exception:
            continue
        wpolys.append(pg)
    for c in osm.get('canals', []):
        if c.get('k') == 'canal' and len(c['l']) >= 2:
            wpolys.append(LineString(c['l']).buffer((c.get('w') or 7.0) / 2, cap_style=2))
    water_union = unary_union(wpolys) if wpolys else None
    if water_union is not None and not water_union.is_empty:
        geoms = getattr(water_union, 'geoms', [water_union])
        for pg in geoms:
            if pg.area < 40: continue
            c_ = pg.representative_point()
            if not ctx['in_corridor'](c_.x, c_.y): continue
            # only where the terrain is land (the HD coastline already has the sea and the big rivers)
            if landS(c_.x, c_.y) <= 0: continue
            pg = pg.simplify(.6)
            ext = list(pg.exterior.coords)[:-1]
            ints = [list(r.coords)[:-1] for r in pg.interiors]
            verts = np.array(ext + [p for r in ints for p in r], np.float64)
            ends = [len(ext)]
            for r in ints: ends.append(ends[-1] + len(r))
            try:
                idx = earcut.triangulate_float64(verts, np.array(ends, np.uint32))
            except Exception:
                continue
            y = min(th(p[0], p[1]) for p in ext[::max(1, len(ext) // 12)]) + .08
            for t in range(0, len(idx), 3):
                ps = [(verts[idx[t + k]][0], y, verts[idx[t + k]][1]) for k in range(3)]
                a_, b_, cc = (np.array(p) for p in ps)
                if np.cross(b_ - a_, cc - a_)[1] < 0: ps = [ps[0], ps[2], ps[1]]
                water_rows += [list(p) for p in ps]

    # ---- write raw chunks
    out_dir = ctx['out_dir']
    os.makedirs(out_dir, exist_ok=True)
    for f in os.listdir(out_dir):
        if f.startswith(key + '_'): os.remove(os.path.join(out_dir, f))
    layout = []
    for n, (cell, parts) in enumerate(sorted(chunks.items())):
        arr = np.array([r for p in parts for r in p], np.float32)
        fn = '%s_%d.bin' % (key, n)
        arr.tofile(os.path.join(out_dir, fn))
        mn, mx = arr[:, :3].min(0), arr[:, :3].max(0)
        layout.append({'file': fn, 'verts': len(arr), 'aabb': [*map(float, mn), *map(float, mx - mn)]})
    if water_rows:
        np.array(water_rows, np.float32).tofile(os.path.join(out_dir, key + '_water.bin'))
    covered = prep(unary_union([Polygon(r).buffer(0) for r, _, _ in footprints])) if footprints else None
    return {'chunks': layout, 'water': key + '_water.bin' if water_rows else None, 'buildings': nb,
            'tris': sum(L['verts'] for L in layout) // 3, 'footprints': footprints, 'covered': covered,
            'roads': osm['roads'], 'areas': osm['areas'], 'water_polys': [list(p.exterior.coords) for p in getattr(water_union, 'geoms', [water_union])] if water_union is not None and not water_union.is_empty else []}
