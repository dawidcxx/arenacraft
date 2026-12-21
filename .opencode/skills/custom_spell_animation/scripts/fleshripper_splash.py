"""Rebuild the Fleshripper model in resources/Spells (Python 3, no dependencies)."""

from math import cos, radians, sin, tau
from pathlib import Path
from random import Random
from struct import pack

SKILL_DIR = Path(__file__).resolve().parents[1]
OUT = SKILL_DIR.parents[2] / "resources/Spells"
NAME = "ac_fleshripper_splash_low"
LAUNCH_HEIGHT = 1.08  # yards above the victim's BaseEffect origin
END_MS = 750  # One impact, with a transparent tail after the fade at 715 ms.
rng = Random(91390)  # Fixed art seed; changing it reshapes the approved spray.
rand = rng.uniform


def binary(fmt, *values):
    return pack("<" + fmt, *values)


def texture():
    # Match the cast's gradientcrescent.blp: opaque DXT1, full mip chain.
    # One solid RGB565 color per 4x4 block, including the two smallest mips.
    blp = bytearray(1172)
    blp[:20] = binary("4sI4BII", b"BLP2", 1, 2, 0, 0, 1, 128, 128)
    for level in range(8):
        blocks = max(1, 32 >> level)
        blp[20+4*level:24+4*level] = binary("I", len(blp))
        blp[84+4*level:88+4*level] = binary("I", blocks*blocks*8)
        for y in range(blocks):
            for x in range(blocks):
                light = .5 + .5*sin(tau*(x+.5)/blocks)
                red = round(11 + 16*light + 4*light**8)
                if y >= blocks/2:
                    red = round(red * .68)
                color = (red << 11) | (1 << 5) | 2
                blp.extend(binary("HHI", color, 0, 0))
    return blp


vertices = []
indices = []
bones = []


def drop(bone, angle, start, end, side, height, rise, width, arc, jet=False, crimson=False):
    """A curved tube with a pinched tail and a heavy rounded leading edge."""
    profile = ([(0, .04), (.12, .66), (.3, 1), (.48, .55), (.65, .28),
                (.75, .41), (.86, .17), (.94, .36), (1, .02)] if jet else
               [(0, .03), (.43, .52), (.76, 1), (.92, .78), (1, .03)])
    c, s = cos(angle), sin(angle)
    for ring, (v, radius) in enumerate(profile):
        d = start + (end-start)*v
        bend = 4*v*(1-v)
        for j in range(6):
            u = j/5
            y, z = cos(tau*u), sin(tau*u)
            lateral = side*v + width*(y*radius + .38*sin(11*v)*bend)
            pos = (-c*d+s*lateral, s*d+c*lateral, height+rise*v+arc*bend+z*width*radius)
            k = len(vertices)
            vertices.append(binary("3f4B4B3f4f", *pos, 255, 0, 0, 0, bone, 0, 0, 0,
                                   s*y, c*y, z, u, .5*crimson + .025 + .45*v, 0, 0))
            if ring and j:
                indices.extend((k-7, k-6, k, k-7, k, k-1))


def spray():
    for i in range(11):
        angle = radians((i-5)*7 + rand(-1.6, 1.6))
        reach = 7.7 if i == 5 else rand(4.3, 7.6)
        rise = rand(-.52, -.08)
        delay = rng.randrange(0, 75)
        flight = rng.randrange(410, 640)
        # Scale the streams out of the wound, then pull the tails forward and
        # shrink the spray as gravity takes over.
        motion = []
        for t, scale, travel in [(0, .001, 0), (.13, .32, 0), (.35, .69, .02),
                                 (.55, .81, .08), (.74, .59, .38), (1, .001, 1)]:
            d = reach * travel
            motion.append((delay+round(flight*t), scale,
                           (-cos(angle)*d, sin(angle)*d, LAUNCH_HEIGHT+rise*travel-.92*t*t)))
        # Cover the full sequence even for jets with a delayed start.
        if delay:
            motion.insert(0, (0, *motion[0][1:]))
        assert motion[-1][0] < END_MS
        motion.append((END_MS, *motion[-1][1:]))
        bones.append(motion)
        width = rand(.11, .26) if i % 2 else rand(.046, .105)
        arc = rand(.02, .13)
        drop(i, angle, 0, reach*.83, 0, 0, rise, width, arc, True)
        # A heavier red stream splits away just below each original jet.
        offset = radians(2 if i % 2 else -2)
        drop(i, angle+offset, 0, reach*.83, 0, -.09, rise-.18, width*1.35,
             arc*.65, jet=True, crimson=True)
        d = rand(.18, .64)*reach
        drop(i, angle, d*.41, d, rand(-.48, .48), rise*.1, rise*d/reach,
             width*rand(.26, .71), rand(-.23, .47))
        for _ in range(5):
            d = rand(.33, 1)*reach
            r = rand(.022, .093)
            drop(i, angle+rand(-.059, .059), d-r*rand(2, 8), d, 0,
                 rise*d/reach+rand(-.5, .55), rand(-.09, .09), r, 0)


