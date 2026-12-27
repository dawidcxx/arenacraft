"""Bake the two Empyrean hanging banner variants for the Wrath client."""

import math
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


def cloth(textures, work):
    # The source atlas has pale silk and gold piping at left. The two
    # pattern masks at right originally used a second set of UVs.
    atlas = work / "atlas.png"
    subprocess.run(["resources-tool", "blp-to-png", "-o", atlas, textures / "2906080.blp"], check=True)
    pixels = subprocess.check_output(["ffmpeg", "-v", "error", "-i", atlas, "-pix_fmt", "rgb24",
                                      "-f", "rawvideo", "-"])
    if len(pixels) != 512 * 512 * 3:
        raise ValueError("Unexpected cloth atlas dimensions")

    def sample(u, v):
        i = 3 * (512 * (int(v * 512) % 512) + int(u * 512))
        return pixels[i:i + 3]

    image = bytearray()
    for y in range(1024):
        t = (y + .5) / 1024
        # Point the two embroidered ends toward one another.
        center = .722 if t < .45 else .903
        height = 1 - t / .45 if t < .45 else (t - .45) / .55
        for x in range(128):
            u = (x + .5) / 128
            rgb = sample(.006 + .402 * u, t * 4)
            if .08 < u < .92:
                mask = sample(center + .19 * (u - .5), height)
                ink = min(.85, sum(mask) / 490)
                # Blue thread on pearl cloth, with a soft longitudinal fold.
                shade = .96 + .06 * math.cos(11 * u + 2 * t)
                rgb = [min(255, round(shade * (c * (1 - ink) + dye * ink)))
                       for c, dye in zip(rgb, (55, 96, 153))]
            image.extend(rgb)
    png = work / "edcloth.png"
    subprocess.run(["ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "128x1024",
                    "-i", "-", "-frames:v", "1", png], input=image, check=True)
    output = work / "edcloth.blp"
    subprocess.run(["resources-tool", "png-to-blp", "-o", output, png], check=True)
    return output.read_bytes()


def uint(data, offset):
    return struct.unpack_from("<I", data, offset)[0]


def banner(models, name, length):
    path = models / f"{name}.m2"
    skin_path = models / f"{name}00.skin"
    model = bytearray(path.read_bytes())
    skin = bytearray(skin_path.read_bytes())
    batches, start = struct.unpack_from("<II", skin, 36)
    if batches == 2 and b"edcloth.blp" in model:
        return {}
    if (batches != 4 or len(skin) != start + 96 or
            [struct.unpack_from("<H", skin, start + i * 24 + 4)[0] for i in range(4)] != [0, 1, 1, 2]):
        raise ValueError(f"{name}: unexpected banner passes")

    # Keep the metal bracket and a single opaque cloth pass. The short
    # banner already has a reverse face; the long one needs two-sided draw.
    del skin[start + 48:]
    struct.pack_into("<I", skin, 36, 2)
    material = uint(model, 116) + 4
    flags, blend = struct.unpack_from("<HH", model, material)
    if flags not in (0, 4) or blend != 2:
        raise ValueError(f"{name}: unexpected cloth material")
    struct.pack_into("<HH", model, material, flags, 0)
    texture = uint(model, 84) + 16
    filename = uint(model, texture + 12)
    end = filename + uint(model, texture + 8)
    if not model[filename:end].endswith(b"2906080.blp\0"):
        raise ValueError(f"{name}: unexpected atlas")
    struct.pack_into("<I", model, texture + 4, 0)  # clamp both axes
    model[end - 12:end] = b"edcloth.blp\0"

    # Bow the fabric away from the support, pinning the top. Use the same
    # position function across UV seams and both sides of the short cloth.
    section = uint(skin, 32) + 48
    first, count = struct.unpack_from("<HH", skin, section + 4)
    indices = struct.unpack_from(f"<{count}H", skin, uint(skin, 8) + first * 2)
    for index in set(indices):
        pos = uint(model, 64) + index * 48
        x, y, z, nx, _, _, u, _ = struct.unpack_from("<3f8x5f", model, pos)
        t = max(0, min(1, (-z - .4) / (length - .4)))
        phase = 3.2 * y + 3 * t
        wave = .85 + .31 * math.sin(8 * t) + .13 * math.sin(phase)
        dxdy = t * .416 * math.cos(phase)
        dxdz = -(wave + t * (2.48 * math.cos(8 * t) + .39 * math.cos(phase))) / (length - .4)
        scale = math.copysign(1 / math.hypot(1, dxdy, dxdz), nx)
        struct.pack_into("<f", model, pos, x + t * wave)
        struct.pack_into("<5f", model, pos + 20, scale, -dxdy * scale, -dxdz * scale,
                         (u - .0056) / .4022, t)

    # Retail bounds describe an animated pose shorter than the static mesh.
    bounds = list(struct.unpack_from("<7f", model, 160))
    bounds[2] = -length - .1
    bounds[6] = max(bounds[6], math.dist(bounds[:3], bounds[3:6]) / 2)
    for offset in (160, uint(model, 32) + 32):
        struct.pack_into("<7f", model, offset, *bounds)
    return {path: model, skin_path: skin}


def update(root):
    textures = root / "world/wmo/2373/textures"
    models = root / "world/2373"
    changes = banner(models, "ed2844695", 19.503)
    changes.update(banner(models, "ed2974128", 31.987))
    with tempfile.TemporaryDirectory() as work:
        changes[textures / "edcloth.blp"] = cloth(textures, Path(work))
    for path, data in changes.items():
        path.write_bytes(data)


if __name__ == "__main__":
    update(Path(sys.argv[1]).resolve())
