#!/usr/bin/env python3
"""Cut a city's flight corridor out of OpenStreetMap and compact it for the baker.

Runs in GitHub Actions (.github/workflows/fetch-osm.yml): the job downloads the Geofabrik extract for the
city's region, cuts the corridor out with osmium (`bbox` gives the box), exports it as a GeoJSON sequence
(osmium assembles multipolygons, courtyards included), and `compact` turns that into the game's local metres
(x east, z south, from the level's geo origin), written as osm/<city>.json.gz:

  buildings: [{"id", "p": outer ring [[x,z],...], "holes": [[...]], "h": metres or null, "lv": levels or null,
               "min": min height, "k": building=*, "roof": roof:shape, "c": building:colour, "m": building:material,
               "part": 1 for building:part only, "name"}]
  water:     areas of natural=water / waterway=riverbank|dock|basin|canal: {"p", "holes", "k"}
  canals:    waterway=canal|river drawn as lines: {"l": [[x,z],...], "w": width or null, "k"}
  roads:     {"l": line, "k": highway class, "w": width or null, "b": 1 if bridge}
  areas:     squares, piers, parks, gardens, grass, cemeteries, railway yards, forest, farmland: {"p", "holes", "k"}
  rails:     {"l": line}

Data (c) OpenStreetMap contributors, ODbL.
Usage: python3 tools/osm_fetch.py region <city>                     -> Geofabrik region path
       python3 tools/osm_fetch.py bbox <city>                       -> W,S,E,N of the corridor
       python3 tools/osm_fetch.py compact <city> <file.geojsonseq>  -> osm/<city>.json.gz
"""
import gzip, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
MARGIN = 1100.0     # metres each side of the flight line
REGION = {'venice': 'europe/italy/nord-est', 'newyork': 'north-america/us/new-york', 'paris': 'europe/france/ile-de-france',
          'london': 'europe/united-kingdom/england/greater-london', 'lisboa': 'europe/portugal',
          'salvador': 'south-america/brazil/nordeste', 'manaus': 'south-america/brazil/norte', 'cairo': 'africa/egypt',
          'saopaulo': 'south-america/brazil/sudeste', 'petropolis': 'south-america/brazil/sudeste',
          'ouropreto': 'south-america/brazil/sudeste', 'palmira': 'south-america/brazil/sudeste',
          'rio': 'south-america/brazil/sudeste'}


def num(v):
    if v is None: return None
    try:
        return float(str(v).lower().replace('m', '').replace(',', '.').strip().split(';')[0].split(' ')[0])
    except ValueError:
        return None


def level_geo(city):
    level = json.load(open(os.path.join(ROOT, 'data', city + '_level.json')))
    return level, level['geo']


def bbox(city):
    level, g = level_geo(city)
    rx, rz = level['route_x'], level['route_z']
    x0, x1 = min(rx) - MARGIN, max(rx) + MARGIN
    z0, z1 = min(rz) - MARGIN, max(rz) + MARGIN
    w, e = g['LON0'] + x0 / g['KX'], g['LON0'] + x1 / g['KX']
    n, s = g['LAT0'] - z0 / g['KZ'], g['LAT0'] - z1 / g['KZ']
    return '%.6f,%.6f,%.6f,%.6f' % (w, s, e, n)


