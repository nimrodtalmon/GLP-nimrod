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
    paste) # typed in pieces of 30 characters: a long string typed at once loses characters
         s=$(head -1 "$2"); while [ -n "$s" ]; do p=${s:0:30}; s=${s:30}
           adb shell input text "$(echo "$p" | sed 's/ /%s/g; s/#/\\#/g; s/&/\\&/g')"; sleep 0.4; done;;
    key) adb shell input keyevent "KEYCODE_$2";;
    wait) sleep "$2";;
    bot) curl -s -H "Authorization: Bearer ${GH_TOKEN}" -H "Accept: application/vnd.github.raw" "https://api.github.com/repos/nimrodtalmon/grassroots-bots/contents/bot.txt?ref=$2" > bot.txt
         sed -n 4p bot.txt > botkey.txt; sed -n 7p bot.txt > botlink.txt
         echo "bot key $(cat botkey.txt)"; echo "bot link $(head -c 60 botlink.txt)";;
    newbot) # until the bot's page shows a link other than the one fetched last (at most four minutes)
         old=$(cat botlink.txt 2>/dev/null)
         for i in $(seq 48); do
           curl -s -H "Authorization: Bearer ${GH_TOKEN}" -H "Accept: application/vnd.github.raw" "https://api.github.com/repos/nimrodtalmon/grassroots-bots/contents/bot.txt?ref=$2" > bot.txt
           [ -n "$(sed -n 7p bot.txt)" ] && [ "$(sed -n 7p bot.txt)" != "$old" ] && break; sleep 5
         done
         sed -n 4p bot.txt > botkey.txt; sed -n 7p bot.txt > botlink.txt
         echo "bot link now $(head -c 60 botlink.txt) ($(head -1 bot.txt))";;
    freshbot) # until the bot's run has at least $3 minutes left (its page, line 10, says when it ends); at most 45 minutes
         for i in $(seq 135); do
           curl -s -H "Authorization: Bearer ${GH_TOKEN}" -H "Accept: application/vnd.github.raw" "https://api.github.com/repos/nimrodtalmon/grassroots-bots/contents/bot.txt?ref=$2" > bot.txt
           end=$(sed -n 10p bot.txt | tr -dc 0-9)
           [ -n "$end" ] && [ $(( end - $(date +%s) )) -ge $(( $3 * 60 )) ] && break
           [ $i = 1 ] && echo "the bot's run ends in $(( (${end:-0} - $(date +%s)) / 60 )) minutes: waiting for the next"
           sleep 20
         done
         echo "bot run ends in $(( ($(sed -n 10p bot.txt | tr -dc 0-9) - $(date +%s)) / 60 )) minutes";;
    reach) # until the device has the bot as a UDP peer (2.5 minutes); otherwise the app is restarted, a fresh socket, and
         # waited for once more: between two GitHub machines about half the first tries are never answered
         k=$(head -c 16 botkey.txt)
         for try in 1 2; do
           for i in $(seq 30); do grep -q "UDP peer connected: wan/$k" flutter.log && break 2; sleep 5; done
           [ $try = 2 ] && { echo "the bot was not reached"; break; }
           echo "the bot not reached: restarting the app"
           adb shell am force-stop com.eshapiro.grassapp; sleep 3
           adb shell monkey -p com.eshapiro.grassapp -c android.intent.category.LAUNCHER 1 > /dev/null; sleep 20
         done
         grep -q "UDP peer connected: wan/$k" flutter.log && echo "the bot reached";;
    mykey) # the device's key, from its log, kept in mykey.txt and put on this repository's branch phone-key
         for i in $(seq 60); do cat flutter.log 2>/dev/null | grep -o '\[identity\] [0-9a-f]\{64\}' | tail -1 | sed 's/.* //' > mykey.txt; [ -s mykey.txt ] && break; sleep 2; done
         echo "my key $(cat mykey.txt)"
         d=$(mktemp -d); cp mykey.txt $d/key.txt
         (cd $d && git init -q -b phone-key && git add key.txt && git -c user.name=phone -c user.email=phone@users.noreply.github.com commit -qm "The emulator's key" && git push -q -f "https://x-access-token:${GH_TOKEN}@github.com/${REPO}.git" phone-key);;
    waitaccept) # until the bots' accept list holds the device's key (at most ten minutes)
         for i in $(seq 120); do
           [ -s mykey.txt ] && curl -s -H "Authorization: Bearer ${GH_TOKEN}" -H "Accept: application/vnd.github.raw" "https://api.github.com/repos/nimrodtalmon/grassroots-bots/contents/accept.txt?ref=accept" | grep -q "$(cat mykey.txt)" && { echo accepted; break; }
           sleep 5
         done;;
    *) echo "unknown step $1";;
  esac
done 3<<< "$steps"
{ cat flutter.log; adb logcat -d | grep -i -E 'FATAL|AndroidRuntime'; } | grep -v 'Peer updated' | tail -600 > shots/log.txt || true
