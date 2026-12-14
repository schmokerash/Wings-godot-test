#!/usr/bin/env python3
"""Download a city's flight corridor from OpenStreetMap (Overpass API) and compact it for the baker.

Runs in GitHub Actions (.github/workflows/fetch-osm.yml), which can reach Overpass.
The corridor is the baked flight loop plus MARGIN metres each side, cut into tiles so each Overpass
request stays small. Everything is converted to the game's local metres (x east, z south, from the
level's geo origin) and written as osm/<city>.json.gz:

  buildings: [{"id", "p": [[x,z],...] outer ring, "holes": [[...]], "h": metres or null, "lv": levels or null,
               "min": min height, "k": building=*, "roof": roof:shape, "c": building:colour, "m": building:material}]
  water:     polygons of natural=water / waterway=riverbank|dock|canal (areas), each {"p", "holes", "k"}
  canals:    waterway=canal|river lines mapped as lines, {"l": [[x,z],...], "w": width}
  roads:     {"l": line, "k": highway class, "w": width or null, "b": 1 if bridge}
  areas:     pedestrian squares, parks, gardens, grass, cemeteries, railway yards, forest, farmland: {"p", "holes", "k"}
  rails:     {"l": line}

Data (c) OpenStreetMap contributors, ODbL. Usage: python3 tools/osm_fetch.py venice [paris ...]
"""
import gzip, json, math, os, sys, time, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
MARGIN = 1100.0     # metres each side of the flight line
TILE = 2200.0       # metres per Overpass request tile
SERVERS = ['https://overpass-api.de/api/interpreter', 'https://overpass.kumi.systems/api/interpreter',
           'https://overpass.private.coffee/api/interpreter']

QUERY = """[out:json][timeout:300][maxsize:1073741824];
(
  way["building"]({b});
  relation["building"]({b});
  way["building:part"]({b});
  way["natural"="water"]({b});
  relation["natural"="water"]({b});
  way["waterway"~"^(riverbank|dock|canal|river|basin)$"]({b});
  relation["waterway"~"^(riverbank|dock)$"]({b});
  way["highway"]({b});
  way["area:highway"]({b});
  way["place"="square"]({b});
  way["leisure"~"^(park|garden|pitch|playground)$"]({b});
  relation["leisure"~"^(park|garden)$"]({b});
  way["landuse"~"^(grass|forest|meadow|farmland|orchard|cemetery|railway|vineyard|allotments)$"]({b});
  relation["landuse"~"^(forest|farmland|meadow|cemetery)$"]({b});
  way["natural"~"^(wood|scrub|beach|sand)$"]({b});
  way["amenity"="grave_yard"]({b});
  way["railway"="rail"]({b});
  way["man_made"="pier"]({b});
);
out geom qt;
"""


def fetch(query):
    data = urllib.parse.urlencode({'data': query}).encode()
    last = None
    for attempt in range(8):
        url = SERVERS[attempt % len(SERVERS)]
        try:
            req = urllib.request.Request(url, data=data, headers={'User-Agent': 'wings-over-brasil-bake/1.0'})
            with urllib.request.urlopen(req, timeout=400) as r:
                return json.loads(r.read().decode('utf-8'))
        except Exception as e:  # 429 / 504 / timeouts: back off and try the next server
            last = e
            wait = 20 * (attempt + 1)
            print('  overpass failed (%s), retrying in %ds' % (e, wait), flush=True)
            time.sleep(wait)
    raise RuntimeError('overpass kept failing: %s' % last)


def num(v):
    if v is None: return None
    try:
        s = str(v).lower().replace('m', '').replace(',', '.').strip().split(';')[0].split(' ')[0]
        return float(s)
    except ValueError:
        return None


