#!/bin/bash
# Runs the app in an Android emulator: opens it, walks the menus into a race with Enter, presses Back, and keeps a picture of
# each step and the game's log in shots/. (Its graphics are done by the processor: this checks that it works, not its speed.)
#   tools/android_check.sh app.apk
set -u
pkg=com.samgoldsteinm.crustrush
mkdir -p shots
shot() { adb exec-out screencap -p > "shots/$1.png"; echo "$1: $(adb shell pidof $pkg || echo NOT RUNNING)"; }
key() { adb shell input keyevent "$1"; sleep "${2:-3}"; }
adb install -r "$1" || exit 1
adb logcat -c
adb shell monkey -p $pkg -c android.intent.category.LAUNCHER 1 > /dev/null
sleep 45; shot 01_start
for i in $(seq 20); do adb logcat -d -s godot | grep -q "ANDROID READY" && break; sleep 6; done
sleep 10; shot 02_home
key 66; key 66 12; shot 03_enter
key 66; key 66 12; shot 04_enter
key 66; key 66 12; shot 05_enter
key 66; key 66 60; shot 06_race
sleep 30; shot 07_race
key 4 6; shot 08_back
adb shell cmd thermalservice override-status 3; sleep 15; shot 09_hot
adb logcat -d > shots/logcat.txt
grep -E "godot|DEBUG  |AndroidRuntime" shots/logcat.txt | grep -v "V/" > shots/game.txt
adb shell pidof $pkg > /dev/null || { echo "::error::the game is not running at the end"; tail -80 shots/game.txt; exit 1; }
if grep -E "SCRIPT ERROR|Parse Error|Could not read" shots/game.txt; then echo "::error::errors in the game's log"; exit 1; fi
