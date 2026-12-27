"""Restore landing planters and keep only the baked, lit perimeter bowls visible."""

import hashlib
import math
import struct
import sys
from pathlib import Path


PLACEMENT = struct.Struct("<II6f2H")
OLD_VINES = {30036285, 30036290, 30036304, 30036330, 30036331, 30036332,
             30036334, 30036335, 30036336, 30036340, 30036341}


def uint(data, offset):
    return struct.unpack_from("<I", data, offset)[0]


def adjust(data, offset, delta):
    struct.pack_into("<I", data, offset, uint(data, offset) + delta)


def decorate(tile):
    if b"edplanter.m2" in tile:
        return tile
    if hashlib.sha256(tile).hexdigest() != "c927c7b16e42914f9a76c3605b76a89417ad491592258dbae7b6f25a6f07ea41":
        raise ValueError("Unexpected Empyrean center tile; check placement IDs and chunk layout")

    # Slot 9 was used exclusively by the removed 30036331 vine. Keep all
    # other model indices and string offsets intact.
    header = 20
    index = header + uint(tile, header + 4) + 8
    mddf = header + uint(tile, header + 28)
    start = mddf + 8
    end = start + uint(tile, mddf + 4)
    rows = list(PLACEMENT.iter_unpack(tile[start:end]))
    template = {r[1]: r for r in rows if 30036242 <= r[1] <= 30036247}
    vase = template[30036244]
    slots = [i for i, row in enumerate(rows) if row[1] in OLD_VINES]
    slots.extend(range(len(rows), len(rows) + 24 - len(slots)))
    rows.extend([None] * (len(slots) - len(OLD_VINES)))
    additions = {}
    # Flat cap centers in 3556604 local space, rotated 315 degrees in MODF.
    # The vase foot extends 0.045 yards below its origin.
    for group, (x, y) in enumerate((x, y) for x in (-60, 60) for y in (-14.416, 13.812)):
        east = 16336.9609375 + (y - x) / math.sqrt(2)
        south = 18316.71875 + (y + x) / math.sqrt(2)
        for j, row in enumerate(template.values()):
            number = 6 * group + j
            slot = slots[number]
            a = east + row[2] - vase[2]
            b = south + row[4] - vase[4]
            height = 7253.72 + row[3] - vase[3]
            rows[slot] = (9 if row == vase else row[0], 237300000 + number, a, height, b, *row[5:])
            cell = (int(a * 0.03) - 480, int(b * 0.03) - 544)
            additions.setdefault(cell, []).append(slot)

    data = bytearray(tile[:start].replace(b"ed3059915.m2", b"edplanter.m2"))
    data.extend(b"".join(PLACEMENT.pack(*row) for row in rows))
    growth = len(data) - end
    adjust(data, mddf + 4, growth)
    adjust(data, header + 32, growth)  # MODF
    data.extend(tile[end:uint(tile, index)])
    for i in range(256):
        entry = index + 16 * i
        offset, size = struct.unpack_from("<II", tile, entry)
        cell = bytearray(tile[offset:offset + size])
        key = struct.unpack_from("<II", cell, 12)
        count = uint(cell, 8 + 16)
        refs = 8 + uint(cell, 8 + 32)
        old = struct.unpack_from(f"<{count}I", cell, refs)
        new = [r for r in old if r not in slots] + additions.pop(key, [])
        # MCRF stores doodad references before the unchanged WMO references.
        cell[refs:refs + 4 * count] = struct.pack(f"<{len(new)}I", *new)
        delta = len(cell) - size
        adjust(cell, 4, delta)
        adjust(cell, 8 + 16, len(new) - count)
        adjust(cell, refs - 4, delta)
        for field in (36, 88):  # MCAL, MCSE
            adjust(cell, 8 + field, delta)
        struct.pack_into("<II", data, entry, len(data), len(cell))
        data.extend(cell)
    if additions:
        raise ValueError("Planter outside center tile")
    return data


def fix_bowls(tile, models):
    # The planter pass freed slot 14. Only the eight main-deck bowls are
    # duplicated in the lit WMO; the four upper bowls still need their M2.
    tile = bytearray(tile.replace(b"ed3059916.m2", b"edbowlcol.m2"))
    names = 28 + uint(tile, 20 + 12)
    if tile[names:].split(b"\0", 15)[14] != b"world\\2373\\edbowlcol.m2":
        raise ValueError("Unexpected bowl model slot")
    mddf = 20 + uint(tile, 20 + 28)
    baked = {29884045, 29884046, 29884047, 29884051, 29884053, 29884060, 29884074, 29884075}
    for pos in range(mddf + 8, mddf + 8 + uint(tile, mddf + 4), PLACEMENT.size):
        model, uid = struct.unpack_from("<II", tile, pos)
        if uid in baked and model in (4, 14):
            struct.pack_into("<I", tile, pos, 14)
            baked.remove(uid)
        elif model == 14:
            raise ValueError("Unexpected use of bowl model slot")
    if baked:
        raise ValueError("Missing perimeter bowls")

    # Keep the M2 collision mesh and a valid Wrath draw batch. Collapse
    # only the duplicate surface to zero-area triangles in the render skin.
    skin = bytearray((models / "ed299477100.skin").read_bytes())
    section, batches, batch = struct.unpack_from("<3I", skin, 32)
    if (batches != 1 or struct.unpack_from("<H", skin, batch + 4)[0] != 0
            or struct.unpack_from("<4H", skin, section + 4) != (0, 378, 0, 1500)):
        raise ValueError("Run empyrean_opacity.py before the bowl pass")
    indices = uint(skin, 16)
    skin[indices:indices + 3000] = bytes(3000)
    (models / "edbowlcol.m2").write_bytes((models / "ed2994771.m2").read_bytes())
    (models / "edbowlcol00.skin").write_bytes(skin)
    return tile


def update(root):
    tile = root / "world/maps/2373/2373_30_34.adt"
    result = decorate(tile.read_bytes())
    models = root / "world/2373"
    result = fix_bowls(result, models)
    # A decorative copy keeps both client and server collision unchanged.
    model = bytearray((models / "ed3073165.m2").read_bytes())
    model[216:240] = bytes(24)
    (models / "edplanter.m2").write_bytes(model)
    (models / "edplanter00.skin").write_bytes((models / "ed307316500.skin").read_bytes())
    tile.write_bytes(result)


if __name__ == "__main__":
    update(Path(sys.argv[1]))
