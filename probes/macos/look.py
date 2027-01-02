#!/usr/bin/env python3
"""Look into the Mac game's program file: names, code, virtual tables, data.

    look.py index <program file>          once per game version; makes the index (about a minute)
    look.py find <regular expression> ..  names that match all expressions (demangled), with address and kind
    look.py code <name or 0xaddress> [n]  instructions of a function, calls and data named
    look.py table <class>                 virtual functions of a class, slot by slot
    look.py at <0xaddress>                the name at or before an address
    look.py data <name or 0xaddress> [n]  n 8-byte words of the file, pointers named
    look.py refs <name or 0xaddress>      functions that form this address (ADRP with ADD or LDR)
    look.py callers <name or 0xaddress> ... who calls these functions (BL and B)

The index lies in build/macos/look/ next to nothing of the game's own content but names.
Set LOOK_INDEX to work with another index.
"""
import bisect, os, pickle, re, struct, subprocess, sys
from array import array

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
INDEX = os.environ.get("LOOK_INDEX", os.path.join(ROOT, "build/macos/look"))


def slice_of(path):
    """(file offset, size) of the arm64 part."""
    with open(path, "rb") as f:
        head = f.read(4096)
    if head[:4] == b"\xca\xfe\xba\xbe":
        for i in range(struct.unpack_from(">I", head, 4)[0]):
            cpu, _, offset, size, _ = struct.unpack_from(">IIIII", head, 8 + i * 20)
            if cpu == 0x0100000C: return offset, size
        raise SystemExit("no arm64 part in this file")
    return 0, os.path.getsize(path)


