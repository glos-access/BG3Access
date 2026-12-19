"""Render the radar's edge sounds, assets/world-navigation/audio/radar/edge.wav and the jump's
jump-ahead.wav, jump-side.wav and jump-behind.wav.

An edge is a drop the character would fall down (a11y-world-radar, dropEdge). Its sound is a
short low gust falling away: a band of noise and a low tone under it, both sliding down in one
swell, 0.2 s, at the level of the opening whistle beside it.

An edge, a fall or a hazard with ground across that the Jump reaches plays the jump on top of its
own sound: d2r-access's "breath" (Ali-Bueno, src/radar_synth.cpp, MIT), a band of noise swelling
for 0.18 s whose centre rises ahead (900 to 2400 Hz), holds to the sides (1200 Hz) and falls
behind (600 to 220 Hz), as the opening whistle does in its own register.

Synthesised here, so they can be rebuilt and changed: py tools/render-edge-sound.py
"""
import math, os, struct, wave

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RADAR = os.path.join(ROOT, "assets", "world-navigation", "audio", "radar")


def gust(seconds=0.2, q=2.0, seed=5):
    out, low, band, phase = [], 0.0, 0.0, 0.0
    for i in range(int(seconds * SR)):
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
        t = i / SR; x = t / seconds
        f = 2 * math.sin(math.pi * 420 * (70 / 420) ** x / SR)
        high = seed / 1073741824.0 - 1 - low - band / q
        band += f * high; low += f * band
        phase += 130 * (55 / 130) ** x / SR
        out.append(math.sin(math.pi * x) ** 1.5 * (band + 0.35 * math.sin(2 * math.pi * phase)))
    return out



def breath(start_hz, end_hz, seconds=0.18, q=3.0, seed=1):
    # d2r-access src/radar_synth.cpp: a state-variable band-pass over white noise, its centre
    # sliding from start_hz to end_hz, under a squared half-sine swell with a 15 ms release.
    out, low, band = [], 0.0, 0.0
    for i in range(int(seconds * SR)):
        seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF
        t = i / SR
        c = start_hz * (end_hz / start_hz) ** (t / seconds)
        f = 2 * math.sin(math.pi * c / SR)
        high = (seed >> 8) / 8388608.0 - 1 - low - band / q
        band += f * high; low += f * band
        swell = math.sin(math.pi * t / seconds)
        out.append(swell * swell * min(1.0, (seconds - t) / 0.015) * band)
    return out


def write(name, sound, k):
    with wave.open(os.path.join(RADAR, name), "w") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v * k)) * 32767)) for v in sound))
    print(name + " written")


def rms(x): return math.sqrt(sum(v * v for v in x) / len(x))


def read(path):
    with wave.open(path) as w:
        d = w.readframes(w.getnframes())
    return [v / 32767 for v in struct.unpack("<%dh" % (len(d) // 2), d)]


def main():
    # As loud as the opening whistle: the layer sets each cue's gain, the files stay alike.
    level = rms(read(os.path.join(RADAR, "open-behind.wav")))
    sounds = (("edge.wav", gust()), ("jump-ahead.wav", breath(900, 2400)),
              ("jump-side.wav", breath(1200, 1200)), ("jump-behind.wav", breath(600, 220)))
    for name, sound in sounds:
        k = min(level / rms(sound), 0.8 / max(abs(v) for v in sound))
        write(name, sound, k)


if __name__ == "__main__":
    main()
