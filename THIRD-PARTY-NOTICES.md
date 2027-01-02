# Wrath Access navigation

The world exploration cursor, scanner controls and audio design are an altered
Lua/C++ port of [Wrath Access](https://github.com/bradjrenshaw/wotr-access),
copyright 2026 Bradley Renshaw. The WAV assets in `assets/world-navigation/audio`, apart
from those under `radar/` (below), are copied from that project's `assets/audio` directory. The original zlib notice
is preserved in [LICENSE-wotr.txt](assets/world-navigation/LICENSE-wotr.txt) and
travels with the packaged and installed sound assets.

BG3 adapters, native input ownership and the native stereo mixer were written for
this project. The altered port uses BG3's sight data, navigation surfaces and
client input controller in place of WotR's Unity/game APIs.

# miniaudio

Navigation playback uses [miniaudio 0.11.26](https://github.com/mackron/miniaudio/tree/0.11.26)
by David Reid under the [MIT No Attribution license](https://github.com/mackron/miniaudio/blob/0.11.26/LICENSE).
It is compiled into the BG3Access Script Extender.

# Radar, after poe2-access and d2r-access

The radar's way of working comes from Ali-Bueno's radars in
[poe2-access](https://github.com/Ali-Bueno/poe2-access) and
[d2r-access](https://github.com/Ali-Bueno/d2r-access): a direction that sounds only when its
answer changes, a change heard only once it has held for a little travel (`confirmWall`), and a
second voice for the way that opens. The code is this project's own; the idea is theirs.

`assets/world-navigation/audio/radar/open-ahead.wav`, `open-side.wav` and `open-behind.wav`
are rendered from the radar's second voice (`Whistle`) in
`Poe2Accessibility/Services/Audio/RadarSynth.cs` of poe2-access, at release v2026.11.29-3,
levelled to the wall tones. That repository carries no licence file. Ali-Bueno gave permission
on 2026-12-10 to use the whistle here, on the condition that the work is credited, which this
section does.

# Radar walk, after grimdark

The radar's walk and wall checks follow [grimdark](https://github.com/ahicks92/grimdark)
(ahicks92's Grim Dawn access mod): the simulated walk that asks "pushing this way, how far do I
get?" (`walk_sim` in its `src/world.cpp`), its cone and step values (`walkLook` 1.25,
`walkStep` 0.25, `coneHalf` 1.5, `coneDeg` 20, in `lua/a11y-world-radar.lua`), and the
straight-line fast path that asks no route when the goal is in plain reach. The code is this
project's own.

# Radar edge sound

`assets/world-navigation/audio/radar/edge.wav` is this project's own, rendered by
`tools/render-edge-sound.py`.

# macOS port, with facts from bg3se-macos

The Mac port of our extender is this project's own code. Two things were learned from
[bg3se-macos](https://github.com/mageweaver/bg3se-macos), a separate Script Extender for the Mac
(MIT licence, a fork of [tdimino/bg3se-macos](https://github.com/tdimino/bg3se-macos)): how Steam for
the Mac takes launch options, and the sizes and places of structures its authors measured in the
running game, which our layouts were checked against. One table of offsets, that of the story
engine's nodes (`NodeVMT` in `external/bg3se/BG3Extender/GameDefinitions/Osiris.h`), follows theirs.

# Radar jump sound, from d2r-access

`assets/world-navigation/audio/radar/jump-ahead.wav`, `jump-side.wav` and `jump-behind.wav` are
rendered by `tools/render-edge-sound.py` from a port of the radar's "breath" in
`src/radar_synth.cpp` of [d2r-access](https://github.com/Ali-Bueno/d2r-access) by Ali-Bueno,
levelled to the opening whistle. Ali-Bueno's permission of 2026-12-10, given for the whistle on
the condition that the work is credited, covers it too; d2r-access is besides under the MIT
licence:

    MIT License

    Copyright (c) 2026 d2r-access contributors

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.

# Long routes, shut doors, fire and jumps, after GO Mods' BG3 Access

Asking a failed route again with a larger search horizon (`h.reach` in
`lua/a11y-world-host.lua`) follows a measurement in
[GO Mods' BG3 Access](https://github.com/gomods1/bg3) by Oriol Gómez and Guillem León: the
game's default horizon is too small for long winding routes in the Blighted Village. Saying
the shut door on the only way (`h.doorOnWay`) follows their finding that a search with
`CheckLockedDoors` off goes through a door the character cannot open, and the fix to the
extender's surface weighting follows their report that `UsePlayerWeighting()` left routes in
fire. The jump across a gap (`lua/a11y-world-jumps.lua`) follows their gap search (edge cells, a
landing within the Jump's reach, a real hole between), and the wall radar's jumpable edge or
hazard asks the same test. The code is
this project's own; the idea is theirs. Their repository carries no licence file; they claim the
design ideas, not the code, and we credit them for each idea we take
(`docs/ideas-from-go-mods.md`).
