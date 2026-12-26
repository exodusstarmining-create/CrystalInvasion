#!/bin/bash
# Plays the iPhone app on simulated phones: an iPhone SE (home button, short screen), the newest plain iPhone (Dynamic
# Island, home bar), and the iPhone Duo opened out (with duoctl, see .github/duoctl/README.md).
# The playing itself is ios/UITests/PlayTest.swift. usage: bash .github/ios-test.sh <derived data folder> <results folder>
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
  TEST_RUNNER_CI_OUT="$D" TEST_RUNNER_CI_PLAIN="$([ "$1" = iphone-new ] && echo 1)" perl -e "alarm 600; exec @ARGV" xcodebuild test-without-building -xctestrun "$RUNFILE" -destination "id=$2" -resultBundlePath "$D/run.xcresult" > "$D/test.log" 2>&1
  local rc=$?; rm -rf "$D/run.xcresult"
  note "$1: test ended ($rc)"
  while IFS= read -r l; do note "$1: $l"; done < <(cat "$D/ui.txt" 2> /dev/null)
  while IFS= read -r l; do note "$1: $l"; done < <(grep -E "^(app: |page |music |FAIL)" "$D/page.txt" 2> /dev/null | cut -c1-600)
  note "$1: last state: $(grep '^state ' "$D/page.txt" 2> /dev/null | grep '"state":"play"' | tail -1 | cut -c1-500)"
  grep -E "error:|failed" "$D/test.log" | head -5 | while IFS= read -r l; do note "$1: $l"; done
}
for SPEC in $PLAN; do
  IFS=: read -r NAME TYPE RUNTIME <<< "$SPEC"
  U=$(xcrun simctl create "ci-$NAME" "$TYPE" "$RUNTIME") || { note "$NAME: could not make the simulator"; continue; }
  xcrun simctl boot "$U"; xcrun simctl bootstatus "$U" -b > /dev/null 2>&1
  [ "$NAME" = iphone-duo ] || play "$NAME" "$U"
  if [ "$NAME" = iphone-duo ]; then
    if python3 "$HERE/duoctl/duoctl" -d "$U" open --duration 1.5 > "$OUT/duo-open.txt" 2>&1; then sleep 2; play iphone-duo-open "$U"
      python3 "$HERE/duoctl/duoctl" -d "$U" screenshot "$OUT/iphone-duo-open/end.png" > /dev/null 2>&1
    else note "iphone-duo: could not open it out: $(tail -1 "$OUT/duo-open.txt")"; fi
  fi
  xcrun simctl shutdown "$U" > /dev/null 2>&1
done
exit 0
