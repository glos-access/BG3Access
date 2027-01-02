#!/bin/sh
# Starts Baldur's Gate 3 with BG3 Access. Nothing in the game's folder is changed.
# In Steam the game's launch options are this file's path and %command%, nothing before it and no quotes: Steam for
# the Mac takes the first word for the program. The installer puts them there; this path has no space for that reason.
support="$HOME/Library/Application Support/BG3Access"
app=
case ${1:-} in
    *.app|*.app/) app=${1%/}; shift ;;
    *.app/Contents/MacOS/*) app=${1%/Contents/MacOS/*}; shift ;;
esac
[ -n "$app" ] || app=$(cat "$support/game.txt" 2>/dev/null)
program="$app/Contents/MacOS/Baldur's Gate 3"
if [ ! -f "$program" ]; then
    osascript -e 'display alert "BG3 Access" message "Baldur'"'"'s Gate 3 was not found. Open BG3 Access and install it again."' >/dev/null 2>&1
    exit 1
fi
# The player's folder lies in Documents, which macOS may keep in iCloud: with little space free it moves saved games out of
# the Mac, and the game stood still for over a minute at "Continue" (2026-12-25). The mod and the two newest saved games
# are fetched while the game starts. Nothing waits for it, and a file that is there is left alone.
player="$HOME/Documents/Larian Studios/Baldur's Gate 3"
(
    ls -td "$player"/PlayerProfiles/*/Savegames/Story/*/ 2>/dev/null | head -n 2 | while IFS= read -r save; do
        find "$save" -type f -exec /usr/bin/brctl download {} \;
    done
    find "$player/Mods" -type f -name "BG3Access*.pak" -exec /usr/bin/brctl download {} \;
) >/dev/null 2>&1 </dev/null &
library="$support/library/libbg3access.dylib"
cd "$app/Contents/MacOS" || exit 1
# Without the library the game starts as it always did.
[ -f "$library" ] || exec "$program" "$@"
# With the two Steam variables the game does not hand itself over to Steam to be started once more. "-NoLauncher 1"
# skips Larian's start window. "arch" picks the Mac's own code, also when Steam itself runs translated.
exec /usr/bin/arch -arm64 -e SteamAppId=1086940 -e SteamGameId=1086940 -e DYLD_INSERT_LIBRARIES="$library" "$program" -NoLauncher 1 "$@"
