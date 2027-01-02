#!/bin/bash
# loose.sh on: the running or next silent test game takes the Lua files of this folder instead of the installed package's
# loose.sh off: takes them away again. Always do that at the end: loose files win over the next package.
R=$(cd "$(dirname "$0")/../.." && pwd); F="$HOME/Library/Application Support/BG3Access/Script Extender/A11y"
case $1 in
on) [ -d "$F" ] || { echo "no folder yet: start the game first"; exit 1; }; cp "$R"/lua/a11y-*.lua "$F/" && echo "$(ls "$F"/a11y-*.lua | wc -l | tr -d ' ') loose modules";;
off) rm -f "$F"/a11y-*.lua; echo "none left: $(ls "$F" | grep -c '^a11y-.*lua$')";;
*) sed -n 2,3p "$0";;
esac
