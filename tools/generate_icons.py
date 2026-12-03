from pathlib import Path
import math
import struct
import zlib


def png_chunk(kind: bytes, data: bytes) -> bytes:
    return (
        struct.pack(">I", len(data))
        + kind
        + data
        + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    )


def save_rgba_png(path: Path, width: int, height: int, sample_fn) -> None:
    """Render sample_fn(x, y) -> (r, g, b, a) with 4x4 supersampling."""
    sub = 4
    rows = []
    for py in range(height):
        row = bytearray((0,))
        for px in range(width):
            r_acc = g_acc = b_acc = a_acc = 0.0
            for sy in range(sub):
                for sx in range(sub):
                    fx = px + (sx + 0.5) / sub
                    fy = py + (sy + 0.5) / sub
                    r, g, b, a = sample_fn(fx, fy)
                    if a > 0.0:
                        r_acc += r * a
                        g_acc += g * a
                        b_acc += b * a
                        a_acc += a
            n = sub * sub
            a_avg = a_acc / n
            if a_avg > 0.001:
                r_out = int(min(255, max(0, round(r_acc / a_acc))))
                g_out = int(min(255, max(0, round(g_acc / a_acc))))
                b_out = int(min(255, max(0, round(b_acc / a_acc))))
                a_out = int(min(255, max(0, round(a_avg * 255))))
            else:
                r_out = g_out = b_out = a_out = 0
            row.extend((r_out, g_out, b_out, a_out))
        rows.append(row)

    image = (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
        + png_chunk(b"IDAT", zlib.compress(b"".join(rows), level=9))
        + png_chunk(b"IEND", b"")
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(image)


def sd_segment(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    denom = bax * bax + bay * bay
    h = 0.0 if denom == 0.0 else max(0.0, min(1.0, (pax * bax + pay * bay) / denom))
    dx, dy = pax - bax * h, pay - bay * h
    return math.hypot(dx, dy)


def sd_circle(px: float, py: float, cx: float, cy: float, r: float) -> float:
    return math.hypot(px - cx, py - cy) - r


def sd_capsule_ring(
    px: float, py: float, cx: float, cy: float, half_len: float, r: float, angle_deg: float
) -> float:
    rad = math.radians(angle_deg)
    dx = math.cos(rad) * half_len
    dy = math.sin(rad) * half_len
    return abs(sd_segment(px, py, cx - dx, cy - dy, cx + dx, cy + dy) - r)


def cov(dist: float, aa: float = 0.75) -> float:
    return max(0.0, min(1.0, 0.5 - dist / aa))


def blend_layer(base_rgba, top_rgb, alpha: float):
    if alpha <= 0.0:
        return base_rgba
    br, bg, bb, ba = base_rgba
    tr, tg, tb = top_rgb
    out_a = alpha + ba * (1.0 - alpha)
    if out_a <= 1e-6:
        return (0.0, 0.0, 0.0, 0.0)
    out_r = (tr * alpha + br * ba * (1.0 - alpha)) / out_a
    out_g = (tg * alpha + bg * ba * (1.0 - alpha)) / out_a
    out_b = (tb * alpha + bb * ba * (1.0 - alpha)) / out_a
    return (out_r, out_g, out_b, out_a)


def tri_logo_sample(x: float, y: float, w: float, h: float, bg_black: bool = False):
    """Interlocking rounded chain-links logo inspired by Garmin FR265 Triathlon."""
    nx = (x - w * 0.5) / (w * 0.5)
    ny = (y - h * 0.5) / (h * 0.5)
    # 3 interlocking chain links arranged cleanly like Garmin's multisport emblem
    links = [
        (-0.34, 0.08, 0.21, 0.28, -32.0, (0, 175, 255)),   # Swim cyan-blue
        (0.0, -0.12, 0.21, 0.28, 0.0, (0, 220, 95)),       # Bike green
        (0.34, 0.08, 0.21, 0.28, 32.0, (255, 70, 45)),     # Run red-orange
    ]
    rgba = (0.0, 0.0, 0.0, 1.0 if bg_black else 0.0)
    thick = 0.11
    gap = 0.165
    for idx, (cx, cy, hl, r, ang, col) in enumerate(links):
        d = sd_capsule_ring(nx, ny, cx, cy, hl, r, ang)
        a_gap = cov((d - gap) * (w * 0.5))
        if idx > 0 and a_gap > 0.0:
            if bg_black:
                rgba = blend_layer(rgba, (0, 0, 0), a_gap)
            else:
                br, bg, bb, ba = rgba
                rgba = (br, bg, bb, ba * (1.0 - a_gap))
        a_col = cov((d - thick) * (w * 0.5))
        rgba = blend_layer(rgba, col, a_col)
    return rgba


def swim_icon_sample(x: float, y: float):
    # 36x36 canvas
    col = (0, 175, 255)
    rgba = (0.0, 0.0, 0.0, 0.0)
    # Smooth waves at bottom
    for wy in (25.5, 30.5):
        wave_y = wy + 1.8 * math.sin((x - 4.0) * 0.42)
        d = abs(y - wave_y) - 1.35
        if 4.0 <= x <= 32.0:
            rgba = blend_layer(rgba, col, cov(d))
    # Swimmer head
    rgba = blend_layer(rgba, col, cov(sd_circle(x, y, 25.5, 13.5, 3.2)))
    # Torso & shoulder
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 8.0, 20.5, 20.5, 15.0) - 2.3))
    # Raised stroke arm
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 16.5, 16.5, 21.0, 9.0) - 1.7))
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 21.0, 9.0, 27.5, 10.2) - 1.5))
    return rgba


