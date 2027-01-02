#!/usr/bin/env python3
# pad.py <step> ...: a controller for the test-mode game that has none; prints what the mod says to each step.
# connect, disconnect, wait:2, a button by name, two joined by + (the first is held, the second pressed), x3:down,
# stick:<x>,<y>[,seconds] (left stick, -1 to 1, y down), b+stick:0,-1 (a flick while b is held), lt, rt, lt+rt
import os, re, socket, sys, time
B = dict(a=0, b=1, x=2, y=3, back=4, guide=5, start=6, l3=7, r3=8, lb=9, rb=10, up=11, down=12, left=13, right=14)
base = os.path.expanduser("~/Library/Application Support/BG3Access/"); log = base + "extender.log"
pause = float(os.environ.get("PAUSE", "0.6")); width = int(os.environ.get("W", "260"))
def send(line):
    s = socket.socket(socket.AF_UNIX); s.connect(base + "console"); s.sendall((line + "\n").encode()); time.sleep(0.04); s.close()
def new(at):
    with open(log, errors="replace") as f: f.seek(at); return f.read()
def button(name, on):
    if name in ("lt", "rt"): send(f"!pad axis {4 if name == 'lt' else 5} {32767 if on else 0}")
    else: send(f"!pad button {B[name]} {int(on)}")
for word in sys.argv[1:]:
    if word.startswith("wait:"): time.sleep(float(word[5:])); continue
    n = 1
    if m := re.match(r"x(\d+):(.+)", word): n, word = int(m[1]), m[2]
    for _ in range(n):
        at = os.path.getsize(log)
        if word in ("connect", "disconnect"): send("!pad " + word)
        elif "stick:" in word:
            held, _, way = word.rpartition("stick:"); held = held.rstrip("+")
            if held: button(held, True); time.sleep(0.12)
            x, y, *hold = way.split(","); send(f"!pad axis 0 {int(float(x) * 32767)}"); send(f"!pad axis 1 {int(float(y) * 32767)}")
            time.sleep(float(hold[0]) if hold else 0.25); send("!pad axis 0 0"); send("!pad axis 1 0")
            if held: time.sleep(0.12); button(held, False)
        else:
            names = word.split("+")
            for name in names: button(name, True); time.sleep(0.06)
            for name in reversed(names): button(name, False); time.sleep(0.06)
        time.sleep(pause)
        said = [re.search(r'text="(.*)"\s*$', l) for l in new(at).split("\n") if l.startswith("[speech]")]
        bad = [l[:200] for l in new(at).split("\n") if not l.startswith("[world-nav]") and re.search(r"rror|ailed|ssert|attempt to|CRASH", l)]
        print(f"{word}:", " / ".join(s[1][:width] for s in said if s) or "-", *(["!! " + b for b in bad]))
