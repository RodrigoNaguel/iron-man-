from pathlib import Path
import math
import zlib

from generate_icons import blend_layer, save_rgba_png


def read_rgba_png(path: Path):
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path} is not a PNG image")

    position = 8
    compressed = []
    while position < len(data):
        length = int.from_bytes(data[position:position + 4], "big")
        kind = data[position + 4:position + 8]
        chunk = data[position + 8:position + 8 + length]
        position += length + 12

        if kind == b"IHDR":
            width = int.from_bytes(chunk[0:4], "big")
            height = int.from_bytes(chunk[4:8], "big")
            depth, color_type, _, _, interlace = chunk[8:13]
            if (depth, color_type, interlace) != (8, 6, 0):
                raise ValueError(f"{path} must be a non-interlaced 8-bit RGBA PNG")
        elif kind == b"IDAT":
            compressed.append(chunk)
        elif kind == b"IEND":
            break

    raw = zlib.decompress(b"".join(compressed))
    stride = width * 4
    rows = []
    previous = bytearray(stride)
    offset = 0

    for _ in range(height):
        filter_type = raw[offset]
        offset += 1
        row = bytearray(raw[offset:offset + stride])
        offset += stride

        for index in range(stride):
            left = row[index - 4] if index >= 4 else 0
            above = previous[index]
            upper_left = previous[index - 4] if index >= 4 else 0

            if filter_type == 1:
                row[index] = (row[index] + left) & 255
            elif filter_type == 2:
                row[index] = (row[index] + above) & 255
            elif filter_type == 3:
                row[index] = (row[index] + ((left + above) // 2)) & 255
            elif filter_type == 4:
                estimate = left + above - upper_left
                distances = (
                    abs(estimate - left),
                    abs(estimate - above),
                    abs(estimate - upper_left),
                )
                predictor = (
                    left if distances[0] <= distances[1] and distances[0] <= distances[2]
                    else above if distances[1] <= distances[2]
                    else upper_left
                )
                row[index] = (row[index] + predictor) & 255
            elif filter_type != 0:
                raise ValueError(f"Unsupported PNG filter {filter_type} in {path}")

        rows.append(row)
        previous = row

    return width, height, rows


def icon_bounds(width: int, height: int, rows):
    xs = []
    ys = []
    for y, row in enumerate(rows):
        for x in range(width):
            offset = x * 4
            red, green, blue, alpha = row[offset:offset + 4]
            if alpha > 0 and max(red, green, blue) > 24:
                xs.append(x)
                ys.append(y)
    if not xs:
        raise ValueError("An icon image contains no visible foreground")
    return min(xs), min(ys), max(xs) + 1, max(ys) + 1


def sample_icon_alpha(rows, width: int, height: int, x: float, y: float, color):
    x = max(0.0, min(width - 1.0, x))
    y = max(0.0, min(height - 1.0, y))
    x0, y0 = int(x), int(y)
    x1, y1 = min(width - 1, x0 + 1), min(height - 1, y0 + 1)
    fx, fy = x - x0, y - y0
    channel = color.index(max(color))

    def coverage(px: int, py: int) -> float:
        pixel = rows[py]
        offset = px * 4
        value = pixel[offset + channel]
        alpha = pixel[offset + 3] / 255.0
        return max(0.0, min(1.0, value / float(color[channel]))) * alpha

    top = coverage(x0, y0) * (1.0 - fx) + coverage(x1, y0) * fx
    bottom = coverage(x0, y1) * (1.0 - fx) + coverage(x1, y1) * fx
    return top * (1.0 - fy) + bottom * fy


def launcher_icon_sample(x: float, y: float, badges):
    rgba = (0.0, 0.0, 0.0, 1.0)
    for cx, cy, color, image in badges:
        width, height, rows, bounds = image
        left, top, right, bottom = bounds
        source_width, source_height = right - left, bottom - top
        max_size = 17.0
        scale = min(max_size / source_width, max_size / source_height)
        icon_width, icon_height = source_width * scale, source_height * scale
        icon_left, icon_top = cx - icon_width / 2.0, cy - icon_height / 2.0

        if icon_left <= x < icon_left + icon_width and icon_top <= y < icon_top + icon_height:
            source_x = left + ((x - icon_left) / icon_width) * (source_width - 1)
            source_y = top + ((y - icon_top) / icon_height) * (source_height - 1)
            alpha = sample_icon_alpha(rows, width, height, source_x, source_y, color)
            rgba = blend_layer(rgba, color, alpha)

        ring_distance = abs(math.hypot(x - cx, y - cy) - 11.5) - 1.4
        ring_alpha = max(0.0, min(1.0, 0.5 - ring_distance / 0.75))
        rgba = blend_layer(rgba, color, ring_alpha)

    return rgba


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    definitions = [
        ("swim.png", (25, 144, 252), 27.0, 14.5),
        ("bike.png", (47, 212, 83), 14.5, 37.5),
        ("run.png", (254, 115, 16), 39.5, 37.5),
    ]
    badges = []
    for filename, color, cx, cy in definitions:
        path = root / "tools/launcher_assets" / filename
        width, height, rows = read_rgba_png(path)
        badges.append((cx, cy, color, (width, height, rows, icon_bounds(width, height, rows))))

    output = root / "resources/drawables/launcher_icon.png"
    save_rgba_png(output, 54, 54, lambda x, y: launcher_icon_sample(x, y, badges))
    print(f"Created {output}")
if __name__ == "__main__":
    main()