def bike_icon_sample(x: float, y: float):
    # 36x36 canvas - crisp road bike + cyclist silhouette in green
    col = (0, 221, 90)
    rgba = (0.0, 0.0, 0.0, 0.0)
    # Wheels
    for wx in (9.5, 26.5):
        d = abs(sd_circle(x, y, wx, 24.5, 5.8)) - 1.65
        rgba = blend_layer(rgba, col, cov(d))
        rgba = blend_layer(rgba, col, cov(sd_circle(x, y, wx, 24.5, 1.6)))
    # Frame
    segs = [
        (9.5, 24.5, 16.5, 24.5, 1.6),
        (9.5, 24.5, 14.5, 16.5, 1.6),
        (16.5, 24.5, 23.0, 16.5, 1.6),
        (14.5, 16.5, 23.0, 16.5, 1.6),
        (26.5, 24.5, 22.0, 14.5, 1.6),
        (21.5, 14.5, 25.0, 14.5, 1.6),  # handlebars
        # Cyclist torso + arms + helmet
        (13.5, 14.5, 19.5, 9.5, 2.0),
        (19.5, 9.5, 24.2, 14.2, 1.8),
        (13.5, 14.5, 16.8, 20.5, 2.0),
    ]
    for ax, ay, bx, by, t in segs:
        rgba = blend_layer(rgba, col, cov(sd_segment(x, y, ax, ay, bx, by) - t))
    # Helmet/head
    rgba = blend_layer(rgba, col, cov(sd_circle(x, y, 22.5, 7.2, 3.0)))
    return rgba


def run_icon_sample(x: float, y: float):
    # 36x36 canvas - dynamic runner silhouette in red-orange
    col = (255, 72, 42)
    rgba = (0.0, 0.0, 0.0, 0.0)
    # Head
    rgba = blend_layer(rgba, col, cov(sd_circle(x, y, 21.5, 7.2, 3.4)))
    # Torso (forward lean)
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 19.8, 11.2, 16.2, 20.0) - 2.8))
    # Front arm & back arm
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 19.2, 13.0, 25.0, 15.2) - 1.8))
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 25.0, 15.2, 27.5, 11.8) - 1.6))
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 18.8, 13.0, 12.8, 13.8) - 1.8))
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 12.8, 13.8, 10.5, 18.0) - 1.6))
    # Striding legs
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 16.2, 20.0, 22.8, 24.5) - 2.2))
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 22.8, 24.5, 21.2, 31.0) - 2.0))
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 16.2, 20.0, 11.5, 25.8) - 2.2))
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 11.5, 25.8, 7.2, 27.2) - 1.8))
    return rgba


def transition_icon_sample(x: float, y: float):
    col = (255, 187, 0)
    rgba = (0.0, 0.0, 0.0, 0.0)
    segs = [
        (8.0, 13.5, 27.0, 13.5, 2.3),
        (22.5, 9.0, 27.5, 13.5, 2.3),
        (22.5, 18.0, 27.5, 13.5, 2.3),
        (9.0, 22.5, 28.0, 22.5, 2.3),
        (8.5, 22.5, 13.5, 18.0, 2.3),
        (8.5, 22.5, 13.5, 27.0, 2.3),
    ]
    for ax, ay, bx, by, t in segs:
        rgba = blend_layer(rgba, col, cov(sd_segment(x, y, ax, ay, bx, by) - t))
    return rgba


