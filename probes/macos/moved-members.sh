#!/bin/bash
# moved-members.sh: classes of the port whose first member the Mac's compiler moved, because an empty base would lie
# twice at one address. Three nested std::variant types and one of the library's own are known.
. "$(dirname "$0")/port-flags.sh"; T=$B/moved-members.cpp
{ echo '#include <stdafx.h>'; for h in Symbols EntitySystem UI GameState Net Resources Level Ai Input Controllers/Input Osiris RootTemplates Misc TranslatedString Stats/Stats Stats/Prototype Dialog Physics; do echo "#include <GameDefinitions/$h.h>"; done
  (cd "$P/BG3Extender" && ls GameDefinitions/Components/*.h GameDefinitions/Controllers/*.h GameDefinitions/*.h) | sed 's/.*/#include <&>/'; } > "$T"
clang++ "${FLAGS[@]}" -Xclang -fdump-record-layouts-complete -fsyntax-only "$T" 2>/dev/null | python3 "$R/probes/macos/moved-members.py"