def index(path):
    os.makedirs(INDEX, exist_ok=True)
    start, _ = slice_of(path)
    f = open(path, "rb")
    f.seek(start)
    magic, _, _, kind, count, size, _, _ = struct.unpack("<IIIIIIII", f.read(32))
    if magic != 0xFEEDFACF: raise SystemExit("not a 64-bit program")
    commands = f.read(size)
    segments, sections, table, fixups, indirect, stubs, at = [], [], None, None, None, None, 0
    for _ in range(count):
        cmd, length = struct.unpack_from("<II", commands, at)
        if cmd == 0x19:
            name, address, vmsize, offset, filesize, _, _, n, _ = struct.unpack_from("<16sQQQQIIII", commands, at + 8)
            segments.append((name.strip(b"\0").decode(), address, vmsize, offset, filesize))
            for i in range(n):
                s, g, a, l, o = struct.unpack_from("<16s16sQQI", commands, at + 72 + i * 80)
                sections.append((g.strip(b"\0").decode() + "," + s.strip(b"\0").decode(), a, l, o))
                if s.startswith(b"__stubs"): stubs = (a, l) + struct.unpack_from("<II", commands, at + 72 + i * 80 + 68)
        elif cmd == 0x2: table = struct.unpack_from("<IIII", commands, at + 8)
        elif cmd == 0xB: indirect = struct.unpack_from("<I", commands, at + 56)[0]
        elif cmd == 0x80000034: fixups = struct.unpack_from("<II", commands, at + 8)
        at += length
    symoff, nsyms, stroff, strsize = table
    f.seek(start + symoff); raw = f.read(nsyms * 16)
    f.seek(start + stroff); strings = f.read(strsize)
    names = []
    for strx, ntype, sect, desc, value in struct.iter_unpack("<IBBHQ", raw):
        if ntype & 0xE0 or not strx: continue
        name = strings[strx:strings.index(b"\0", strx)].decode("latin1")
        if ntype & 0x0E == 0x0E: names.append((value, "exported" if ntype & 1 else "local", name))
    # Calls into other libraries go through stubs; the indirect symbol table says which is whose.
    if stubs and indirect:
        address, length, first, each = stubs
        f.seek(start + indirect + first * 4)
        for i, number in enumerate(struct.unpack(f"<{length // each}I", f.read(length // each * 4))):
            if number < nsyms:
                strx = struct.unpack_from("<I", raw, number * 16)[0]
                names.append((address + i * each, "stub", strings[strx:strings.index(b"\0", strx)].decode("latin1")))
    names.sort()
    plain = subprocess.run(["c++filt"], input="\n".join(n[2] for n in names), capture_output=True, text=True).stdout.split("\n")
    names = [(a, k, m, p) for (a, k, m), p in zip(names, plain)]
    # Pointers in constant data are written as chains of fixups; followed once, kept as address -> target.
    pointers, imports = {}, []
    if fixups:
        f.seek(start + fixups[0]); blob = f.read(fixups[1])
        _, starts_at, imports_at, symbols_at, imports_count, imports_format, _ = struct.unpack_from("<IIIIIII", blob, 0)
        for i in range(imports_count):
            if imports_format == 1: name_at = struct.unpack_from("<I", blob, imports_at + i * 4)[0] >> 9
            elif imports_format == 2: name_at = struct.unpack_from("<I", blob, imports_at + i * 8)[0] >> 9
            else: name_at = struct.unpack_from("<Q", blob, imports_at + i * 16)[0] >> 32
            begin = symbols_at + name_at
            imports.append(blob[begin:blob.index(b"\0", begin)].decode("latin1"))
        base = next(s[1] for s in segments if s[0] == "__TEXT")
        for g in range(struct.unpack_from("<I", blob, starts_at)[0]):
            info = struct.unpack_from("<I", blob, starts_at + 4 + g * 4)[0]
            if not info: continue
            info += starts_at
            _, page, form, segment_offset, _, pages = struct.unpack_from("<IHHQIH", blob, info)
            seg = segments[g]
            f.seek(start + seg[3]); data = f.read(seg[4])
            for p in range(pages):
                first = struct.unpack_from("<H", blob, info + 22 + p * 2)[0]
                if first == 0xFFFF: continue
                where = p * page + first
                while True:
                    value = struct.unpack_from("<Q", data, where)[0]
                    step = (value >> 51) & 0xFFF
                    if value >> 63: pointers[seg[1] + where] = -1 - (value & 0xFFFFFF)
                    else: pointers[seg[1] + where] = (value & 0xFFFFFFFFF) + (base if form == 6 else 0)
                    if not step: break
                    where += step * 4
    pickle.dump({"path": os.path.abspath(path), "start": start, "segments": segments, "sections": sections,
        "names": names, "pointers": pointers, "imports": imports}, open(os.path.join(INDEX, "index.pickle"), "wb"), 4)
    print(f"{len(names)} names, {len(pointers)} pointers, {len(imports)} imports")


class Program:
    def __init__(self):
        for k, v in pickle.load(open(os.path.join(INDEX, "index.pickle"), "rb")).items(): setattr(self, k, v)
        self.addresses = [n[0] for n in self.names]
        self.by_name = {}
        for n in self.names: self.by_name.setdefault(n[2], n); self.by_name.setdefault(n[3], n)
        # The project's folder may have moved since: the copy beside the index is meant then.
        if not os.path.exists(self.path): self.path = os.path.join(INDEX, "bin", os.path.basename(self.path))
        self.file = open(self.path, "rb")

    def resolve(self, text):
        if re.fullmatch(r"0x[0-9a-fA-F]+", text): return int(text, 16)
        if text in self.by_name: return self.by_name[text][0]
        hits = [n for n in self.names if text in n[3]]
        exact = [n for n in hits if n[3].split("(")[0].endswith(text)]
        for n in (exact or hits)[:12]: print(f"  {n[0]:#x} {n[3][:200]}", file=sys.stderr)
        if len(set(n[0] for n in exact or hits)) == 1: return (exact or hits)[0][0]
        raise SystemExit(f"{len(hits)} names fit {text!r}")

    def pointer(self, at):
        """The address stored at an address; older files keep it in place instead of in a chain."""
        if self.pointers: return self.pointers.get(at)
        value = struct.unpack("<Q", self.read(at, 8).ljust(8, b"\0"))[0]
        return value if value and self.section(value) != "?" else None

    def name(self, address, loose=True):
        if address < 0: return "import " + self.imports[-1 - address]
        i = bisect.bisect_right(self.addresses, address) - 1
        if i < 0: return hex(address)
        at = self.addresses[i]
        while i and self.addresses[i - 1] == at: i -= 1
        off = address - at
        if off and not loose: return hex(address)
        return self.names[i][3] + (f" + {off:#x}" if off else "")

    def next(self, address):
        i = bisect.bisect_right(self.addresses, address)
        return self.addresses[i] if i < len(self.addresses) else address + 4096

    def read(self, address, size):
        for name, a, vmsize, offset, filesize in self.segments:
            if a <= address < a + vmsize:
                if address - a >= filesize: return bytes(size)
                self.file.seek(self.start + offset + address - a)
                return self.file.read(size)
        return b""

    def section(self, address):
        for name, a, l, _ in self.sections:
            if a <= address < a + l: return name
        return "?"

    def string(self, address):
        if not self.section(address).endswith(("cstring", "__const", "ustring")): return None
        data = self.read(address, 200).split(b"\0")[0]
        return data.decode("latin1") if 1 < len(data) < 200 and all(32 <= c < 127 for c in data) else None

    def label(self, address):
        text = self.string(address) if self.section(address) == "__TEXT,__cstring" else None
        return f'"{text}"' if text else self.name(address)

    def code(self, address, count):
        """Decoded by the system's disassembler; what ADRP forms is worked out here."""
        end = self.next(address) if not count else address + 4 * count
        if end - address > 0x40000: end = address + 0x40000
        data = self.read(address, end - address)
        part = os.path.join(INDEX, f"part-{os.getpid()}.o")
        out = disassemble(data, address, part)
        pages = {}
        for at, text in out:
            note, m = "", re.match(r"(\S+)\s*(.*)", text)
            op, args = m.group(1), m.group(2)
            word = struct.unpack_from("<I", data, at - address)[0]
            if word & 0x9F000000 == 0x90000000:
                imm = ((word >> 5 & 0x7FFFF) << 2 | word >> 29 & 3)
                if imm & 1 << 20: imm -= 1 << 21
                pages[word & 31] = (at & ~0xFFF) + (imm << 12)
            elif word & 0xFF800000 == 0x91000000 and word >> 5 & 31 in pages:
                target = pages[word >> 5 & 31] + ((word >> 10 & 0xFFF) << (12 if word >> 22 & 1 else 0))
                note = self.label(target)
                if word & 31 != word >> 5 & 31: pages.pop(word & 31, None)
                else: pages[word & 31] = target
            elif word & 0x3B000000 == 0x39000000 and word >> 5 & 31 in pages:
                scale = word >> 30
                if word >> 26 & 1 and word >> 23 & 1: scale += 4
                target = pages[word >> 5 & 31] + ((word >> 10 & 0xFFF) << scale)
                note = "[" + self.name(target) + "]"
                if target in self.pointers and self.section(target).endswith("__got"): note += " = " + self.name(self.pointers[target])
                if word >> 22 & 1 and not word >> 26 & 1: pages.pop(word & 31, None)
            elif word & 0x7C000000 == 0x14000000 or word & 0xFF000010 == 0x54000000 or word & 0x7E000000 in (0x34000000, 0x36000000):
                width, shift = (26, 0) if word & 0x7C000000 == 0x14000000 else (14, 5) if word & 0x7E000000 == 0x36000000 else (19, 5)
                imm = word >> shift & (1 << width) - 1
                if imm >> width - 1: imm -= 1 << width
                target = at + imm * 4
                note = f"to {target:#x}" if address <= target < end else self.name(target)
                args = re.sub(r"(, )?(#-?)?(0x)?[0-9a-f]+( <[^>]*>)?$", "", args) if op in ("b", "bl") else args
            print(f"{at:x} +{at - address:<5x} {op:<7} {args}" + (f"    ; {note[:260]}" if note else ""))

    def table(self, name):
        symbol = self.by_name.get("vtable for " + name)
        if not symbol: raise SystemExit("no table for " + name)
        at, end = symbol[0], self.next(symbol[0])
        print(f"{symbol[0]:#x} {symbol[1]}")
        for a in range(at + 16, end, 8):
            target = self.pointer(a)
            print(f"  +{a - at - 16:<4x} {(a - at - 16) // 8:<3} " + (self.name(target)[:230] if target is not None else "0"))

    def refs(self, target):
        """Every ADRP followed within eight instructions by an ADD or a load that forms the address."""
        name, a, l, o = next(s for s in self.sections if s[0] == "__TEXT,__text")
        self.file.seek(self.start + o)
        found, at = {}, a
        page = target & ~0xFFF
        while at < a + l:
            words = array("I", self.file.read(min(1 << 24, a + l - at)))
            for i, w in enumerate(words):
                if w & 0x9F000000 != 0x90000000: continue
                imm = (w >> 5 & 0x7FFFF) << 2 | w >> 29 & 3
                if imm & 1 << 20: imm -= 1 << 21
                if ((at + i * 4) & ~0xFFF) + (imm << 12) != page: continue
                reg = w & 31
                for k in range(i + 1, min(i + 9, len(words))):
                    x = words[k]
                    if x >> 5 & 31 != reg: continue
                    if x & 0xFFC00000 == 0x91000000 and (x >> 10 & 0xFFF) == target & 0xFFF: kind = "address"
                    elif x & 0x3B000000 == 0x39000000 and (x >> 10 & 0xFFF) << (x >> 30) == target & 0xFFF: kind = "load" if x >> 22 & 1 else "store"
                    else: continue
                    found.setdefault(self.name(at + i * 4).split(" + 0x")[0], []).append((at + k * 4, kind))
                    break
            at += len(words) * 4
        for name, places in sorted(found.items()): print(f"{name[:200]}  " + ", ".join(f"{p:#x} {k}" for p, k in places[:4]))

    def callers(self, targets):
        """Every BL or B from another function to one of the addresses."""
        name, a, l, o = next(s for s in self.sections if s[0] == "__TEXT,__text")
        self.file.seek(self.start + o)
        found, at, wanted = {t: [] for t in targets}, a, set(targets)
        while at < a + l:
            words = array("I", self.file.read(min(1 << 24, a + l - at)))
            for i, w in enumerate(words):
                if w & 0x7C000000 != 0x14000000: continue
                imm = w & 0x3FFFFFF
                to = at + i * 4 + ((imm - (1 << 26) if imm & 1 << 25 else imm) << 2)
                if to in wanted: found[to].append(at + i * 4)
            at += len(words) * 4
        for t in targets:
            print(f"== {self.name(t)[:150]}: {len(found[t])}")
            for p in found[t]: print(f"  {p:#x} {self.name(p)[:220]}")


def disassemble(data, address, part):
    """The bytes as a small object file for llvm-objdump."""
    text = len(data)
    header = struct.pack("<IIIIIIII", 0xFEEDFACF, 0x0100000C, 0, 1, 1, 152, 0, 0)
    segment = struct.pack("<II16sQQQQIIII", 0x19, 152, b"", address, text, 184, text, 7, 7, 1, 0)
    section = struct.pack("<16s16sQQIIIIIIII", b"__text", b"__TEXT", address, text, 184, 2, 0, 0, 0x80000400, 0, 0, 0)
    open(part, "wb").write(header + segment + section + data)
    out = subprocess.run(["/Library/Developer/CommandLineTools/usr/bin/llvm-objdump", "-d", "--no-show-raw-insn", part],
        capture_output=True, text=True).stdout
    os.unlink(part)
    return [(int(m.group(1), 16), re.sub(r" <[^>]*>$", "", m.group(2).replace("\t", " ").strip())) for m in re.finditer(r"^\s*([0-9a-f]+):\s+(.*)$", out, re.M)]


def main():
    if len(sys.argv) < 3: raise SystemExit(__doc__)
    what, rest = sys.argv[1], sys.argv[2:]
    if what == "index": return index(rest[0])
    program = Program()
    if what == "find":
        tests = [re.compile(r) for r in rest]
        hits = [n for n in program.names if all(t.search(n[3]) for t in tests)]
        for n in hits[:int(os.environ.get("LOOK_MAX", 60))]: print(f"{n[0]:#x} {n[1][:1]} {n[3][:int(os.environ.get('LOOK_WIDTH', 260))]}")
        print(len(hits), "names")
    elif what == "code": program.code(program.resolve(rest[0]), int(rest[1]) if len(rest) > 1 else 0)
    elif what == "table": program.table(rest[0])
    elif what == "at": print(program.name(int(rest[0], 16)), program.section(int(rest[0], 16)))
    elif what == "refs": program.refs(program.resolve(rest[0]))
    elif what == "callers": program.callers([program.resolve(r) for r in rest])
    elif what == "data":
        at = program.resolve(rest[0])
        for i in range(int(rest[1]) if len(rest) > 1 else 8):
            a = at + i * 8
            word = struct.unpack("<Q", program.read(a, 8).ljust(8, b"\0"))[0]
            target = program.pointer(a)
            print(f"+{i * 8:<4x} " + (program.label(target) if target is not None else f"{word:#x}"))
    else: raise SystemExit(__doc__)


if __name__ == "__main__":
    try: main()
    except BrokenPipeError: os.dup2(os.open(os.devnull, os.O_WRONLY), 1)
