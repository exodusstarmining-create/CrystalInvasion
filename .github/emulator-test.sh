#!/bin/bash
# Runs inside the Android emulator step: installs the test copy, plays it, tries the Back button, the banner, the
# privacy settings, leaving and coming back, and a page that stops. Takes screenshots along the way. Nothing here
# stops the build if something goes wrong; the notes, the pictures and the log show what happened.
PKG=com.stephenseachord.crystalinvasion; ACT=$PKG/.MainActivity
OUT=emulator-results; mkdir -p "$OUT"
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
note() { echo "::notice title=$1::$2"; echo "$1: $2" >> "$OUT/notes.txt"; }
top() { adb shell dumpsys activity activities | grep -m1 -E "topResumedActivity|mResumedActivity" | sed 's/^ *//' | cut -c1-140 | tr -d '\r'; }
hook() { P=$(adb shell pidof $PKG | tr -d '\r'); adb forward --remove-all; adb forward tcp:9222 localabstract:webview_devtools_remote_$P > /dev/null; }
page() { node .github/cdp.mjs 9222 eval "$1" 2>&1 | tail -1; }
S="JSON.stringify({state:__ci.state, on:[...document.querySelectorAll('.ov.on')].map(e=>e.id).join(), level:__ci.level, score:__ci.score, H:innerHeight, W:innerWidth, music:!!(__ci.MUS.cur&&__ci.MUS.cur.ready), sound:__ci.AC&&__ci.AC.state, art:!!__ci.art('gems'), app:!!window.CIApp, adSpace:document.body.classList.contains('ad'), ver:document.getElementById('verTap').textContent})"

adb install -r app/build/outputs/apk/debug/app-debug.apk > "$OUT/install.txt" 2>&1
note install "$(tr '\n' ' ' < "$OUT/install.txt" | cut -c1-300)"
adb shell settings put secure immersive_mode_confirmations confirmed
adb logcat -c; adb logcat -G 8M
adb shell am start -W -n $ACT > "$OUT/start.txt" 2>&1
sleep 4; shot 1-logo; sleep 26; shot 2-menu-with-banner; hook
note start "$(grep -E 'LaunchState|TotalTime' "$OUT/start.txt" | tr -d '\r' | tr '\n' ' ') screen $(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1)"
note menu "$(page "$S")"
note banner "$(adb logcat -d | grep -E 'CrystalInvasion.*(banner|consent|age range|ads)' | sed 's/.*CrystalInvasion: //' | tr '\n' '|' | cut -c1-900)"

