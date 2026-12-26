#!/bin/bash
# Runs the app in an Android emulator: opens it, walks the menus into a race with Enter, presses Back, and keeps a picture of
# each step and the game's log in shots/. (Its graphics are done by the processor: this checks that it works, not its speed.)
#   tools/android_check.sh app.apk
set -u
pkg=com.samgoldsteinm.crustrush
mkdir -p shots
last=""; same=0
shot() {
  adb exec-out screencap -p > "shots/$1.png"
  local h; h=$(md5sum < "shots/$1.png"); [ "$h" = "$last" ] && same=$((same + 1)); last=$h
  echo "$1: pid $(adb shell pidof $pkg || echo NOT RUNNING) $(stat -c %s "shots/$1.png") bytes"
}
key() { adb shell input keyevent "$1"; sleep "${2:-4}"; }
logs() { adb logcat -d > shots/logcat.txt; grep -E " godot  +: | F DEBUG |FATAL|AndroidRuntime: (FATAL|Caused|  *at)" shots/logcat.txt > shots/game.txt; }
stuck() {   # what every thread of the game is doing
  local p; p=$(adb shell pidof $pkg) || return
  adb shell top -H -b -n 1 -p "$p" | head -30 > shots/top.txt; head -20 shots/top.txt
  adb root > /dev/null 2>&1; sleep 3; adb wait-for-device
  adb shell debuggerd -b "$p" > shots/stacks.txt 2>&1
  grep -A14 -E '"(VkThread|GLThread|.*[Rr]ender.*)"' shots/stacks.txt | head -60
}
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell wm size 1200x540; adb shell wm density 210   # (a 2400 x 1080 phone's layout with a quarter of the drawing; sideways)
adb logcat -G 16M; adb install -r "$1" || exit 1
adb logcat -c
sleep 20   # (a phone that has only just started drops the first app opened on it)
for i in 1 2 3; do
  adb shell am start -W -n $pkg/com.godot.game.GodotAppLauncher | tail -4; sleep 6
  adb shell pidof $pkg > /dev/null && break
done
ready=0
for i in $(seq 60); do
  sleep 5
  adb logcat -d -s godot | grep -q "ANDROID READY" && { ready=1; echo "ready after about $((i * 5)) s"; break; }
  [ "$i" = 12 ] && { shot 01_start; stuck; }
done
if [ $ready = 0 ]; then shot 02_never_ready; stuck; logs; tail -40 shots/game.txt; echo "::error::the game never got to its menu"; exit 1; fi
sleep 10; shot 02_home
key 66; key 66 15; shot 03_enter
key 66; key 66 15; shot 04_enter
key 66; key 66 15; shot 05_enter
key 66; key 66 70; shot 06_race
sleep 20; shot 07_race
key 4 8; shot 08_back
adb shell cmd thermalservice override-status 3; sleep 10; shot 09_hot
logs; grep -vE "^$" shots/game.txt | cut -c1-240 | tail -60
adb shell pidof $pkg > /dev/null || { echo "::error::the game is not running at the end"; exit 1; }
[ "$same" -lt 4 ] || { echo "::error::the picture hardly ever changed"; exit 1; }
if grep -E "SCRIPT ERROR|Parse Error|Could not read" shots/game.txt; then echo "::error::errors in the game's log"; exit 1; fi
