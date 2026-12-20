"""Generates deterministic PBR facial, hair, and pro-knit jersey textures.

Runs inside Blender's bundled Python (numpy + bpy.data.images) and writes opaque
RGB PNG maps into art/textures/ (never storing sparse masks in PNG alpha so
mipmaps and VRAM compression stay artifact-free). All facial maps are aligned
mathematically to the canonical MakeHuman head coordinates in head.json.
"""

import json
import math
import os

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
TEX_DIR = os.path.normpath(os.path.join(HERE, "..", "textures"))

# Canonical UV projection shared with build_skater.py so every facial landmark
# in head.json lands on the exact same texel in Blender and Godot.
UV_FOCUS = 2.2
UV_Z_CENTER = 0.45
UV_Y_MIN = 6.82
UV_Y_SPAN = 2.52


def head_uv_scalar(x, y, z):
    """Map raw MakeHuman head.json (x, y, z) to front-weighted cylindrical UV."""
    theta = math.atan2(x, z - UV_Z_CENTER)
    u = 0.5 + math.atan2(UV_FOCUS * math.sin(theta * 0.5), math.cos(theta * 0.5)) / math.pi
    v = max(0.0, min(1.0, (y - UV_Y_MIN) / UV_Y_SPAN))
    return u, v


def _save_rgb(name, rgb, path, colorspace="Non-Color"):
    """Write an opaque float (H, W, 3) array (bottom-to-top) to PNG via Blender."""
    h, w, _ = rgb.shape
    os.makedirs(os.path.dirname(path), exist_ok=True)
    rgba = np.empty((h, w, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(rgb, 0.0, 1.0)
    rgba[:, :, 3] = 1.0
    img = bpy.data.images.new(name=name, width=w, height=h, alpha=False, float_buffer=False)
    img.colorspace_settings.name = colorspace
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def _value_noise(u, v, freq_u, freq_v, seed):
    """Fast tileable bilinear value noise in numpy."""
    rng = np.random.default_rng(seed)
    grid = rng.random((freq_v, freq_u), dtype=np.float32)
    gu = (u * freq_u) % freq_u
    gv = (v * freq_v) % freq_v
    i0 = np.floor(gu).astype(np.int32) % freq_u
    j0 = np.floor(gv).astype(np.int32) % freq_v
    i1 = (i0 + 1) % freq_u
    j1 = (j0 + 1) % freq_v
    fu = gu - np.floor(gu)
    fv = gv - np.floor(gv)
    su = fu * fu * (3.0 - 2.0 * fu)
    sv = fv * fv * (3.0 - 2.0 * fv)
    n00 = grid[j0, i0]
    n10 = grid[j0, i1]
    n01 = grid[j1, i0]
    n11 = grid[j1, i1]
    return (n00 * (1.0 - su) + n10 * su) * (1.0 - sv) + (n01 * (1.0 - su) + n11 * su) * sv


def _fbm(u, v, base_u, base_v, octaves, seed, lacunarity=2.0, gain=0.5):
    total = np.zeros_like(u, dtype=np.float32)
    amp = 1.0
    norm = 0.0
    fu, fv = float(base_u), float(base_v)
    for k in range(octaves):
        total += amp * _value_noise(u, v, max(2, int(round(fu))), max(2, int(round(fv))), seed + k * 97)
        norm += amp
        amp *= gain
        fu *= lacunarity
        fv *= lacunarity
    return total / norm


def _cellular_pores(u, v, cells_u, cells_v, seed):
    """Voronoi-like pore dimples (0 at pore pit center, 1 between pores)."""
    rng = np.random.default_rng(seed)
    ox = rng.uniform(0.15, 0.85, size=(cells_v, cells_u)).astype(np.float32)
    oy = rng.uniform(0.15, 0.85, size=(cells_v, cells_u)).astype(np.float32)
    gu = u * cells_u
    gv = v * cells_v
    iu = np.floor(gu).astype(np.int32)
    iv = np.floor(gv).astype(np.int32)
    fu = gu - iu
    fv = gv - iv
    best = np.full_like(u, 4.0, dtype=np.float32)
    for dv in (-1, 0, 1):
        for du in (-1, 0, 1):
            ci = (iu + du) % cells_u
            cj = (iv + dv) % cells_v
            dx = (du + ox[cj, ci]) - fu
            dy = (dv + oy[cj, ci]) - fv
            d2 = dx * dx + dy * dy
            best = np.minimum(best, d2)
    return np.sqrt(best)


def _rasterize_head_attributes(size=1024):
    """Rasterize exact 3D MakeHuman coordinates, normals and curvature into UV space."""
    with open(os.path.join(HERE, "head.json")) as stream:
        data = json.load(stream)
    verts = np.array(data["vertices"], dtype=np.float64)
    faces = data["faces"]
    n_verts = len(verts)

    vnorm = np.zeros((n_verts, 3), dtype=np.float64)
    neighbor_sum = np.zeros((n_verts, 3), dtype=np.float64)
    neighbor_cnt = np.zeros(n_verts, dtype=np.float64)
    tris = []
    for f in faces:
        p0, p1, p2 = verts[f[0]], verts[f[1]], verts[f[2]]
        fn = np.cross(p1 - p0, p2 - p0)
        for idx in f:
            vnorm[idx] += fn
        m = len(f)
        for k in range(m):
            a, b = f[k], f[(k + 1) % m]
            neighbor_sum[a] += verts[b]
            neighbor_cnt[a] += 1.0
            neighbor_sum[b] += verts[a]
            neighbor_cnt[b] += 1.0
        for k in range(1, m - 1):
            tris.append((f[0], f[k], f[k + 1]))

    nlen = np.linalg.norm(vnorm, axis=1, keepdims=True)
    vnorm = vnorm / np.maximum(nlen, 1e-8)
    lap = neighbor_sum / np.maximum(neighbor_cnt[:, None], 1.0) - verts
    concavity = np.einsum("ij,ij->i", lap, vnorm)
    cav = concavity.copy()
    for _ in range(2):
        acc = np.zeros(n_verts, dtype=np.float64)
        for f in faces:
            m = len(f)
            for k in range(m):
                a, b = f[k], f[(k + 1) % m]
                acc[a] += cav[b]
                acc[b] += cav[a]
        cav = 0.55 * cav + 0.45 * (acc / np.maximum(neighbor_cnt, 1.0))

    uvs = np.array([head_uv_scalar(*v) for v in verts], dtype=np.float64)

    pos_buf = np.zeros((size, size, 3), dtype=np.float32)
    nrm_buf = np.zeros((size, size, 3), dtype=np.float32)
    cav_buf = np.zeros((size, size), dtype=np.float32)
    depth_buf = np.full((size, size), -1e9, dtype=np.float32)

    attrs = np.column_stack([verts, vnorm, cav]).astype(np.float32)
    scale = float(size - 1)

    for i0, i1, i2 in tris:
        u0, v0 = uvs[i0]
        u1, v1 = uvs[i1]
        u2, v2 = uvs[i2]
        us = [u0, u1, u2]
        if max(us) - min(us) > 0.5:
            us = [u + 1.0 if u < 0.5 else u for u in us]
            u0, u1, u2 = us
            shifts = (0.0, -1.0)
        else:
            shifts = (0.0,)

        a0, a1, a2 = attrs[i0], attrs[i1], attrs[i2]
        for sh in shifts:
            x0, y0 = (u0 + sh) * scale, v0 * scale
            x1, y1 = (u1 + sh) * scale, v1 * scale
            x2, y2 = (u2 + sh) * scale, v2 * scale
            min_x = max(0, int(math.floor(min(x0, x1, x2))))
            max_x = min(size - 1, int(math.ceil(max(x0, x1, x2))))
            min_y = max(0, int(math.floor(min(y0, y1, y2))))
            max_y = min(size - 1, int(math.ceil(max(y0, y1, y2))))
            if min_x > max_x or min_y > max_y:
                continue
            denom = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
            if abs(denom) < 1e-6:
                continue
            inv_d = 1.0 / denom
            xs = np.arange(min_x, max_x + 1, dtype=np.float32)[None, :]
            ys = np.arange(min_y, max_y + 1, dtype=np.float32)[:, None]
            w0 = ((y1 - y2) * (xs - x2) + (x2 - x1) * (ys - y2)) * inv_d
            w1 = ((y2 - y0) * (xs - x2) + (x0 - x2) * (ys - y2)) * inv_d
            w2 = 1.0 - w0 - w1
            inside = (w0 >= -0.01) & (w1 >= -0.01) & (w2 >= -0.01)
            if not np.any(inside):
                continue
            px = w0 * a0[0] + w1 * a1[0] + w2 * a2[0]
            py = w0 * a0[1] + w1 * a1[1] + w2 * a2[1]
            pz = w0 * a0[2] + w1 * a1[2] + w2 * a2[2]
            rad = np.sqrt(px * px + (pz - UV_Z_CENTER) ** 2 + 0.25 * (py - 8.0) ** 2)
            sub_d = depth_buf[min_y:max_y + 1, min_x:max_x + 1]
            mask = inside & (rad > sub_d)
            if not np.any(mask):
                continue
            sub_d[mask] = rad[mask]
            w0m, w1m, w2m = w0[mask], w1[mask], w2[mask]
            sub_p = pos_buf[min_y:max_y + 1, min_x:max_x + 1]
            sub_n = nrm_buf[min_y:max_y + 1, min_x:max_x + 1]
            sub_c = cav_buf[min_y:max_y + 1, min_x:max_x + 1]
            sub_p[mask] = w0m[:, None] * a0[:3] + w1m[:, None] * a1[:3] + w2m[:, None] * a2[:3]
            sub_n[mask] = w0m[:, None] * a0[3:6] + w1m[:, None] * a1[3:6] + w2m[:, None] * a2[3:6]
            sub_c[mask] = w0m * a0[6] + w1m * a1[6] + w2m * a2[6]

    valid = depth_buf > -1e8
    for _ in range(18):
        if np.all(valid):
            break
        inv = ~valid
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            sv = np.roll(valid, shift=(dy, dx), axis=(0, 1))
            fill = inv & sv
            if np.any(fill):
                pos_buf[fill] = np.roll(pos_buf, shift=(dy, dx), axis=(0, 1))[fill]
                nrm_buf[fill] = np.roll(nrm_buf, shift=(dy, dx), axis=(0, 1))[fill]
                cav_buf[fill] = np.roll(cav_buf, shift=(dy, dx), axis=(0, 1))[fill]
                valid[fill] = True
                inv = ~valid

    nl = np.linalg.norm(nrm_buf, axis=2, keepdims=True)
    nrm_buf = nrm_buf / np.maximum(nl, 1e-6)
    return pos_buf[:, :, 0], pos_buf[:, :, 1], pos_buf[:, :, 2], nrm_buf[:, :, 0], nrm_buf[:, :, 1], nrm_buf[:, :, 2], cav_buf


def _smoothstep(edge0, edge1, x):
    diff = edge1 - edge0
    denom = np.where(diff >= 0.0, np.maximum(diff, 1e-6), np.minimum(diff, -1e-6))
    t = np.clip((x - edge0) / denom, 0.0, 1.0)
    return (t * t * (3.0 - 2.0 * t)).astype(np.float32)


def _gauss(ax, y, cx, cy, rx, ry):
    return np.exp(-((ax - cx) / rx) ** 2 - ((y - cy) / ry) ** 2).astype(np.float32)


def generate_face_maps(size=1024):
    """Build opaque RGB facial PBR maps aligned to head.json:
    - face_detail.png: R=hemoglobin/winter flush, G=melanin/mottling, B=lip vermilion
    - face_masks.png : R=dark anatomical lines (lash/brow/lip/nostril), G=cavity AO, B=jaw stubble
    - face_pbr.png   : R=regional roughness, G=SSS thickness, B=scalp/sideburn buzz shadow
    - face_normal.png: tangent-space skin pores, fine creases & lip micro-relief
    """
    x, y, z, nx, ny, nz, cav = _rasterize_head_attributes(size)
    ax = np.abs(x)
    front = _smoothstep(0.55, 1.05, z)

    lin = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    uu, vv = np.meshgrid(lin, lin)

    macro = _fbm(uu, vv, 10, 10, 4, seed=101)
    mottle = _fbm(uu, vv, 28, 28, 4, seed=202)
    fine_n = _fbm(uu, vv, 96, 96, 3, seed=303)
    micro_grain = _fbm(uu, vv, 220, 220, 2, seed=404)
    pores_fine = _cellular_pores(uu, vv, 260, 260, seed=505)
    pores_med = _cellular_pores(uu, vv, 165, 165, seed=606)

    # ------------------------------------------------------- anatomical masks --
    xe, ye, ze = 0.2927, 8.2136, 1.3068
    rx, ry, rz = 0.141, 0.168, 0.160
    eye_d = np.sqrt(((ax - xe) / rx) ** 2 + ((y - ye) / ry) ** 2 + ((z - ze) / rz) ** 2)
    eye_front = _smoothstep(1.26, 1.41, z)
    lid_margin = np.exp(-((eye_d - 1.05) / 0.105) ** 2) * eye_front * _smoothstep(0.11, 0.17, ax) * (1.0 - _smoothstep(0.42, 0.48, ax))
    upper_lid_rim = lid_margin * _smoothstep(8.18, 8.245, y)
    lower_lid_rim = lid_margin * (1.0 - _smoothstep(8.14, 8.20, y))
    upper_crease = np.exp(-((eye_d - 1.25) / 0.105) ** 2) * _smoothstep(8.245, 8.30, y) * (1.0 - _smoothstep(8.34, 8.40, y)) * eye_front
    canthus = _gauss(ax, y, 0.165, 8.175, 0.045, 0.045) * eye_front
    undereye = _gauss(ax, y, 0.285, 8.055, 0.155, 0.055) * front

    # Soft feathered eyebrow hair bed underneath the 3D sculpted brows.
    t_brow = np.clip((ax - 0.13) / 0.35, 0.0, 1.0)
    brow_y_center = 8.395 + 0.052 * np.sin(t_brow * math.pi) + 0.020 * t_brow
    brow_mask = np.exp(-((y - brow_y_center) / (0.044 - 0.014 * t_brow)) ** 2)
    brow_mask *= _smoothstep(0.10, 0.16, ax) * (1.0 - _smoothstep(0.44, 0.51, ax)) * front
    brow_tex = _fbm(uu * 2.5, vv * 0.8, 70, 18, 3, seed=777)
    brow_bed = brow_mask * (0.45 + 0.55 * brow_tex)

    # Anatomical lips aligned to head.json centerline (7.42..7.59).
    lip_x = ax / 0.250
    lip_span = np.clip(1.0 - lip_x * lip_x, 0.0, 1.0) ** 0.72
    cupid = 0.015 * np.cos(np.clip(ax / 0.105, 0.0, 1.0) * math.pi)
    upper_lip_top = 7.515 + (0.072 - cupid) * lip_span
    lower_lip_bot = 7.506 - 0.088 * lip_span
    mouth_front = _smoothstep(1.38, 1.50, z)
    lip_upper = _smoothstep(7.504, 7.520, y) * (1.0 - _smoothstep(upper_lip_top - 0.016, upper_lip_top + 0.016, y))
    lip_lower = _smoothstep(lower_lip_bot - 0.016, lower_lip_bot + 0.016, y) * (1.0 - _smoothstep(7.502, 7.518, y))
    lip_mask = np.clip((lip_upper + lip_lower) * _smoothstep(0.0, 0.22, lip_span) * mouth_front, 0.0, 1.0)
    mouth_part = np.exp(-((y - (7.508 + 0.008 * lip_x * lip_x)) / 0.0145) ** 2) * _smoothstep(0.0, 0.15, lip_span) * mouth_front
    mouth_corner = _gauss(ax, y, 0.242, 7.515, 0.036, 0.026) * mouth_front

    nostril_cav = _gauss(ax, y, 0.088, 7.710, 0.044, 0.032) * _smoothstep(1.42, 1.56, z) * _smoothstep(0.15, -0.35, ny)
    alar_crease = _gauss(ax, y, 0.168, 7.755, 0.032, 0.055) * front

    # ------------------------------------------ Map 1: face_detail.png (RGB) --
    cheek_flush = _gauss(ax, y, 0.42, 7.94, 0.24, 0.16) * front
    nose_flush = _gauss(ax, y, 0.0, 7.81, 0.13, 0.12) * _smoothstep(1.50, 1.66, z)
    ear_flush = _smoothstep(0.70, 0.84, ax) * _smoothstep(7.60, 7.90, y) * (1.0 - _smoothstep(8.28, 8.50, y))
    chin_flush = _gauss(ax, y, 0.0, 7.22, 0.16, 0.10) * front * 0.30
    brow_flush = _gauss(ax, y, 0.28, 8.33, 0.24, 0.08) * front * 0.22
    capillary = 0.65 + 0.35 * mottle + 0.18 * (fine_n - 0.5)
    flush = np.clip((cheek_flush * 0.72 + nose_flush * 0.68 + ear_flush * 0.48 + chin_flush + brow_flush) * capillary + canthus * 0.55 + lip_mask * 0.85, 0.0, 1.0)

    freckle_zone = (_gauss(ax, y, 0.28, 7.97, 0.28, 0.14) + _gauss(ax, y, 0.0, 7.92, 0.14, 0.12)) * front
    freckles = _smoothstep(0.70, 0.87, fine_n) * freckle_zone * 0.24
    socket_mel = _gauss(ax, y, 0.29, 8.20, 0.19, 0.12) * front * 0.18 + undereye * 0.15
    forehead_warm = _smoothstep(8.42, 8.75, y) * front * 0.07
    melanin = np.clip(0.50 + (macro - 0.5) * 0.14 + (mottle - 0.5) * 0.12 + freckles + socket_mel + forehead_warm - nose_flush * 0.05, 0.0, 1.0)

    lips_ch = np.clip(lip_mask * (0.90 + 0.10 * fine_n), 0.0, 1.0)
    _save_rgb("face_detail", np.stack([flush, melanin, lips_ch], axis=2), os.path.join(TEX_DIR, "face_detail.png"))

    # ------------------------------------------- Map 2: face_masks.png (RGB) --
    dark_lines = np.clip(
        upper_lid_rim * 0.90 + lower_lid_rim * 0.35 + upper_crease * 0.20
        + brow_bed * 0.38 + mouth_part * 0.78 + mouth_corner * 0.32
        + nostril_cav * 0.88 + alar_crease * 0.20,
        0.0, 1.0,
    )

    mesh_cav = np.clip(1.0 - np.maximum(0.0, cav) * 14.0, 0.38, 1.0)
    ear_cav = _smoothstep(0.66, 0.78, ax) * (1.0 - _smoothstep(0.80, 0.87, ax)) * _smoothstep(7.70, 7.90, y) * (1.0 - _smoothstep(8.18, 8.34, y)) * 0.22
    under_chin = _smoothstep(7.24, 7.00, y) * _smoothstep(0.0, -0.55, ny) * 0.24
    cavity = np.clip(mesh_cav - ear_cav - under_chin - upper_crease * 0.14 - alar_crease * 0.12 - mouth_part * 0.22, 0.24, 1.0)

    # Jaw / cheek / chin / upper-lip stubble mask strictly on the front/sides of jaw!
    beard_upper = 7.72 + 0.32 * _smoothstep(0.32, 0.66, ax)
    beard_zone = (1.0 - _smoothstep(beard_upper - 0.09, beard_upper + 0.07, y)) * _smoothstep(6.98, 7.14, y)
    beard_zone *= _smoothstep(0.36, 0.72, z)  # never wrap onto the back of the neck!
    beard_zone *= (1.0 - _smoothstep(0.66, 0.75, ax))  # keep ears clear
    beard_zone *= (1.0 - _smoothstep(0.15, 0.55, lip_mask))  # keep vermilion lips clear
    beard_zone *= 1.0 - _gauss(ax, y, 0.0, 7.80, 0.18, 0.12) * front
    follicle_dots = _smoothstep(0.28, 0.76, micro_grain * 0.65 + (1.0 - np.clip(pores_fine * 1.5, 0.0, 1.0)) * 0.35)
    stubble = np.clip(beard_zone * (0.45 + 0.55 * follicle_dots), 0.0, 1.0)
    _save_rgb("face_masks", np.stack([dark_lines, cavity, stubble], axis=2), os.path.join(TEX_DIR, "face_masks.png"))

    # --------------------------------------------- Map 3: face_pbr.png (RGB) --
    t_zone = (_gauss(ax, y, 0.0, 7.83, 0.13, 0.18) + _gauss(ax, y, 0.0, 8.52, 0.32, 0.16)) * front
    cheek_sheen = _gauss(ax, y, 0.38, 7.98, 0.19, 0.12) * front
    pore_rough = (1.0 - np.clip(pores_fine * 1.4, 0.0, 1.0)) * 0.07
    rough = 0.60 - 0.16 * t_zone - 0.10 * cheek_sheen - 0.25 * lip_mask - 0.12 * lid_margin + pore_rough + (mottle - 0.5) * 0.06
    rough = np.clip(rough, 0.28, 0.78)

    ears_sss = _smoothstep(0.68, 0.84, ax) * _smoothstep(7.55, 7.80, y) * (1.0 - _smoothstep(8.35, 8.55, y))
    sss = 0.46 + 0.42 * ears_sss + 0.32 * nose_flush + 0.28 * cheek_flush + 0.26 * lip_mask + 0.18 * lid_margin - 0.38 * dark_lines
    sss = np.clip(sss, 0.12, 1.0)

    # Buzzed scalp & sideburn shadow (used when hair == SHAVED or bare-headed temples).
    hairline_y = 8.70 - 0.50 * _smoothstep(0.36, 0.72, ax) - 0.85 * _smoothstep(0.55, -0.10, z)
    scalp_zone = _smoothstep(hairline_y - 0.08, hairline_y + 0.08, y) * (1.0 - ears_sss)
    scalp_buzz = np.clip(scalp_zone * (0.50 + 0.50 * follicle_dots), 0.0, 1.0)
    _save_rgb("face_pbr", np.stack([rough, sss, scalp_buzz], axis=2), os.path.join(TEX_DIR, "face_pbr.png"))

    # ------------------------------------------ Map 4: face_normal.png (RGB) --
    pore_zone = front * (1.0 - lip_mask * 0.92) * (1.0 - lid_margin * 0.85)
    nose_cheek = _gauss(ax, y, 0.20, 7.90, 0.35, 0.24) * front
    pore_h = np.clip(pores_fine, 0.0, 0.65) * 0.62 + np.clip(pores_med, 0.0, 0.70) * 0.38
    height = pore_h * (0.35 + 0.65 * nose_cheek) * pore_zone * 0.32
    height += (micro_grain - 0.5) * 0.11 * pore_zone

    # Subtle natural athletic forehead & glabella micro-creases.
    forehead = _smoothstep(8.44, 8.56, y) * (1.0 - _smoothstep(8.78, 8.94, y)) * (1.0 - _smoothstep(0.30, 0.52, ax)) * front
    height += np.sin((y - 8.46) * 52.0 + (macro - 0.5) * 3.0) * forehead * 0.065
    glabella = _gauss(ax, y, 0.0, 8.34, 0.09, 0.07) * front
    height -= np.exp(-((ax - 0.032) / 0.015) ** 2) * glabella * 0.15

    # Subtle outer-eye expression lines.
    crow_zone = _gauss(ax, y, 0.50, 8.17, 0.09, 0.075) * front
    crow_angle = np.arctan2(y - 8.18, np.maximum(0.02, ax - 0.42))
    height += np.sin(crow_angle * 16.0 + mottle * 2.5) * crow_zone * 0.075

    # Fine vertical lip micro-creases + plump vermilion contour.
    lip_creases = np.sin(x * 260.0 + fine_n * 5.0) * lip_mask * 0.095
    lip_plump = lip_mask * 0.28 - mouth_part * 0.48
    height += lip_creases + lip_plump

    # Subtle nasolabial fold, upper eyelid crease & nostril alar groove.
    nl_x = 0.175 + np.clip((7.78 - y) / 0.30, 0.0, 1.0) * 0.125
    nasolabial = np.exp(-((ax - nl_x) / 0.028) ** 2) * _smoothstep(7.42, 7.54, y) * (1.0 - _smoothstep(7.72, 7.82, y)) * front
    height -= nasolabial * 0.15 + upper_crease * 0.30 + alar_crease * 0.24
    height += stubble * (follicle_dots - 0.5) * 0.14

    strength = 2.5
    dh_du = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5 * strength
    h_pad_v = np.pad(height, ((1, 1), (0, 0)), mode="edge")
    dh_dv = (h_pad_v[2:, :] - h_pad_v[:-2, :]) * 0.5 * strength
    tnx, tny, tnz = -dh_du, -dh_dv, np.ones_like(height, dtype=np.float32)
    tlen = np.sqrt(tnx * tnx + tny * tny + tnz * tnz)
    normal_rgb = np.stack([
        (tnx / tlen) * 0.5 + 0.5,
        (tny / tlen) * 0.5 + 0.5,
        (tnz / tlen) * 0.5 + 0.5,
    ], axis=2)
    _save_rgb("face_normal", normal_rgb, os.path.join(TEX_DIR, "face_normal.png"))


def generate_hair_maps(size=512):
    """Build seamless anisotropic hair strand albedo & normal maps for hair/beards."""
    lin = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    uu, vv = np.meshgrid(lin, lin)
    wave = _fbm(uu, vv, 6, 4, 3, seed=711) * 0.04
    strands_hi = _fbm((uu + wave) % 1.0, vv, 140, 10, 3, seed=712)
    strands_mid = _fbm((uu + wave * 0.6) % 1.0, vv, 52, 6, 3, seed=713)
    clump = 0.52 * strands_hi + 0.48 * strands_mid
    shade = np.clip(0.72 + 0.42 * clump, 0.0, 1.0)
    hair_alb = np.stack([
        np.clip(shade * 1.02, 0.0, 1.0),
        shade,
        np.clip(shade * 0.97, 0.0, 1.0),
    ], axis=2)
    _save_rgb("hair_strand", hair_alb, os.path.join(TEX_DIR, "hair_strand.png"))

    strength = 4.0
    dh_du = (np.roll(clump, -1, axis=1) - np.roll(clump, 1, axis=1)) * 0.5 * strength
    dh_dv = (np.roll(clump, -1, axis=0) - np.roll(clump, 1, axis=0)) * 0.5 * (strength * 0.35)
    tnx, tny, tnz = -dh_du, -dh_dv, np.ones_like(clump)
    tlen = np.sqrt(tnx * tnx + tny * tny + tnz * tnz)
    hair_nrm = np.stack([
        (tnx / tlen) * 0.5 + 0.5,
        (tny / tlen) * 0.5 + 0.5,
        (tnz / tlen) * 0.5 + 0.5,
    ], axis=2)
    _save_rgb("hair_normal", hair_nrm, os.path.join(TEX_DIR, "hair_normal.png"))


def generate_jersey_maps(size=256):
    """Build seamless pro-hockey air-knit mesh weave albedo & normal maps."""
    lin = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    uu, vv = np.meshgrid(lin, lin)
    reps = 32.0
    x = uu * reps
    y = vv * reps
    row = np.floor(y)
    xs = (x + 0.5 * (row % 2.0)) % 1.0 - 0.5
    ys = (y % 1.0) - 0.5
    eyelet = np.exp(-(xs * xs / 0.055 + ys * ys / 0.075)).astype(np.float32)
    ribs = 0.5 + 0.5 * np.cos(x * math.tau * 2.0 + np.sin(y * math.tau) * 0.45)
    cross = 0.5 + 0.5 * np.cos(y * math.tau * 2.0)
    fiber = _fbm(uu, vv, 32, 32, 3, seed=811)
    height = 0.55 * ribs * (0.65 + 0.35 * cross) - 0.48 * eyelet + (fiber - 0.5) * 0.14

    dye = np.clip(0.955 - 0.095 * eyelet + 0.038 * (ribs - 0.5) + (fiber - 0.5) * 0.03, 0.78, 1.0)
    knit_alb = np.stack([dye, dye, dye], axis=2)
    _save_rgb("jersey_weave", knit_alb, os.path.join(TEX_DIR, "jersey_weave.png"))

    strength = 3.2
    dh_du = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5 * strength
    dh_dv = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5 * strength
    tnx, tny, tnz = -dh_du, -dh_dv, np.ones_like(height)
    tlen = np.sqrt(tnx * tnx + tny * tny + tnz * tnz)
    knit_nrm = np.stack([
        (tnx / tlen) * 0.5 + 0.5,
        (tny / tlen) * 0.5 + 0.5,
        (tnz / tlen) * 0.5 + 0.5,
    ], axis=2)
    _save_rgb("jersey_normal", knit_nrm, os.path.join(TEX_DIR, "jersey_normal.png"))


def _height_to_normal(height, strength=3.0, strength_v=None):
    sv = strength if strength_v is None else strength_v
    dh_du = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5 * strength
    dh_dv = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5 * sv
    tnx, tny, tnz = -dh_du, -dh_dv, np.ones_like(height, dtype=np.float32)
    tlen = np.sqrt(tnx * tnx + tny * tny + tnz * tnz)
    return np.stack([
        (tnx / tlen) * 0.5 + 0.5,
        (tny / tlen) * 0.5 + 0.5,
        (tnz / tlen) * 0.5 + 0.5,
    ], axis=2)


def generate_gear_maps(size=256):
    """Build seamless opaque RGB PBR maps for gloves, sticks, skates, tape, denim and flannel."""
    lin = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    uu, vv = np.meshgrid(lin, lin)

    # 1. Pebbled hockey glove leather / cordura nylon + subtle crease grain.
    pebble = _cellular_pores(uu, vv, 52, 52, seed=911)
    grain = _fbm(uu, vv, 24, 24, 4, seed=912)
    crease = np.sin(uu * math.tau * 4.0 + grain * 2.2) * np.sin(vv * math.tau * 3.0)
    leather_h = np.clip(pebble, 0.0, 0.72) * 0.62 + (grain - 0.5) * 0.30 + crease * 0.08
    leather_c = np.clip(0.90 + (leather_h - 0.30) * 0.22, 0.74, 1.0)
    _save_rgb("gear_leather", np.stack([leather_c, leather_c, leather_c], axis=2), os.path.join(TEX_DIR, "gear_leather.png"))
    _save_rgb("gear_leather_normal", _height_to_normal(leather_h, 3.6), os.path.join(TEX_DIR, "gear_leather_normal.png"))

    # 2. Ash / maple hockey stick wood grain (elongated vertical fibers).
    warp = _fbm(uu, vv, 6, 4, 3, seed=921) * 0.12
    rings = 0.5 + 0.5 * np.sin((uu * 14.0 + warp * 8.0) * math.tau)
    fibers = _fbm((uu + warp * 0.25) % 1.0, vv, 72, 10, 3, seed=922)
    pores = _fbm(uu, vv, 110, 14, 2, seed=923)
    wood_h = 0.35 * rings + 0.45 * fibers + 0.20 * pores
    wood_r = np.clip(0.87 + 0.16 * wood_h, 0.72, 1.0)
    wood_g = np.clip(0.84 + 0.16 * wood_h, 0.68, 1.0)
    wood_b = np.clip(0.79 + 0.16 * wood_h, 0.62, 1.0)
    _save_rgb("gear_wood", np.stack([wood_r, wood_g, wood_b], axis=2), os.path.join(TEX_DIR, "gear_wood.png"))
    _save_rgb("gear_wood_normal", _height_to_normal(wood_h, 3.2, 1.2), os.path.join(TEX_DIR, "gear_wood_normal.png"))

    # 3. 2x2 diagonal twill carbon-fiber weave (modern composite sticks & skate quarters).
    cells = 28.0
    cx = uu * cells
    cy = vv * cells
    ix = np.floor(cx).astype(np.int32)
    iy = np.floor(cy).astype(np.int32)
    fx = cx - ix
    fy = cy - iy
    twill = (((ix + iy) % 4) < 2).astype(np.float32)
    strand_u = np.sin(fx * math.pi) * (0.85 + 0.15 * np.sin(fy * math.tau * 3.0))
    strand_v = np.sin(fy * math.pi) * (0.85 + 0.15 * np.sin(fx * math.tau * 3.0))
    carb_h = twill * strand_u + (1.0 - twill) * strand_v
    carb_c = np.clip(0.82 + 0.22 * carb_h + 0.08 * (twill - 0.5), 0.68, 1.0)
    _save_rgb("gear_carbon", np.stack([carb_c, carb_c, carb_c], axis=2), os.path.join(TEX_DIR, "gear_carbon.png"))
    _save_rgb("gear_carbon_normal", _height_to_normal(carb_h, 3.8), os.path.join(TEX_DIR, "gear_carbon_normal.png"))

    # 4. Woven cotton hockey stick friction tape + spiral wrap overlap ridges.
    warp_t = 0.5 + 0.5 * np.cos(uu * math.tau * 64.0)
    weft_t = 0.5 + 0.5 * np.cos(vv * math.tau * 64.0)
    spiral = ((uu * 3.0 + vv * 7.0) % 1.0)
    overlap = _smoothstep(0.0, 0.12, spiral) * (1.0 - _smoothstep(0.88, 1.0, spiral))
    tape_h = 0.36 * warp_t + 0.34 * weft_t + 0.30 * overlap + (_fbm(uu, vv, 40, 40, 2, seed=931) - 0.5) * 0.15
    _save_rgb("gear_tape_normal", _height_to_normal(tape_h, 3.4), os.path.join(TEX_DIR, "gear_tape_normal.png"))

    # 5. Diagonal 3x1 indigo denim twill weave (pond-hockey jeans).
    twill_diag = 0.5 + 0.5 * np.sin((uu * 42.0 + vv * 42.0) * math.tau)
    slub_u = _fbm(uu, vv, 14, 72, 3, seed=941)
    slub_v = _fbm(uu, vv, 72, 14, 3, seed=942)
    denim_h = 0.50 * twill_diag + 0.28 * slub_u + 0.22 * slub_v
    denim_c = np.clip(0.84 + 0.20 * denim_h + (slub_u - 0.5) * 0.10, 0.70, 1.0)
    _save_rgb("denim_weave", np.stack([denim_c, denim_c, np.clip(denim_c * 1.03, 0.0, 1.0)], axis=2), os.path.join(TEX_DIR, "denim_weave.png"))
    _save_rgb("denim_normal", _height_to_normal(denim_h, 3.1), os.path.join(TEX_DIR, "denim_normal.png"))

    # 6. Classic Minnesota buffalo-plaid check (neutral luminance pattern tinted by albedo_color).
    bx = (uu * 4.0) % 1.0
    by = (vv * 4.0) % 1.0
    sx = _smoothstep(0.02, 0.06, bx) * (1.0 - _smoothstep(0.46, 0.50, bx))
    sy = _smoothstep(0.02, 0.06, by) * (1.0 - _smoothstep(0.46, 0.50, by))
    # Bright base square where both bands are open, half-tone twill mix on single crossbars, deep charcoal on intersections.
    diag = 0.5 + 0.5 * np.sin((uu * 48.0 - vv * 48.0) * math.tau)
    plaid = 0.13 + 0.43 * (sx + sy) + (diag - 0.5) * 0.06 * (sx + sy - 2.0 * sx * sy)
    fuzz = (_fbm(uu, vv, 48, 48, 2, seed=951) - 0.5) * 0.05
    plaid_c = np.clip(plaid + fuzz, 0.10, 1.0)
    _save_rgb("flannel_plaid", np.stack([plaid_c, plaid_c, plaid_c], axis=2), os.path.join(TEX_DIR, "flannel_plaid.png"))


def generate_all():
    generate_face_maps(1024)
    generate_hair_maps(512)
    generate_jersey_maps(256)
    generate_gear_maps(256)
    print("TEXTURES GENERATED in", TEX_DIR)


if __name__ == "__main__":
    generate_all()