page "document.getElementById('btnStart').click()" > /dev/null; sleep 3
# Real Android touches: slide the cannon with a finger, then a quick swipe up to fire
SZ=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1); W=${SZ%x*}; H=${SZ#*x}
G="JSON.stringify({state:__ci.state, level:__ci.level, score:__ci.score, lives:__ci.lives, shots:__ci.shotsFired, fps:Math.round(__ci.fps)})"
play() { X=$((W/2)); for i in $(seq 1 $1); do N=$((W*(15+RANDOM%70)/100)); adb shell "input swipe $X $((H*88/100)) $N $((H*88/100)) 200; input swipe $N $((H*88/100)) $N $((H*66/100)) 130"; X=$N; sleep 0.6
  [ $((i%6)) = 0 ] && page "(()=>{ if (__ci.state !== 'play') { const b = ['btnNext','btnCont'].map(i => document.getElementById(i)).find(e => e.offsetParent); if (b) b.click(); } })()" > /dev/null; [ $i = 9 ] && shot 3-playing; done; }
play 24; note playing "$(page "$G")"; shot 3b-later
page "__ci.state==='play'||__ci.startLevel(3)" > /dev/null; sleep 1
adb shell input keyevent KEYCODE_BACK; sleep 2; shot 4-back-pauses; note "Back in a game" "$(page "$S")"
adb shell input keyevent KEYCODE_BACK; sleep 2; note "Back again" "$(page "$S")"
adb shell input keyevent KEYCODE_HOME; sleep 4; note "home: page" "$(page "$S")"
adb shell am start -n $ACT > /dev/null 2>&1; sleep 4; shot 5-back-in-the-game; note "returned" "$(page "$S")"

# A swipe up from the bottom edge brings back the phone's hidden buttons. The next touch there must not leave the game.
B=0; T=0
for nav in threebutton gestural; do
  adb shell cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.$nav; sleep 6
  for i in 1 2 3; do
    adb shell am start -n $ACT > /dev/null 2>&1; sleep 2; page "__ci.state==='paused'&&__ci.resumeGame()" > /dev/null; sleep 1
    adb shell input swipe $((W/2)) $((H-3)) $((W/2)) $((H-500)) 130; sleep 1
    if [ $nav = threebutton ]; then adb shell input tap $((W*77/100)) $((H-55)); else adb shell input swipe $((W*15/100)) $((H-8)) $((W*85/100)) $((H-8)) 220; fi
    sleep 4; T=$((T+1)); top | grep -q $PKG && B=$((B+1))
  done
done
note "bottom-edge touches" "stayed in the game $B of $T; $(page "$S" | cut -c1-60)"
adb shell am start -n $ACT > /dev/null 2>&1; sleep 2; page "__ci.state==='play'&&__ci.pauseGame()" > /dev/null; sleep 1
page "document.getElementById('btnPauseMenu').click(); document.getElementById('btnPrefs').click(); document.getElementById('btnPriv').click()" > /dev/null; sleep 2
shot 6-privacy-settings; note privacy "$(page "JSON.stringify(__ci.priv)")"
page "document.getElementById('p_ads').click()" > /dev/null; sleep 8; shot 7-personalized-off; note "ads off" "$(page "JSON.stringify(__ci.priv)")"
page "document.getElementById('btnPrivBack').click(); document.getElementById('btnPrefsBack').click(); document.getElementById('btnScores').click(); document.getElementById('btnWorld_insane').click()" > /dev/null; sleep 7; shot 8-world-scores; note "world scores opened" "$(top)"
adb shell input keyevent KEYCODE_BACK; sleep 1; page "document.getElementById('btnAbout').click(); document.getElementById('btnPrivacy').click()" > /dev/null; sleep 6; shot 9-privacy-policy-opens; note "policy link" "$(top)"
adb shell am start -n $ACT > /dev/null 2>&1; sleep 3; adb shell input keyevent KEYCODE_BACK; sleep 2; adb shell input keyevent KEYCODE_BACK; sleep 3
note "Back on the menu" "$(top) | still ready: process $(adb shell pidof $PKG | tr -d '\r')"
adb shell am start -W -n $ACT > /dev/null 2>&1; sleep 3; hook

node .github/cdp.mjs 9222 crash > /dev/null 2>&1; sleep 14; hook; note "after the page stopped" "$(page "$S")"; shot 10-after-restart
adb shell am force-stop $PKG; adb shell am start -W -n $ACT > /dev/null 2>&1; sleep 12; hook; note "closed and opened: choices kept" "$(page "JSON.stringify([__ci.priv, Object.keys(__ci.scores).length, !!localStorage.getItem('ciSave')])")"

# With no internet the game must still open and play
adb shell svc wifi disable; adb shell svc data disable; adb shell am force-stop $PKG; sleep 2
adb shell am start -W -n $ACT > /dev/null 2>&1; sleep 14; hook; page "document.getElementById('btnStart').click();document.getElementById('btnStart').click()" > /dev/null
sleep 2; play 5; note offline "$(page "$G")"; shot 11-offline

adb logcat -d > "$OUT/logcat-full.txt" 2>&1
grep -E "CrystalInvasion|AndroidRuntime|FATAL|chromium" "$OUT/logcat-full.txt" > "$OUT/logcat-game.txt" 2>&1
note "game log" "$(grep -E 'CrystalInvasion|FATAL|AndroidRuntime' "$OUT/logcat-game.txt" | tail -14 | sed 's/.*CrystalInvasion: //' | tr '\n' '|' | cut -c1-1500)"
D=$(grep -E "Killing [0-9]+:$PKG|app died|FATAL EXCEPTION|ANR in|Force removing ActivityRecord.*$PKG" "$OUT/logcat-full.txt" | grep -v 'force stop\|from pid' | tail -5 | tr '\n' '|' | cut -c1-1200)
note "app deaths" "${D:-none}"
note memory "$(adb shell dumpsys meminfo $PKG | grep -m1 'TOTAL PSS' | tr -s ' ')"
gzip -f "$OUT/logcat-full.txt"
exit 0
