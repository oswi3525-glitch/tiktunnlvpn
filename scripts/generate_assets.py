import os
import struct
import zlib

OUT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NIGHT = (5, 16, 22)
DEEP = (8, 43, 59)
TEAL = (95, 195, 199)
MINT = (184, 255, 240)
ICE = (233, 252, 255)
SHADOW = (22, 63, 82)


def write_png(path, width, height, shade, scale=1):
    rw, rh = width * scale, height * scale
    pixels = []
    for y in range(rh):
        row = bytearray()
        for x in range(rw):
            r, g, b, a = shade(x, y, rw, rh)
            row.extend((r, g, b, a))
        pixels.append(row)
    raw = bytearray()
    if scale == 1:
        for row in pixels:
            raw.append(0)
            raw.extend(row)
    else:
        for y in range(height):
            raw.append(0)
            for x in range(width):
                acc = [0, 0, 0, 0]
                for dy in range(scale):
                    src = pixels[y * scale + dy]
                    for dx in range(scale):
                        p = (x * scale + dx) * 4
                        for i in range(4):
                            acc[i] += src[p + i]
                n = scale * scale
                raw.extend(int(v / n) for v in acc)

    def chunk(tag, data):
        head = struct.pack(">I", len(data)) + tag + data
        return head + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    blob = b"\x89PNG\r\n\x1a\n"
    blob += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    blob += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    blob += chunk(b"IEND", b"")
    with open(path, "wb") as handle:
        handle.write(blob)


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(int(a[i] * (1 - t) + b[i] * t) for i in range(3))


def smooth(edge0, edge1, x):
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3 - 2 * t)


def gateway(x, y, size):
    nx = (x + 0.5) / size - 0.5
    ny = (y + 0.5) / size - 0.5
    r = (nx * nx + ny * ny) ** 0.5

    color = mix(NIGHT, DEEP, smooth(0.5, 0.0, r))
    color = mix(color, (18, 52, 64), smooth(0.46, 0.30, r) * 0.5)

    ring = abs(r - 0.425)
    if ring < 0.012:
        color = mix(color, TEAL, smooth(0.012, 0.0, ring) * 0.75)

    # Outer arch: half circle above y=-0.05 plus straight walls
    dy = ny + 0.05
    outer = (dx := nx, dy := dy)
    outer_r = (nx * nx + dy * dy) ** 0.5
    in_outer_arc = dy <= 0 and outer_r < 0.315
    in_outer_wall = dy > 0 and abs(nx) < 0.315 and ny < 0.27
    if in_outer_arc or in_outer_wall:
        shade_t = smooth(-0.34, 0.25, ny)
        color = mix(ICE, TEAL, shade_t)
        color = mix(color, DEEP, shade_t * 0.55)

    inner_r = (nx * nx + dy * dy) ** 0.5
    in_inner_arc = dy <= 0 and inner_r < 0.245
    in_inner_wall = dy > 0 and abs(nx) < 0.245 and ny < 0.235
    if in_inner_arc or in_inner_wall:
        color = mix(SHADOW, (8, 32, 44), smooth(-0.28, 0.24, ny))

    # Portal glow
    glow = max(0.0, 1.0 - ((nx / 0.20) ** 2 + ((ny + 0.04) / 0.17) ** 2) ** 0.5)
    color = mix(color, MINT, glow * glow * 0.9)

    # Monogram T inside the portal
    bar = abs(ny + 0.075) < 0.018 and abs(nx) < 0.115
    stem = abs(nx) < 0.018 and -0.075 < ny < 0.155
    if bar or stem:
        color = mix(color, ICE, 0.96)

    # Road perspective
    if ny > 0.20:
        w = 0.06 + (ny - 0.20) * 0.85
        if abs(nx) < w:
            color = mix(color, TEAL, 0.35)
            if abs(nx) < 0.008 and int((ny - 0.20) * 26) % 2 == 0:
                color = mix(color, ICE, 0.85)

    return color + (255,)


def banner(x, y, w, h):
    nx = x / w
    ny = y / h
    color = mix(ICE, (185, 239, 241), ny)
    glow = max(0.0, 1.0 - ((nx - 0.22) ** 2 + (ny - 0.5) ** 2) ** 0.5 * 2.2)
    color = mix(color, TEAL, glow * 0.3)
    dx = (nx - 0.22) / 0.16
    dy = (ny - 0.5) / 0.42
    r = (dx * dx + dy * dy) ** 0.5
    if 0.72 < r < 0.84:
        color = mix(color, DEEP, 0.9)
    if r < 0.66:
        color = mix(color, (8, 43, 59), 0.88)
    if 0.18 < ny < 0.24 and 0.40 < nx < 0.62:
        color = mix(color, ICE, 0.95)
    if 0.27 < ny < 0.32 and 0.40 < nx < 0.82:
        color = mix(color, TEAL, 0.9)
    if 0.36 < ny < 0.41 and 0.40 < nx < 0.70:
        color = mix(color, MINT, 0.8)
    return color + (255,)


def build():
    icon_dir = os.path.join(OUT, "TikFlow", "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(icon_dir, exist_ok=True)
    write_png(os.path.join(icon_dir, "icon_1024.png"), 1024, 1024,
              lambda x, y, w, h: gateway(x, y, w), scale=2)

    external = os.path.join(OUT, "assets", "external")
    os.makedirs(external, exist_ok=True)
    write_png(os.path.join(external, "icon-512.png"), 512, 512,
              lambda x, y, w, h: gateway(x, y, w), scale=2)
    write_png(os.path.join(external, "banner-1200x630.png"), 1200, 630, banner, scale=1)

    inapp = os.path.join(OUT, "TikFlow", "Assets.xcassets")
    for name in ["LogoMark", "ShieldSecure", "ServerNode", "SpeedGauge", "DataChart"]:
        write_png(os.path.join(inapp, name + ".imageset", name + ".png"), 256, 256,
                  lambda x, y, w, h: gateway(x, y, w), scale=2)
    write_png(os.path.join(inapp, "GatewayIllustration.imageset", "GatewayIllustration.png"),
              640, 420, banner, scale=1)


if __name__ == "__main__":
    build()
