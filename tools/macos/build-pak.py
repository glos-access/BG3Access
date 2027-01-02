#!/usr/bin/env python3
"""Build dist/BG3Access.pak on a Mac: what tools/build-mod.ps1 -Pak does on Windows.

    tools/macos/build-pak.py [output.pak]

Takes BG3Access/, the Lua modules of lua/ and the sounds of assets/world-navigation/. The package is
LSPK version 18, the only one the game lists; its files are stored uncompressed.
"""
import os, re, struct, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MOD = "Mods/BG3Access/ScriptExtender/"


def collect():
    files = {}
    def add(folder, target, wanted=lambda name: True):
        for where, _, names in os.walk(folder):
            for name in names:
                if name == ".DS_Store" or not wanted(name): continue
                path = os.path.join(where, name)
                files[target + os.path.relpath(path, folder).replace(os.sep, "/")] = path
    add(os.path.join(ROOT, "BG3Access"), "")
    # The staged copies Windows leaves in the mod folder are ignored: lua/ is the source.
    for name in [n for n in files if n.startswith((MOD + "Lua/A11y/", MOD + "Audio/world/"))]: del files[name]
    add(os.path.join(ROOT, "lua"), MOD + "Lua/A11y/", lambda name: name.endswith(".lua"))
    add(os.path.join(ROOT, "assets/world-navigation/audio"), MOD + "Audio/world/")
    files[MOD + "Audio/world/LICENSE-wotr.txt"] = os.path.join(ROOT, "assets/world-navigation/LICENSE-wotr.txt")
    return files


def check(files):
    """The faults that make the game leave a module out without a word."""
    meta = open(files["Mods/BG3Access/meta.lsx"], encoding="utf-8").read()
    info = meta.split('id="ModuleInfo"', 1)
    if len(info) != 2 or "PublishVersion" not in info[1]: raise SystemExit("meta.lsx: PublishVersion has to be inside ModuleInfo")
    start = open(files[MOD + "Lua/BootstrapClient.lua"], encoding="utf-8").read()
    for name in re.findall(r'name = "(a11y-[a-z-]+)"', start):
        if MOD + "Lua/A11y/" + name + ".lua" not in files: raise SystemExit("BootstrapClient.lua wants a module that is not in lua/: " + name)


def lz4_literals(data):
    """An LZ4 block that holds the data as one run of literals."""
    out, length = bytearray(), len(data)
    if length < 15: out.append(length << 4)
    else:
        out.append(0xF0)
        length -= 15
        while length >= 255: out.append(255); length -= 255
        out.append(length)
    return bytes(out) + data


def write(files, target):
    entries = bytearray()
    with open(target, "wb") as out:
        out.write(bytes(40))
        for name in sorted(files):
            data = open(files[name], "rb").read()
            offset, raw = out.tell(), name.encode()
            if len(raw) > 255: raise SystemExit("path too long: " + name)
            out.write(data)
            # name, offset in 48 bits, archive part, flags (stored), size on disk, uncompressed size (0: stored)
            entries += struct.pack("<256sIHBBII", raw, offset & 0xFFFFFFFF, offset >> 32, 0, 0, len(data), 0)
        table = out.tell()
        block = lz4_literals(bytes(entries))
        out.write(struct.pack("<II", len(files), len(block)) + block)
        size = out.tell() - table
        out.seek(0)
        # magic, version, file list offset, file list size, flags, priority, checksum, parts
        out.write(struct.pack("<4sIQIBB16sH", b"LSPK", 18, table, size, 0, 0, bytes(16), 1))


def main():
    target = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "dist/BG3Access.pak")
    os.makedirs(os.path.dirname(os.path.abspath(target)), exist_ok=True)
    files = collect()
    check(files)
    write(files, target)
    print(f"{len(files)} files -> {target} ({os.path.getsize(target)} bytes)")


if __name__ == "__main__":
    main()
