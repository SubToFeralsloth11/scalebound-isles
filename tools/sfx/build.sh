#!/bin/bash
# Renders the game's sounds in a headless SoundCraft, then shuts SoundCraft down whatever happens.
# - SoundCraft runs with no settings folder, so a build never writes autosaves or touches the
#   app's preferences.
# - soundcraft_sfx.py asks SoundCraft to quit; the trap force-kills it if it does not.
# Run it through the machine-wide queue: ~/.agents/bin/heavy 900 tools/sfx/build.sh [--only name ...]
set -u
DIR=$(cd "$(dirname "$0")" && pwd)
PORT=47131
APP=/Applications/SoundCraft.app/Contents/MacOS/SoundCraft

SOUNDCRAFT_CONFIG_DIR="" SOUNDCRAFT_NO_PREFS=1 "$APP" --no-audio --control "$PORT" \
	>/tmp/soundcraft-scalebound.log 2>&1 &
SC_PID=$!
cleanup() {
	for _ in $(seq 10); do
		kill -0 "$SC_PID" 2>/dev/null || return
		sleep 0.5
	done
	kill -9 "$SC_PID" 2>/dev/null
	wait "$SC_PID" 2>/dev/null
}
trap cleanup EXIT

for _ in $(seq 60); do
	nc -z 127.0.0.1 "$PORT" 2>/dev/null && break
	sleep 0.5
done

perl -e 'alarm 850; exec @ARGV' python3 "$DIR/soundcraft_sfx.py" --port "$PORT" "$@"
STATUS=$?
[ "$STATUS" -ne 0 ] && echo "build failed or timed out (exit $STATUS)" >&2
exit "$STATUS"
