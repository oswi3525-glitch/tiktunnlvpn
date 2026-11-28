import os
import struct
import zlib

OUT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def write_png(path, width, height, shade):
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        for x in range(width):
            r, g, b, a = shade(x, y, width, height)
            raw.extend((r, g, b, a))

    def chunk(tag, data):
        head = struct.pack(">I", len(data)) + tag + data
        return head + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    blob = b"\x89PNG\r\n\x1a\n"
    blob += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    blob += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    blob += chunk(b"IEND", b"")
    with open(path, "wb") as handle:
        handle.write(blob)


def blend(dst, src, alpha):
    return tuple(int(dst[i] * (1 - alpha) + src[i] * alpha) for i in range(3))


def mark(x, y, size):
    bg = (10, 14, 20)
    nx = (x + 0.5) / size - 0.5
    ny = (y + 0.5) / size - 0.5
    radius = (nx * nx + ny * ny) ** 0.5
    if radius < 0.34:
        bg = blend(bg, (18, 27, 38), 1.0)
    if 0.28 < radius < 0.33:
        bg = blend(bg, (47, 129, 247), 0.95)
    bar = (47, 129, 247)
    if -0.09 < ny < 0.20 and -0.21 < nx < 0.21 and (nx < -0.16 or nx > 0.16 or -0.16 < nx < 0.16 and -0.09 < ny < -0.04):
        bg = blend(bg, bar, 1.0)
    if -0.22 < nx < -0.17 and 0.02 < ny < 0.20:
        bg = blend(bg, bar, 1.0)
    if 0.17 < nx < 0.22 and 0.02 < ny < 0.20:
        bg = blend(bg, bar, 1.0)
    if -0.16 < nx < 0.16 and -0.09 < ny < -0.04:
        bg = blend(bg, bar, 1.0)
    return bg + (255,)


def wide_banner(x, y, w, h):
    nx = x / w
    ny = y / h
    color = (10, 14, 20)
    glow = max(0.0, 1.0 - ((nx - 0.18) ** 2 + (ny - 0.5) ** 2) ** 0.5 * 2.6)
    color = blend(color, (18, 38, 66), glow * 0.8)
    minor = 0.18 + 0.06 * (nx - 0.5) ** 2
    cx = 0.18
    cy = 0.5
    dx = (nx - cx) / minor
    dy = (ny - cy) / 0.36
    r = (dx * dx + dy * dy) ** 0.5
    if 0.78 < r < 0.88:
        color = blend(color, (47, 129, 247), 0.95)
    if 0.10 < ny < 0.16 and 0.29 < nx < 0.47:
        color = blend(color, (232, 238, 245), 0.9)
    if 0.24 < ny < 0.30 and 0.29 < nx < 0.61:
        color = blend(color, (63, 185, 80), 0.85)
    return color + (255,)


def build():
    icon_dir = os.path.join(OUT, "TikFlow", "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(icon_dir, exist_ok=True)
    write_png(os.path.join(icon_dir, "icon_1024.png"), 1024, 1024,
              lambda x, y, w, h: mark(x, y, w))

    external = os.path.join(OUT, "assets", "external")
    os.makedirs(external, exist_ok=True)
    write_png(os.path.join(external, "icon-512.png"), 512, 512,
              lambda x, y, w, h: mark(x, y, w))
    write_png(os.path.join(external, "banner-1200x630.png"), 1200, 630, wide_banner)

    inapp = os.path.join(OUT, "TikFlow", "Assets.xcassets")
    for name in ["LogoMark", "ShieldSecure", "ServerNode", "SpeedGauge", "DataChart"]:
        d = os.path.join(inapp, name + ".imageset")
        os.makedirs(d, exist_ok=True)
        write_png(os.path.join(d, name + ".png"), 256, 256,
                  lambda x, y, w, h: mark(x, y, w))


if __name__ == "__main__":
    build()
