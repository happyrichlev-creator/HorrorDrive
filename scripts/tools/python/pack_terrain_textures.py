"""Pack CC0 PBR maps into Terrain3D's two-texture format (2048 px PNG):
   <name>_albedo_height.png  = RGB albedo (sRGB) + A height
   <name>_normal_rough.png   = RGB normal (OpenGL, +Y) + A roughness
usage: python -I pack_terrain_textures.py <download_root> <out_dir>
"""
import os, sys, shutil
import numpy as np
import OpenImageIO as oiio

DL, OUT = sys.argv[1], sys.argv[2]
SIZE = 2048

SETS = {   # name: (albedo, normal_gl, roughness, height, source credit)
    'Grass':        ('Grass004/x/Grass004_2K-JPG_Color.jpg', 'Grass004/x/Grass004_2K-JPG_NormalGL.jpg',
                     'Grass004/x/Grass004_2K-JPG_Roughness.jpg', 'Grass004/x/Grass004_2K-JPG_Displacement.jpg',
                     'ambientCG Grass004 (CC0)'),
    'ForestGround': ('forest_ground_04/forest_ground_04_diff.jpg', 'forest_ground_04/forest_ground_04_nor_gl.jpg',
                     'forest_ground_04/forest_ground_04_rough.jpg', 'forest_ground_04/forest_ground_04_disp.jpg',
                     'Poly Haven forest_ground_04 (CC0)'),
    'Soil':         ('brown_mud_dry/brown_mud_dry_diff.jpg', 'brown_mud_dry/brown_mud_dry_nor_gl.jpg',
                     'brown_mud_dry/brown_mud_dry_rough.jpg', 'brown_mud_dry/brown_mud_dry_disp.jpg',
                     'Poly Haven brown_mud_dry (CC0)'),
    'Gravel':       ('Gravel043/x/Gravel043_2K-JPG_Color.jpg', 'Gravel043/x/Gravel043_2K-JPG_NormalGL.jpg',
                     'Gravel043/x/Gravel043_2K-JPG_Roughness.jpg', 'Gravel043/x/Gravel043_2K-JPG_Displacement.jpg',
                     'ambientCG Gravel043 (CC0)'),
    'Rock':         ('rock_face_03/rock_face_03_diff.jpg', 'rock_face_03/rock_face_03_nor_gl.jpg',
                     'rock_face_03/rock_face_03_rough.jpg', 'rock_face_03/rock_face_03_disp.jpg',
                     'Poly Haven rock_face_03 (CC0)'),
    'Sand':         ('coast_sand_01/coast_sand_01_diff.jpg', 'coast_sand_01/coast_sand_01_nor_gl.jpg',
                     'coast_sand_01/coast_sand_01_rough.jpg', 'coast_sand_01/coast_sand_01_disp.jpg',
                     'Poly Haven coast_sand_01 (CC0)'),
    'Pebbles':      ('ganges_river_pebbles/ganges_river_pebbles_diff.jpg',
                     'ganges_river_pebbles/ganges_river_pebbles_nor_gl.jpg',
                     'ganges_river_pebbles/ganges_river_pebbles_rough.jpg',
                     'ganges_river_pebbles/ganges_river_pebbles_disp.jpg',
                     'Poly Haven ganges_river_pebbles (CC0)'),
    'DryGrass':     ('Grass004/x/Grass004_2K-JPG_Color.jpg', 'Grass004/x/Grass004_2K-JPG_NormalGL.jpg',
                     'Grass004/x/Grass004_2K-JPG_Roughness.jpg', 'Grass004/x/Grass004_2K-JPG_Displacement.jpg',
                     'ambientCG Grass004 (CC0), recoloured to dry vegetation'),
}

# Cold, weathered woodland palette (sRGB hex of the average albedo) and how much of the source
# saturation to keep. The photo detail (luminance variation) is kept; only the mean colour moves.
RECOLOR = {
    'Grass':        ('51533B', 0.65),
    'ForestGround': ('393B2E', 0.65),
    'Soil':         ('554940', 0.6),
    'Gravel':       ('494747', 0.4),
    'Rock':         ('656362', 0.3),    # cliffs and mountains
    'Sand':         ('6B6352', 0.55),   # muted shore sand
    'Pebbles':      ('494747', 0.45),   # weathered charcoal shore stones
    'DryGrass':     ('77705A', 0.5),
}


def srgb_to_lin(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def lin_to_srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def recolor(a, hexcol, sat):
    lin = srgb_to_lin(a)
    lum = lin @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    lin = lum[..., None] + (lin - lum[..., None]) * sat              # desaturate around luminance
    target = srgb_to_lin(np.array([int(hexcol[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32))
    # match the mean in linear light; geometric mean keeps contrast natural for dark targets
    mean = np.exp(np.log(np.maximum(lin, 1e-4)).mean(axis=(0, 1)))
    gmean_target = target * mean / lin.mean(axis=(0, 1))
    return lin_to_srgb(lin * (gmean_target / mean)).astype(np.float32)


def load(rel, channels):
    path = os.path.join(DL, rel)
    buf = oiio.ImageBuf(path)
    spec = buf.spec()
    if spec.width != SIZE or spec.height != SIZE:
        buf = oiio.ImageBufAlgo.resize(buf, roi=oiio.ROI(0, SIZE, 0, SIZE, 0, 1, 0, spec.nchannels))
    px = buf.get_pixels(oiio.FLOAT)          # (h, w, c) 0..1, values as stored (sRGB stays sRGB)
    if px.ndim == 2:
        px = px[:, :, None]
    if px.shape[2] < channels:
        px = np.repeat(px[:, :, :1], channels, axis=2)
    return px[:, :, :channels]


def save(path, arr):
    arr = np.clip(arr * 255.0 + 0.5, 0, 255).astype(np.uint8)
    out = oiio.ImageOutput.create(path)
    spec = oiio.ImageSpec(SIZE, SIZE, 4, oiio.UINT8)
    spec.attribute('oiio:UnassociatedAlpha', 1)   # RGB is not premultiplied: keep it as is
    out.open(path, spec)
    out.write_image(arr)
    out.close()


os.makedirs(OUT, exist_ok=True)
credits = []
for name, (alb, nrm, rgh, hgt, credit) in SETS.items():
    a = load(alb, 3)
    if name in RECOLOR:
        a = recolor(a, *RECOLOR[name])
    h = load(hgt, 1)
    h = (h - h.min()) / max(1e-6, (h.max() - h.min()))      # full 0..1 range for height blending
    save(os.path.join(OUT, f'{name}_albedo_height.png'), np.concatenate([a, h], axis=2))
    n = load(nrm, 3)
    r = load(rgh, 1)
    save(os.path.join(OUT, f'{name}_normal_rough.png'), np.concatenate([n, r], axis=2))
    credits.append(f'- {name}: {credit}')
    print(name, 'albedo mean', a.mean(axis=(0, 1)).round(3), 'rough mean', float(r.mean().round(3)))

with open(os.path.join(OUT, 'CREDITS.md'), 'w', encoding='utf-8') as f:
    f.write('# Terrain textures (CC0)\n\nPacked for Terrain3D: albedo+height, normal(OpenGL)+roughness, 2048 px.\n'
            'Sources: Poly Haven (polyhaven.com) and ambientCG (ambientcg.com), both CC0.\n\n'
            + '\n'.join(credits) + '\n')
