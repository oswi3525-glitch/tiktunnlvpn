import os
import struct
import zlib

OUT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEAL = (95, 195, 199)
DEEP = (40, 126, 137)
DARK_TEAL = (23, 98, 111)
NIGHT = (7, 22, 28)
MIST = (233, 252, 255)
GLOW = (184, 255, 240)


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


def mix(a, b, t):
    return tuple(int(a[i] * (1 - t) + b[i] * t) for i in range(3))


def arch(nx, ny, radius, bottom):
    dx = nx
    dy = ny + 0.06
    if dy <= 0:
        return dx * dx + dy * dy < radius * radius
    return abs(dx) < radius and dy < bottom


def gateway(x, y, size):
    nx = (x + 0.5) / size - 0.5
    ny = (y + 0.5) / size - 0.5
    t = min(1.0, max(0.0, ny + 0.5))
    color = mix(NIGHT, mix(NIGHT, DEEP, 0.35), t)
    if arch(nx, ny, 0.31, 0.27):
        wall = mix(TEAL, DEEP, min(1.0, max(0.0, (ny + 0.42) / 0.7)))
        color = wall
    if arch(nx, ny, 0.245, 0.235):
        tunnel = mix((22, 63, 82), (8, 43, 59), min(1.0, max(0.0, (ny + 0.4) / 0.65)))
        color = tunnel
    glow = max(0.0, 1.0 - ((nx / 0.19) ** 2 + ((ny + 0.045) / 0.16) ** 2) ** 0.5)
    if glow > 0:
        color = mix(color, GLOW, glow * glow * 0.85)
    if 0.20 < ny < 0.49 and abs(nx) < (ny - 0.20) * 0.85:
        color = mix(color, MIST, 0.72)
    if abs(nx) < 0.012 and 0.21 < ny < 0.47:
        color = mix(color, MIST, 0.9)
    if arch(nx, ny, 0.31, 0.27) and not arch(nx, ny, 0.285, 0.26):
        color = mix(color, MIST, 0.55)
    return color + (255,)


def banner(x, y, w, h):
    nx = x / w
    ny = y / h
    color = mix(MIST, (185, 239, 241), ny)
    haze = max(0.0, 1.0 - ((nx - 0.22) ** 2 + (ny - 0.5) ** 2) ** 0.5 * 2.2)
    color = mix(color, TEAL, haze * 0.35)
    dx = (nx - 0.22) / 0.16
    dy = (ny - 0.5) / 0.42
    r = (dx * dx + dy * dy) ** 0.5
    if 0.72 < r < 0.84:
        color = mix(color, DARK_TEAL, 0.9)
    if r < 0.66:
        color = mix(color, (8, 43, 59), 0.85)
    if 0.18 < ny < 0.24 and 0.40 < nx < 0.62:
        color = mix(color, DARK_TEAL, 0.85)
    if 0.30 < ny < 0.35 and 0.40 < nx < 0.80:
        color = mix(color, TEAL, 0.85)
    if 0.42 < ny < 0.47 and 0.40 < nx < 0.70:
        color = mix(color, DEEP, 0.85)
    return color + (255,)


def build():
    icon_dir = os.path.join(OUT, "TikFlow", "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(icon_dir, exist_ok=True)
    write_png(os.path.join(icon_dir, "icon_1024.png"), 1024, 1024,
              lambda x, y, w, h: gateway(x, y, w))

    external = os.path.join(OUT, "assets", "external")
    os.makedirs(external, exist_ok=True)
    write_png(os.path.join(external, "icon-512.png"), 512, 512,
              lambda x, y, w, h: gateway(x, y, w))
    write_png(os.path.join(external, "banner-1200x630.png"), 1200, 630, banner)

    inapp = os.path.join(OUT, "TikFlow", "Assets.xcassets")
    for name in ["LogoMark", "ShieldSecure", "ServerNode", "SpeedGauge", "DataChart"]:
        target = os.path.join(inapp, name + ".imageset", name + ".png")
        write_png(target, 256, 256, lambda x, y, w, h: gateway(x, y, w))

    illustration = os.path.join(inapp, "GatewayIllustration.imageset", "GatewayIllustration.png")
    os.makedirs(os.path.dirname(illustration), exist_ok=True)
    write_png(illustration, 640, 420, lambda x, y, w, h: banner(x, y, w, h))


if __name__ == "__main__":
    build()
