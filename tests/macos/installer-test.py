#!/usr/bin/env python3
"""Checks the Mac installer in a home folder of its own; the game's files are only read, Steam is left alone.

    tests/macos/installer-test.py ["dist/BG3 Access.app"]

Needs the app (tools/macos/build-app.sh) and the installed game, whose default keys it reads.
"""
import json, os, re, shutil, subprocess, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
APP = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "dist/BG3 Access.app"))
GAME = os.environ.get("BG3ACCESS_GAME", os.path.expanduser("~/Library/Application Support/Steam/steamapps/common/Baldurs Gate 3/Baldur's Gate 3.app"))
LIBRARY = GAME.split("/steamapps/")[0]
ORDER = '''<?xml version="1.0" encoding="UTF-8"?>
<save>
    <version major="4" minor="8" revision="0" build="500"/>
    <region id="ModuleSettings">
        <node id="root">
            <children>
                <node id="Mods">
                    <children>
                        <node id="ModuleShortDesc">
                            <attribute id="Folder" type="LSString" value="GustavX"/>
                            <attribute id="MD5" type="LSString" value=""/>
                            <attribute id="Name" type="LSString" value="GustavX"/>
                            <attribute id="PublishHandle" type="uint64" value="0"/>
                            <attribute id="UUID" type="guid" value="cb555efe-2d9e-131f-8195-a89329d218ea"/>
                            <attribute id="Version64" type="int64" value="145100779997082619"/>
                        </node>
                    </children>
                </node>
            </children>
        </node>
    </region>
</save>
'''
failed = 0


def check(what, ok):
    global failed
    failed += not ok
    print(("ok   " if ok else "FAIL ") + what)


def run(home, *args):
    r = subprocess.run([APP + "/Contents/MacOS/BG3 Access", *args], env={**os.environ, "BG3ACCESS_HOME": home}, capture_output=True, text=True)
    return r.returncode, r.stdout


def read(path): return open(path, encoding="utf-8").read() if os.path.exists(path) else None


def home():
    base = tempfile.mkdtemp(prefix="bg3access-installer-")
    public = base + "/Documents/Larian Studios/Baldur's Gate 3/PlayerProfiles/Public"
    os.makedirs(public)
    open(public + "/modsettings.lsx", "w").write(ORDER)
    os.makedirs(base + "/Library/Application Support/Steam/steamapps")
    open(base + "/Library/Application Support/Steam/steamapps/libraryfolders.vdf", "w").write(
        '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"/nowhere"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"%s"\n\t\t"apps"\n\t\t{\n\t\t\t"1086940"\t\t"0"\n\t\t}\n\t}\n}\n' % LIBRARY)
    return base, public


base, public = home()
order, keys = public + "/modsettings.lsx", public + "/inputconfig_p1.json"
support, start = base + "/Library/Application Support/BG3Access", base + "/Library/BG3Access/start"
package = base + "/Documents/Larian Studios/Baldur's Gate 3/Mods/BG3Access.pak"

code, text = run(base, "--install")
check("installs", code == 0)
check("the module is the last of two in the list", re.findall(r'id="Folder"[^>]*value="(\w+)"', read(order)) == ["GustavX", "BG3Access"])
check("package, library, Prism and start script are there", all(map(os.path.exists, (package, support + "/library/libbg3access.dylib", support + "/library/libprism.dylib", start))))
check("the start script can be run and has a path without a space", os.access(start, os.X_OK) and " " not in start)
check("the game's place is remembered", read(support + "/game.txt") == GAME + "\n")
got = json.loads(read(keys))

# The same with the script for developers, which is proven in the game.
other, other_public = home()
r = subprocess.run([sys.executable, ROOT + "/tools/macos/install-mod.py"], env={**os.environ, "BG3ACCESS_PLAYER": other + "/Documents/Larian Studios/Baldur's Gate 3", "BG3ACCESS_GAME": GAME}, capture_output=True, text=True)
if "game is running" in r.stderr: print("     the game runs, so the developers' script was not compared")
else:
    check("the keys are the same as the developers' script makes them", got == json.loads(read(other_public + "/inputconfig_p1.json")))
    entry = lambda t: re.findall(r'<attribute id="(\w+)" type="(\w+)" value="([^"]*)"', t[t.index("BG3Access") - 60:])
    check("the entry in the list is the same", entry(read(order)) == entry(read(other_public + "/modsettings.lsx")))
