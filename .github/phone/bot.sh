#!/usr/bin/env bash
# The other side of the emulator check, on the machine the emulator runs on: a rendezvous server of this commit and the
# Grassroots Bot, both of the same code as the app, so that the check depends on no server and no other network.
#
#   bot.sh GLP     GLP: this repository with nimrodtalmon/grassroots-bots' overlay laid on it, its apps compiled
#
# Both stand on 10.77.0.1, an address given to this machine, which the emulator reaches through its own network as any
# address outside it: the app and the bot meet over the Internet underlay, by a link and a punch, as two persons far
# apart do.  services.json beside this file names the server, under the key rv-identity.json gives it, a key of this
# check alone; the emulator's app is built with it (.github/workflows/grassroots-app.yml).
#
# Leaves the bot's page on http://127.0.0.1:6001/status.json, its data in /tmp/gbot, and the logs /tmp/rv.log and
# /tmp/gbot.log.
set -eu
glp=$(cd "$1" && pwd); here=$(cd "$(dirname "$0")" && pwd)
sudo ip addr add 10.77.0.1/32 dev lo 2>/dev/null || true
cp "$here/services.json" "$glp/programs/social/graph/core/services.json"
mkdir -p /tmp/rv /tmp/gbot; cp "$here/rv-identity.json" /tmp/rv/identity.json
(cd "$glp/networking/glue" && flutter pub get >/dev/null)
(cd "$glp/servers/gbot" && dart pub get >/dev/null)
cd "$glp/networking/glue"
nohup dart run bin/rendezvous_server.dart --identity /tmp/rv/identity.json --port 9516 --public-address 10.77.0.1:9516 \
  --outbound-queue-file /tmp/rv/queue.json --state-file /tmp/rv/state \
  --program "$glp/programs/examples/rendezvous/rv_agent.glp" --root-self "$glp/programs/self.glp" > /tmp/rv.log 2>&1 &
for i in $(seq 60); do grep -q '^READY' /tmp/rv.log && break; sleep 2; done
grep '^READY' /tmp/rv.log
cd "$glp/servers/gbot"
nohup dart run bin/gbot.dart --programs "$glp/programs" --data /tmp/gbot --port 6001 > /tmp/gbot.log 2>&1 &
for i in $(seq 90); do [ -n "$(curl -s http://127.0.0.1:6001/status.json | jq -r '.link // empty')" ] && break; sleep 2; done
curl -s http://127.0.0.1:6001/status.json | jq -r '"bot " + .key + "\nlink " + .link[0:60]'
