"""Paint a city's ground map: one image over the flight corridor, laid on the terrain by the terrain shader.

Called by bake_city.py once every building, tree and field is placed, so it paints what is really there:
- streets and cobbles in the gaps between buildings, with soft shade at the foot of every wall
- pale stone quays with a dark joint along every canal, river and harbour edge
- squares in big paving slabs, parks with gravel paths and tree shade
- fields with furrows and hedgerows, forest canopy, desert ripples
The base colours come from the terrain's own baked colours, so the map and the far terrain agree at the edges.
Written as assets/ground/<city>.png, RGB (imported with Basis Universal, a few MB per city).
"""
import math, os
import numpy as np
from scipy import ndimage

MAX_PX = 3072     # longest side
TARGET_MPP = 3.0  # metres per pixel when the corridor is small enough
MARGIN = 900      # metres of corridor each side of the flight line


def _hex(h):
    h = h.lstrip('#')
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)], np.float32)


def _noise(X, Z, f=1.0, seed=0.0):
    """Cheap smooth value-like noise from summed sines (vectorised), 0..1."""
    X = X * f; Z = Z * f
    n = (np.sin(X * .0021 + 1.3 + seed) * np.cos(Z * .0017 - seed) + .6 * np.sin(X * .0047 + Z * .0031 + .7 + seed * 2)
         + .35 * np.cos(X * .0093 - Z * .0081 + seed) + .2 * np.sin(X * .019 + Z * .013 - seed * 3))
    return n / 4.3 + .5


def _hash(a, b):
    v = np.sin(a * 12.9898 + b * 78.233) * 43758.5453
    return v - np.floor(v)