def model():
    # Wrath MD20 v264. All offsets are absolute, including the nested arrays
    # of timestamps and values for the single embedded Stand sequence.
    data = bytearray(304)

    def store(blob):
        data.extend(bytes(-len(data) % 16))
        offset = len(data)
        data.extend(blob)
        return offset

    def array(offset, count, blob):
        data[offset:offset+8] = binary("II", count, store(blob))

    def track(times, fmt, values):
        stamps = store(binary(f"{len(times)}I", *times))
        keys = store(b"".join(binary(fmt, *value) for value in values))
        return binary("Hh4I", 1, -1, 1, store(binary("II", len(times), stamps)),
                      1, store(binary("II", len(values), keys)))

    name = NAME.encode() + b"\0"
    data[:8] = binary("4sI", b"MD20", 264)
    array(8, len(name), name)
    bounds = (-8, -5.5, -3, .5, 5.5, 3, 10)
    data[160:188] = binary("7f", *bounds)
    # Match backstab_cast_base: embedded, non-looping Stand. Leave the optional
    # sequence lookup at offset 36 empty; a full one-slot table has no miss slot.
    array(28, 1, binary("HHIfIhHIII7fhH", 0, 0, END_MS, 0, 0xA0, 32767, 0,
                        0, 0, 0, *bounds, -1, 0))
    empty = binary("Hh4I", 0, -1, 0, 0, 0, 0)
    records = bytearray()
    for motion in bones:
        times, sizes, positions = zip(*motion)
        records.extend(binary("iIhHI", -1, 0x200, -1, 0, 0))
        records.extend(track(times, "3f", positions))
        records.extend(empty)
        records.extend(track(times, "3f", [(s, s, s) for s in sizes]))
        records.extend(bytes(12))
    array(44, len(bones), records)
    array(52, 1, binary("h", -1))
    array(60, len(vertices), b"".join(vertices))
    data[68:72] = binary("I", 1)
    path = f"Spells\\{NAME}.blp\0".encode()
    array(80, 1, binary("4I", 0, 1, len(path), store(path)))
    array(88, 1, track([0, 45, 295, 510, 715, END_MS], "h",
                       [(0,), (32767,), (32767,), (22300,), (0,), (0,)]))
    array(112, 1, binary("HH", 0x15, 2))  # unlit, two-sided, no depth write, alpha blend
    array(120, len(bones), binary(f"{len(bones)}H", *range(len(bones))))
    for offset in (128, 136, 144, 152):
        array(offset, 1, binary("h", -1 if offset == 152 else 0))
    data.extend(bytes(-len(data) % 16))
    return data


def skin():
    n = len(vertices)
    assert n < 32768 and len(indices) < 32768 and len(bones) <= 21
    data = bytearray(48)
    data[:4] = b"SKIN"
    data[44:48] = binary("I", 21)
    section = binary("10H7f", 0, 0, 0, n, 0, len(indices), len(bones), 0, 1, 0,
                     -3, 0, 0, -3, 0, 0, 7)
    batch = binary("BB11h", 0, 0, 0, 0, 0, -1, 0, 0, 1, 0, 0, 0, 0)
    for offset, count, blob in [
        (4, n, binary(f"{n}H", *range(n))),
        (12, len(indices), binary(f"{len(indices)}H", *indices)),
        (20, n, b"".join(v[16:20] for v in vertices)),
        (28, 1, section), (36, 1, batch),
    ]:
        data.extend(bytes(-len(data) % 16))
        data[offset:offset+8] = binary("II", count, len(data))
        data.extend(blob)
    data.extend(bytes(-len(data) % 16))
    return data


if __name__ == "__main__":
    spray()
    OUT.mkdir(parents=True, exist_ok=True)
    for suffix, blob in [(".m2", model()), ("00.skin", skin()), (".blp", texture())]:
        path = OUT / (NAME + suffix)
        if not path.exists() or path.read_bytes() != blob:
            temp = path.with_suffix(path.suffix + ".tmp")
            temp.write_bytes(blob)
            temp.replace(path)
