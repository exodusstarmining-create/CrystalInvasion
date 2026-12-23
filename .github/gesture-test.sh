#!/bin/bash
PKG=com.stephenseachord.crystalinvasion; ACT=$PKG/.MainActivity; OUT=emulator-results; mkdir -p $OUT
note() { echo "$1: $2" | tee -a $OUT/notes.txt; }
top() { adb shell dumpsys activity activities | grep -m1 topResumedActivity | sed 's/.*u0 //' | cut -c1-70 | tr -d '\r'; }
hook() { P=$(adb shell pidof $PKG | tr -d '\r'); adb forward --remove-all; adb forward tcp:9222 localabstract:webview_devtools_remote_$P > /dev/null; }
page() { node .github/cdp.mjs 9222 eval "$1" 2>&1 | tail -1; }
adb install -r app/build/outputs/apk/debug/app-debug.apk | tail -1
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell cmd overlay enable com.android.internal.systemui.navbar.gestural; adb shell cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.gestural; sleep 6
note nav "$(adb shell settings get secure navigation_mode)"
SZ=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1); W=${SZ%x*}; H=${SZ#*x}
trial() { # name, guard on/off, second move
  adb shell am start -W -a android.settings.SETTINGS > /dev/null; sleep 3
  adb shell am start -W -n $ACT > /dev/null; sleep 9; hook
  page "__ci.SET.practice=true;__ci.startGame();__ci.state" > /dev/null; sleep 2
  [ $2 = off ] && page "CIApp.setPlaying(false)" > /dev/null; sleep 1
  A=$(page "__ci.state"); adb shell input swipe $((W/2)) $((H-3)) $((W/2)) $((H-500)) 130; sleep 0.7
  adb exec-out screencap -p > $OUT/$1-bars.png &
  sleep 0.5; adb shell "$3"; sleep 3
  note "$1 (guard $2)" "before $A | after: $(top) | $(adb shell dumpsys window displays | grep -m1 -oE 'mSystemGestureExclusion=[^ ]*.{0,60}')"
  adb exec-out screencap -p > $OUT/$1-after.png
}
adb shell am start -W -n $ACT > /dev/null; sleep 20
LEFT="input swipe $((W*85/100)) $((H-8)) $((W*15/100)) $((H-8)) 220"; RIGHT="input swipe $((W*15/100)) $((H-8)) $((W*85/100)) $((H-8)) 220"
SIDE="input swipe $((W-3)) $((H*80/100)) $((W/3)) $((H*80/100)) 200"
for r in 1 2; do
trial left-off-$r off "$LEFT"; trial left-on-$r on "$LEFT"; trial right-off-$r off "$RIGHT"; trial right-on-$r on "$RIGHT"
done
trial side-off off "$SIDE; sleep 0.6; $SIDE"; trial side-on on "$SIDE; sleep 0.6; $SIDE"
trial home-on on "input swipe $((W/2)) $((H-3)) $((W/2)) $((H/3)) 200"
exit 0