def paint(ctx):
    import cairocffi as cairo
    key = ctx['key']
    RX, RZ = np.asarray(ctx['RX']), np.asarray(ctx['RZ'])
    X0T, Z0T, TW, TH = ctx['terrain_rect']
    mx0 = max(X0T, RX.min() - MARGIN); mz0 = max(Z0T, RZ.min() - MARGIN)
    mx1 = min(X0T + TW, RX.max() + MARGIN); mz1 = min(Z0T + TH, RZ.max() + MARGIN)
    mpp = max(TARGET_MPP, max(mx1 - mx0, mz1 - mz0) / MAX_PX)
    W = int(math.ceil((mx1 - mx0) / mpp)); H = int(math.ceil((mz1 - mz0) / mpp))
    mx1, mz1 = mx0 + W * mpp, mz0 + H * mpp
    xs = (mx0 + (np.arange(W, dtype=np.float32) + .5) * mpp)[None, :]
    zs = (mz0 + (np.arange(H, dtype=np.float32) + .5) * mpp)[:, None]
    X = np.broadcast_to(xs, (H, W)); Z = np.broadcast_to(zs, (H, W))

    # ---- sample the coastline distance and the terrain's baked colours at map resolution
    sx0, sz0, sres, sdf = ctx['sdf_x0'], ctx['sdf_z0'], ctx['sdf_res'], ctx['sdf']
    S = ndimage.map_coordinates(sdf, [((Z - sz0) / sres).ravel(), ((X - sx0) / sres).ravel()], order=1, mode='nearest').reshape(H, W).astype(np.float32)
    tc, tx0, tz0, tdx, tdz = ctx['tcol'], ctx['tcol_x0'], ctx['tcol_z0'], ctx['tcol_dx'], ctx['tcol_dz']
    ci = ((X - tx0) / tdx).ravel(); cj = ((Z - tz0) / tdz).ravel()
    base = np.stack([ndimage.map_coordinates(tc[..., k], [cj, ci], order=1, mode='nearest') for k in range(4)], -1).reshape(H, W, 4).astype(np.float32)
    col = base[..., :3].copy()
    tex = base[..., 3].copy()          # park / forest texture weight, kept for the shader's detail texture
    land = S > 0

    # ---- rasterise what stands on the ground: building footprints, squares, parks, tree crowns
    def surface():
        s_ = cairo.ImageSurface(cairo.FORMAT_A8, W, H)
        c_ = cairo.Context(s_)
        c_.scale(1 / mpp, 1 / mpp); c_.translate(-mx0, -mz0)
        return s_, c_

    def to_np(s_):
        s_.flush()
        a = np.frombuffer(s_.get_data(), np.uint8).reshape(H, s_.get_stride())[:, :W]
        return a.astype(np.float32) / 255

    def quad(c_, x, z, w, d, ry):
        cc, ss = math.cos(ry), math.sin(ry)
        ax, az = cc * w / 2, -ss * w / 2
        bx, bz = ss * d / 2, cc * d / 2
        c_.move_to(x - ax - bx, z - az - bz); c_.line_to(x + ax - bx, z + az - bz)
        c_.line_to(x + ax + bx, z + az + bz); c_.line_to(x - ax + bx, z - az + bz); c_.close_path()

    def ring_path(c_, r):
        c_.move_to(*r[0])
        for p in r[1:]: c_.line_to(*p)
        c_.close_path()

    osm = ctx.get('osm')
    bs, bc = surface()
    for x, y, z, w, h, d, ry in ctx['footprints']:
        if mx0 - 60 < x < mx1 + 60 and mz0 - 60 < z < mz1 + 60:
            quad(bc, x, z, w, d, ry)
    bc.fill()
    if osm:
        bc.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
        for ring, holes, h in osm['footprints']:
            ring_path(bc, ring)
            for hh in holes: ring_path(bc, hh)
            bc.fill()
    B = to_np(bs)
    ps, pc = surface()
    for x, z, w, l, rot in ctx['plazas']:
        quad(pc, x, z, w, l, rot)
    pc.fill()
    ks, kc = surface()
    for x, z, w, l, rot in ctx['parks']:
        quad(kc, x, z, w, l, rot)
    kc.fill()
    # OpenStreetMap: squares, parks and gardens, streets and lanes, canals and docks
    RD = WT = None
    if osm:
        pc.set_fill_rule(cairo.FILL_RULE_EVEN_ODD); kc.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
        for a in osm['areas']:
            c_ = pc if a['k'] in ('square', 'pier', 'pedestrian') else kc if a['k'] in (
                'park', 'garden', 'grass', 'cemetery', 'meadow', 'playground', 'pitch', 'allotments', 'village_green') else None
            if c_ is None: continue
            ring_path(c_, a['p'])
            for hh in a.get('holes', []): ring_path(c_, hh)
            c_.fill()
        rs, rc = surface()
        rc.set_line_cap(cairo.LINE_CAP_ROUND); rc.set_line_join(cairo.LINE_JOIN_ROUND)
        WIDTH = {'motorway': 18, 'trunk': 16, 'primary': 14, 'secondary': 12, 'tertiary': 10, 'residential': 8,
                 'unclassified': 7, 'living_street': 6, 'service': 5, 'pedestrian': 6, 'footway': 3, 'path': 2.5,
                 'steps': 3, 'cycleway': 3, 'track': 4, 'pier': 6}
        for r in osm['roads']:
            w = r.get('w') or WIDTH.get(r['k'], 0)
            if not w or len(r['l']) < 2: continue
            rc.set_line_width(w)
            rc.move_to(*r['l'][0])
            for p in r['l'][1:]: rc.line_to(*p)
            rc.stroke()
        RD = to_np(rs)
        ws, wc = surface()
        wc.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
        for ring in osm['water_polys']:
            if len(ring) >= 3:
                ring_path(wc, ring)
        wc.fill()
        WT = to_np(ws)
    PLZ = to_np(ps)
    PRK = to_np(ks)
    ts, tcx = surface()
    for x, z, r in ctx['trees']:
        if mx0 < x < mx1 and mz0 < z < mz1:
            tcx.arc(x, z, r, 0, 2 * math.pi); tcx.close_path()
    tcx.fill()
    TR = to_np(ts)

    px = lambda m: m / mpp   # metres -> pixels
    # where OSM has buildings, streets and squares over the old map's sea, it is land (Venice's islands)
    if osm:
        ol = np.maximum(np.maximum(B, PLZ), RD if RD is not None else 0) > .3
        ol = ndimage.binary_dilation(ol, iterations=max(1, int(px(2.5))))
        if WT is not None: ol &= WT < .5
        newl = ol & ~land
        col[newl] = _hex(ctx['street'])
        land = land | ol
    built = ndimage.gaussian_filter(B, px(14)) > .02            # the urban fabric: within ~15-20 m of buildings
    urban = built & land & (PRK < .5)

    # ---- streets: paving between the buildings, varied plot by plot, with a darker gutter grain
    street = _hex(ctx['street'])
    quay_c = _hex(ctx['quay'])
    plot = _hash(np.floor(X / 9.0), np.floor(Z / 9.0))[..., None]
    pave = street * (0.9 + 0.16 * plot) * (0.95 + 0.1 * _noise(X, Z, 6.0, 1.7)[..., None])
    uw = np.clip(ndimage.gaussian_filter(urban.astype(np.float32), px(3)), 0, 1)[..., None]
    col = col * (1 - uw * .85) + pave * uw * .85
    tex = tex * (1 - uw[..., 0])

    # ---- OSM streets: darker setts along the real street lines; canals: a stone fondamenta round the water
    if RD is not None:
        rw = np.clip(ndimage.gaussian_filter(RD, px(.8)), 0, 1)[..., None] * land[..., None]
        col = col * (1 - rw * .6) + pave * .82 * rw * .6
    if WT is not None and WT.any():
        edge_w = np.clip(ndimage.maximum_filter(WT, size=max(3, int(px(5)))) - WT, 0, 1) * land
        ew = ndimage.gaussian_filter(edge_w, px(.6))[..., None]
        col = col * (1 - ew) + quay_c * (0.97 + 0.06 * plot) * ew
        col = col * (1 - WT[..., None]) + _hex('#3c5a5c') * WT[..., None]

    # ---- squares: large pale slabs in a grid turned to the square, a darker border
    slab = _hex(ctx['plaza_col'])
    g = (np.abs(((X * .7 + Z * .7) / 6.0) % 1 - .5) > .46) | (np.abs(((X * .7 - Z * .7) / 6.0) % 1 - .5) > .46)
    sq = slab * np.where(g, .86, 1.0)[..., None] * (0.96 + 0.08 * plot)
    pw = np.clip(ndimage.gaussian_filter(PLZ, px(1.5)), 0, 1)[..., None] * land[..., None]
    col = col * (1 - pw) + sq * pw
    edge = np.clip(ndimage.gaussian_filter(PLZ, px(2)) - ndimage.gaussian_filter(PLZ, px(.6)), 0, 1)
    col *= (1 - np.abs(edge)[..., None] * 1.2)

    # ---- parks: winding gravel paths and the grass under the trees
    if PRK.any():
        n1 = _noise(X, Z, 3.2, 4.1); n2 = _noise(X, Z, 2.1, 9.3)
        path = (np.abs(n1 - .5) < .012) | (np.abs(n2 - .5) < .009)
        path &= (PRK > .5) & land
        pathw = np.clip(ndimage.gaussian_filter(path.astype(np.float32), px(1.2)) * 2.2, 0, 1)[..., None]
        col = col * (1 - pathw) + _hex('#cbbf9f') * pathw
        tex = tex * (1 - pathw[..., 0])

    # ---- country: furrowed fields with hedgerows, mottled forest canopy, rippled desert
    fields = ctx['fields_mask'](X, Z, S)          # 0 none, 1 fields, 2 forest, 3 desert
    m1 = (fields == 1) & ~urban
    if m1.any():
        # organic fields: a Voronoi of jittered seeds (~120 m apart) over wobbling coordinates, so plots
        # have irregular straight-ish edges like real farmland; farm tracks follow a coarser Voronoi
        from scipy.spatial import cKDTree
        wx = X + (_noise(X, Z, 5.0, 1.1) - .5) * 34; wz = Z + (_noise(X, Z, 5.0, 7.7) - .5) * 34
        def voronoi(spacing, seed):
            gx = np.arange(mx0 - spacing, mx1 + spacing, spacing); gz = np.arange(mz0 - spacing, mz1 + spacing, spacing)
            GX, GZ = np.meshgrid(gx, gz)
            jx = (_hash(GX * .013 + seed, GZ * .017) - .5) * spacing * .9
            jz = (_hash(GX * .019, GZ * .011 + seed) - .5) * spacing * .9
            pts = np.stack([(GX + jx).ravel(), (GZ + jz).ravel()], -1)
            ii = np.nonzero(m1.ravel())[0]
            d, idx = cKDTree(pts).query(np.stack([wx.ravel()[ii], wz.ravel()[ii]], -1), k=2, workers=-1)
            return ii, idx[:, 0], d[:, 1] - d[:, 0]
        ii, fid, gap = voronoi(125.0, 3.3)
        PAL = np.array([_hex(c) for c in ('#8fae5c', '#9bb866', '#7f9c4c', '#c8ac64', '#b9a05a', '#6f8f43',
                                          '#8a6c4a', '#9a7a52', '#a8b870', '#5f7f3e', '#d0b878', '#7a8a46')])
        fh_ = _hash(fid * .37 + 1.0, fid * .61 + 2.0)
        fc = PAL[(fh_ * len(PAL)).astype(int) % len(PAL)]
        ang = _hash(fid * .23, fid * .71) * math.pi
        xs_, zs_ = X.ravel()[ii], Z.ravel()[ii]
        fur = np.sin((xs_ * np.cos(ang) + zs_ * np.sin(ang)) * .45)   # furrows / crop rows ~14 m apart
        furrowed = fh_ > .3
        shade_ = np.where(furrowed, .93 + .07 * fur, 1.0) * (.95 + .1 * _hash(fid * 1.7, fid * .3))
        flat_ = col.reshape(-1, 3)
        flat_[ii] = fc * shade_[:, None]
        # hedgerows on the plot edges, farm tracks on the coarser grid
        hedge = gap < 6.0
        flat_[ii[hedge]] = flat_[ii[hedge]] * .5 + _hex('#3a5a2a') * .5
        ii2, _, gap2 = voronoi(520.0, 8.1)
        track = gap2 < 5.5
        flat_[ii2[track]] = _hex('#b09a74') * (.95 + .1 * _hash(ii2[track] * .001, 1.0))[:, None]
        col = flat_.reshape(H, W, 3)
    m2 = (fields == 2) & ~urban
    can = _noise(X, Z, 18.0, 2.2) * .6 + _noise(X, Z, 41.0, 5.1) * .4
    col[m2] *= (0.72 + 0.5 * can[m2])[..., None]
    m3 = (fields == 3) & ~urban
    rip = np.sin((X * .82 + Z * .57) * .55 + _noise(X, Z, 4.0, 3.3) * 14)
    col[m3] *= (0.94 + 0.06 * rip[m3] + 0.08 * (_noise(X, Z, 2.0, 8.8)[m3] - .5))[..., None]

    # ---- quays: a pale stone edge along every bank with a dark joint and a wet line at the water
    quay = _hex(ctx['quay'])
    qw = (np.clip(1 - S / 3.2, 0, 1) * (S > 0))[..., None] * (1.0 if not ctx['dry'] else .3)
    col = col * (1 - qw) + quay * (0.98 + 0.06 * plot) * qw
    joint = ((S > 3.0) & (S < 3.8)).astype(np.float32)
    col *= (1 - ndimage.gaussian_filter(joint, px(.4))[..., None] * .35)
    wet = (S > 0) & (S < .7)
    col[wet] *= .72

    # ---- shade: soft occlusion round every building (a little longer on the side away from the sun) and under trees
    occ = ndimage.gaussian_filter(B, px(4.0)) * .75 + ndimage.gaussian_filter(B, px(11.0)) * .5
    sdx, sdz = ctx['shadow_dir']
    sh = ndimage.shift(ndimage.gaussian_filter(B, px(3.0)), (px(sdz * 5), px(sdx * 5)), order=1, mode='constant')
    shade = np.clip(occ * .55 + sh * .45, 0, 1) * (1 - B)
    tsh = ndimage.shift(ndimage.gaussian_filter(TR, px(1.5)), (px(sdz * 3), px(sdx * 3)), order=1, mode='constant')
    shade = np.clip(shade + tsh * .55, 0, 1)
    col *= (1 - shade[..., None] * .55)

    # gentle large-scale variation so nothing reads as a flat fill
    col *= (0.95 + 0.1 * _noise(X, Z, .7, 6.6))[..., None]

    img8 = (np.clip(col, 0, 1) * 255 + .5).astype(np.uint8)
    out = ctx['out_png']
    os.makedirs(os.path.dirname(out), exist_ok=True)
    from PIL import Image
    Image.fromarray(img8, 'RGB').save(out)
    # where the city's street paving shows (the terrain shader picks the street, country or park detail tile)
    sm = (np.clip(uw[..., 0] * land, 0, 1) * 255 + .5).astype(np.uint8)
    Image.fromarray(sm, 'L').resize((max(1, W // 2), max(1, H // 2)), Image.BILINEAR).save(out[:-4] + '_street.png')
    return {'x0': mx0, 'z0': mz0, 'w': mx1 - mx0, 'h': mz1 - mz0, 'mpp': mpp, 'px': [W, H]}
