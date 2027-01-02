#!/usr/bin/env python3
"""tools/check-lang.ps1 for a Mac without PowerShell: the same rules, the same messages.

Usage: python3 tools/macos/check-lang.py    (exit code 1 when a rule is broken)
"""
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[2]
MOD = ROOT / "BG3Access/Mods/BG3Access"
STRICT, LOOSE = ["Russian"], ["German", "Polish", "French", "Korean"]
errors, texts = set(), {}


def arguments(text):
    return sorted(set(re.findall(r"\[(\d+)\]", text)))


for language in ["English"] + STRICT + LOOSE:
    entries = {}
    for entry in ET.parse(MOD / "Localization" / language / "bg3access.xml").getroot().iter("content"):
        handle, text = entry.get("contentuid") or "", entry.text or ""
        if not re.fullmatch(r"BG3Access[A-Za-z0-9]+", handle):
            errors.add(f"{language} invalid mod handle: {handle}")
        if handle in entries:
            errors.add(f"{language} duplicate handle: {handle}")
        if int(entry.get("version") or 0) < 1:
            errors.add(f"{language} invalid version: {handle}")
        if not text:
            errors.add(f"{language} empty text: {handle}")
        entries[handle] = text
    texts[language] = entries

english, missing = texts["English"], {language: [] for language in LOOSE}
for language in STRICT + LOOSE:
    for handle, text in english.items():
        if handle not in texts[language]:
            if language in missing:
                missing[language].append(handle)
            else:
                errors.add(f"Missing {language} handle: {handle}")
        elif arguments(text) != arguments(texts[language][handle]):
            errors.add(f"{language} different argument numbers: {handle}")
    for handle in texts[language]:
        if handle not in english:
            errors.add(f"Missing English handle for {language}: {handle}")

references = set()
for file in sorted((ROOT / "lua").glob("*.lua")) + sorted((MOD / "ScriptExtender/Lua").glob("Bootstrap*.lua")):
    source = file.read_text(encoding="utf-8")
    for key, text in re.findall(r'\bT\("([^"]+)"\s*,\s*"((?:[^"\\]|\\.)*)"\)', source):
        if re.search(r"%[-+ #0-9.]*[cdiouxXeEfgGqs]", text):
            errors.add(f"{file.name} formatted native message needs F instead of T: {key}")
    for key in re.findall(r'\b(?:T|F|(?:host|h|H)\.(?:translate|format)|(?:G\.)?Lang\.t)\("([^"]+)"\s*,', source):
        if re.match(r"h[0-9a-f]{8}g", key):
            continue
        references.add("BG3Access" + key)
        if "BG3Access" + key not in english:
            errors.add(f"{file.name} missing native resource: BG3Access{key}")

# Keys put together from an engine or config name.
for key in re.findall(r'bind\("([^"]+)"', (ROOT / "lua/a11y-world-keys.lua").read_text(encoding="utf-8")):
    if "BG3AccessWorldBinding" + key not in english:
        errors.add(f"Missing navigation binding: BG3AccessWorldBinding{key}")
for key in re.findall(r'M\.plural\([^\r\n]*?, "([^"]+)",', (ROOT / "lua/a11y-pad.lua").read_text(encoding="utf-8")):
    for form in ("One", "Few", "Many"):
        if f"BG3AccessCount{key}{form}" not in english:
            errors.add(f"Missing count form: BG3AccessCount{key}{form}")

if errors:
    print("\n".join(sorted(errors)))
    sys.exit(1)
for language, handles in missing.items():
    if handles:
        print(f"{language} lacks {len(handles)} handle(s), spoken in English until translated: {', '.join(sorted(handles))}")
print(f"Native localization OK: {len(english)} matching English/Russian handles, {len(references)} static mod references, "
      "numbered arguments match.")
