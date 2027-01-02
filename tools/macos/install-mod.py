#!/usr/bin/env python3
"""Put the mod into the Mac game's player folder, or take it out again.

    tools/macos/install-mod.py            build the package, copy it, switch it on, move the game's keys
    tools/macos/install-mod.py --remove   undo all of it
    tools/macos/install-mod.py --status   say what is there

The game has to have been started once, so that its player folder exists, and must not run now.
This is what tools/build-mod.ps1, register-mod.ps1 and rebind-vanilla.ps1 do on Windows. Files that
were there before are kept beside the new ones with the ending .before-bg3access.
"""
import json, os, re, shutil, subprocess, sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
PLAYER = os.environ.get("BG3ACCESS_PLAYER", os.path.expanduser("~/Documents/Larian Studios/Baldur's Gate 3"))
GAME = os.environ.get("BG3ACCESS_GAME", os.path.expanduser(
    "~/Library/Application Support/Steam/steamapps/common/Baldurs Gate 3/Baldur's Gate 3.app"))
PACKAGE = os.path.join(PLAYER, "Mods/BG3Access.pak")
ORDER = os.path.join(PLAYER, "PlayerProfiles/Public/modsettings.lsx")
KEYS = os.path.join(PLAYER, "PlayerProfiles/Public/inputconfig_p1.json")
KEPT = ".before-bg3access"
MADE = ".bg3access-created"

# The game's actions that give up their plain key to the layer and get Ctrl with it instead; the same
# list as tools/rebind-vanilla.ps1.
MOVES = {
    "ToggleSneak": "c", "ToggleMap": "m", "UIToggleTadpolePowers": "b", "ToggleCharacterOverview": "n", "Shove": "v",
    "ToggleInventory": "i", "ToggleSpells": "k", "Throw": "x", "Jump": "z", "ShortRest": "y",
    "ToggleTacticalCamera": "o", "ToggleReactions": "l", "TogglePartyCharacterView": "tab", "ToggleDualWielding": "r",
    "ToggleCombatMode": "u",
}
# The game's panels that answer inside another screen too, where a letter searches the list: these get Ctrl beside the plain key.
BESIDE = {"ToggleJournal": "j", "UIToggleAlchemy": "h", "ToggleInspiration": "p"}


def running():
    return subprocess.run(["pgrep", "-f", "Contents/MacOS/Baldur's Gate 3"], capture_output=True).returncode == 0


def identity():
    info = ET.parse(os.path.join(ROOT, "BG3Access/Mods/BG3Access/meta.lsx")).getroot().find(".//node[@id='ModuleInfo']")
    return {a.get("id"): a.get("value") for a in info.findall("attribute")}


def modules(tree):
    return tree.getroot().find(".//node[@id='Mods']/children")


def entry(children, folder):
    for node in children.findall("node[@id='ModuleShortDesc']"):
        if any(a.get("id") == "Folder" and a.get("value") == folder for a in node.findall("attribute")): return node
    return None


def keep(path):
    if os.path.exists(path) and not os.path.exists(path + KEPT): shutil.copy2(path, path + KEPT)


def save_order(tree):
    ET.indent(tree, "    ") if hasattr(ET, "indent") else None
    text = ET.tostring(tree.getroot(), encoding="unicode")
    with open(ORDER, "w", encoding="utf-8") as f: f.write('<?xml version="1.0" encoding="UTF-8"?>\n' + text + "\n")


def switch_on():
    me = identity()
    tree = ET.parse(ORDER)
    children = modules(tree)
    if children is None: raise SystemExit("modsettings.lsx has no list of mods; start the game once more")
    if entry(children, me["Folder"]) is not None: return print("Already in the load order.")
    keep(ORDER)
    node = ET.SubElement(children, "node", {"id": "ModuleShortDesc"})
    for name, kind, value in (("Folder", "LSString", me["Folder"]), ("MD5", "LSString", me.get("MD5", "")),
            ("Name", "LSString", me["Name"]), ("PublishHandle", "uint64", me.get("PublishHandle", "0")),
            ("UUID", "guid", me["UUID"]), ("Version64", "int64", me["Version64"])):
        ET.SubElement(node, "attribute", {"id": name, "type": kind, "value": value})
    save_order(tree)
    print("Switched on in the load order.")


