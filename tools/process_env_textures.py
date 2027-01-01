#!/usr/bin/env python3
"""Post-process Nano Banana 3 generated textures for Godot 4 Mobile/Metal (iPad Pro M1).

Pure Python + Pillow 13 (no numpy/scipy/cv2). Uses ImageMath.lambda_eval and
ImageChops.offset for fast toroidal PBR normal/roughness generation, BFS chroma
keying with color despill for signage, white-halo un-premultiplication for decals,
and weathered composite fallbacks for quota-blocked signs.
"""

from __future__ import annotations

import math
import os
import random
from collections import deque
from pathlib import Path
from typing import Callable

from PIL import (
    Image,
    ImageChops,
    ImageDraw,
    ImageEnhance,
    ImageFilter,
    ImageFont,
    ImageMath,
    ImageStat,
)

REPO_ROOT = Path("/home/antigravity")
ARTIFACT_DIR = Path(
    "/home/antigravity/.gemini/jetski/brain/v1/default/jetski_remote_agents_3p_devbox/5b3a5791-4f24-42c3-bba6-3b3790e8bf51"
)
OUT_DIR = REPO_ROOT / "assets" / "environment" / "textures"
SCRATCH_DIR = ARTIFACT_DIR / "scratch"

FONT_SANS_BOLD = "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"
FONT_SERIF_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf"

RAW_INPUTS = {
    "asphalt_cracked": ARTIFACT_DIR / "asphalt_cracked_1798813269679.jpg",
    "brick_charred": ARTIFACT_DIR / "brick_charred_1798813272189.jpg",
    "stone_bank": ARTIFACT_DIR / "stone_bank_1798813272823.jpg",
    "industrial_concrete": ARTIFACT_DIR / "industrial_concrete_1798813273103.jpg",
    "wood_planks": ARTIFACT_DIR / "wood_planks_1798813276053.jpg",
    "rusted_metal": ARTIFACT_DIR / "rusted_metal_1798813275985.jpg",
    "decal_blood": ARTIFACT_DIR / "decal_blood_1798813296809.jpg",
    "decal_scorch": ARTIFACT_DIR / "decal_scorch_1798813290799.jpg",
    "chain_link_fence": ARTIFACT_DIR / "chain_link_fence_1798813291985.jpg",
    "perk_juggernog": ARTIFACT_DIR / "perk_juggernog_1798813313366.jpg",
    "perk_speed_cola": ARTIFACT_DIR / "perk_speed_cola_1798813314428.jpg",
    "perk_double_tap": ARTIFACT_DIR / "perk_double_tap_1798813297047.jpg",
    "sign_pack_a_punch": ARTIFACT_DIR / "sign_pack_a_punch_1798813294803.jpg",
}

PBR_CONFIGS = {
    "asphalt_cracked": {
        "structured": False,
        "normal_scale": 2.6,
        "rgh_min": 0.58,
        "rgh_max": 0.95,
        "rgh_invert": False,
    },
    "brick_charred": {
        "structured": True,
        "normal_scale": 3.0,
        "rgh_min": 0.72,
        "rgh_max": 0.97,
        "rgh_invert": True,
    },
    "stone_bank": {
        "structured": False,
        "normal_scale": 2.4,
        "rgh_min": 0.56,
        "rgh_max": 0.94,
        "rgh_invert": True,
    },
    "industrial_concrete": {
        "structured": True,
        "normal_scale": 2.2,
        "rgh_min": 0.60,
        "rgh_max": 0.95,
        "rgh_invert": False,
    },
    "wood_planks": {
        "structured": True,
        "normal_scale": 2.8,
        "rgh_min": 0.62,
        "rgh_max": 0.97,
        "rgh_invert": True,
    },
    "rusted_metal": {
        "structured": False,
        "normal_scale": 2.6,
        "rgh_min": 0.28,
        "rgh_max": 0.96,
        "rgh_invert": False,
    },
}


def clamp01(v: float) -> float:
    return 0.0 if v < 0.0 else (1.0 if v > 1.0 else v)


def smoothstep(t: float) -> float:
    t = clamp01(t)
    return t * t * (3.0 - 2.0 * t)


def edge_mae_lr(img: Image.Image) -> float:
    w, h = img.size
    left = img.crop((0, 0, 1, h))
    right = img.crop((w - 1, 0, w, h))
    diff = ImageChops.difference(left, right)
    return sum(ImageStat.Stat(diff).mean) / 3.0


def edge_mae_tb(img: Image.Image) -> float:
    w, h = img.size
    top = img.crop((0, 0, w, 1))
    bottom = img.crop((0, h - 1, w, h))
    diff = ImageChops.difference(top, bottom)
    return sum(ImageStat.Stat(diff).mean) / 3.0


def make_1d_seam_mask(size: tuple[int, int], band_frac: float, horizontal: bool) -> Image.Image:
    """Mask is 0 near edges (uses shifted copy) and 255 in center (uses original)."""
    w, h = size
    length = w if horizontal else h
    band = max(1, int(round(length * band_frac)))
    row = bytearray(length)
    for i in range(length):
        d = min(i, length - 1 - i)
        if d >= band:
            row[i] = 255
        else:
            row[i] = int(round(255.0 * smoothstep(d / float(band))))
    if horizontal:
        strip = Image.frombytes("L", (w, 1), bytes(row))
        return strip.resize((w, h), Image.Resampling.NEAREST)
    else:
        strip = Image.frombytes("L", (1, h), bytes(row))
        return strip.resize((w, h), Image.Resampling.NEAREST)


