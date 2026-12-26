#!/bin/bash
# Plays the iPhone app on simulated phones: an iPhone SE (home button, short screen), the newest plain iPhone (Dynamic
# Island, home bar), and the iPhone Duo opened out (with duoctl, see .github/duoctl/README.md).
# The playing itself is ios/UITests/PlayTest.swift. PHONE=iphone-se (or -new, -duo) plays on that one only.
# usage: bash .github/ios-test.sh <derived data folder> <results folder>
DD="$1"; OUT="$PWD/${2:-ios-results}"; HERE="$(cd "$(dirname "$0")" && pwd)"
RUNFILE=$(ls "$DD"/Build/Products/*.xctestrun | head -1)
note() { echo "$*" | tee -a "$OUT/notes.txt"; echo "::notice title=iphone::$(echo "$*" | tr -d '\r' | cut -c1-900)"; }
xcrun simctl list runtimes -j > "$OUT/runtimes.json"; xcrun simctl list devicetypes -j > "$OUT/devicetypes.json"
PLAN=$(python3 - "$OUT/runtimes.json" "$OUT/devicetypes.json" <<'PY'
import json, re, sys
runtimes = [r for r in json.load(open(sys.argv[1]))["runtimes"] if r.get("isAvailable") and r["name"].startswith("iOS")]
runtimes.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
types = {t["name"]: t["identifier"] for t in json.load(open(sys.argv[2]))["devicetypes"]}
def runtime_for(t):
    ok = [r for r in runtimes if any(d.get("identifier") == t for d in r.get("supportedDeviceTypes", []))]
    return (ok or runtimes)[-1]["identifier"]
se = [n for n in ("iPhone SE (3rd generation)", "iPhone SE (2nd generation)") if n in types]
plain = sorted((n for n in types if re.fullmatch(r"iPhone \d+", n)), key=lambda n: int(n.split()[1]))
duo = sorted(n for n in types if "Duo" in n)
for name, pick in (("iphone-se", se[:1]), ("iphone-new", plain[-1:]), ("iphone-duo", duo[:1])):
    if pick: print(f"{name}:{types[pick[0]]}:{runtime_for(types[pick[0]])}")
PY
)
note "phones: $(echo "$PLAN" | tr '\n' ' ')"
play() {   # name, simulator
  local D="$OUT/$1"; mkdir -p "$D"
  xcrun simctl uninstall "$2" com.stephenseachord.crystalinvasion > /dev/null 2>&1      # each run starts as a new player
  TEST_RUNNER_CI_OUT="$D" TEST_RUNNER_CI_PLAIN="$([ "$1" = iphone-new ] && echo 1)" perl -e "alarm 480; exec @ARGV" xcodebuild test-without-building -xctestrun "$RUNFILE" -destination "id=$2" -resultBundlePath "$D/run.xcresult" > "$D/test.log" 2>&1
  local rc=$?; rm -rf "$D/run.xcresult"
  note "$1: test ended ($rc)"
  while IFS= read -r l; do note "$1: $l"; done < <(cat "$D/ui.txt" 2> /dev/null)
  while IFS= read -r l; do note "$1: $l"; done < <(grep -E "^(app: |page |music |FAIL)" "$D/page.txt" 2> /dev/null | cut -c1-600)
  note "$1: last state: $(grep '^state ' "$D/page.txt" 2> /dev/null | grep '"state":"play"' | tail -1 | cut -c1-500)"
  grep -E "error:|failed" "$D/test.log" | head -5 | while IFS= read -r l; do note "$1: $l"; done
}
# Played, left for another app, closed, and opened again, without Apple's test tool (which can stall on these slow machines):
# the menu must come up again and offer Continue, and Continue must bring the game back.
restart() {   # name, simulator
  local D="$OUT/$1" APP=com.stephenseachord.crystalinvasion n
  until_line() { local i; for i in $(seq 1 120); do grep -q "$2" "$1" 2> /dev/null && return 0; sleep 1; done; return 1; }
  xcrun simctl terminate "$2" $APP > /dev/null 2>&1
  for n in 1 2; do
    SIMCTL_CHILD_CI_TEST=1 SIMCTL_CHILD_CI_PLAIN=2 SIMCTL_CHILD_CI_LOG="$D/restart-$n.txt" xcrun simctl launch "$2" $APP > /dev/null
    until_line "$D/restart-$n.txt" "^menu after" || note "$1: opening $n: FAIL no menu in two minutes"
    sleep 3; xcrun simctl io "$2" screenshot "$D/restart-$n-menu.png" > /dev/null 2>&1
    until_line "$D/restart-$n.txt" '"state":"play"' || note "$1: opening $n: FAIL the game did not start"
    sleep 5; xcrun simctl io "$2" screenshot "$D/restart-$n-game.png" > /dev/null 2>&1
    note "$1: opening $n: $(grep '^menu after' "$D/restart-$n.txt") | $(grep '"state":"play"' "$D/restart-$n.txt" | tail -1 | cut -c1-120)"
    xcrun simctl launch "$2" com.apple.Preferences > /dev/null; sleep 6
    xcrun simctl terminate "$2" $APP; sleep 2
  done
}
# The iPhone Duo opened out: Apple's test tool can't see its inner screen, so the game is started there by itself (CI_PLAIN=2:
# no questions, and it presses Play) with a picture of the menu and of the game, sideways and upright.
duo() {
  local D="$OUT/iphone-duo-open" C="python3 $HERE/duoctl/duoctl -d $1"; mkdir -p "$D"
  xcrun simctl install "$1" "$DD/Build/Products/Debug-iphonesimulator/CrystalInvasion.app"
  $C open --duration 1.5 > "$D/open.txt" 2>&1 || { note "iphone-duo: could not open it out: $(tail -1 "$D/open.txt")"; return; }
  sleep 3
  SIMCTL_CHILD_CI_TEST=1 SIMCTL_CHILD_CI_PLAIN=2 SIMCTL_CHILD_CI_LOG="$D/page.txt" xcrun simctl launch "$1" com.stephenseachord.crystalinvasion > /dev/null
  sleep 12; $C screenshot "$D/1-menu.png" > /dev/null 2>&1; sleep 14; $C screenshot "$D/2-playing.png" > /dev/null 2>&1
  $C rotate portrait > "$D/turn.txt" 2>&1; sleep 4; $C screenshot "$D/3-upright.png" > /dev/null 2>&1
  $C close --duration 1.5 > /dev/null 2>&1; sleep 4; $C screenshot "$D/4-folded.png" > /dev/null 2>&1
  while IFS= read -r l; do note "iphone-duo-open: $l"; done < <(grep -E "^(app: |page |menu |FAIL)" "$D/page.txt" | cut -c1-600)
  note "iphone-duo-open: last state: $(grep '^state ' "$D/page.txt" | tail -1 | cut -c1-400)"
}
for SPEC in $PLAN; do
  IFS=: read -r NAME TYPE RUNTIME <<< "$SPEC"
  [ -z "$PHONE" ] || [ "$PHONE" = "$NAME" ] || continue
  U=$(xcrun simctl create "ci-$NAME" "$TYPE" "$RUNTIME") || { note "$NAME: could not make the simulator"; continue; }
  xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b > /dev/null 2>&1
  if [ "$NAME" = iphone-duo ]; then duo "$U"; else play "$NAME" "$U"; restart "$NAME" "$U"; fi
  xcrun simctl shutdown "$U" > /dev/null 2>&1
done
exit 0
