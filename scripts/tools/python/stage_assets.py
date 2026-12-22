"""Copy the Norwood kits into the Godot project and write shared materials + .import files.

Embedded GLB textures are discarded at import (gltf/embedded_image_handling=0) and every
material is remapped to one shared StandardMaterial3D .tres built from the loose textures,
so each texture exists once in the project.

usage: python -I stage_assets.py <project_root>
"""
import json, os, shutil, struct, sys, glob

PROJ = sys.argv[1]
ROAD_SRC = r'D:\Загрузки\NorwoodRoadKit'
ENV_SRC = r'D:\Загрузки\NorwoodEnvPack'
CAR_SRC = [r'D:\Загрузки\Fairheaven_Dashboard.glb', r'D:\Загрузки\Fairheaven_LT80_Dynamic.glb']

report = {'copied': 0, 'materials': [], 'missing': [], 'vertex_color': [], 'notes': []}


def res(path):
    return 'res://' + os.path.relpath(path, PROJ).replace('\\', '/')


def glb_json(path):
    with open(path, 'rb') as f:
        f.read(12)
        clen, _ = struct.unpack('<II', f.read(8))
        return json.loads(f.read(clen))


def copy(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if not os.path.exists(dst) or os.path.getsize(dst) != os.path.getsize(src):
        shutil.copy2(src, dst)
        report['copied'] += 1


def write_if_absent(path, text):
    # never clobber an .import Godot already completed (it has a [remap] path=)
    if os.path.exists(path):
        with open(path, encoding='utf-8') as f:
            if 'path=' in f.read():
                return
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)


def texture_import(path, normal=False):
    write_if_absent(path + '.import', (
        '[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n'
        f'[deps]\n\nsource_file="{res(path)}"\n\n'
        '[params]\n\ncompress/mode=2\ncompress/high_quality=false\n'
        f'compress/normal_map={1 if normal else 2}\n'
        'mipmaps/generate=true\ndetect_3d/compress_to=0\n'
        'roughness/mode=0\nprocess/fix_alpha_border=true\n'))


def scene_import(glb, mat_map, discard_images=True):
    subs = {'materials': {name: {'use_external/enabled': True, 'use_external/path': p}
                          for name, p in mat_map.items()}}
    body = json.dumps(subs).replace('true', 'true')
    write_if_absent(glb + '.import', (
        '[remap]\n\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\n\n'
        f'[deps]\n\nsource_file="{res(glb)}"\n\n'
        '[params]\n\n'
        f'gltf/embedded_image_handling={0 if discard_images else 1}\n'
        'meshes/generate_lods=true\nmeshes/create_shadow_meshes=true\n'
        'meshes/light_baking=1\n'
        f'_subresources={body}\n'))


def find_loose(tex_root, image_name):
    hits = [p for p in glob.glob(os.path.join(tex_root, '**', image_name + '.*'), recursive=True)
            if not p.endswith('.import')]
    return hits[0] if hits else None


def build_material(gj, mat, tex_root, out_path, used_textures):
    """StandardMaterial3D .tres from a glTF material, textures taken from tex_root."""
    pbr = mat.get('pbrMetallicRoughness', {})
    exts = []          # (id, res_path)
    props = []

    def tex(ref, normal=False):
        if ref is None:
            return None
        img = gj['images'][gj['textures'][ref['index']]['source']]
        loose = find_loose(tex_root, img.get('name', ''))
        if loose is None:
            report['missing'].append(f"{mat['name']}: {img.get('name')}")
            return None
        used_textures[loose] = normal or used_textures.get(loose, False)
        exts.append(res(os.path.join(TEX_DST[0], os.path.relpath(loose, tex_root))))
        return f'ExtResource("{len(exts)}")'

    a = tex(pbr.get('baseColorTexture'))
    col = pbr.get('baseColorFactor')
    if col and col != [1, 1, 1, 1]:
        props.append(f'albedo_color = Color({col[0]}, {col[1]}, {col[2]}, {col[3]})')
    if a:
        props.append(f'albedo_texture = {a}')
    props.append(f"metallic = {pbr.get('metallicFactor', 1.0)}")
    spec = mat.get('extensions', {}).get('KHR_materials_specular', {}).get('specularFactor')
    if spec is not None:
        props.append(f'metallic_specular = {0.5 * spec:.3f}')
    mr = pbr.get('metallicRoughnessTexture')
    props.append(f"roughness = {pbr.get('roughnessFactor', 1.0)}")
    mr_name = None
    if mr is not None:
        mr_name = gj['images'][gj['textures'][mr['index']]['source']].get('name', '')
    if mr_name and '-' in mr_name:
        # Blender packed "<M>_metallic-<M>_roughness": use the two loose grayscale maps
        met_name, rough_name = mr_name.split('-', 1)
        for nm, slot in ((rough_name, 'roughness'), (met_name, 'metallic')):
            loose = find_loose(tex_root, nm)
            if loose is None:
                if slot == 'roughness':
                    report['missing'].append(f"{mat['name']}: {nm}")
                continue
            if slot == 'metallic' and pbr.get('metallicFactor', 1.0) == 0:
                continue
            used_textures[loose] = used_textures.get(loose, False)
            exts.append(res(os.path.join(TEX_DST[0], os.path.relpath(loose, tex_root))))
            props += [f'{slot}_texture = ExtResource("{len(exts)}")', f'{slot}_texture_channel = 0']
    else:
        r = tex(mr)
        if r:
            props += [f'roughness_texture = {r}', 'roughness_texture_channel = 1']
    n = tex(mat.get('normalTexture'), normal=True)
    if n:
        props += ['normal_enabled = true', f'normal_texture = {n}']
        sc = mat['normalTexture'].get('scale')
        if sc is not None and sc != 1:
            props.append(f'normal_scale = {sc}')
    o = tex(mat.get('occlusionTexture'))
    if o:
        props += ['ao_enabled = true', f'ao_texture = {o}', 'ao_texture_channel = 0']
    e = mat.get('emissiveFactor')
    if e and any(e):
        props += ['emission_enabled = true', f'emission = Color({e[0]}, {e[1]}, {e[2]}, 1)']
        et = tex(mat.get('emissiveTexture'))
        if et:
            props.append(f'emission_texture = {et}')
    if mat.get('alphaMode') == 'MASK':
        props += ['transparency = 2', f"alpha_scissor_threshold = {mat.get('alphaCutoff', 0.5)}",
                  'alpha_antialiasing_mode = 1']
    elif mat.get('alphaMode') == 'BLEND':
        props.append('transparency = 1')
    if mat.get('doubleSided'):
        props.append('cull_mode = 2')
    props.append('texture_filter = 5')   # linear mipmaps anisotropic

    head = '[gd_resource type="StandardMaterial3D" format=3]\n\n'
    head += ''.join(f'[ext_resource type="Texture2D" path="{p}" id="{i + 1}"]\n'
                    for i, p in enumerate(exts))
    body = f'\n[resource]\nresource_name = "{mat["name"]}"\n' + '\n'.join(props) + '\n'
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(head + body)


