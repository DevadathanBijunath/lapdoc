#!/bin/bash
# Tries LapDoc on a Linux computer that nobody is using, with stand-in screens.
# GitHub runs this: see .github/workflows/linux.yml.
#
#   on-linux.sh closing   asks a test window to close, in four ways
#   on-linux.sh window    opens the window with example readings
#   on-linux.sh real      drags the test window off the bunny, and saves the picture
#   on-linux.sh cost      how much of the processor LapDoc itself needs
#   on-linux.sh wayland   the same questions under Wayland
#
# Each runs alone, so they can run side by side. Pictures and logs go to linux/build/shots.
set -u
part=$1
cd "$(dirname "$0")/../.."
shots=$PWD/linux/build/shots
mkdir -p "$shots"
lapdoc=${LAPDOC:-linux/lapdoc}
run_test="${LAPDOC_GJS:-gjs} -m $PWD/linux/test/closing.mjs"      # the Flatpak runs this inside its box
bad=0
mine=()                                        # programs to stop at the end
export GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 NO_AT_BRIDGE=1

# ---- helpers

# check "what should be true" command...
check() {
  if "${@:2}"; then
    echo "ok  $1"
  else
    echo "FAILED  $1"
    bad=1
  fi
}

shot() { import -window root "$shots/$1.png"; }

end() {
  kill "$1" 2>/dev/null
  ${LAPDOC_STOP:-true}                         # a Flatpak goes on without the program that started it
  wait "$1" 2>/dev/null
}

# Opens the test window. Its number is then in $pid.
dummy() {
  gjs -m linux/test/dummy.mjs "$1" &
  pid=$!
  sleep 4
}

# Finds LapDoc's window, and sets X, Y, WIDTH and HEIGHT.
find_window() {
  eval "$(xdotool search --onlyvisible --name '^LapDoc$' getwindowgeometry --shell | head -5)"
}

# The colour of the sky in LapDoc's window. A question makes it darker.
sky() { import -window root -crop "1x1+$((X + 40))+$((Y + 90))" -depth 8 txt:- | tail -1 | grep -o '#[0-9A-F]*'; }

# The small window is only an apology.
big_window() {
  find_window
  [ "${WIDTH:-0}" -ge 700 ]
}

# ---- the parts

try_closing() {
  dummy plain
  check "an app closes when asked" $run_test closed
  end $pid
  dummy refuse
  check "an app may say no, then yes" $run_test open closed
  end $pid
  dummy hide
  check "an app may stay in the background" $run_test background
  end $pid
  dummy frozen
  check "a frozen app can be forced to quit after asking" $run_test open --force
  check "it is really gone" bash -c "! kill -0 $pid 2>/dev/null"
  end $pid
  dummy frozen
  check "a frozen app can be forced to quit right away" $run_test forced
  check "it is really gone" bash -c "! kill -0 $pid 2>/dev/null"
  end $pid
}

try_window() {
  local example
  for example in memory healthy several; do
    $lapdoc --example $example > "$shots/$example.log" 2>&1 &
    pid=$!
    sleep 7
    check "the window opens ($example)" big_window
    [ $example = memory ] && shot start
    xdotool key Return
    sleep 2
    shot "$example-checking"
    sleep 6
    shot "$example"
    end $pid
    cat "$shots/$example.log"
    # A window that stayed empty has only a few colours.
    check "the answer is on screen ($example)" [ "$(identify -format %k "$shots/$example.png")" -gt 500 ]
  done
}

# Takes the thing off the bunny's head and drops it far away.
drag_off() {
  local x=$((X + 167)) y=$((Y + ${GRAB:-363})) i
  xdotool mousemove $x $y
  sleep .5
  xdotool mousedown 1
  for i in $(seq 20); do
    xdotool mousemove $((x + i * 20)) $((y - i * 8))
    sleep .03
  done
  shot dragging
  xdotool mouseup 1
  sleep 1.5
}

