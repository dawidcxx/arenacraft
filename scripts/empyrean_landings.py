"""Close the lower landing rims of the decorated Empyrean collision shell."""

import struct
import sys
from pathlib import Path


def update(path):
    group = path.read_bytes()
    if group[12:16] != b"PGOM":
        raise ValueError("Expected a Wrath WMO group")
    fields = {}
    offset = 88
    while offset < len(group):
        tag, length = struct.unpack_from("<4sI", group, offset)
        fields[tag[::-1]] = bytearray(group[offset + 8:offset + 8 + length])
        offset += 8 + length

    # Shell-local coordinates. Overlap the original side walls at both
    # ends, following the rounded stone lip below the jump from each gate.
    # Floor z ~45.1, upper deck z ~60. Keep the drop clear above the rail.
    rim = [(64, 11.45), (65, 11), (69, 11), (71.75, 8), (74.25, 4), (76.25, -.25),
           (74.25, -4.5), (71.75, -8.5), (69, -11.5), (64.75, -11.5), (64, -12)]
    count = 436
    added = 4 * (len(rim) - 1)
    if len(fields[b"MOBR"]) == 2 * (count + added):
        return
    if (fields[b"MOBN"] != struct.pack("<HhhHIf", 4, -1, -1, count, 0, 0)
            or fields[b"MOBR"] != struct.pack(f"<{count}H", *range(count))
            or len(fields[b"MOVT"]) != 51316 * 12):
        raise ValueError("Unexpected Empyrean collision shell")

    indices = bytearray()
    for side in (-1, 1):
        # Clockwise from above: normals point into the arena.
        for i, (x, y) in enumerate(rim if side == 1 else reversed(rim)):
            base = len(fields[b"MOVT"]) // 12
            for z in (41, 48.75):
                fields[b"MOVT"] += struct.pack("<3f", side * x, y, z)
                fields[b"MONR"] += struct.pack("<3f", -side, 0, 0)
                fields[b"MOTV"] += bytes(8)
                fields[b"MOCV"] += bytes(4)
            if i:
                indices += struct.pack("<6H", base-2, base, base+1, base-2, base+1, base-1)

    # Keep collision faces contiguous in the BSP and skip them in all draw batches.
    fields[b"MOVI"][6*count:6*count] = indices
    fields[b"MOPY"][2*count:2*count] = bytes((0x4A, 255)) * added
    fields[b"MOBR"] += struct.pack(f"<{added}H", *range(count, count + added))
    struct.pack_into("<H", fields[b"MOBN"], 6, count + added)
    batches = fields[b"MOBA"]
    for pos in range(12, len(batches), 24):
        start, = struct.unpack_from("<I", batches, pos)
        if start < count * 3:
            raise ValueError("Unexpected rendered collision face")
        struct.pack_into("<I", batches, pos, start + added * 3)
    payload = b"".join(struct.pack("<4sI", tag[::-1], len(data)) + data for tag, data in fields.items())
    path.write_bytes(group[:16] + struct.pack("<I", len(payload) + 68) + group[20:88] + payload)


if __name__ == "__main__":
    update(Path(sys.argv[1]) / "world/wmo/2373/3535868_000.wmo")
