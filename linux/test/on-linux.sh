#!/bin/bash
# Tries LapDoc on a Linux computer that nobody is using, with stand-in screens. GitHub runs this: see .github/workflows/linux.yml.
# on-linux.sh closing|window|real|wayland runs one part, so the parts can run side by side. Pictures and logs go to linux/build/shots.
set -u; part=$1
cd "$(dirname "$0")/../.."; shots=$PWD/linux/build/shots; mkdir -p "$shots"; bad=0; mine=()
export GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 NO_AT_BRIDGE=1
check() { if "${@:2}"; then echo "ok  $1"; else echo "FAILED  $1"; bad=1; fi; }
shot() { import -window root "$shots/$1.png"; }
end() { kill "$1" 2>/dev/null; wait "$1" 2>/dev/null; }
apps=${XDG_DATA_HOME:-$HOME/.local/share}/applications; mkdir -p "$apps"
printf '[Desktop Entry]\nType=Application\nName=LapDoc dummy\nExec=gjs -m %s/linux/test/dummy.mjs\nIcon=accessories-text-editor\n' "$PWD" > "$apps/io.github.devadathanbijunath.LapDocDummy.desktop"

dummy() { gjs -m linux/test/dummy.mjs "$1" & pid=$!; sleep 4; }
if [ $part != wayland ]; then
Xvfb :7 -screen 0 1100x800x24 & mine+=($!); export DISPLAY=:7 GDK_BACKEND=x11; sleep 2
openbox & mine+=($!); sleep 1
if [ $part = closing ]; then
dummy plain;  check "an app closes when asked" gjs -m linux/test/closing.mjs closed; end $pid
dummy refuse; check "an app may say no, then yes" gjs -m linux/test/closing.mjs open closed; end $pid
dummy hide;   check "an app may stay in the background" gjs -m linux/test/closing.mjs background; end $pid

fi
wins() { eval "$(xdotool search --onlyvisible --name '^LapDoc$' getwindowgeometry --shell | head -5)"; [ "${WIDTH:-0}" -ge 900 ]; }      # the small window is only an apology
if [ $part = window ]; then for e in memory healthy several; do
  ${LAPDOC:-linux/lapdoc} --example $e > "$shots/$e.log" 2>&1 & pid=$!; sleep 7
  check "the window opens ($e)" wins; [ $e = memory ] && shot start
  xdotool key Return; sleep 2; shot "$e-checking"; sleep 6; shot "$e"; end $pid; cat "$shots/$e.log"
  check "the answer is on screen ($e)" [ "$(identify -format %k "$shots/$e.png")" -gt 500 ]
done; fi

if [ $part = real ]; then
dummy plain; app=$pid
${LAPDOC:-linux/lapdoc} > "$shots/real.log" 2>&1 & pid=$!; sleep 7
xdotool key Return; sleep 12; shot real
eval "$(xdotool search --onlyvisible --name '^LapDoc$' getwindowgeometry --shell | head -5)"; echo "window at $X,$Y ${WIDTH}x$HEIGHT"
# The dummy is alone on the bunny. Take hold of it and pull it away.
x=$((X + 203)); y=$((Y + ${GRAB:-440})); xdotool mousemove $x $y; sleep .5; xdotool mousedown 1
for i in $(seq 20); do xdotool mousemove $((x + i * 20)) $((y - i * 8)); sleep .03; done; shot dragging; xdotool mouseup 1; sleep 1.5; shot asking
xdotool key Tab Return; sleep 4; shot closing; check "dragging it off and saying yes really closes it" bash -c "! kill -0 $app 2>/dev/null"; sleep 9; shot after
xdotool key ctrl+d; sleep 1; shot details
# Save the picture through the real dialogs.
touch "$shots/before"; xdotool key ctrl+s; sleep 1; xdotool key Tab Tab Return; sleep 3; shot saving; xdotool key Return; sleep 2
saved=$(find "$HOME" "$PWD" -name 'Laptop check.png' -newer "$shots/before" 2>/dev/null | head -1); check "the picture is saved" test -s "$saved"; [ -n "$saved" ] && mv "$saved" "$shots/card.png"
echo "LapDoc and its helpers, share of one processor at rest:"; top -b -n 2 -d 5 | awk '/^top/{n++} n==2 && /gjs|WebKit/' | tee "$shots/cost.txt"
check "still running" kill -0 $pid; check "nothing went wrong inside" bash -c "! grep -E 'page:|check:|close:|JS ERROR' $shots/real.log"; end $pid; cat "$shots/real.log"; end $app
fi
if [ $part = cost ]; then      # share of one processor, while asleep and while a very sick bunny carries five things
  cost() { echo "cost  $1: $(top -b -n 2 -d 8 -w 200 -p "$(pgrep -d, -f 'share/lapdoc/lapdoc|WebKitWebProcess')" | awk '/^top/{n++} n==2 && /gjs|WebKitW/{c+=$9; m+=$6} END{print c "%, " int(m/1024) " MB with shared parts"}')"; }
  for what in asleep still busy; do ${LAPDOC:-linux/lapdoc} --example memory --measure $what > "$shots/cost.log" 2>&1 & pid=$!; sleep 13; cost $what; end $pid; done
  ${LAPDOC:-linux/lapdoc} --example memory > "$shots/cost.log" 2>&1 & pid=$!; sleep 6; xdotool key Return; sleep 8; cost "in front"; dummy plain; sleep 2; cost "another app in front"; kill $pid; pkill -f test/dummy.mjs
fi
for p in "${mine[@]}"; do kill $p; done; wait 2>/dev/null
fi

if [ $part = wayland ]; then
if command -v weston >/dev/null && systemctl --user is-system-running 2>/dev/null | grep -Eq 'running|degraded'; then
  unset DISPLAY; export WAYLAND_DISPLAY=lapdoc-0 GDK_BACKEND=wayland XDG_SESSION_TYPE=wayland
  weston --backend=headless --socket=lapdoc-0 > "$shots/weston.log" 2>&1 & w=$!; sleep 3
  systemd-run --user --scope --unit=app-gnome-io.github.devadathanbijunath.LapDocDummy-1.scope gjs -m linux/test/dummy.mjs refuse & sleep 6
  check "without seeing windows it finds the app and uses its Quit" gjs -m linux/test/closing.mjs open closed
  ${LAPDOC:-linux/lapdoc} --example memory > "$shots/wayland.log" 2>&1 & pid=$!; sleep 7; check "the window stays open there" kill -0 $pid; end $pid; cat "$shots/wayland.log"; end $w
else echo "FAILED  no Wayland or user session here"; bad=1; fi; fi
exit $bad