def main():
    for city in sys.argv[1:]:
        level = json.load(open(os.path.join(ROOT, 'data', city + '_level.json')))
        g = level['geo']
        to_ll = lambda x, z: (g['LAT0'] - z / g['KZ'], g['LON0'] + x / g['KX'])
        to_xz = lambda la, lo: (round((lo - g['LON0']) * g['KX'], 1), round(-(la - g['LAT0']) * g['KZ'], 1))
        rx, rz = level['route_x'], level['route_z']
        x0, x1 = min(rx) - MARGIN, max(rx) + MARGIN
        z0, z1 = min(rz) - MARGIN, max(rz) + MARGIN
        # only tiles the corridor actually crosses
        tiles = []
        nx, nz = math.ceil((x1 - x0) / TILE), math.ceil((z1 - z0) / TILE)
        for i in range(nx):
            for j in range(nz):
                tx0, tz0 = x0 + i * TILE, z0 + j * TILE
                tx1, tz1 = tx0 + TILE, tz0 + TILE
                near = any(tx0 - MARGIN < a < tx1 + MARGIN and tz0 - MARGIN < b < tz1 + MARGIN for a, b in zip(rx[::10], rz[::10]))
                if near: tiles.append((tx0, tz0, tx1, tz1))
        print('== %s: %d tiles' % (city, len(tiles)), flush=True)
        seen = {}
        for k, (tx0, tz0, tx1, tz1) in enumerate(tiles):
            s, w = to_ll(tx0, tz1)
            n, e = to_ll(tx1, tz0)
            bbox = '%.6f,%.6f,%.6f,%.6f' % (s, w, n, e)
            res = fetch(QUERY.replace('{b}', bbox))
            for el in res.get('elements', []):
                seen[(el['type'], el['id'])] = el
            print('  tile %d/%d: %d elements, %d total' % (k + 1, len(tiles), len(res.get('elements', [])), len(seen)), flush=True)
            time.sleep(4)

        def ring(geom):
            return [list(to_xz(p['lat'], p['lon'])) for p in geom if p]

        def poly_of(el):
            """outer ring + holes; relations stitch their member ways"""
            if el['type'] == 'way':
                if 'geometry' not in el or len(el['geometry']) < 4: return None
                return ring(el['geometry']), []
            outers, inners = [], []
            for m in el.get('members', []):
                if m.get('type') != 'way' or 'geometry' not in m: continue
                (inners if m.get('role') == 'inner' else outers).append(ring(m['geometry']))
            outers = stitch(outers); inners = stitch(inners)
            if not outers: return None
            outers.sort(key=lambda r: -abs(area(r)))
            return outers[0], inners

        out = {'city': city, 'credit': '(c) OpenStreetMap contributors, ODbL', 'buildings': [], 'water': [], 'canals': [],
               'roads': [], 'areas': [], 'rails': []}
        for (typ, oid), el in seen.items():
            t = el.get('tags', {})
            if 'building' in t or 'building:part' in t:
                if t.get('building') in ('no', 'roof', 'construction') or t.get('location') == 'underground': continue
                pg = poly_of(el)
                if not pg or len(pg[0]) < 4: continue
                out['buildings'].append({'id': oid, 'p': pg[0], 'holes': pg[1], 'h': num(t.get('height')),
                                         'lv': num(t.get('building:levels')), 'min': num(t.get('min_height')),
                                         'k': t.get('building') or t.get('building:part'), 'roof': t.get('roof:shape'),
                                         'c': t.get('building:colour'), 'm': t.get('building:material'),
                                         'part': 1 if 'building:part' in t else 0, 'name': t.get('name')})
                continue
            area_way = el['type'] == 'relation' or (el.get('geometry') and len(el['geometry']) > 3 and
                                                    el['geometry'][0] == el['geometry'][-1])
            if t.get('natural') == 'water' or t.get('waterway') in ('riverbank', 'dock', 'basin') or \
                    (t.get('waterway') == 'canal' and t.get('area') == 'yes'):
                pg = poly_of(el)
                if pg: out['water'].append({'p': pg[0], 'holes': pg[1], 'k': t.get('water') or t.get('waterway') or 'water'})
                continue
            if t.get('waterway') in ('canal', 'river') and el['type'] == 'way' and 'geometry' in el:
                out['canals'].append({'l': ring(el['geometry']), 'w': num(t.get('width')), 'k': t['waterway']})
                continue
            if 'highway' in t and el['type'] == 'way' and 'geometry' in el:
                if t.get('area') == 'yes' and area_way:
                    pg = poly_of(el)
                    if pg: out['areas'].append({'p': pg[0], 'holes': pg[1], 'k': 'square'})
                else:
                    out['roads'].append({'l': ring(el['geometry']), 'k': t['highway'], 'w': num(t.get('width')),
                                         'b': 1 if t.get('bridge') not in (None, 'no') else 0})
                continue
            if t.get('railway') == 'rail' and el['type'] == 'way' and 'geometry' in el:
                out['rails'].append({'l': ring(el['geometry'])})
                continue
            if t.get('man_made') == 'pier' and el['type'] == 'way' and 'geometry' in el:
                if area_way:
                    pg = poly_of(el)
                    if pg: out['areas'].append({'p': pg[0], 'holes': pg[1], 'k': 'pier'})
                else:
                    out['roads'].append({'l': ring(el['geometry']), 'k': 'pier', 'w': num(t.get('width')), 'b': 0})
                continue
            kind = ('square' if t.get('place') == 'square' or 'area:highway' in t else
                    t.get('leisure') or t.get('landuse') or t.get('natural') or ('cemetery' if t.get('amenity') == 'grave_yard' else None))
            if kind and area_way:
                pg = poly_of(el)
                if pg: out['areas'].append({'p': pg[0], 'holes': pg[1], 'k': kind})
        os.makedirs(os.path.join(ROOT, 'osm'), exist_ok=True)
        path = os.path.join(ROOT, 'osm', city + '.json.gz')
        with gzip.open(path, 'wt', encoding='utf-8') as f:
            json.dump(out, f, separators=(',', ':'))
        print('  wrote %s: %d buildings, %d water, %d canals, %d roads, %d areas, %d rails (%.1f MB)' % (
            path, len(out['buildings']), len(out['water']), len(out['canals']), len(out['roads']), len(out['areas']),
            len(out['rails']), os.path.getsize(path) / 1e6), flush=True)


def area(r):
    return sum(r[i][0] * r[i - 1][1] - r[i - 1][0] * r[i][1] for i in range(len(r))) / 2


def stitch(parts):
    """Join multipolygon member ways that share end points into closed rings."""
    parts = [p[:] for p in parts if len(p) > 1]
    rings = []
    while parts:
        cur = parts.pop(0)
        changed = True
        while cur[0] != cur[-1] and changed:
            changed = False
            for i, p in enumerate(parts):
                if p[0] == cur[-1]: cur += p[1:]
                elif p[-1] == cur[-1]: cur += p[::-1][1:]
                elif p[-1] == cur[0]: cur = p + cur[1:]
                elif p[0] == cur[0]: cur = p[::-1] + cur[1:]
                else: continue
                parts.pop(i); changed = True
                break
        if len(cur) >= 4: rings.append(cur)
    return rings


if __name__ == '__main__':
    main()
