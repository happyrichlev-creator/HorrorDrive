"""Heightmap + Terrain3D control map for ForestHighway (2 x 4 km playable, 2048 x 4096 px, 1 m/px).

Map coords: x east, y north (metres, origin at map centre). Godot: X = x, Z = -y.
Image row 0 = north edge (Z = -2048), col 0 = west edge (X = -1024).

Outputs (out_dir): height_f32.raw, control_u32.raw, layout.json, preview.png, preview_height.png
usage: python -I gen_forest_highway.py <out_dir>
"""
import json, math, os, sys
import numpy as np
import OpenImageIO as oiio

OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
W, H = 2048, 4096
rng = np.random.default_rng(20261216)

xs = np.arange(W, dtype=np.float32) - 1024.0 + 0.5
ys = 2048.0 - np.arange(H, dtype=np.float32) - 0.5
X, Y = np.meshgrid(xs, ys)          # (H, W)


def smoothstep(e0, e1, v):
    t = np.clip((v - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def value_noise(cell, seed_off=0):
    """Smooth value noise in [-1, 1] with lattice spacing `cell` metres."""
    gw, gh = int(W / cell) + 3, int(H / cell) + 3
    g = np.random.default_rng(1000 + seed_off).uniform(-1, 1, (gh, gw)).astype(np.float32)
    fx = (np.arange(W, dtype=np.float32) + 0.5) / cell
    fy = (np.arange(H, dtype=np.float32) + 0.5) / cell
    ix, iy = fx.astype(int), fy.astype(int)
    tx, ty = fx - ix, fy - iy
    tx = tx * tx * tx * (tx * (tx * 6 - 15) + 10)
    ty = ty * ty * ty * (ty * (ty * 6 - 15) + 10)
    a = g[iy][:, ix]; b = g[iy][:, ix + 1]
    c = g[iy + 1][:, ix]; d = g[iy + 1][:, ix + 1]
    top = a + (b - a) * tx[None, :]
    bot = c + (d - c) * tx[None, :]
    return top + (bot - top) * ty[:, None]


def fbm(cell, octaves, seed, gain=0.5):
    s, amp, tot = np.zeros((H, W), np.float32), 1.0, 0.0
    for o in range(octaves):
        s += amp * value_noise(cell / (2 ** o), seed + o * 17)
        tot += amp
        amp *= gain
    return s / tot


def ridged(cell, octaves, seed):
    s, amp, tot = np.zeros((H, W), np.float32), 1.0, 0.0
    for o in range(octaves):
        n = 1.0 - np.abs(value_noise(cell / (2 ** o), seed + o * 31))
        s += amp * n * n
        tot += amp
        amp *= 0.5
    return s / tot


def catmull(points, step=4.0):
    p = np.array(points, dtype=np.float64)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(p) - 2):
        p0, p1, p2, p3 = p[i - 1], p[i], p[i + 1], p[i + 2]
        n = max(2, int(np.linalg.norm(p2 - p1) / step))
        for t in np.linspace(0, 1, n, endpoint=False):
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    out.append(p[-2])
    return np.array(out)


def polyline_distance(pts, margin):
    """Per-pixel distance to polyline and arc-length parameter of the nearest point."""
    dist = np.full((H, W), 1e9, np.float32)
    param = np.zeros((H, W), np.float32)
    side = np.zeros((H, W), np.float32)          # +1 left of the direction of travel, -1 right
    seg_len = np.linalg.norm(np.diff(pts, axis=0), axis=1)
    cum = np.concatenate([[0], np.cumsum(seg_len)])
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        x0, x1 = min(a[0], b[0]) - margin, max(a[0], b[0]) + margin
        y0, y1 = min(a[1], b[1]) - margin, max(a[1], b[1]) + margin
        c0 = max(0, int(x0 + 1024)); c1 = min(W, int(x1 + 1024) + 1)
        r0 = max(0, int(2048 - y1)); r1 = min(H, int(2048 - y0) + 1)
        if c0 >= c1 or r0 >= r1:
            continue
        px, py = X[r0:r1, c0:c1], Y[r0:r1, c0:c1]
        ab = b - a
        L2 = float(ab @ ab) or 1e-9
        t = np.clip(((px - a[0]) * ab[0] + (py - a[1]) * ab[1]) / L2, 0, 1)
        d = np.hypot(px - (a[0] + t * ab[0]), py - (a[1] + t * ab[1]))
        sub = dist[r0:r1, c0:c1]
        m = d < sub
        sub[m] = d[m]
        param[r0:r1, c0:c1][m] = (cum[i] + t * seg_len[i])[m]
        cross = ab[0] * (py - a[1]) - ab[1] * (px - a[0])
        side[r0:r1, c0:c1][m] = np.where(cross >= 0, 1.0, -1.0)[m]
    return dist, param, cum, side


def curvature(pts, window=9):
    """Signed curvature per polyline point (+ = turning left), smoothed."""
    d = np.diff(pts, axis=0)
    ang = np.unwrap(np.arctan2(d[:, 1], d[:, 0]))
    seg = np.linalg.norm(d, axis=1)
    k = np.diff(ang) / np.maximum(1e-6, 0.5 * (seg[1:] + seg[:-1]))
    k = np.concatenate([[k[0]], k, [k[-1]]])
    return np.convolve(np.pad(k, window // 2, mode='edge'), np.ones(window) / window, mode='valid')


def sample(arr, x, y):
    c = int(np.clip(x + 1024, 0, W - 1)); r = int(np.clip(2048 - y, 0, H - 1))
    return float(arr[r, c])


# ---------------------------------------------------------------- layout ----
VALLEY_H = 20.5           # forest valley floor
WATER_H = 17.8            # lake + river water surface
ROAD = [(-260, -2060), (-250, -1800), (-150, -1560), (-300, -1300), (-200, -1050), (20, -850),
        (60, -600), (-60, -380), (-260, -150), (-180, 120), (40, 330), (10, 560), (-160, 760),
        (-120, 1000), (-60, 1150)]
RIVER = [(440, 1400), (515, 1270), (600, 1175), (575, 1060), (490, 965), (520, 850), (635, 770),
         (660, 650), (595, 540), (650, 430), (775, 360), (860, 255), (960, 170), (1070, 115)]
LAKE_C = (230.0, 1470.0)
PAD = dict(center=(122.0, -600.0), size=(90.0, 140.0))   # east of the road, (x, y) extents

road_pts = catmull(ROAD)
river_pts = catmull(RIVER)

# ------------------------------------------------------------ base relief --
south = smoothstep(480, -1250, Y)                      # 0 valley ... 1 southern highlands
hills = fbm(520, 5, 1) * 0.75 + fbm(160, 4, 2) * 0.25
base = VALLEY_H + 52.0 * south + (2.0 + 38.0 * south) * hills
base += 0.6 * fbm(40, 3, 3)                            # micro relief everywhere

# mountains around the whole map (irregular band)
d_edge = np.minimum.reduce([X + 1000, 1000 - X, Y + 2000, 2000 - Y]) + 140 * fbm(600, 3, 4)
ring = smoothstep(430, 30, d_edge)
mount = ring ** 1.25 * (120 + 120 * ridged(700, 6, 5))

# road and river distances (also used to open the pass / gorge through the ring)
d_road, s_road, road_cum, _ = polyline_distance(road_pts, 260)
d_river, s_river, river_cum, r_side = polyline_distance(river_pts, 260)
mount *= smoothstep(30, 240, d_road) * 0.85 + 0.15 * smoothstep(20, 60, d_road)
mount *= smoothstep(25, 220, d_river)

hgt = base + mount

# flat forest valley at the end of the highway, plus the lake / river lowland
valley = smoothstep(380, 700, Y) * (1 - ring) ** 2
river_band = smoothstep(170, 90, d_river) * (1 - smoothstep(0.35, 0.8, ring))
flat_target = VALLEY_H + 0.45 * fbm(60, 3, 6)
w_flat = np.maximum(valley, river_band)
hgt = hgt * (1 - w_flat) + flat_target * w_flat

# lake: irregular shoreline (radius modulated by angle noise)
dx, dy = (X - LAKE_C[0]) / 1.45, Y - LAKE_C[1]
ang = np.arctan2(dy, dx)
r = np.hypot(dx, dy)
phase = rng.uniform(0, 2 * np.pi, 6)
rad = 245 + 38 * np.sin(2 * ang + phase[0]) + 26 * np.sin(3 * ang + phase[1]) \
      + 18 * np.sin(5 * ang + phase[2]) + 10 * np.sin(8 * ang + phase[3]) + 14 * fbm(90, 3, 7)
inside = r / rad                                       # <1 inside the lake
d_shore = (inside - 1.0) * rad                         # ~metres from the shoreline (+ outside)
# shore character along the perimeter: >0.3 sandy beach, <-0.25 rocky, else grassy
shore_t = 0.75 * np.sin(ang + 0.7) + 0.35 * np.sin(3 * ang + 2.1) + 0.2 * fbm(120, 2, 21)
beach = smoothstep(0.15, 0.45, shore_t)
rocky = smoothstep(-0.1, -0.4, shore_t)
# lake bed: clear shallow shelf near the shore, then a deep basin
shelf_w = 10 + 12 * beach                              # wide shallows at beaches
bed = WATER_H - 0.15 - 1.6 * smoothstep(0, shelf_w, -d_shore) \
      - 8.5 * smoothstep(shelf_w, shelf_w + 90, -d_shore) - 0.25 * fbm(25, 2, 22)
# shore rise: gentle at beaches, steep and bumpy where rocky
rise_w = 6 + 12 * beach - 3 * rocky
land = WATER_H + 0.15 + (hgt - WATER_H - 0.15) * smoothstep(0, rise_w + 30, d_shore)
land = np.maximum(land, WATER_H + 0.15 + 1.4 * rocky * smoothstep(0, 4, d_shore)
                  * (0.6 + 0.4 * fbm(9, 2, 23)))
hgt = np.where(d_shore < 0, bed, np.where(d_shore < rise_w + 30, land, hgt))

# river: meandering channel that widens into the lake outlet; thalweg on the outer bend
k_pts = curvature(river_pts)
k_pix = np.interp(s_river, river_cum, k_pts)            # signed curvature at nearest point
inner = np.sign(k_pix) == r_side                        # inside of the bend (point bar)
bendy = smoothstep(0.002, 0.012, np.abs(k_pix))
hw = 7.0 + 2.5 * fbm(60, 2, 24) + 22.0 * np.exp(-s_river / 80.0)   # half width + outlet flare
u = d_river / hw                                        # 0 centre .. 1 water edge
depth = (1.6 + 0.5 * fbm(80, 2, 25)) * (1 + 0.5 * bendy)
shift = np.where(inner, 1.0 + 0.6 * bendy, 1.0 - 0.45 * bendy)   # deeper toward the outer bank
river_bed = WATER_H - 0.1 - depth * np.clip(1 - (u * shift) ** 2, 0, 1)
bank_w = np.where(inner, 4 + 8 * bendy, 5 - 2.5 * bendy)        # gentle sand bar vs cut bank
bank_top = np.where(inner, WATER_H + 0.3, WATER_H + 0.5 + 0.8 * bendy * (0.6 + 0.4 * fbm(15, 2, 26)))
t_bank = smoothstep(0, bank_w, d_river - hw)
bank_h = bank_top + (np.maximum(hgt, bank_top) - bank_top) * smoothstep(0, 40, d_river - hw - bank_w)
near_bank = d_river < hw + bank_w + 40
new_h = np.where(d_river < hw, river_bed,
                 WATER_H + 0.1 + (bank_h - WATER_H - 0.1) * t_bank)
in_lake = d_shore < 0
hgt = np.where(near_bank & ~in_lake, np.where(d_river < hw, np.minimum(new_h, hgt), new_h), hgt)
edge_n = fbm(12, 3, 27) * 0.5 + 0.5
river_sand = (~in_lake) & inner & (d_river > hw - 3) & (d_river < hw + bank_w * (0.3 + 0.5 * edge_n)) & (bendy > 0.5)
river_rock = (~in_lake) & (~inner) & (d_river > hw - 2) & (d_river < hw + bank_w * (0.4 + 0.8 * edge_n)) & (bendy > 0.45)

# road corridor: smooth longitudinal profile (no road mesh, just a buildable bench)
prof_s = np.arange(0, road_cum[-1] + 1, 4.0)
prof_xy = np.array([np.interp(prof_s, road_cum, road_pts[:, k]) for k in (0, 1)]).T
prof = np.array([sample(hgt, x, y) for x, y in prof_xy])
for _ in range(60):                                     # low-pass (~250 m)
    prof = np.convolve(np.pad(prof, 6, mode='edge'), np.ones(13) / 13, mode='valid')
for i in range(1, len(prof)):                           # max 7 % grade
    prof[i] = np.clip(prof[i], prof[i - 1] - 0.28, prof[i - 1] + 0.28)
road_h = np.interp(s_road, prof_s, prof).astype(np.float32)
w_road = smoothstep(55, 14, d_road)
hgt = hgt * (1 - w_road) + road_h * w_road

# gas-station pad: perfectly flat rectangle at road level, aligned to the road
pcx, pcy = PAD['center']
k = int(np.argmin(np.hypot(prof_xy[:, 0] - (pcx - 60), prof_xy[:, 1] - pcy)))
pad_h = float(prof[k])
tang = prof_xy[min(k + 3, len(prof_xy) - 1)] - prof_xy[max(k - 3, 0)]
ang_p = math.atan2(tang[0], tang[1])                    # road heading (from north, clockwise)
ca, sa = math.cos(ang_p), math.sin(ang_p)
lx = (X - pcx) * ca - (Y - pcy) * sa                    # across the road
ly = (X - pcx) * sa + (Y - pcy) * ca                    # along the road
hx, hy = PAD['size'][0] / 2, PAD['size'][1] / 2
out_d = np.hypot(np.maximum(np.abs(lx) - hx, 0), np.maximum(np.abs(ly) - hy, 0))
pad_in = out_d <= 0
w_pad = smoothstep(40, 0, out_d)
hgt = hgt * (1 - w_pad) + pad_h * w_pad
hgt[pad_in] = pad_h                                     # exactly flat

hgt = np.clip(hgt, 0.0, 256.0).astype(np.float32)

# ---------------------------------------------------------- control map ---
GRASS, FOREST, SOIL, GRAVEL, ROCK = 0, 1, 2, 3, 4
gy, gx = np.gradient(hgt)
slope = np.degrees(np.arctan(np.hypot(gx, gy)))

base_id = np.full((H, W), FOREST, np.uint32)
over_id = np.full((H, W), GRASS, np.uint32)
patch = fbm(70, 4, 11) * 0.5 + 0.5
blend = smoothstep(0.45, 0.75, patch) * 0.8             # grassy clearings in the forest

meadow = np.maximum(valley, river_band) * smoothstep(0.3, 0.7, fbm(140, 3, 12) * 0.5 + 0.5)
blend = np.maximum(blend, meadow)                       # open meadows near lake / river

DRY = 7
# dry vegetation: patches inside the clearings and a band along the mountain foothills
dry_n = fbm(110, 4, 41) * 0.5 + 0.5
dry_patch = (over_id == GRASS) & (dry_n > 0.55)
over_id[dry_patch] = DRY
foot = smoothstep(45, 85, hgt) * (1 - smoothstep(110, 150, hgt))
foot_m = foot > 0.25
base_id[foot_m] = FOREST; over_id[foot_m] = DRY
blend = np.where(foot_m, np.maximum(blend, 0.35 + 0.5 * smoothstep(0.35, 0.7, dry_n) * foot), blend)

hi = smoothstep(95, 150, hgt)                           # mountain zone
mtn = hi > 0.5
base_id[mtn] = ROCK; over_id[mtn] = SOIL
# lower mountain: rock broken up by soil and dry scrub, fading out toward the bare upper ridges
blend = np.where(mtn, (smoothstep(0.55, 0.3, patch) * 0.5 + 0.3) * (1 - smoothstep(150, 210, hgt)), blend)
scrub = mtn & (hgt < 170) & (dry_n > 0.5)
over_id[scrub] = DRY

steep = slope > 33
base_id[steep] = ROCK; over_id[steep] = SOIL
blend = np.where(steep, smoothstep(50, 30, slope) * 0.6, blend)
mid = (slope > 22) & ~steep
base_id[mid] = SOIL; over_id[mid] = ROCK
blend = np.where(mid, smoothstep(18, 36, slope), blend)

SAND, PEBBLES = 5, 6
fine = fbm(18, 3, 31) * 0.5 + 0.5
# damp grassy shore strip
shore_strip = (hgt < WATER_H + 0.8) & ~steep
base_id[shore_strip] = SOIL; over_id[shore_strip] = GRASS
blend = np.where(shore_strip, smoothstep(0.4, 0.7, patch) * 0.7, blend)
# underwater: sand and pebbles in the clear shallows, darker silt in the deep
under = hgt < WATER_H
deep = hgt < WATER_H - 2.5
base_id[under] = SAND; over_id[under] = PEBBLES
blend = np.where(under, smoothstep(0.35, 0.65, fine), blend)
base_id[deep] = SOIL; over_id[deep] = PEBBLES
blend = np.where(deep, 0.35 * smoothstep(0.4, 0.7, fine), blend)
# sandy beaches (lake) and point bars (river)
lake_sand = (beach > 0.5) & (d_shore > -shelf_w) & (d_shore < rise_w * (0.3 + 0.5 * fine) + 1)
sand_m = (lake_sand | river_sand) & ~steep
base_id[sand_m] = SAND; over_id[sand_m] = PEBBLES
blend = np.where(sand_m, 0.3 * smoothstep(0.6, 0.85, fine), blend)
# rocky shores (lake) and cut banks (river)
lake_rock = (rocky > 0.5) & (d_shore > -8) & (d_shore < 2 + 5 * fine)
rock_m = lake_rock | river_rock
base_id[rock_m] = PEBBLES; over_id[rock_m] = ROCK
blend = np.where(rock_m, smoothstep(0.45, 0.75, fine) * 0.8, blend)

# picturesque boulders along rocky shores: (x_map, y_map, kind, scale, yaw)
rocks = []
rr = np.random.default_rng(77)
cand = np.argwhere(rock_m[::3, ::3] & (np.abs(hgt[::3, ::3] - WATER_H) < 1.6))
rr.shuffle(cand)
for (r3, c3) in cand[:420]:
    row, col = r3 * 3, c3 * 3
    if rr.random() < 0.35:
        continue
    x, y = float(X[row, col]), float(Y[row, col])
    kind = int(rr.choice([1, 2, 3, 4, 5], p=[0.18, 0.2, 0.27, 0.25, 0.1]))
    scale = float(rr.uniform(1.0, 2.2) * (1.7 if kind in (1, 2) and rr.random() < 0.3 else 1.0))
    rocks.append([x, float(hgt[row, col]), y, kind, scale, float(rr.uniform(0, 360))])

near_pad = out_d < 6
base_id[near_pad] = GRAVEL; over_id[near_pad] = SOIL
blend = np.where(pad_in, 0.25 * smoothstep(0.55, 0.85, patch),
                 np.where(near_pad, 0.5 + 0.4 * smoothstep(0, 6, out_d), blend))

blend_u = np.clip(blend * 255 + 0.5, 0, 255).astype(np.uint32)
uv_angle = (fbm(30, 2, 13) * 0.5 + 0.5) * 15
# Terrain3D bit layout: base 32-28, overlay 27-23, blend 22-15, uv angle 14-11 (1-based bits)
control = (base_id << 27) | (over_id << 22) | (blend_u << 14) | (uv_angle.astype(np.uint32) << 10)
control = control.astype(np.uint32)

hgt.tofile(os.path.join(OUT, 'height_f32.raw'))
control.tofile(os.path.join(OUT, 'control_u32.raw'))

# ------------------------------------------------------------- previews ---
pal = np.array([[0.36, 0.45, 0.20], [0.30, 0.25, 0.17], [0.45, 0.35, 0.24],
                [0.55, 0.55, 0.52], [0.50, 0.48, 0.46], [0.80, 0.70, 0.50], [0.62, 0.58, 0.52], [0.47, 0.44, 0.35]], np.float32)
col = pal[base_id] * (1 - blend[..., None]) + pal[over_id] * blend[..., None]
light = np.clip(0.55 + 0.45 * ((-gx * 0.6 + gy * 0.8) / np.sqrt(gx * gx + gy * gy + 1)), 0, 1.2)
img = col * light[..., None]
water = hgt < WATER_H
img[water] = img[water] * 0.4 + np.array([0.05, 0.45, 0.45]) * 0.6
road_line = d_road < 4
img[road_line] = [0.85, 0.75, 0.2]                      # preview only: future road centreline
img = np.clip(img, 0, 1)
small = img[::4, ::4]


def save(path, arr, ch):
    o = oiio.ImageOutput.create(path)
    o.open(path, oiio.ImageSpec(arr.shape[1], arr.shape[0], ch, oiio.UINT8))
    o.write_image(np.clip(arr * 255 + 0.5, 0, 255).astype(np.uint8))
    o.close()


save(os.path.join(OUT, 'preview.png'), small, 3)
save(os.path.join(OUT, 'preview_height.png'), (hgt[::4, ::4] / 256.0)[..., None], 1)

layout = dict(
    size_m=[W, H], playable_m=[2000, 4000], origin_godot=[-1024, 0, -2048],
    valley_h=VALLEY_H, water_h=WATER_H, pad_h=pad_h, pad_center_godot=[pcx, pad_h, -pcy],
    pad_size=PAD['size'], pad_heading_deg=math.degrees(ang_p),
    road_start_godot=[float(road_pts[1][0]), float(np.interp(road_cum[1], prof_s, prof)), float(-road_pts[1][1])],
    road_end_godot=[float(road_pts[-1][0]), float(prof[-1]), float(-road_pts[-1][1])],
    lake_center_godot=[LAKE_C[0], WATER_H, -LAKE_C[1]],
    height_min=float(hgt.min()), height_max=float(hgt.max()),
    shore_rocks_godot=[[x, h, -y, k, s, yaw] for x, h, y, k, s, yaw in rocks],
    road_centerline_godot=[[float(x), float(np.interp(s, prof_s, prof)), float(-y)]
                           for (x, y), s in zip(road_pts[::10], road_cum[::10])],
)
with open(os.path.join(OUT, 'layout.json'), 'w') as f:
    json.dump(layout, f, indent=1)
print(json.dumps({k: v for k, v in layout.items() if k != 'road_centerline_godot'}, indent=1))
print('pad flat check: std', float(hgt[pad_in].std()), 'px', int(pad_in.sum()))
