#!/bin/bash
# Tries LapDoc on a Linux computer that nobody is using, with stand-in screens. GitHub runs this: see .github/workflows/linux.yml.
# Pictures and logs go to linux/build/shots.
set -u
cd "$(dirname "$0")/../.."; shots=$PWD/linux/build/shots; mkdir -p "$shots"; bad=0; mine=()
export GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 NO_AT_BRIDGE=1
check() { if "${@:2}"; then echo "ok  $1"; else echo "FAILED  $1"; bad=1; fi; }
shot() { import -window root "$shots/$1.png"; }
end() { kill "$1" 2>/dev/null; wait "$1" 2>/dev/null; }
apps=${XDG_DATA_HOME:-$HOME/.local/share}/applications; mkdir -p "$apps"
printf '[Desktop Entry]\nType=Application\nName=LapDoc dummy\nExec=gjs -m %s/linux/test/dummy.mjs\nIcon=accessories-text-editor\n' "$PWD" > "$apps/io.github.devadathanbijunath.LapDocDummy.desktop"

echo "--- an X11 desktop"
Xvfb :7 -screen 0 1100x800x24 & mine+=($!); export DISPLAY=:7 GDK_BACKEND=x11; sleep 2
openbox & mine+=($!); sleep 1
dummy() { gjs -m linux/test/dummy.mjs "$1" & pid=$!; sleep 5; }
dummy plain;  check "an app closes when asked" gjs -m linux/test/closing.mjs closed; end $pid
dummy refuse; check "an app may say no, then yes" gjs -m linux/test/closing.mjs open closed; end $pid
dummy hide;   check "an app may stay in the background" gjs -m linux/test/closing.mjs background; end $pid

wins() { xdotool search --onlyvisible --name '^LapDoc$' >/dev/null; }
for e in memory healthy several; do
  ${LAPDOC:-linux/lapdoc} --example $e > "$shots/$e.log" 2>&1 & pid=$!; sleep 7
  check "the window opens ($e)" wins; [ $e = memory ] && shot start
  xdotool key Return; sleep 2; shot "$e-checking"; sleep 6; shot "$e"; end $pid; cat "$shots/$e.log"
done

dummy plain; app=$pid
${LAPDOC:-linux/lapdoc} > "$shots/real.log" 2>&1 & pid=$!; sleep 7
xdotool key Return; sleep 12; shot real
eval "$(xdotool search --onlyvisible --name '^LapDoc$' getwindowgeometry --shell | head -5)"; echo "window at $X,$Y ${WIDTH}x$HEIGHT"
if [ -n "${GRAB:-}" ]; then
  set -- $GRAB; x=$((X + $1)); y=$((Y + $2)); xdotool mousemove $x $y; sleep .5; xdotool mousedown 1
  for i in $(seq 20); do xdotool mousemove $((x + i * 20)) $((y - i * 3)); sleep .03; done; shot dragging; xdotool mouseup 1; sleep 1.5; shot asking
  xdotool key Tab Return; sleep 5; check "dragging it off and saying yes really closes it" bash -c "! kill -0 $app 2>/dev/null"; sleep 9; shot after
fi
echo "LapDoc and its helpers, share of one processor at rest:"; top -b -n 2 -d 5 | awk '/^top/{n++} n==2 && /gjs|WebKit/' | tee "$shots/cost.txt"
kill -0 $pid; check "still running" kill -0 $pid; end $pid; cat "$shots/real.log"; end $app
for p in "${mine[@]}"; do kill $p; done; wait 2>/dev/null

if command -v weston >/dev/null && systemctl --user is-system-running 2>/dev/null | grep -Eq 'running|degraded'; then
  echo "--- a Wayland desktop"
  unset DISPLAY; export WAYLAND_DISPLAY=lapdoc-0 GDK_BACKEND=wayland XDG_SESSION_TYPE=wayland
  weston --backend=headless --socket=lapdoc-0 > "$shots/weston.log" 2>&1 & w=$!; sleep 3
  systemd-run --user --scope --unit=app-gnome-io.github.devadathanbijunath.LapDocDummy-1.scope gjs -m linux/test/dummy.mjs refuse & sleep 6
  check "without seeing windows it finds the app and uses its Quit" gjs -m linux/test/closing.mjs open closed
  ${LAPDOC:-linux/lapdoc} --example memory > "$shots/wayland.log" 2>&1 & pid=$!; sleep 7; check "the window stays open there" kill -0 $pid; end $pid; cat "$shots/wayland.log"; end $w
else echo "no Wayland test here"; fi
exit $bad