check("15 keys moved to Ctrl", sum(b.startswith("ctrl+key:") and b[9:] in "cmbnvikxzyolru" + "tab" for a in ("ToggleSneak", "ToggleMap", "UIToggleTadpolePowers", "ToggleCharacterOverview", "Shove", "ToggleInventory", "ToggleSpells", "Throw", "Jump", "ShortRest", "ToggleTacticalCamera", "ToggleReactions", "TogglePartyCharacterView", "ToggleDualWielding", "ToggleCombatMode") for b in got[a]) == 15)

check("journal, alchemy and inspiration have Ctrl beside their plain key", all({"key:" + k, "ctrl+key:" + k} <= set(got[a]) for a, k in (("ToggleJournal", "j"), ("UIToggleAlchemy", "h"), ("ToggleInspiration", "p"))))

before = read(order), read(keys)
code, _ = run(base, "--install")
check("a second time changes nothing", code == 0 and (read(order), read(keys)) == before)
run(base, "--remove")
check("taken out, everything is as before", read(order) == ORDER and not any(map(os.path.exists, (keys, package, start, support + "/library"))) and os.listdir(public) == ["modsettings.lsx"])

# A player with bindings of their own, who changes one more after the installation.
base, public = home()
order, keys = public + "/modsettings.lsx", public + "/inputconfig_p1.json"
mine = '{\n  "ToggleMap": [ "key:m", "c:back" ],\n  "Jump": [ "key:j" ],\n  "Throw": [ "key:x" ],\n  "Other": []\n}\n'
open(keys, "w").write(mine)
run(base, "--install")
now = json.loads(read(keys))
check("own bindings: only the plain ones move", now == {"ToggleMap": ["ctrl+key:m", "c:back"], "Jump": ["key:j"], "Throw": ["ctrl+key:x"], "Other": []})
changed = read(keys).replace('"key:j"', '"key:g"')
open(keys, "w").write(changed)
run(base, "--remove")
check("taken out: moves are undone, the later change stays", read(keys) == mine.replace('"key:j"', '"key:g"'))

# Steam's launch options of two accounts; the third does not know the game.
base, public = home()
settings = lambda n: base + f"/Library/Application Support/Steam/userdata/{n}/config/localconfig.vdf"
vdf = lambda app, options: '"UserLocalConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"apps"\n\t\t\t\t{\n\t\t\t\t\t"%s"\n\t\t\t\t\t{\n%s\t\t\t\t\t}\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n}\n' % (
    app, '\t\t\t\t\t\t"LaunchOptions"\t\t"%s"\n' % options if options is not None else "")
for n, app, options in ((11, "1086940", None), (22, "1086940", "/old/wrapper %command% -skip"), (33, "5", None)):
    os.makedirs(os.path.dirname(settings(n)))
    open(settings(n), "w").write(vdf(app, options))
steam_start = base + "/Library/BG3Access/start"
option = lambda n: (re.findall(r'"LaunchOptions"\t\t"([^"]*)"', read(settings(n))) or [None])[0]
run(base, "--steam-on")
check("Steam: our script stands first, the game's own arguments stay", option(11) == steam_start + " %command%" and option(22) == steam_start + " %command% -skip")
check("Steam: other accounts are left alone", read(settings(33)) == vdf("5", None))
run(base, "--steam-on")
check("Steam: a second time changes nothing", option(22) == steam_start + " %command% -skip")
run(base, "--steam-off")
check("Steam: the old options come back", option(11) in (None, "") and option(22) == "/old/wrapper %command% -skip")

# A list without any mod, and one of an unknown form.
base, public = home()
open(public + "/modsettings.lsx", "w").write('<save>\n    <node id="Mods"/>\n</save>\n')
code, _ = run(base, "--install")
check("an empty list gets the entry", code == 0 and 'value="BG3Access"' in read(public + "/modsettings.lsx"))
base, public = home()
open(public + "/modsettings.lsx", "w").write("<save/>\n")
code, text = run(base, "--install")
check("an unknown form is refused and left alone", code == 1 and read(public + "/modsettings.lsx") == "<save/>\n" and not os.path.exists(base + "/Library/BG3Access/start"))
base, public = home()
os.remove(public + "/modsettings.lsx")
code, _ = run(base, "--install")
check("a game that never ran is refused", code == 1)
print("FAILED" if failed else "all passed")
sys.exit(failed != 0)
