#!/bin/sh
# Starts the Mac game with our library, for tests. Nothing in the game's folder is changed.
#   tools/macos/start-game.sh [arguments for the game, for example -continueGame]
# Steam has to run. BG3ACCESS_LIBRARY names another library than the one just built.
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd)
library=${BG3ACCESS_LIBRARY:-$here/build/macos/se-build/libbg3access.dylib}
app=${BG3ACCESS_GAME:-$HOME/Library/Application Support/Steam/steamapps/common/Baldurs Gate 3/Baldur\'s Gate 3.app}
program="$app/Contents/MacOS/Baldur's Gate 3"
[ -f "$program" ] || { echo "The game is not there: $program" >&2; exit 1; }
[ -f "$library" ] || { echo "Build the library first: $library" >&2; exit 1; }
# A copy of its own for every start: a new build must not change the library under a running game.
copy="$HOME/Library/Application Support/BG3Access/library"
mkdir -p "$copy"
for file in "$library" "$(dirname "$library")/libprism.dylib"; do
    [ -f "$file" ] || { echo "Missing: $file" >&2; exit 1; }
    rm -f "$copy/$(basename "$file")"
    cp "$file" "$copy/"
done
library="$copy/$(basename "$library")"
cd "$app/Contents/MacOS"
# With the two Steam variables set the game does not hand itself over to Steam to be started once more.
# "-NoLauncher 1" skips Larian's start window for this start only; macOS reads it like a setting.
exec env SteamAppId=1086940 SteamGameId=1086940 DYLD_INSERT_LIBRARIES="$library" "$program" -NoLauncher 1 "$@"