def compact(city, path):
    level, g = level_geo(city)
    rx, rz = level['route_x'][::8], level['route_z'][::8]

    def to_xz(lo, la, *_):
        return [round((lo - g['LON0']) * g['KX'], 1), round(-(la - g['LAT0']) * g['KZ'], 1)]

    def near(r):
        """only features within the corridor (MARGIN of the flight line)"""
        # any of a handful of its points: a long river polygon's middle vertex can lie far off at the other end
        for x, z in r[::max(1, len(r) // 12)] + [r[-1]]:
            if any(abs(a - x) < MARGIN and abs(b - z) < MARGIN for a, b in zip(rx, rz)): return True
        return False

    out = {'city': city, 'credit': '(c) OpenStreetMap contributors, ODbL', 'buildings': [], 'water': [], 'canals': [],
           'roads': [], 'areas': [], 'rails': []}
    with open(path, encoding='utf-8') as f:
        for n_, line in enumerate(f):
            line = line.strip().lstrip('\x1e')
            if not line: continue
            ft = json.loads(line)
            geom, t = ft.get('geometry') or {}, ft.get('properties') or {}
            gt = geom.get('type')
            oid = t.get('@id') or n_
            if isinstance(oid, str):   # osmium writes ids like "w123" / "a456"
                oid = int(''.join(ch for ch in oid if ch.isdigit()) or n_)
            polys = geom['coordinates'] if gt == 'MultiPolygon' else [geom['coordinates']] if gt == 'Polygon' else []
            for pc in polys:
                outer = [to_xz(*p) for p in pc[0]]
                holes = [[to_xz(*p) for p in r] for r in pc[1:]]
                if len(outer) < 4 or not near(outer): continue
                if 'building' in t or 'building:part' in t:
                    if t.get('building') in ('no', 'roof', 'construction') or t.get('location') == 'underground': continue
                    out['buildings'].append({'id': oid, 'p': outer, 'holes': holes, 'h': num(t.get('height')),
                                             'lv': num(t.get('building:levels')), 'min': num(t.get('min_height')),
                                             'k': t.get('building') or t.get('building:part'), 'roof': t.get('roof:shape'),
                                             'c': t.get('building:colour'), 'm': t.get('building:material'),
                                             'part': 1 if 'building:part' in t and 'building' not in t else 0,
                                             'name': t.get('name')})
                elif t.get('natural') == 'water' or t.get('waterway') in ('riverbank', 'dock', 'basin', 'canal'):
                    out['water'].append({'p': outer, 'holes': holes, 'k': t.get('water') or t.get('waterway') or 'water'})
                elif 'highway' in t or 'area:highway' in t or t.get('place') == 'square':
                    out['areas'].append({'p': outer, 'holes': holes, 'k': 'square'})
                elif t.get('man_made') == 'pier':
                    out['areas'].append({'p': outer, 'holes': holes, 'k': 'pier'})
                else:
                    kind = (t.get('leisure') or t.get('landuse') or t.get('natural') or
                            ('cemetery' if t.get('amenity') == 'grave_yard' else None))
                    if kind: out['areas'].append({'p': outer, 'holes': holes, 'k': kind})
            if gt == 'LineString':
                ln = [to_xz(*p) for p in geom['coordinates']]
                if len(ln) < 2 or not near(ln): continue
                if t.get('tunnel') not in (None, 'no') or t.get('location') == 'underground' or t.get('layer', '0').startswith('-'):
                    continue                     # covered canals (Canal Saint-Martin under its boulevard), road tunnels
                if t.get('waterway') in ('canal', 'river'):
                    out['canals'].append({'l': ln, 'w': num(t.get('width')), 'k': t['waterway']})
                elif 'highway' in t:
                    out['roads'].append({'l': ln, 'k': t['highway'], 'w': num(t.get('width')),
                                         'b': 1 if t.get('bridge') not in (None, 'no') else 0})
                elif t.get('railway') == 'rail':
                    out['rails'].append({'l': ln})
                elif t.get('man_made') == 'pier':
                    out['roads'].append({'l': ln, 'k': 'pier', 'w': num(t.get('width')), 'b': 0})
    os.makedirs(os.path.join(ROOT, 'osm'), exist_ok=True)
    dst = os.path.join(ROOT, 'osm', city + '.json.gz')
    with gzip.open(dst, 'wt', encoding='utf-8') as f:
        json.dump(out, f, separators=(',', ':'))
    print('%s: %d buildings, %d water, %d canals, %d roads, %d areas, %d rails (%.1f MB)' % (
        city, len(out['buildings']), len(out['water']), len(out['canals']), len(out['roads']), len(out['areas']),
        len(out['rails']), os.path.getsize(dst) / 1e6), flush=True)


def main():
    cmd, city = sys.argv[1], sys.argv[2]
    if cmd == 'region': print(REGION[city])
    elif cmd == 'bbox': print(bbox(city))
    elif cmd == 'compact': compact(city, sys.argv[3])


if __name__ == '__main__':
    main()
