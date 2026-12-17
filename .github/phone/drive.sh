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
# A screenshot and the screen's labels, numbered in order.
snap() { local f="shots/$(printf %02d $n)-$1"; adb exec-out screencap -p > "$f.png"; python3 .github/phone/ui.py flutter.log --list > "$f.txt"; n=$((n+1)); }
# In QA mode ("qa" step) every tap is followed by a snap, named by what was tapped.
qa=
qasnap() { [ -n "$qa" ] && { sleep 4; snap "after-$(echo "$1" | tr -c 'A-Za-z0-9' '_' | cut -c1-30)"; }; return 0; }
stop=
failed=
while IFS= read -r -u 3 line; do
  [ -n "$stop" ] && break
  [ -z "$line" ] && continue
  set -- $line
  echo "step: $line"
  case "$1" in
    shot) snap "$2";;
    qa) qa=1; echo "QA mode: a shot after every tap";;
    tapt) # tapt SECS LABEL...: tap what is labelled LABEL once it is on the screen, at most SECS seconds; @bot: the
         # bot's key as the app shows it, its first eight characters
         secs=$2; shift 2; label="$*"; label="${label//@bot/$(head -c 8 botkey.txt)}"; at=
         for i in $(seq $(( secs / 3 + 1 ))); do
           at=$(python3 .github/phone/ui.py flutter.log "$label"); [ -n "$at" ] && break; sleep 2
         done
         if [ -n "$at" ]; then adb shell input tap $at; echo "tapped “$label” at $at"; qasnap "$label"; else echo "no “$label”"; fi;;
    e2e4) # the move e2-e4 on the board on the screen, found by its pieces (ui.py --e2e4)
         at=$(python3 .github/phone/ui.py flutter.log --e2e4)
         if [ -n "$at" ]; then set -- $at; adb shell input tap $1 $2; sleep 3; adb shell input tap $3 $4; echo "played e2-e4 at $at"
         else echo "no board"; fi;;
    require) # require SECS LABEL...: LABEL on the screen within SECS seconds; otherwise the drive stops, marking
         # shots/unreached, and the workflow tries again on a fresh machine
         secs=$2; shift 2; label="$*"; at=
         for i in $(seq $(( secs / 3 + 1 ))); do at=$(python3 .github/phone/ui.py flutter.log "$label"); [ -n "$at" ] && break; sleep 3; done
         if [ -n "$at" ]; then echo "“$label” is there"; else echo "no “$label”: the bot was not reached"; touch shots/unreached; stop=1; fi;;
    verdict) # verdict SECS LABEL...: the check passes where LABEL is on the screen within SECS seconds; the drive's exit
         # code says so, and the run is red where it fails
         secs=$2; shift 2; label="$*"; at=
         for i in $(seq $(( secs / 3 + 1 ))); do at=$(python3 .github/phone/ui.py flutter.log "$label"); [ -n "$at" ] && break; sleep 3; done
         if [ -n "$at" ]; then echo "CHECK PASSED: “$label”"; else echo "CHECK FAILED: no “$label”"; failed=1; fi;;
    answer) # answer SECS STOP | LABEL | LABEL ...: for SECS seconds, or until STOP is on the screen ("-": none), tap
         # whichever LABEL is on the screen, the first that is, every six seconds; @row: the bot as a row of a list of
         # persons labels it, its initial and its key's first eight characters
         secs=$2; shift 2; IFS='|' read -r -a parts <<< "$*"; until=$(echo "${parts[0]}" | xargs)
         until="${until//@bot/$(head -c 8 botkey.txt)}"; end=$(( $(date +%s) + secs ))
         while [ $(date +%s) -lt $end ]; do
           [ "$until" != "-" ] && [ -n "$(python3 .github/phone/ui.py flutter.log "$until")" ] && { echo "“$until” is there"; break; }
           for l in "${parts[@]:1}"; do
             l=$(echo "$l" | xargs); k=$(head -c 8 botkey.txt); l="${l//@row/$(echo ${k:0:1} | tr a-z A-Z) ${k}…}"; l="${l//@bot/$k}"
             at=$(python3 .github/phone/ui.py flutter.log "$l")
             [ -n "$at" ] && { adb shell input tap $at; echo "tapped “$l”"; qasnap "$l"; break; }
           done
           sleep 6
         done;;
    yesuntil) # yesuntil SECS LABEL...: answer yes to each question, and set up the identity, until LABEL is on the screen
         secs=$2; shift 2; label="$*"; label="${label//@bot/$(head -c 8 botkey.txt)}"; end=$(( $(date +%s) + secs ))
         while [ $(date +%s) -lt $end ]; do
           [ -n "$(python3 .github/phone/ui.py flutter.log "$label")" ] && { echo "“$label” is there"; break; }
           at=
           for l in =yes =Yes =Accept "=Set up my identity"; do at=$(python3 .github/phone/ui.py flutter.log "$l"); [ -n "$at" ] && { echo "answered “$l”"; break; }; done
           [ -n "$at" ] && adb shell input tap $at
           sleep 6
         done;;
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
    reach) # until the device has the bot as a UDP peer (four minutes); otherwise the drive stops, marking shots/unreached,
         # and the workflow tries again on a fresh machine: from some emulators the bot is never answered
         k=$(head -c 16 botkey.txt)
         for i in $(seq 48); do grep -q "UDP peer connected: wan/$k" flutter.log && break; sleep 5; done
         if grep -q "UDP peer connected: wan/$k" flutter.log; then echo "the bot reached"; else echo "the bot not reached"; touch shots/unreached; stop=1; fi;;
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
[ -z "$failed" ]