def flatten_illumination(img: Image.Image, radius: int = 128, strength: float = 0.45) -> Image.Image:
    blur = img.filter(ImageFilter.GaussianBlur(radius=radius))
    means = ImageStat.Stat(img).mean
    channels = img.split()
    b_channels = blur.split()
    out_ch = []
    for c, bc, mu in zip(channels, b_channels, means):
        cf = c.convert("F")
        bcf = bc.convert("F")
        flat = ImageMath.lambda_eval(
            lambda a: a["c"] - a["s"] * (a["b"] - a["m"]),
            c=cf,
            b=bcf,
            s=strength,
            m=float(mu),
        )
        out_ch.append(flat.convert("L"))
    return Image.merge("RGB", out_ch)


def make_seamless(img: Image.Image, structured: bool) -> tuple[Image.Image, float, float]:
    raw_lr = edge_mae_lr(img)
    raw_tb = edge_mae_tb(img)
    out = img
    if raw_lr >= 18.0:
        band = 0.06 if structured else 0.14
        shift_x = ImageChops.offset(out, out.width // 2, 0)
        mx = make_1d_seam_mask(out.size, band, horizontal=True)
        out = Image.composite(out, shift_x, mx)
    if raw_tb >= 18.0:
        band = 0.06 if structured else 0.14
        shift_y = ImageChops.offset(out, 0, out.height // 2)
        my = make_1d_seam_mask(out.size, band, horizontal=False)
        out = Image.composite(out, shift_y, my)
    return out, edge_mae_lr(out), edge_mae_tb(out)


def derive_normal_map(albedo: Image.Image, scale: float) -> Image.Image:
    """Derive toroidal OpenGL tangent-space normal map (+X right, +Y up, +Z out)."""
    h_u8 = albedo.convert("L")
    h_fine = h_u8.convert("F")
    h_med = h_u8.filter(ImageFilter.GaussianBlur(radius=2.5)).convert("F")
    h = ImageMath.lambda_eval(lambda a: 0.55 * a["f"] + 0.45 * a["m"], f=h_fine, m=h_med)

    tl = ImageChops.offset(h, 1, 1)
    tc = ImageChops.offset(h, 0, 1)
    tr = ImageChops.offset(h, -1, 1)
    ml = ImageChops.offset(h, 1, 0)
    mr = ImageChops.offset(h, -1, 0)
    bl = ImageChops.offset(h, 1, -1)
    bc = ImageChops.offset(h, 0, -1)
    br = ImageChops.offset(h, -1, -1)

    inv_norm = 1.0 / (255.0 * 4.0)
    dx = ImageMath.lambda_eval(
        lambda a: ((a["tr"] + 2.0 * a["mr"] + a["br"]) - (a["tl"] + 2.0 * a["ml"] + a["bl"])) * a["k"],
        tl=tl, ml=ml, bl=bl, tr=tr, mr=mr, br=br, k=inv_norm * scale,
    )
    dy_down = ImageMath.lambda_eval(
        lambda a: ((a["bl"] + 2.0 * a["bc"] + a["br"]) - (a["tl"] + 2.0 * a["tc"] + a["tr"])) * a["k"],
        tl=tl, tc=tc, tr=tr, bl=bl, bc=bc, br=br, k=inv_norm * scale,
    )

    nx = ImageMath.lambda_eval(lambda a: -a["dx"], dx=dx)
    ny = dy_down  # OpenGL +Y up matches +dy_down directly
    inv_len = ImageMath.lambda_eval(
        lambda a: 1.0 / (a["x"] * a["x"] + a["y"] * a["y"] + 1.0) ** 0.5,
        x=nx, y=ny,
    )
    r = ImageMath.lambda_eval(lambda a: 127.5 + 127.5 * a["x"] * a["l"], x=nx, l=inv_len).convert("L")
    g = ImageMath.lambda_eval(lambda a: 127.5 + 127.5 * a["y"] * a["l"], y=ny, l=inv_len).convert("L")
    b = ImageMath.lambda_eval(lambda a: 127.5 + 127.5 * a["l"], l=inv_len).convert("L")
    return Image.merge("RGB", (r, g, b))


def derive_roughness_map(name: str, albedo: Image.Image, cfg: dict) -> Image.Image:
    if name == "rusted_metal":
        rf, gf, bf = [c.convert("F") for c in albedo.split()]
        lum = albedo.convert("L").convert("F")
        # Rust has high (R - B); bare steel is cool/neutral grey with low (R - B)
        def eval_metal(a):
            rm = (a["r"] - a["b"]) / 90.0
            rm = rm.max(0.0) if hasattr(rm, "max") else rm
            return a["lum"]

        # Pure ImageMath.lambda_eval uses min/max on scalars/images:
        diff_rb = ImageMath.lambda_eval(lambda a: a["r"] - a["b"], r=rf, b=bf)
        # Clamp 0..90 -> 0..1 using convert("L") on scaled image
        rust_u8 = ImageMath.lambda_eval(lambda a: a["d"] * (255.0 / 90.0), d=diff_rb).convert("L")
        rust_f = rust_u8.convert("F")
        # Map rust_f (0..255) -> steel roughness (0.28..0.46) vs rust (0.80..0.96)
        rgh_f = ImageMath.lambda_eval(
            lambda a: 255.0 * (
                (1.0 - a["rm"] / 255.0) * (0.28 + 0.18 * (1.0 - a["lum"] / 255.0))
                + (a["rm"] / 255.0) * (0.80 + 0.16 * (1.0 - a["lum"] / 255.0))
            ),
            rm=rust_f,
            lum=lum,
        )
        return rgh_f.convert("L")

    # Gentle local contrast stretch on luminance so roughness responds dynamically
    lum_img = albedo.convert("L")
    lo, hi = lum_img.getextrema()
    span = max(1.0, float(hi - lo))
    lum_f = lum_img.convert("F")
    r_min = cfg["rgh_min"]
    r_max = cfg["rgh_max"]
    invert = cfg["rgh_invert"]
    if invert:
        rgh_f = ImageMath.lambda_eval(
            lambda a: 255.0 * (a["rmax"] - (a["rmax"] - a["rmin"]) * ((a["l"] - a["lo"]) / a["span"])),
            l=lum_f, lo=float(lo), span=span, rmin=r_min, rmax=r_max,
        )
    else:
        rgh_f = ImageMath.lambda_eval(
            lambda a: 255.0 * (a["rmin"] + (a["rmax"] - a["rmin"]) * ((a["l"] - a["lo"]) / a["span"])),
            l=lum_f, lo=float(lo), span=span, rmin=r_min, rmax=r_max,
        )
    return rgh_f.convert("L")


def process_pbr_surfaces() -> dict[str, Image.Image]:
    albedos: dict[str, Image.Image] = {}
    print("=== PBR Surfaces (1024x1024) ===")
    for name, cfg in PBR_CONFIGS.items():
        raw = Image.open(RAW_INPUTS[name]).convert("RGB").resize((1024, 1024), Image.Resampling.LANCZOS)
        raw_lr, raw_tb = edge_mae_lr(raw), edge_mae_tb(raw)
        flat = flatten_illumination(raw, radius=128, strength=0.45)
        alb, seam_lr, seam_tb = make_seamless(flat, cfg["structured"])
        nrm = derive_normal_map(alb, cfg["normal_scale"])
        rgh = derive_roughness_map(name, alb, cfg)

        alb.save(OUT_DIR / f"{name}_albedo.png", optimize=True)
        nrm.save(OUT_DIR / f"{name}_normal.png", optimize=True)
        rgh.save(OUT_DIR / f"{name}_roughness.png", optimize=True)

        nrm_b_mean = ImageStat.Stat(nrm).mean[2]
        rgh_std = ImageStat.Stat(rgh).stddev[0]
        print(
            f"  {name:20s} raw_mae=({raw_lr:.1f},{raw_tb:.1f}) -> seam_mae=({seam_lr:.1f},{seam_tb:.1f}) "
            f"| nrm_B={nrm_b_mean:.1f} | rgh_std={rgh_std:.1f}"
        )
        albedos[name] = alb
    return albedos


def process_white_decal(name: str, src_path: Path, d_low: float, d_high: float) -> Image.Image:
    size = 512
    img = Image.open(src_path).convert("RGB").resize((size, size), Image.Resampling.LANCZOS)
    px = bytearray(img.tobytes())
    out = bytearray(size * size * 4)
    half = (size - 1) * 0.5
    fade_start = 0.88  # outer 6% radial margin fades smoothly to 0

    for y in range(size):
        dy = (y - half) / half
        for x in range(size):
            dx = (x - half) / half
            r_norm = max(abs(dx), abs(dy))
            border_fade = 1.0 if r_norm <= fade_start else smoothstep((1.0 - r_norm) / (1.0 - fade_start))

            idx3 = (y * size + x) * 3
            r = px[idx3]
            g = px[idx3 + 1]
            b = px[idx3 + 2]
            lum = 0.299 * r + 0.587 * g + 0.114 * b
            dist = max(255.0 - r, 255.0 - g, 255.0 - b, 255.0 - lum)
            if dist <= d_low:
                a = 0.0
            elif dist >= d_high:
                a = 1.0
            else:
                a = smoothstep((dist - d_low) / (d_high - d_low))
            a *= border_fade

            if a > 0.002:
                denom = max(a, 0.10)
                nr = (r - (1.0 - a) * 255.0) / denom
                ng = (g - (1.0 - a) * 255.0) / denom
                nb = (b - (1.0 - a) * 255.0) / denom
                out_r = max(0, min(255, int(round(nr))))
                out_g = max(0, min(255, int(round(ng))))
                out_b = max(0, min(255, int(round(nb))))
            else:
                out_r = out_g = out_b = 0

            idx4 = (y * size + x) * 4
            out[idx4] = out_r
            out[idx4 + 1] = out_g
            out[idx4 + 2] = out_b
            out[idx4 + 3] = int(round(a * 255.0))

    res = Image.frombytes("RGBA", (size, size), bytes(out))
    res.save(OUT_DIR / f"{name}.png", optimize=True)
    alpha_hist = res.getchannel("A").histogram()
    trans_pct = 100.0 * sum(alpha_hist[:20]) / (size * size)
    opaque_pct = 100.0 * sum(alpha_hist[235:]) / (size * size)
    print(f"  {name:20s} 512x512 RGBA | trans={trans_pct:.1f}% opaque={opaque_pct:.1f}%")
    return res


def process_chain_link_fence(src_path: Path) -> Image.Image:
    """Crisp NO-cross-blend wire extraction so diamond weave stays razor-sharp."""
    size = 512
    img = Image.open(src_path).convert("RGB").resize((size, size), Image.Resampling.LANCZOS)
    px = bytearray(img.tobytes())
    out = bytearray(size * size * 4)

    for i in range(size * size):
        r = px[i * 3]
        g = px[i * 3 + 1]
        b = px[i * 3 + 2]
        lum = 0.299 * r + 0.587 * g + 0.114 * b
        if lum <= 190.0:
            a = 1.0
        elif lum >= 232.0:
            a = 0.0
        else:
            a = smoothstep((232.0 - lum) / 42.0)

        if a > 0.01:
            denom = max(a, 0.15)
            nr = (r - (1.0 - a) * 255.0) / denom
            ng = (g - (1.0 - a) * 255.0) / denom
            nb = (b - (1.0 - a) * 255.0) / denom
            # Slightly deepen weathered galvanized steel so wires pop against fog/lava
            out[i * 4] = max(0, min(255, int(round(nr * 0.90))))
            out[i * 4 + 1] = max(0, min(255, int(round(ng * 0.88))))
            out[i * 4 + 2] = max(0, min(255, int(round(nb * 0.86))))
            out[i * 4 + 3] = int(round(a * 255.0))

    res = Image.frombytes("RGBA", (size, size), bytes(out))
    res.save(OUT_DIR / "chain_link_fence.png", optimize=True)
    alpha_hist = res.getchannel("A").histogram()
    trans_pct = 100.0 * sum(alpha_hist[:20]) / (size * size)
    opaque_pct = 100.0 * sum(alpha_hist[115:]) / (size * size)  # >0.45 scissor threshold
    print(f"  {'chain_link_fence':20s} 512x512 RGBA | holes={trans_pct:.1f}% wire(>=0.45)={opaque_pct:.1f}%")
    return res


def chroma_key_sign(
    name: str,
    src_path: Path,
    mode: str,
    out_size: tuple[int, int] = (1024, 512),
    pad: int = 24,
) -> Image.Image:
    """Border-connected BFS chroma key + soft 2px feather + despill + tight auto-crop fit."""
    img = Image.open(src_path).convert("RGB")
    w, h = img.size
    px = bytearray(img.tobytes())
    n = w * h

    def is_bg_seed(i: int) -> bool:
        r = px[i * 3]
        g = px[i * 3 + 1]
        b = px[i * 3 + 2]
        if mode == "green":
            return (g - max(r, b)) > 28 and g > 85
        else:
            return (min(r, b) - g) > 28 and r > 85 and b > 85

    def chroma_score(i: int) -> int:
        r = px[i * 3]
        g = px[i * 3 + 1]
        b = px[i * 3 + 2]
        return (g - max(r, b)) if mode == "green" else (min(r, b) - g)

    visited = bytearray(n)
    q: deque[int] = deque()

    # Seed from all 4 borders
    for x in range(w):
        for y in (0, h - 1):
            idx = y * w + x
            if not visited[idx] and is_bg_seed(idx):
                visited[idx] = 1
                q.append(idx)
    for y in range(h):
        for x in (0, w - 1):
            idx = y * w + x
            if not visited[idx] and is_bg_seed(idx):
                visited[idx] = 1
                q.append(idx)

    while q:
        idx = q.popleft()
        x = idx % w
        y = idx // w
        if x > 0:
            nb = idx - 1
            if not visited[nb] and is_bg_seed(nb):
                visited[nb] = 1
                q.append(nb)
        if x < w - 1:
            nb = idx + 1
            if not visited[nb] and is_bg_seed(nb):
                visited[nb] = 1
                q.append(nb)
        if y > 0:
            nb = idx - w
            if not visited[nb] and is_bg_seed(nb):
                visited[nb] = 1
                q.append(nb)
        if y < h - 1:
            nb = idx + w
            if not visited[nb] and is_bg_seed(nb):
                visited[nb] = 1
                q.append(nb)

    # Also clear obvious interior pure-chroma pockets (e.g. between Pack-a-Punch bulbs)
    for i in range(n):
        if not visited[i]:
            r, g, b = px[i * 3], px[i * 3 + 1], px[i * 3 + 2]
            if mode == "green" and (g - max(r, b)) > 85 and g > 155:
                visited[i] = 1
            elif mode == "magenta" and (min(r, b) - g) > 85 and r > 155 and b > 155:
                visited[i] = 1

    # Alpha mask: 0 for bg, 255 for fg, soft feather on 2px boundary
    alpha_raw = Image.frombytes("L", (w, h), bytes(0 if v else 255 for v in visited))
    # Erode 1px & blur gently to soften jagged edges without shrinking thin details
    alpha_soft = alpha_raw.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(radius=1.0))
    # Keep solid interior firmly 255
    alpha_final = ImageMath.lambda_eval(
        lambda a: a["s"] * 1.18,
        s=alpha_soft.convert("F"),
    ).convert("L")
    # Zero out confirmed pure bg pixels
    a_bytes = bytearray(alpha_final.tobytes())
    out = bytearray(n * 4)

    for i in range(n):
        a = 0 if visited[i] else a_bytes[i]
        r = px[i * 3]
        g = px[i * 3 + 1]
        b = px[i * 3 + 2]
        score = chroma_score(i)
        if mode == "green":
            # Aggressive despill near edges and mild despill on any green bounce
            if a < 245 or score > 8:
                cap = max(r, b)
                if g > cap:
                    # Preserve slight saturation only if clearly not chroma fringe
                    g = cap if a < 245 else int(round(cap + (g - cap) * 0.25))
            if score > 20 and a < 200:
                a = int(round(a * max(0.0, 1.0 - (score - 20.0) / 50.0)))
        else:
            if a < 245 or score > 8:
                avg_rb = (r + b) * 0.5
                if avg_rb > g:
                    # Pull magenta spill down toward neutral luminance
                    blend = 0.0 if a < 245 else 0.25
                    r = int(round(g + (r - g) * blend)) if r > g else r
                    b = int(round(g + (b - g) * blend)) if b > g else b
            if score > 20 and a < 200:
                a = int(round(a * max(0.0, 1.0 - (score - 20.0) / 50.0)))

        if a <= 4:
            out[i * 4] = out[i * 4 + 1] = out[i * 4 + 2] = out[i * 4 + 3] = 0
        else:
            out[i * 4] = max(0, min(255, r))
            out[i * 4 + 1] = max(0, min(255, g))
            out[i * 4 + 2] = max(0, min(255, b))
            out[i * 4 + 3] = max(0, min(255, a))

    rgba = Image.frombytes("RGBA", (w, h), bytes(out))

    # Tight auto-crop to opaque bounding box (alpha > 16)
    bbox = rgba.getchannel("A").point(lambda v: 255 if v > 16 else 0).getbbox()
    if bbox:
        rgba = rgba.crop(bbox)

    # Fit inside out_size preserving aspect ratio with padding
    ow, oh = out_size
    max_w = ow - pad * 2
    max_h = oh - pad * 2
    scale = min(max_w / rgba.width, max_h / rgba.height)
    nw = max(1, int(round(rgba.width * scale)))
    nh = max(1, int(round(rgba.height * scale)))
    fitted = rgba.resize((nw, nh), Image.Resampling.LANCZOS)

    canvas = Image.new("RGBA", out_size, (0, 0, 0, 0))
    canvas.paste(fitted, ((ow - nw) // 2, (oh - nh) // 2), fitted)
    canvas.save(OUT_DIR / f"{name}.png", optimize=True)

    ah = canvas.getchannel("A").histogram()
    trans_pct = 100.0 * sum(ah[:20]) / (ow * oh)
    opaque_pct = 100.0 * sum(ah[235:]) / (ow * oh)
    print(
        f"  {name:20s} {ow}x{oh} RGBA ({mode:7s}) | fit={nw}x{nh} | "
        f"trans={trans_pct:.1f}% opaque={opaque_pct:.1f}%"
    )
    return canvas


def build_quick_revive_composite(rusted: Image.Image, stone: Image.Image, scorch: Image.Image) -> Image.Image:
    """Weathered composite stand-in matching Juggernog/Speed Cola BO2 plaque style."""
    rng = random.Random(2012)
    W, H = 1024, 512
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))

    # Plaque frame dimensions matching Juggernog/Speed Cola proportions
    x0, y0, x1, y1 = 24, 96, 1000, 416
    pw, ph = x1 - x0, y1 - y0
    rad = 14

    # Outer rusted metal frame
    frame_mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(frame_mask).rounded_rectangle([x0, y0, x1, y1], radius=rad, fill=255)
    metal_bg = rusted.resize((W, H), Image.Resampling.LANCZOS)
    metal_bg = ImageEnhance.Brightness(metal_bg).enhance(0.88)
    metal_rgba = metal_bg.convert("RGBA")
    metal_rgba.putalpha(frame_mask)
    canvas = Image.alpha_composite(canvas, metal_rgba)

    # Bevel border lines on frame
    draw = ImageDraw.Draw(canvas)
    draw.rounded_rectangle([x0 + 2, y0 + 2, x1 - 2, y1 - 2], radius=rad - 2, outline=(28, 22, 18, 220), width=4)
    draw.rounded_rectangle([x0 + 8, y0 + 8, x1 - 8, y1 - 8], radius=rad - 5, outline=(120, 106, 92, 140), width=2)

    # Inner enamel face (vintage cream/cyan textured with cracked stone_bank)
    bx0, by0, bx1, by1 = x0 + 22, y0 + 22, x1 - 22, y1 - 22
    bw, bh = bx1 - bx0, by1 - by0
    inner_mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(inner_mask).rounded_rectangle([bx0, by0, bx1, by1], radius=6, fill=255)

    # Base cream-cyan enamel gradient
    enamel = Image.new("RGB", (W, H), (222, 232, 228))
    ed = ImageDraw.Draw(enamel)
    for y in range(by0, by1):
        t = (y - by0) / float(max(1, bh - 1))
        # Subtle worn aqua vignette top/bottom
        v = abs(t - 0.5) * 2.0
        r = int(round(224 - 58 * v * v))
        g = int(round(238 - 32 * v * v))
        b = int(round(236 - 20 * v * v))
        ed.line([(bx0, y), (bx1, y)], fill=(r, g, b))

    # Overlay subtle fine plaster/stone texture (lighter so lettering stays crisp like Juggernog/Speed Cola)
    stone_tex = stone.resize((W, H), Image.Resampling.LANCZOS)
    stone_gray = ImageEnhance.Contrast(stone_tex.convert("L")).enhance(0.65).convert("RGB")
    stone_soft = Image.blend(Image.new("RGB", (W, H), (242, 245, 244)), stone_gray, 0.34)
    enamel = ImageChops.multiply(enamel, stone_soft)
    enamel_rgba = enamel.convert("RGBA")
    enamel_rgba.putalpha(inner_mask)
    canvas = Image.alpha_composite(canvas, enamel_rgba)

    # Edge rust/soot staining inside enamel face
    scorch_layer = scorch.resize((bw + 120, bh + 120), Image.Resampling.LANCZOS)
    scorch_layer.putalpha(scorch_layer.getchannel("A").point(lambda v: int(v * 0.24)))
    stain_tmp = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    stain_tmp.paste(scorch_layer, (bx0 - 110, by0 - 95), scorch_layer)
    stain_tmp.paste(scorch_layer, (bx1 - bw + 75, by1 - bh + 25), scorch_layer)
    stain_alpha = ImageChops.multiply(stain_tmp.getchannel("A"), inner_mask)
    stain_tmp.putalpha(stain_alpha)
    canvas = Image.alpha_composite(canvas, stain_tmp)

    draw = ImageDraw.Draw(canvas)
    # Inner dark cyan pinstripe border
    draw.rounded_rectangle([bx0 + 6, by0 + 6, bx1 - 6, by1 - 6], radius=4, outline=(18, 92, 128, 225), width=5)

    # Left winged medical/revive emblem badge
    cx, cy = bx0 + 116, (by0 + by1) // 2
    draw.ellipse([cx - 82, cy - 82, cx + 82, cy + 82], fill=(16, 118, 162, 245), outline=(232, 242, 238, 240), width=6)
    draw.ellipse([cx - 66, cy - 66, cx + 66, cy + 66], outline=(10, 56, 86, 220), width=4)
    # Stylized wings
    for side in (-1, 1):
        pts_top = [(cx + side * 12, cy - 10), (cx + side * 62, cy - 38), (cx + side * 52, cy - 14), (cx + side * 12, cy + 2)]
        pts_mid = [(cx + side * 14, cy + 2), (cx + side * 54, cy - 8), (cx + side * 42, cy + 12), (cx + side * 14, cy + 16)]
        pts_bot = [(cx + side * 14, cy + 16), (cx + side * 40, cy + 18), (cx + side * 30, cy + 32), (cx + side * 14, cy + 24)]
        draw.polygon(pts_top, fill=(232, 246, 250, 245))
        draw.polygon(pts_mid, fill=(210, 236, 244, 240))
        draw.polygon(pts_bot, fill=(182, 222, 236, 235))
    # Revive figure/cross center
    draw.rectangle([cx - 11, cy - 40, cx + 11, cy + 40], fill=(240, 248, 250, 255))
    draw.rectangle([cx - 32, cy - 11, cx + 32, cy + 11], fill=(240, 248, 250, 255))
    # Arrowhead on top of cross (Quick Revive motif)
    draw.polygon([(cx, cy - 56), (cx - 20, cy - 32), (cx + 20, cy - 32)], fill=(64, 212, 255, 255))

    # Main typography sized cleanly inside right enamel area (zero overlap with badge or border)
    font_big = ImageFont.truetype(FONT_SERIF_BOLD, 70)
    font_sub = ImageFont.truetype(FONT_SANS_BOLD, 25)
    area_left = cx + 100
    area_right = bx1 - 24
    tx_center = (area_left + area_right) // 2

    title = "QUICK REVIVE"
    tb = draw.textbbox((0, 0), title, font=font_big)
    tw, th = tb[2] - tb[0], tb[3] - tb[1]
    tx = tx_center - tw // 2 - tb[0]
    ty = cy - th // 2 - tb[1] - 18

    # Distress layers: shadow, outline, fill
    draw.text((tx + 4, ty + 4), title, font=font_big, fill=(10, 38, 56, 220))
    draw.text((tx, ty), title, font=font_big, fill=(18, 134, 186, 255), stroke_width=4, stroke_fill=(10, 50, 78, 255))
    draw.text((tx, ty - 1), title, font=font_big, fill=(76, 212, 246, 120))

    sub = "REVIVAL SODA  •  500 PTS"
    sb = draw.textbbox((0, 0), sub, font=font_sub)
    sw = sb[2] - sb[0]
    draw.text((tx_center - sw // 2, cy + 40), sub, font=font_sub, fill=(18, 66, 92, 235))

    # Weathered chips/scratches over enamel & text
    for _ in range(180):
        sx = rng.randint(bx0 + 4, bx1 - 4)
        sy = rng.randint(by0 + 4, by1 - 4)
        if rng.random() < 0.7:
            sr = rng.randint(1, 3)
            col = rng.choice([(82, 46, 28, 150), (54, 42, 34, 135), (212, 218, 214, 120)])
            draw.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=col)
        else:
            dx = rng.randint(-18, 18)
            dy = rng.randint(-10, 10)
            draw.line([(sx, sy), (sx + dx, sy + dy)], fill=(196, 198, 190, 95), width=1)

    # Rivets along rusted bezel
    rivet_pts = [
        (x0 + 12, y0 + 12), (W // 2, y0 + 11), (x1 - 12, y0 + 12),
        (x0 + 12, y1 - 12), (W // 2, y1 - 11), (x1 - 12, y1 - 12),
        (x0 + 11, (y0 + y1) // 2), (x1 - 11, (y0 + y1) // 2),
    ]
    for rx, ry in rivet_pts:
        draw.ellipse([rx - 7, ry - 7, rx + 7, ry + 7], fill=(52, 40, 34, 255), outline=(22, 16, 12, 240), width=1)
        draw.ellipse([rx - 4, ry - 4, rx + 1, ry + 1], fill=(122, 106, 92, 190))

    canvas.save(OUT_DIR / "perk_quick_revive.png", optimize=True)
    ah = canvas.getchannel("A").histogram()
    trans_pct = 100.0 * sum(ah[:20]) / (W * H)
    opaque_pct = 100.0 * sum(ah[235:]) / (W * H)
    print(f"  {'perk_quick_revive':20s} {W}x{H} RGBA (comp   ) | trans={trans_pct:.1f}% opaque={opaque_pct:.1f}%")
    return canvas


def build_diner_neon_composite(rusted: Image.Image, scorch: Image.Image) -> Image.Image:
    """Weathered retro 1950s apocalyptic DINER neon arrow sign composite stand-in."""
    rng = random.Random(1955)
    W, H = 1024, 512
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))

    # Arrow-shaped sign housing silhouette (pointing right)
    arrow_pts = [
        (36, 124),
        (760, 124),
        (760, 68),
        (988, 256),
        (760, 444),
        (760, 388),
        (36, 388),
    ]
    housing_mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(housing_mask).polygon(arrow_pts, fill=255)

    # Dark scorched rusted metal sign body
    metal = rusted.resize((W, H), Image.Resampling.LANCZOS)
    metal = ImageEnhance.Brightness(metal).enhance(0.42)
    metal = ImageEnhance.Contrast(metal).enhance(1.25)
    metal_rgba = metal.convert("RGBA")
    metal_rgba.putalpha(housing_mask)
    canvas = Image.alpha_composite(canvas, metal_rgba)

    # Scorch grime overlay clipped to housing
    scorch_big = scorch.resize((720, 420), Image.Resampling.LANCZOS)
    scorch_big.putalpha(scorch_big.getchannel("A").point(lambda v: int(v * 0.48)))
    st = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    st.paste(scorch_big, (80, 45), scorch_big)
    st.putalpha(ImageChops.multiply(st.getchannel("A"), housing_mask))
    canvas = Image.alpha_composite(canvas, st)

    # Inner recessed panel + glowing neon arrow rim
    inner_pts = [
        (60, 148),
        (782, 148),
        (782, 108),
        (952, 256),
        (782, 404),
        (782, 364),
        (60, 364),
    ]
    draw = ImageDraw.Draw(canvas)
    draw.polygon(arrow_pts, outline=(36, 22, 18, 255), width=8)
    draw.polygon(inner_pts, fill=(18, 12, 12, 255), outline=(66, 36, 24, 240), width=5)

    # Multi-pass neon border glow
    border_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(border_layer)
    bd.polygon(inner_pts, outline=(255, 58, 18, 255), width=10)
    glow_wide = border_layer.filter(ImageFilter.GaussianBlur(radius=18))
    glow_mid = border_layer.filter(ImageFilter.GaussianBlur(radius=7))
    glow_wide.putalpha(glow_wide.getchannel("A").point(lambda v: min(255, int(v * 1.4))))
    canvas = Image.alpha_composite(canvas, glow_wide)
    canvas = Image.alpha_composite(canvas, glow_mid)

    # Crisp glass tube border + hot core
    draw = ImageDraw.Draw(canvas)
    draw.polygon(inner_pts, outline=(255, 96, 32, 255), width=8)
    draw.polygon(inner_pts, outline=(255, 226, 152, 245), width=3)

    # Neon letters "DINER" — 'E' slightly dimmer (cracked tube authenticity)
    font = ImageFont.truetype(FONT_SANS_BOLD, 168)
    letters = "DINER"
    widths = [draw.textbbox((0, 0), ch, font=font)[2] - draw.textbbox((0, 0), ch, font=font)[0] for ch in letters]
    spacing = 22
    total_w = sum(widths) + spacing * (len(letters) - 1)
    start_x = 420 - total_w // 2
    base_y = 256

    # Unlit mounting brackets behind letters
    x_cur = start_x
    for ch, lw in zip(letters, widths):
        bb = draw.textbbox((0, 0), ch, font=font)
        ch_h = bb[3] - bb[1]
        tx = x_cur - bb[0]
        ty = base_y - ch_h // 2 - bb[1]
        draw.text((tx + 3, ty + 4), ch, font=font, fill=(10, 6, 6, 230), stroke_width=8, stroke_fill=(12, 8, 8, 220))
        x_cur += lw + spacing

    # Neon bloom passes
    neon_red = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    neon_core = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dr = ImageDraw.Draw(neon_red)
    dc = ImageDraw.Draw(neon_core)

    x_cur = start_x
    for idx, (ch, lw) in enumerate(zip(letters, widths)):
        bb = dr.textbbox((0, 0), ch, font=font)
        ch_h = bb[3] - bb[1]
        tx = x_cur - bb[0]
        ty = base_y - ch_h // 2 - bb[1]
        # Slightly dimmed/flickering 'N' for gritty BO2 abandoned diner feel
        dim = 0.52 if idx == 2 else 1.0
        dr.text(
            (tx, ty),
            ch,
            font=font,
            fill=(int(255 * dim), int(72 * dim), int(18 * dim), 255),
            stroke_width=10,
            stroke_fill=(int(255 * dim), int(42 * dim), int(10 * dim), 255),
        )
        dc.text(
            (tx, ty),
            ch,
            font=font,
            fill=(int(255 * dim), int(238 * dim), int(172 * dim), 255),
            stroke_width=2,
            stroke_fill=(int(255 * dim), int(184 * dim), int(84 * dim), 240),
        )
        x_cur += lw + spacing

    bloom_lg = neon_red.filter(ImageFilter.GaussianBlur(radius=22))
    bloom_md = neon_red.filter(ImageFilter.GaussianBlur(radius=9))
    bloom_lg.putalpha(bloom_lg.getchannel("A").point(lambda v: min(255, int(v * 1.5))))
    canvas = Image.alpha_composite(canvas, bloom_lg)
    canvas = Image.alpha_composite(canvas, bloom_md)
    canvas = Image.alpha_composite(canvas, neon_red)
    canvas = Image.alpha_composite(canvas, neon_core)

    # Subtle grime/rust flecks on metal frame corners
    draw = ImageDraw.Draw(canvas)
    for _ in range(90):
        px_x = rng.randint(40, 960)
        px_y = rng.randint(80, 430)
        if housing_mask.getpixel((px_x, px_y)) > 0:
            rr = rng.randint(1, 3)
            draw.ellipse([px_x - rr, px_y - rr, px_x + rr, px_y + rr], fill=(42, 24, 18, 90))

    canvas.save(OUT_DIR / "sign_diner_neon.png", optimize=True)
    ah = canvas.getchannel("A").histogram()
    trans_pct = 100.0 * sum(ah[:20]) / (W * H)
    opaque_pct = 100.0 * sum(ah[235:]) / (W * H)
    print(f"  {'sign_diner_neon':20s} {W}x{H} RGBA (comp   ) | trans={trans_pct:.1f}% opaque={opaque_pct:.1f}%")
    return canvas


def make_checkerboard(size: tuple[int, int], cell: int = 16) -> Image.Image:
    w, h = size
    bg = Image.new("RGB", (w, h), (72, 72, 78))
    d = ImageDraw.Draw(bg)
    for y in range(0, h, cell):
        for x in range(0, w, cell):
            if ((x // cell) + (y // cell)) % 2 == 0:
                d.rectangle([x, y, x + cell - 1, y + cell - 1], fill=(104, 104, 112))
    return bg


def build_contact_sheets(
    albedos: dict[str, Image.Image],
    fence: Image.Image,
    transparents: dict[str, Image.Image],
) -> None:
    SCRATCH_DIR.mkdir(parents=True, exist_ok=True)
    font = ImageFont.truetype(FONT_SANS_BOLD, 20)

    # 1. PBR 2x2 tiled preview sheet (7 tiles: 6 PBR + chain_link_fence)
    cell = 440
    cols, rows = 4, 2
    sheet1 = Image.new("RGB", (cols * cell, rows * cell), (22, 22, 26))
    d1 = ImageDraw.Draw(sheet1)
    items = list(albedos.items()) + [("chain_link_fence", fence)]
    for idx, (name, im) in enumerate(items):
        cx = (idx % cols) * cell
        cy = (idx // cols) * cell
        tile = im.resize((200, 200), Image.Resampling.LANCZOS)
        if tile.mode == "RGBA":
            bg = make_checkerboard((400, 400), cell=16)
            for ty in (0, 200):
                for tx in (0, 200):
                    bg.paste(tile, (tx, ty), tile)
            sheet1.paste(bg, (cx + 20, cy + 32))
        else:
            for ty in (0, 200):
                for tx in (0, 200):
                    sheet1.paste(tile, (cx + 20 + tx, cy + 32 + ty))
        # Subtle crosshair marking the tile seam
        d1.line([(cx + 220, cy + 32), (cx + 220, cy + 432)], fill=(255, 210, 60), width=1)
        d1.line([(cx + 20, cy + 232), (cx + 420, cy + 232)], fill=(255, 210, 60), width=1)
        d1.text((cx + 22, cy + 6), f"{name} (2x2)", font=font, fill=(240, 240, 240))
    sheet1.save(SCRATCH_DIR / "pbr_tiled_preview.png")

    # 2. Signage & decals checkerboard preview sheet (9 items: 3x3 grid)
    cw, ch = 540, 310
    s_cols, s_rows = 3, 3
    sheet2 = Image.new("RGB", (s_cols * cw, s_rows * ch), (28, 28, 32))
    d2 = ImageDraw.Draw(sheet2)
    for idx, (name, im) in enumerate(transparents.items()):
        cx = (idx % s_cols) * cw
        cy = (idx // s_cols) * ch
        box_w, box_h = cw - 24, ch - 44
        bg = make_checkerboard((box_w, box_h), cell=14)
        sc = min(box_w / im.width, box_h / im.height)
        nw, nh = int(im.width * sc), int(im.height * sc)
        rs = im.resize((nw, nh), Image.Resampling.LANCZOS)
        bg.paste(rs, ((box_w - nw) // 2, (box_h - nh) // 2), rs)
        sheet2.paste(bg, (cx + 12, cy + 34))
        d2.text((cx + 14, cy + 7), f"{name} ({im.width}x{im.height})", font=font, fill=(240, 240, 240))
    sheet2.save(SCRATCH_DIR / "signage_decals_preview.png")
    print(f"=== Contact sheets saved to {SCRATCH_DIR} ===")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    albedos = process_pbr_surfaces()

    print("=== Decals & Chain-Link Fence (512x512 RGBA) ===")
    blood = process_white_decal("decal_blood", RAW_INPUTS["decal_blood"], d_low=14.0, d_high=110.0)
    scorch = process_white_decal("decal_scorch", RAW_INPUTS["decal_scorch"], d_low=18.0, d_high=165.0)
    fence = process_chain_link_fence(RAW_INPUTS["chain_link_fence"])

    print("=== Signage & Machine Graphics (1024x512 RGBA) ===")
    jugg = chroma_key_sign("perk_juggernog", RAW_INPUTS["perk_juggernog"], mode="green")
    speed = chroma_key_sign("perk_speed_cola", RAW_INPUTS["perk_speed_cola"], mode="magenta")
    dtap = chroma_key_sign("perk_double_tap", RAW_INPUTS["perk_double_tap"], mode="green")
    pap = chroma_key_sign("sign_pack_a_punch", RAW_INPUTS["sign_pack_a_punch"], mode="green")
    qrev = build_quick_revive_composite(albedos["rusted_metal"], albedos["stone_bank"], scorch)
    diner = build_diner_neon_composite(albedos["rusted_metal"], scorch)

    transparents = {
        "decal_blood": blood,
        "decal_scorch": scorch,
        "chain_link_fence": fence,
        "perk_juggernog": jugg,
        "perk_speed_cola": speed,
        "perk_double_tap": dtap,
        "perk_quick_revive": qrev,
        "sign_pack_a_punch": pap,
        "sign_diner_neon": diner,
    }
    build_contact_sheets(albedos, fence, transparents)


if __name__ == "__main__":
    main()
