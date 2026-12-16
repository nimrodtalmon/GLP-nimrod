#!/usr/bin/env bash
# Drives the Grassroots App on an Android emulator by a list of steps, one a line (STEPS, or the file .github/phone/steps.txt):
#   shot NAME          a screenshot, shots/NAME.png
#   tap X Y            a tap at pixels X, Y of the screen
#   swipe X1 Y1 X2 Y2  a swipe
#   text WORDS         typed into the field that has the focus (spaces as %s)
#   paste FILE         the first line of FILE typed (a key, a link)
#   key CODE           a key event (BACK, ENTER, ...)
#   wait SECONDS
#   bot PAGE           fetches the bot's page (cloud or studio) into bot.txt: line 4 its key, line 7 its link
# Each step is echoed; the app's log lines (flutter) go to shots/log.txt.
set -u
mkdir -p shots
pkg=com.eshapiro.grassapp
steps=${STEPS:-$(cat .github/phone/steps.txt)}
n=0
while IFS= read -r -u 3 line; do
  [ -z "$line" ] && continue
  set -- $line
  echo "step: $line"
  case "$1" in
    shot) adb exec-out screencap -p > "shots/$(printf %02d $n)-$2.png"; n=$((n+1));;
    tap) adb shell input tap "$2" "$3";;
    swipe) adb shell input swipe "$2" "$3" "$4" "$5" 400;;
    text) shift; adb shell input text "$(echo "$*" | sed 's/ /%s/g')";;
    paste) adb shell input text "$(head -1 "$2" | sed 's/ /%s/g; s/#/\\#/g; s/&/\\&/g')";;
    key) adb shell input keyevent "KEYCODE_$2";;
    wait) sleep "$2";;
    bot) curl -s "https://raw.githubusercontent.com/nimrodtalmon/grassroots-bots/$2/bot.txt" > bot.txt
         sed -n 4p bot.txt > botkey.txt; sed -n 7p bot.txt | sed 's/.*#//' > botlink.txt
         echo "bot key $(cat botkey.txt)"; echo "bot link $(head -c 60 botlink.txt)";;
    *) echo "unknown step $1";;
  esac
done 3<<< "$steps"
adb logcat -d | grep -i -E "flutter|glp|grassroots|FATAL|AndroidRuntime" | tail -400 > shots/log.txt || true