def defaults(name):
    sys.path.insert(0, HERE)
    import lspk
    return lspk.extract(os.path.join(GAME, "Contents/Data/Engine.pak"), "PlayerProfiles/Eoc/" + name).decode("utf-8-sig")


def move_keys():
    fresh = not os.path.exists(KEYS)
    text = defaults("keyboard_1.json") if fresh else open(KEYS, encoding="utf-8-sig").read()
    moved, left = 0, []
    for action, key in {**MOVES, **BESIDE}.items():
        plain = r'("' + action + r'"\s*:\s*\[[^\]]*?)"key:' + re.escape(key) + '"'
        there = re.search('"' + action + r'"\s*:\s*\[[^\]]*"ctrl\+key:' + re.escape(key) + '"', text)
        n = 0
        if action in MOVES or not there:
            text, n = re.subn(plain, r'\1' + (f'"key:{key}", ' if action in BESIDE else "") + '"ctrl+key:' + key + '"', text)
        moved += n
        if not n and not there: left.append(action)
    if fresh:
        # The game takes this file as the whole set, so the controller's defaults go in as well.
        keys = json.loads(text)
        for action, bindings in json.loads(defaults("controller_1.json")).items():
            keys[action] = keys.get(action, []) + [b for b in bindings if b not in keys.get(action, [])]
        text = json.dumps(keys, indent=4)
    if not moved and not fresh: return print("The game's keys were already moved.")
    keep(KEYS)
    if fresh: open(KEYS + MADE, "w").write("made by tools/macos/install-mod.py\n")
    with open(KEYS, "w", encoding="utf-8") as f: f.write(text)
    print(f"{moved} actions of the game moved to Ctrl and their key.")
    if left: print("Left where the player put them: " + ", ".join(left))


def install():
    if not os.path.exists(ORDER): raise SystemExit("Start the game once first: there is no " + ORDER)
    os.makedirs(os.path.dirname(PACKAGE), exist_ok=True)
    subprocess.run([sys.executable, os.path.join(HERE, "build-pak.py"), PACKAGE], check=True)
    switch_on()
    move_keys()


def remove():
    if os.path.exists(ORDER):
        tree = ET.parse(ORDER)
        children = modules(tree)
        node = entry(children, identity()["Folder"]) if children is not None else None
        if node is not None:
            children.remove(node)
            save_order(tree)
            print("Taken out of the load order.")
    if os.path.exists(PACKAGE):
        os.remove(PACKAGE)
        print("Package removed.")
    if os.path.exists(KEYS + MADE):
        os.remove(KEYS + MADE)
        if os.path.exists(KEYS): os.remove(KEYS)
        print("The game's keys are its own defaults again.")
    elif os.path.exists(KEYS + KEPT):
        os.replace(KEYS + KEPT, KEYS)
        print("The game's keys are as they were before.")


def status():
    print("Player folder: " + ("there" if os.path.isdir(PLAYER) else "missing, start the game once"))
    print("Package: " + (f"{os.path.getsize(PACKAGE)} bytes" if os.path.exists(PACKAGE) else "not installed"))
    if os.path.exists(ORDER):
        children = modules(ET.parse(ORDER))
        print("Load order: " + ("switched on" if children is not None and entry(children, identity()["Folder"]) is not None else "not in it"))
    print("Keys: " + ("moved" if os.path.exists(KEYS) and '"ctrl+key:c"' in open(KEYS, encoding="utf-8-sig").read() else "the game's own"))


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "--install"
    if what == "--status": status()
    elif what not in ("--install", "--remove"): raise SystemExit(__doc__)
    elif running(): raise SystemExit("The game is running. Quit it first.")
    else: remove() if what == "--remove" else install()
