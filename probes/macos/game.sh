#!/bin/bash
# game.sh start [game arguments]: starts the Mac game with our library in the silent test mode (T= for the normal one)
# game.sh continue: the same, and loads the newest savegame. game.sh stop: ends the game started here. game.sh alive
R=$(cd "$(dirname "$0")/../.." && pwd); W=$R/build/macos/test; mkdir -p "$W"
case $1 in
start|continue) what=$1; shift
  pgrep -f "MacOS/Baldur's Gate 3" >/dev/null && { echo "a game is already running"; exit 1; }
  [ $what = continue ] && set -- -continueGame "$@"
  rm -f "$W/game.pid" "$W/game.exit"
  ( [ "${T-1}" ] && export BG3ACCESS_TEST=1; "$R/tools/macos/start-game.sh" "$@" > "$W/game-out.txt" 2>&1 & echo $! > "$W/game.pid"; wait $!; echo $? > "$W/game.exit" ) > /dev/null 2>&1 &
  sleep 0.3; echo "started $(cat "$W/game.pid")";;
stop) p=$(cat "$W/game.pid"); kill -TERM $p 2>/dev/null; for i in 1 2 3 4 5 6; do kill -0 $p 2>/dev/null || break; sleep 1; done
  kill -0 $p 2>/dev/null && kill -KILL $p; sleep 0.5; kill -0 $p 2>/dev/null && echo "still there" || echo "ended";;
alive) kill -0 $(cat "$W/game.pid") 2>/dev/null && echo "running $(ps -p $(cat "$W/game.pid") -o etime=,rss=,pcpu=)" || echo "not running, exit $(cat "$W/game.exit" 2>/dev/null)";;
*) sed -n 2,3p "$0";;
esac