def sd_triangle(px: float, py: float, ax: float, ay: float, bx: float, by: float, cx: float, cy: float) -> float:
    def edge(x0, y0, x1, y1):
        ex, ey = x1 - x0, y1 - y0
        vx, vy = px - x0, py - y0
        t = max(0.0, min(1.0, (vx * ex + vy * ey) / (ex * ex + ey * ey)))
        return math.hypot(vx - ex * t, vy - ey * t), ex * vy - ey * vx
    d0, s0 = edge(ax, ay, bx, by)
    d1, s1 = edge(bx, by, cx, cy)
    d2, s2 = edge(cx, cy, ax, ay)
    d = min(d0, d1, d2)
    inside = (s0 >= 0 and s1 >= 0 and s2 >= 0) or (s0 <= 0 and s1 <= 0 and s2 <= 0)
    return -d if inside else d


def hydrate_icon_sample(x: float, y: float):
    # Sharp teardrop water droplet in cyan
    col = (0, 185, 255)
    rgba = (0.0, 0.0, 0.0, 0.0)
    d_body = sd_circle(x, y, 18.0, 22.0, 8.6)
    d_cone = sd_triangle(x, y, 18.0, 5.5, 9.6, 20.5, 26.4, 20.5)
    d = min(d_body, d_cone)
    rgba = blend_layer(rgba, col, cov(d))
    # Subtle shine highlight
    d_shine = abs(sd_circle(x, y, 18.0, 22.0, 5.3)) - 0.9
    if x < 17.0 and y > 19.0:
        rgba = blend_layer(rgba, (185, 242, 255), cov(d_shine))
    return rgba


def gel_icon_sample(x: float, y: float):
    # Crisp angular lightning bolt in amber-gold
    col = (255, 175, 0)
    rgba = (0.0, 0.0, 0.0, 0.0)
    d1 = sd_triangle(x, y, 21.5, 5.0, 10.5, 19.5, 19.5, 19.5)
    d2 = sd_triangle(x, y, 14.5, 31.0, 25.5, 16.5, 16.5, 16.5)
    d = min(d1, d2)
    rgba = blend_layer(rgba, col, cov(d))
    return rgba


def settings_icon_sample(x: float, y: float):
    col = (0, 180, 235)
    rgba = (0.0, 0.0, 0.0, 0.0)
    d_ring = abs(sd_circle(x, y, 18.0, 18.0, 7.2)) - 2.8
    rgba = blend_layer(rgba, col, cov(d_ring))
    for i in range(8):
        ang = math.radians(i * 45.0)
        ax, ay = 18.0 + math.cos(ang) * 7.8, 18.0 + math.sin(ang) * 7.8
        bx, by = 18.0 + math.cos(ang) * 12.2, 18.0 + math.sin(ang) * 12.2
        rgba = blend_layer(rgba, col, cov(sd_segment(x, y, ax, ay, bx, by) - 2.3))
    return rgba


def save_icon_sample(x: float, y: float):
    col = (0, 221, 90)
    rgba = (0.0, 0.0, 0.0, 0.0)
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 8.5, 18.5, 15.0, 25.5) - 3.0))
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 15.0, 25.5, 27.5, 11.0) - 3.0))
    return rgba


def discard_icon_sample(x: float, y: float):
    col = (255, 72, 42)
    rgba = (0.0, 0.0, 0.0, 0.0)
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 10.0, 10.0, 26.0, 26.0) - 3.0))
    rgba = blend_layer(rgba, col, cov(sd_segment(x, y, 10.0, 26.0, 26.0, 10.0) - 3.0))
    return rgba


def main() -> None:
    out_dir = Path(__file__).resolve().parents[1] / "resources/drawables"
    save_rgba_png(out_dir / "tri_logo.png", 52, 40, lambda x, y: tri_logo_sample(x, y, 52.0, 40.0, False))
    # Keep the user-provided swim, bike, and run PNGs intact.
    save_rgba_png(out_dir / "icon_transition.png", 36, 36, transition_icon_sample)
    save_rgba_png(out_dir / "icon_hydrate.png", 36, 36, hydrate_icon_sample)
    save_rgba_png(out_dir / "icon_gel.png", 36, 36, gel_icon_sample)
    save_rgba_png(out_dir / "icon_settings.png", 36, 36, settings_icon_sample)
    save_rgba_png(out_dir / "icon_save.png", 36, 36, save_icon_sample)
    save_rgba_png(out_dir / "icon_discard.png", 36, 36, discard_icon_sample)
    print(f"Generated supporting icons in {out_dir}")


if __name__ == "__main__":
    main()
