#!/usr/bin/env python3
"""Read the game's packages (LSPK version 18).

    tools/macos/lspk.py list <package> [part of a name]
    tools/macos/lspk.py show <package> <name>
"""
import struct, sys, zlib


def unpack_lz4(source, size):
    out, at, end = bytearray(), 0, len(source)
    while at < end:
        token = source[at]; at += 1
        count = token >> 4
        if count == 15:
            while True:
                more = source[at]; at += 1; count += more
                if more != 255: break
        out += source[at:at + count]; at += count
        if at >= end: break
        back = source[at] | source[at + 1] << 8; at += 2
        count = token & 15
        if count == 15:
            while True:
                more = source[at]; at += 1; count += more
                if more != 255: break
        count += 4
        start = len(out) - back
        if back >= count: out += out[start:start + count]
        else:
            for i in range(count): out.append(out[start + i])
    if len(out) != size: raise ValueError("damaged package")
    return bytes(out)


def entries(path):
    """(name, offset, part, flags, size in the file, unpacked size) of every file."""
    with open(path, "rb") as f:
        magic, version, offset, _ = struct.unpack("<4sIQI", f.read(20))
        if magic != b"LSPK" or version != 18: raise ValueError(path + " is no LSPK version 18 package")
        f.seek(offset)
        count, packed = struct.unpack("<II", f.read(8))
        table = unpack_lz4(f.read(packed), count * 272)
    for i in range(count):
        name, low, high, part, flags, size, unpacked = struct.unpack_from("<256sIHBBII", table, i * 272)
        yield name.split(b"\0")[0].decode(), low | high << 32, part, flags, size, unpacked


def extract(path, wanted):
    for name, offset, part, flags, size, unpacked in entries(path):
        if name != wanted: continue
        with open(path if not part else f"{path[:-4]}_{part}.pak", "rb") as f:
            f.seek(offset)
            data = f.read(size)
        method = flags & 15
        if method == 0: return data
        if method == 1: return zlib.decompress(data)
        if method == 2: return unpack_lz4(data, unpacked)
        raise ValueError(f"{wanted} is packed in a way this script does not know ({method})")
    raise KeyError(wanted)


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "list":
        for e in entries(sys.argv[2]):
            if len(sys.argv) < 4 or sys.argv[3].lower() in e[0].lower(): print(e[0], e[5] or e[4])
    elif len(sys.argv) == 4 and sys.argv[1] == "show": sys.stdout.buffer.write(extract(sys.argv[2], sys.argv[3]))
    else: raise SystemExit(__doc__)
