"""Repair the original Empyrean static M2 export before building patch-R."""

import argparse
import struct
from pathlib import Path


def remove_batch(path, sections, geometry, target):
    skin = bytearray(path.read_bytes())
    total, section_start, count, start = struct.unpack_from("<4I", skin, 28)
    if total != sections or struct.unpack_from("<4H", skin, section_start + 48 * target + 4) != geometry:
        raise ValueError(f"{path}: unexpected effect geometry")
    batches = [skin[start + i * 24:start + (i + 1) * 24] for i in range(count)]
    indices = [struct.unpack_from("<H", batch, 4)[0] for batch in batches]
    if sorted(indices) == [i for i in range(sections) if i != target]:
        return None
    if sorted(indices) != list(range(sections)) or start + count * 24 != len(skin):
        raise ValueError(f"{path}: unexpected effect batches")
    del batches[indices.index(target)]
    skin[start:] = b"".join(batches)
    struct.pack_into("<I", skin, 36, len(batches))
    return skin


def repair(path):
    model = bytearray(path.read_bytes())
    skin = path.with_name(path.stem + "00.skin").read_bytes()
    if model[:8] != struct.pack("<4sI", b"MD20", 264) or skin[:4] != b"SKIN":
        raise ValueError(f"{path}: expected Wrath M2 and SKIN")

    sequences, = struct.unpack_from("<I", model, 28)
    weights, tracks = struct.unpack_from("<II", model, 88)
    count, lookup = struct.unpack_from("<II", model, 144)
    batches, start = struct.unpack_from("<II", skin, 36)
    if sequences != 1 or count != 1 or not batches:
        raise ValueError(f"{path}: unexpected static model layout")
    for i in range(batches):
        batch = struct.unpack_from("<12H", skin, start + 24 * i)
        if batch[7] != 1 or batch[10] != 0:
            raise ValueError(f"{path}: unexpected texture count or weight combo")

    index, = struct.unpack_from("<H", model, lookup)
    # Avoid washing out the baked crown highlights with stacked additive layers.
    opacity = {"ed3256418": 8192, "ed2839465": 16384}.get(path.stem, 32767)
    if weights == 1 and index == 0:
        if opacity != 32767:
            interp, global_seq, times, _, values, table = struct.unpack_from("<HhIIII", model, tracks)
            keys, value = struct.unpack_from("<II", model, table)
            if (interp, global_seq, times, values, keys) != (0, -1, 1, 1, 1):
                raise ValueError(f"{path}: expected constant opacity")
            if struct.unpack_from("<h", model, value)[0] != opacity:
                struct.pack_into("<h", model, value, opacity)
                return model
        return None
    if (weights, tracks, index) != (0, 0, 0xFFFF):
        raise ValueError(f"{path}: unexpected opacity data")

    def append(fmt, *values):
        model.extend(bytes(-len(model) % 16))
        offset = len(model)
        model.extend(struct.pack("<" + fmt, *values))
        return offset

    # One embedded stand sequence, one constant key at t=0. M2Track uses
    # nested arrays with absolute file offsets for both times and values.
    times = append("II", 1, append("I", 0))
    values = append("II", 1, append("h", opacity))
    track = append("HhIIII", 0, -1, 1, times, 1, values)
    struct.pack_into("<II", model, 88, 1, track)
    struct.pack_into("<H", model, lookup, 0)
    return model


def separate_bell_glow(model, skin):
    # Section 0 was baked into the WMO. Section 1 still follows exactly
    # the same faces, but is drawn separately with additive blending.
    sections, start = struct.unpack_from("<II", skin, 28)
    if sections != 2 or struct.unpack_from("<4H", skin, start + 52) != (1002, 234, 4812, 1176):
        raise ValueError("Unexpected bell glow geometry")
    vertices, = struct.unpack_from("<I", model, 64)
    lookup, = struct.unpack_from("<I", skin, 8)
    indices = struct.unpack_from("<1236H", skin, lookup)
    offsets = [vertices + 48 * i for i in indices]
    surface = {bytes(model[pos:pos + 12]) for pos in offsets[:1002]}
    glow = offsets[1002:]
    if len(set(glow)) != len(glow) or set(glow).intersection(offsets[:1002]):
        raise ValueError("Expected independent bell glow vertices")
    matches = sum(bytes(model[pos:pos + 12]) in surface for pos in glow)
    if not matches:
        return False
    if matches != len(glow):
        raise ValueError("Partially offset bell glow")
    # About 0.06 yards at the placed scale. Inner wall normals point into
    # the cavity, while the clapper normals point away from the clapper.
    for pos in glow:
        x, y, z, nx, ny, nz = struct.unpack_from("<3f8x3f", model, pos)
        struct.pack_into("<3f", model, pos, x + .045 * nx, y + .045 * ny, z + .045 * nz)
    floor = min(struct.unpack_from("<f", model, pos + 8)[0] for pos in offsets)
    struct.pack_into("<f", model, 168, floor)
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, help="asset root, e.g. resources")
    parser.add_argument("--check", action="store_true", help="fail without writing if repairs are needed")
    args = parser.parse_args()
    paths = sorted((args.root / "world/2373").glob("ed*.m2"))
    if not paths:
        parser.error("no Empyrean models found")
    changes = {p: data for p in paths if (data := repair(p)) is not None}
    bell = args.root / "world/2373/ed2839465.m2"
    if bell.exists():
        model = changes.get(bell) or bytearray(bell.read_bytes())
        if separate_bell_glow(model, bell.with_name("ed283946500.skin").read_bytes()):
            changes[bell] = model
    for name, sections, geometry, target in [
        ("ed325641800.skin", 6, (0, 24, 0, 36), 0),      # box under the bell
        ("ed283946500.skin", 2, (0, 1002, 0, 4812), 0),  # duplicate baked bell
        ("ed299477100.skin", 2, (378, 4, 1500, 6), 1),   # static additive crystal flare
    ]:
        path = args.root / "world/2373" / name
        if path.exists() and (skin := remove_batch(path, sections, geometry, target)) is not None:
            changes[path] = skin
    if args.check and changes:
        parser.error(f"{len(changes)} asset files need repair")
    for path, data in changes.items():
        path.write_bytes(data)
    print(f"Checked {len(paths)} models; repaired {len(changes)} files.")


if __name__ == "__main__":
    main()
