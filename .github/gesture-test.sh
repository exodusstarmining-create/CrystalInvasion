#!/bin/bash
PKG=com.stephenseachord.crystalinvasion; ACT=$PKG/.MainActivity; OUT=emulator-results; mkdir -p $OUT
note() { echo "$1: $2" | tee -a $OUT/notes.txt; }
top() { adb shell dumpsys activity activities | grep -m1 topResumedActivity | sed 's/.*u0 //' | cut -c1-60 | tr -d '\r'; }
hook() { for k in 1 2 3 4 5 6; do P=$(adb shell pidof $PKG | tr -d '\r'); adb forward --remove-all; adb forward tcp:9222 localabstract:webview_devtools_remote_$P > /dev/null; node .github/cdp.mjs 9222 eval "__ci.state" 2>&1 | grep -qE "title|intro|play|paused" && return; sleep 3; done; }
page() { node .github/cdp.mjs 9222 eval "$1" 2>&1 | tail -1; }
adb install -r app/build/outputs/apk/debug/app-debug.apk | tail -1
adb shell settings put secure immersive_mode_confirmations confirmed
SZ=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1); W=${SZ%x*}; H=${SZ#*x}
trial() { # name, guard on/off, wait, second move
  adb shell am force-stop $PKG; adb shell am start -W -a android.settings.SETTINGS > /dev/null; sleep 4
  adb shell am start -W -n $ACT > /dev/null; sleep 11; hook
  page "__ci.SET.practice=true;__ci.startGame();__ci.state" > /dev/null; sleep 2
  [ $2 = off ] && page "CIApp.setPlaying(false)" > /dev/null; sleep 1
  A=$(page "__ci.state"); adb shell input swipe $((W/2)) $((H-3)) $((W/2)) $((H-500)) 130; sleep $3
  [ -n "$5" ] && adb exec-out screencap -p > $OUT/$1.png
  adb shell "$4"; sleep 3
  note "$1 (guard $2)" "before $A | after: $(top) | $(page "__ci.state")"
  [ -n "$5" ] && adb exec-out screencap -p > $OUT/$1-after.png
}
adb shell am start -W -n $ACT > /dev/null; sleep 20
adb shell cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.threebutton; sleep 6
note nav "$(adb shell settings get secure navigation_mode) (0 is three buttons)"
SQ=$((W*77/100)); Y=$((H-55))
trial tap-off off 1.0 "input tap $SQ $Y" pic; trial tap-on on 1.0 "input tap $SQ $Y" pic
for r in 1 2 3 4; do trial tap-off-$r off 1.0 "input tap $SQ $Y"; trial tap-on-$r on 1.0 "input tap $SQ $Y"; done
for r in 1 2; do trial quick-off-$r off 0.3 "input tap $SQ $Y"; trial quick-on-$r on 0.3 "input tap $SQ $Y"; done
trial double-off off 1.0 "input tap $SQ $Y; input tap $SQ $Y"; trial double-on on 1.0 "input tap $SQ $Y; input tap $SQ $Y"
trial drag-off off 1.0 "input swipe $SQ $Y $((W/5)) $Y 250"; trial drag-on on 1.0 "input swipe $SQ $Y $((W/5)) $Y 250"
page "__ci.pauseGame()"; sleep 1; adb shell input swipe $((W/2)) $((H-3)) $((W/2)) $((H-500)) 130; sleep 1; adb shell input tap $((W/2)) $Y; sleep 3; note "leaving from a pause with the circle" "$(top)"
adb shell cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.gestural; sleep 5; note nav "$(adb shell settings get secure navigation_mode)"
for r in 1 2 3; do trial home-on-$r on 0.8 "input swipe $((W/2)) $((H-3)) $((W/2)) $((H/3)) 200"; done
adb logcat -d | grep "CrystalInvasion" | grep -i bars > $OUT/bars.txt
exit 0
