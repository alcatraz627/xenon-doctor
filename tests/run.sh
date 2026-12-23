#!/bin/bash
# The three checks before calling a change done.
#
#   tests/run.sh            self-test, snapshots, live smoke test
#   tests/run.sh --no-live  skip the live launch (a Mac where a copy must keep running)
#
# 1. --self-test: the decision logic (parser, pad lookup, classifier, updater, shortcuts).
# 2. --snapshot: every surface drawn in each state, lit and at rest, in light and dark. Read the
#    PNGs it prints the folder of; a missing or collapsed image fails here.
# 3. Live: launches the built app with --no-repairs (so launchd, Steam and the key
#    mapper are left alone), checks it stays up, that a second launch hands over to it
#    and exits, then quits it.
set -uo pipefail
cd "$(dirname "$0")/.."

APP="XenonDoctor.app"
BIN="${APP}/Contents/MacOS/XenonDoctor"
fails=0
ok()   { echo "  ok   $1"; }
fail() { echo "  FAIL $1"; fails=$((fails + 1)); }

test -x "${BIN}" || { echo "build first: ./build.sh"; exit 2; }

echo "-- self-test"
if "${BIN}" --self-test; then ok "self-test"; else fail "self-test"; fi
# The same program outside its app, as the build folder has it, must still be the same app.
BARE=".build/release/XenonDoctor"
if "${BARE}" --self-test; then ok "self-test outside the app"; else fail "self-test outside the app"; fi

echo "-- snapshots"
SNAP="${TMPDIR:-/tmp}/xenon-snapshots"
if "${BIN}" --snapshot "${SNAP}"; then
    n=$(find "${SNAP}" -name '*.png' -size +2k | wc -l | tr -d ' ')
    if [[ "${n}" -ge 106 ]]; then ok "${n} snapshots in ${SNAP}"; else fail "only ${n} snapshots drawn"; fi
else
    fail "snapshot"
fi

if [[ "${1:-}" == "--no-live" ]]; then echo "-- live skipped"; exit "${fails}"; fi

echo "-- live"
if pgrep -f "Contents/MacOS/XenonDoctor" >/dev/null; then
    echo "  skip a copy is already running; quit it or pass --no-live"
    exit "${fails}"
fi
"${BIN}" --no-repairs >/dev/null 2>&1 &
pid=$!
sleep 4
if kill -0 "${pid}" 2>/dev/null; then ok "app stays up"; else fail "app exited at launch"; fi
second="$("${BIN}" --no-repairs 2>&1)"
if [[ "${second}" == *"already running"* ]]; then ok "a second launch hands over and exits"; else fail "second launch: ${second}"; fi
if [[ "$(pgrep -f "Contents/MacOS/XenonDoctor" | wc -l | tr -d ' ')" == "1" ]]; then ok "one copy running"; else fail "more than one copy running"; fi
kill "${pid}" 2>/dev/null
wait "${pid}" 2>/dev/null
echo "${fails} failure(s)"
exit "${fails}"
