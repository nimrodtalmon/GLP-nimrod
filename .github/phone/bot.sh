#!/usr/bin/env bash
# The Grassroots Bot for the emulator check (.github/workflows/grassroots-app.yml, job bot), run from servers/gbot of
# this commit with the bot's code laid on it: its page, its key on line 4, its link on line 7, when it ends on line 10
# and the phone's key it accepts on line 12, is the branch ci-bot while it runs.  The phone's key, which the drive puts
# on the branch ci-phone, is accepted, an emulator having no attestation.  It ends when this run's phone jobs have.
set -u
api="https://api.github.com/repos/$GITHUB_REPOSITORY"
auth=(-H "Authorization: Bearer $GH_TOKEN")
dart pub get >/dev/null
nohup dart run bin/gbot.dart --programs ../../programs --data /tmp/gbot --port 6001 > /tmp/gbot.log 2>&1 &
push() { # push BRANCH FILE: the file alone on the branch
  local d; d=$(mktemp -d); cp "$2" "$d/"
  (cd "$d" && git init -q -b "$1" && git add . && git -c user.name="Grassroots Bot" -c user.email="bot@users.noreply.github.com" commit -qm "$1" \
    && git push -q -f "https://x-access-token:$GH_TOKEN@github.com/$GITHUB_REPOSITORY.git" "$1")
}
n=0 last="" accepted="" end=$(( $(date +%s) + 75*60 ))
while [ $(date +%s) -lt $end ]; do
  sleep 10
  s=$(curl -s http://127.0.0.1:6001/status.json || true)
  link=$(echo "$s" | jq -r '.link // empty' 2>/dev/null); key=$(echo "$s" | jq -r '.key // empty' 2>/dev/null)
  pk=$(curl -s -f "${auth[@]}" -H "Accept: application/vnd.github.raw" "$api/contents/key.txt?ref=ci-phone" | tr -dc 0-9a-f)
  if [ ${#pk} = 64 ] && [ "$pk" != "$accepted" ]; then
    accepted=$pk; echo "$pk" > /tmp/gbot/accept.txt
    sleep 22; curl -s http://127.0.0.1:6001/newlink > /dev/null; sleep 4   # the bot reads the list every 20 seconds
    link=$(curl -s http://127.0.0.1:6001/status.json | jq -r '.link // empty')
    echo "accepts the phone $pk"
  fi
  if [ -n "$link" ] && [ "$link $accepted" != "$last" ]; then
    last="$link $accepted"
    printf 'The bot of the emulator check (%s UTC)\n\nIts key:\n%s\n\nIts link:\n%s\n\nIt ends at:\n%s\n\n%s\n' "$(date -u +%H:%M)" "$key" "$link" "$end" "$accepted" > /tmp/bot.txt
    push ci-bot /tmp/bot.txt && echo "published at $(date -u +%H:%M:%S)"
  fi
  # Every job of the phone done, twice in a row, phone-again being made a little after phone ends.
  st=$(curl -s "${auth[@]}" "$api/actions/runs/$GITHUB_RUN_ID/jobs" | jq -r '[.jobs[]? | select(.name | startswith("phone")) | .status] | if length > 0 and all(. == "completed") then "done" else "" end')
  if [ "$st" = done ]; then n=$((n + 1)); [ $n -ge 3 ] && { echo "the phone is done"; break; }; else n=0; fi
done
for b in ci-bot ci-phone; do curl -s -X DELETE "${auth[@]}" "$api/git/refs/heads/$b" > /dev/null; done
