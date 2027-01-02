#!/bin/bash
# virtual-calls.sh [all]: lists all calls of the Mac port through tables of virtual functions and compares them with the
# game's tables; about 40 seconds. Shows what does not fit by name; "all" shows every call.
. "$(dirname "$0")/port-flags.sh"; O=$B/virtual-calls; mkdir -p "$O"; rm -f "$O"/*.txt; export PORT=$P
C=/Library/Developer/CommandLineTools/usr/lib
[ "$O/virtual-calls" -nt "$R/probes/macos/virtual-calls.cpp" ] || clang++ -std=c++20 -O1 -w "$R/probes/macos/virtual-calls.cpp" $C/libclang.dylib -Wl,-rpath,$C -o "$O/virtual-calls" || exit 1
EXTRA=(-isysroot "$(xcrun --show-sdk-path)" -resource-dir "$(clang++ -print-resource-dir)")
{ grep -oE 'ClCompile Include="[^"]+"' "$P/BG3Extender/BG3Extender.vcxproj" | sed 's/.*="//; s/"//; s#\\#/#g' | grep -vE '^\.\.|tinyxml2|dllmain|DWriteWrapper|CrashReporter|stdafx' | sed "s#^#$P/BG3Extender/#"; ls "$P"/macos/*.cpp; } > "$O/files"
one() { "$O/virtual-calls" "$1" "${FLAGS[@]}" "${EXTRA[@]}" > "$O/$(echo "${1#$P/}" | tr / _).txt" 2>> "$O/errors"; }
: > "$O/errors"; while read -r f; do one "$f" & while [ $(jobs -r | wc -l) -ge 3 ]; do sleep 0.1; done; done < "$O/files"; wait
grep 'errors in' "$O/errors"; python3 "$R/probes/macos/virtual-calls.py" "$O" $1
