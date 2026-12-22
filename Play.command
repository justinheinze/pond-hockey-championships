#!/bin/zsh
# Finder launcher. A stalled CoreAudio startup happens before the scene loads.
set -u
cd "${0:A:h}" || exit 1
engine="/Applications/Godot.app/Contents/MacOS/Godot"
if [[ ! -x "$engine" ]]; then
  engine="$(command -v godot)" || { echo 'Install Godot 4.8 to play.'; exit 1; }
fi
if [[ ! -f .godot/global_script_class_cache.cfg ]]; then
  "$engine" --headless --path . --import || exit 1
fi
if [[ "${1:-}" == --silent ]]; then
  shift
  exec "$engine" --path . --audio-driver Dummy "$@"
fi
log="$(mktemp -t warming-house-hockey)" || exit 1
trap 'rm -f "$log"' EXIT
echo 'Starting Warming House Hockey…'
"$engine" --path . "$@" >"$log" 2>&1 &
game_pid=$!
for attempt in {1..100}; do
  if ! kill -0 "$game_pid" 2>/dev/null || grep -q 'Warming House Hockey ready' "$log"; then
    wait "$game_pid"
    result=$?
    cat "$log"
    exit "$result"
  fi
  sleep 0.1
done
# Only stop the child this launcher created, and never interrupt active play.
if kill -0 "$game_pid" 2>/dev/null && ! grep -q 'Warming House Hockey ready' "$log"; then
  echo 'Startup timed out. Retrying without audio.'
  kill -TERM "$game_pid"
  sleep 0.4
  if kill -0 "$game_pid" 2>/dev/null; then kill -KILL "$game_pid"; fi
  wait "$game_pid" 2>/dev/null
  cat "$log"
  rm -f "$log"
  exec "$engine" --path . --audio-driver Dummy "$@"
fi
wait "$game_pid"