try_real() {
  local app try calm saved
  dummy plain
  app=$pid
  $lapdoc > "$shots/real.log" 2>&1 &
  pid=$!
  sleep 7
  xdotool key Return
  sleep 15                                     # the check, and the bunny has to land again
  shot real
  check "the window opens" big_window
  if [ $bad = 1 ]; then
    cat "$shots/real.log"
    end $pid
    end $app
    return
  fi
  echo "window at $X,$Y ${WIDTH}x$HEIGHT"

  # The dummy is alone on the bunny. Now and then the bunny hops, and then a hand can miss it.
  calm=$(sky)
  for try in 1 2 3; do
    drag_off
    [ "$(sky)" != "$calm" ] && break
    echo "missed it, try $try"
    sleep 2
  done
  shot asking
  xdotool key Tab Return
  sleep 4
  shot closing
  check "dragging it off and saying yes really closes it" bash -c "! kill -0 $app 2>/dev/null"
  sleep 9
  shot after
  xdotool key ctrl+d
  sleep 1
  shot details

  # Save the picture through the real dialogs.
  touch "$shots/before"
  xdotool key ctrl+s
  sleep 1
  xdotool key Tab Tab Return
  sleep 3
  shot saving
  xdotool key Return
  sleep 2
  saved=$(find "$HOME" "$PWD" -name 'Laptop check.png' -newer "$shots/before" 2>/dev/null | head -1)
  check "the picture is saved" test -s "$saved"
  [ -n "$saved" ] && mv "$saved" "$shots/card.png"

  echo "LapDoc and its helpers, share of one processor at rest:"
  top -b -n 2 -d 5 | awk '/^top/{n++} n==2 && /gjs|WebKit/' | tee "$shots/cost.txt"
  check "still running" kill -0 $pid
  check "nothing went wrong inside" \
    bash -c "! grep -E 'page:|check:|close:|JS ERROR' $shots/real.log"
  end $pid
  cat "$shots/real.log"
  end $app
}

# cost "what it is doing" : prints the share of one processor, and the memory.
cost() {
  local pids sum
  pids=$(pgrep -d, -f 'share/lapdoc/lapdoc|WebKitWebProcess')
  sum='/^top/{n++} n==2 && /gjs|WebKitW/{c+=$9; m+=$6}
    END{print c "%, " int(m/1024) " MB with shared parts"}'
  echo "cost  $1: $(top -b -n 2 -d 8 -w 200 -p "$pids" | awk "$sum")"
}

try_cost() {
  local what
  # Asleep, still, and while a very sick bunny carries five things.
  for what in asleep still busy; do
    $lapdoc --example memory --measure $what > "$shots/cost.log" 2>&1 &
    pid=$!
    sleep 13
    cost $what
    end $pid
  done
  $lapdoc --example memory > "$shots/cost.log" 2>&1 &
  pid=$!
  sleep 6
  xdotool key Return
  sleep 8
  cost "in front"
  dummy plain
  sleep 2
  cost "another app in front"
  kill $pid
  pkill -f test/dummy.mjs
}

try_wayland() {
  local weston
  if ! command -v weston >/dev/null ||
    ! systemctl --user is-system-running 2>/dev/null | grep -Eq 'running|degraded'; then
    echo "FAILED  no Wayland or user session here"
    bad=1
    return
  fi
  unset DISPLAY
  export WAYLAND_DISPLAY=lapdoc-0 GDK_BACKEND=wayland XDG_SESSION_TYPE=wayland
  weston --backend=headless --socket=lapdoc-0 > "$shots/weston.log" 2>&1 &
  weston=$!
  sleep 3
  # In a unit of its own, the way a real desktop starts apps.
  systemd-run --user --scope --unit=app-gnome-io.github.devadathanbijunath.LapDocDummy-1.scope \
    gjs -m linux/test/dummy.mjs refuse &
  sleep 6
  check "without seeing windows it finds the app and uses its Quit" \
    $run_test open closed
  $lapdoc --example memory > "$shots/wayland.log" 2>&1 &
  pid=$!
  sleep 7
  check "the window stays open there" kill -0 $pid
  end $pid
  cat "$shots/wayland.log"
  end $weston
}

# ---- run one

# The test window needs to be an installed app, with a name and a picture.
apps=${XDG_DATA_HOME:-$HOME/.local/share}/applications
mkdir -p "$apps"
cat > "$apps/io.github.devadathanbijunath.LapDocDummy.desktop" <<D
[Desktop Entry]
Type=Application
Name=LapDoc dummy
Exec=gjs -m $PWD/linux/test/dummy.mjs
Icon=accessories-text-editor
D

if [ "$part" = wayland ]; then
  try_wayland
else
  Xvfb :7 -screen 0 1100x800x24 &              # a screen nobody sees
  mine+=($!)
  export DISPLAY=:7 GDK_BACKEND=x11
  sleep 2
  openbox &                                    # a window manager, so that windows can be closed
  mine+=($!)
  sleep 1
  case $part in
    closing) try_closing ;;
    window) try_window ;;
    real) try_real ;;
    cost) try_cost ;;
  esac
  for program in "${mine[@]}"; do kill "$program"; done
  wait 2>/dev/null
fi
exit $bad