TEX_DST = [None]


def stage_kit(src_glb_root, dst_root, tex_src, tex_dst):
    TEX_DST[0] = tex_dst
    os.makedirs(dst_root, exist_ok=True)
    mats_dir = os.path.join(dst_root, 'materials')
    used = {}
    built = {}
    for src in sorted(glob.glob(os.path.join(src_glb_root, '**', '*.glb'), recursive=True)):
        rel = os.path.relpath(src, src_glb_root)
        dst = os.path.join(dst_root, 'glb', rel)
        copy(src, dst)
        gj = glb_json(src)
        # vertex colours: Godot's glTF importer turns them on for albedo; keep note
        for m in gj.get('meshes', []):
            for p in m['primitives']:
                if 'COLOR_0' in p.get('attributes', {}):
                    report['vertex_color'].append(rel)
        mat_map = {}
        for mat in gj.get('materials', []):
            name = mat['name']
            out = os.path.join(mats_dir, name + '.tres')
            if name not in built:
                build_material(gj, mat, tex_src, out, used)
                built[name] = out
                report['materials'].append(res(out))
            mat_map[name] = res(out)
        scene_import(dst, mat_map)
    # copy only the loose textures the materials use, keeping their folder layout
    for src, is_normal in used.items():
        dst = os.path.join(tex_dst, os.path.relpath(src, tex_src))
        copy(src, dst)
    return used


def import_textures(used, tex_src, tex_dst):
    for src, is_normal in used.items():
        dst = os.path.join(tex_dst, os.path.relpath(src, tex_src))
        texture_import(dst, normal=is_normal)


# ---- road kit -------------------------------------------------------------
road_dst = os.path.join(PROJ, 'assets', 'norwood_road_kit')
road_tex_dst = os.path.join(road_dst, 'textures')
used = stage_kit(os.path.join(ROAD_SRC, 'glb'), road_dst, os.path.join(ROAD_SRC, 'textures'), road_tex_dst)
import_textures(used, os.path.join(ROAD_SRC, 'textures'), road_tex_dst)
# all road kit textures (the Road Generator trim material uses some the GLBs don't)
for t in glob.glob(os.path.join(ROAD_SRC, 'textures', '*.png')):
    d = os.path.join(road_tex_dst, os.path.basename(t))
    copy(t, d)
    texture_import(d, normal='Normal' in t)
with open(os.path.join(ROAD_SRC, 'godot', 'M_RoadTrim.tres'), encoding='utf-8') as f:
    trim = f.read().replace('res://norwood_road_kit/textures/', res(road_tex_dst) + '/')
with open(os.path.join(road_dst, 'M_RoadTrim_RoadGenerator.tres'), 'w', encoding='utf-8', newline='\n') as f:
    f.write(trim)
copy(os.path.join(ROAD_SRC, 'LEEME.md'), os.path.join(road_dst, 'LEEME.md'))

# ---- environment pack -----------------------------------------------------
env_dst = os.path.join(PROJ, 'assets', 'norwood_env')
env_tex_dst = os.path.join(env_dst, 'textures')
used = stage_kit(os.path.join(ENV_SRC, 'glb'), env_dst, os.path.join(ENV_SRC, 'textures'), env_tex_dst)
import_textures(used, os.path.join(ENV_SRC, 'textures'), env_tex_dst)
copy(os.path.join(ENV_SRC, 'LEEME.md'), os.path.join(env_dst, 'LEEME.md'))

# ---- Fairheaven car GLBs (kept as authored, own textures) -----------------
car_dst = os.path.join(PROJ, 'assets', 'vehicles', 'fairheaven')
for c in CAR_SRC:
    if os.path.exists(c):
        copy(c, os.path.join(car_dst, os.path.basename(c)))

report['vertex_color'] = sorted(set(report['vertex_color']))
print(json.dumps(report, indent=1, ensure_ascii=False))
