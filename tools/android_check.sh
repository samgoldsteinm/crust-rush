#!/bin/bash
# Runs the app in an Android emulator: opens it, walks the menus into a race with a finger, presses Back, and keeps a picture of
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
wait_ready() {
  local i
  for i in $(seq 60); do
    sleep 5
    adb logcat -d -s godot | grep -q "ANDROID READY" && { ready=1; echo "ready after about $((i * 5)) s"; break; }
    [ "$i" = 12 ] && { shot 01_start; stuck; }
  done
}
wait_ready
# the emulator's own graphics driver (vulkan.ranchu) sometimes stops answering, with the game's threads waiting in it (2026-12-26, 3 runs of 6
# on Android 17). Only then: once more from the start. A hang anywhere else is the game's, and fails
if [ $ready = 0 ]; then
  stuck > /dev/null 2>&1
  if [ "$(grep -c 'vulkan.ranchu.so (.*VulkanStreamGuest::read' shots/stacks.txt)" -gt 0 ]; then
    echo "::warning::the emulator's graphics driver stopped answering: starting the game once more"
    adb shell am force-stop $pkg; sleep 5; adb logcat -c
    adb shell am start -W -n $pkg/com.godot.game.GodotAppLauncher | tail -4; wait_ready
  fi
fi
if [ $ready = 0 ]; then shot 02_never_ready; stuck; logs; tail -40 shots/game.txt; echo "::error::the game never got to its menu"; exit 1; fi
# loading takes this emulator minutes (it draws in software), and Android may ask whether to close the game: the taps below
# would press "Close app" (2026-12-26). Wait is pressed instead
patience() {
  local i at
  for i in 1 2 3; do
    adb shell dumpsys window | grep -q "mCurrentFocus.*Application Not Responding" || return 0
    adb shell uiautomator dump /sdcard/w.xml > /dev/null 2>&1
    at=$(adb shell cat /sdcard/w.xml | python3 -c "
import re, sys
m = re.search(r'text=\"Wait\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]', sys.stdin.read())
print((int(m[1]) + int(m[3])) // 2, (int(m[2]) + int(m[4])) // 2) if m else print('')")
    echo "::warning::Android asked whether to close the slow game: Wait at $at"
    [ -n "$at" ] && adb shell input tap $at
    sleep 8
  done
}
sleep 10; patience; shot 02_home
tap() { adb shell input tap "$1" "$2"; sleep "$3"; }   # (places on the 1200 x 540 screen)
title() { adb exec-out screencap -p > /tmp/t.png; python3 -c "
from PIL import Image
print(' '.join('1' if p > 150 else '0' for p in Image.open('/tmp/t.png').convert('L').crop((90, 5, 520, 75)).resize((86, 14)).getdata()))"; }
go() {   # taps the button in the top right corner and waits for the next screen (its title changes): the emulator is slow
  local a b i; patience; a=$(title); adb shell input tap 1072 56
  for i in $(seq 40); do
    sleep 5; b=$(title)
    [ "$(python3 -c "import sys; a, b = sys.argv[1].split(), sys.argv[2].split(); print(sum(x != y for x, y in zip(a, b)) > 60)" "$a" "$b")" = True ] && break
  done
  [ "$i" -lt 40 ] || { echo "::error::the next screen never came"; bad=1; }
  echo "next screen after about $((i * 5)) s"; sleep 15
}
tap 310 240 12; shot 03_username     # Choose driver: a new player is asked for a name first
tap 295 294 10; tap 310 240 15; shot 04_driver     # Not now, then Choose driver
go; shot 05_garage
adb shell input swipe 850 420 850 200 600; sleep 12; shot 05b_garage_scrolled
go; shot 05c_cup
go                                   # Start Grand Prix
for i in $(seq 40); do adb logcat -d -s godot | grep -q "track margherita" && break; sleep 5; done
sleep 75; shot 06_race
sleep 20; shot 07_race
python3 - <<'P' || { echo "::error::the race's picture is black"; bad=1; }
from PIL import Image
a = Image.open('shots/07_race.png').convert('L').crop((300, 120, 900, 400))
d = sum(1 for v in a.getdata() if v < 12) / (a.size[0] * a.size[1])
print('dark share of the race picture: %.2f' % d)
raise SystemExit(d > 0.6)
P
key 4 8; shot 08_back
adb shell cmd thermalservice override-status 3; sleep 10; shot 09_hot
logs; grep -vE "^$" shots/game.txt | cut -c1-240 | tail -60
adb shell pidof $pkg > /dev/null || { echo "::error::the game is not running at the end"; exit 1; }
[ "$same" -lt 4 ] || { echo "::error::the picture hardly ever changed"; exit 1; }
if grep -E "SCRIPT ERROR|Parse Error|Could not read" shots/game.txt; then echo "::error::errors in the game's log"; exit 1; fi
[ -z "${bad:-}" ]
