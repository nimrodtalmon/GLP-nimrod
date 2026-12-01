# Running the Grassroots App on your own server

This guide sets up the Grassroots App in a browser on a server of your own. You get three parts, all on one host:

1. **The web app.** The same app as on a phone, built for the browser. Each visitor's agent (their GLP program, their
   key and their state) runs inside their own browser tab and is kept in that browser's storage. The server only hands
   out the files.
2. **The relay.** Browsers can't talk to each other directly, so they pass signed messages through a small relay.
   Without one, a browser reaches no one.
3. **The bot (optional).** A scripted person, "Grassroots Bot", that someone trying the app alone can befriend. It
   invites its friends to its apps, says yes to their invitations, and answers in Chat and Chess.

A live copy runs at https://talmonlab.bgu.ac.il/grassroots/web/ (its bot's status is at
https://talmonlab.bgu.ac.il/appbot/).

## What is grassroots here and what is not

Every screen is drawn by one general renderer straight from the apps' GLP programs and their UI structures and
styles. The device decides nothing for the person and takes no act for her unless she says yes (her "routing rules";
see the paper "The Grassroots UI Layer").

The relay and the bot are a **layer 2**: a convenience, not part of the grassroots platform or its papers.

- Messages through the relay are signed but **not yet encrypted end to end**. Whoever runs the relay can read them,
  and sees who writes to whom, when, and how much.
- A browser can't prove which app it runs. The relay reports every peer as running this web app, and nothing checks
  that.

## Where the code is

All of it is on branch `app-web-relay` of https://github.com/nimrodtalmon/GLP-nimrod. That's a fork of
https://github.com/EShapiro2/GLP plus the phone app and these additions. The parts:

| Path | What it is |
|---|---|
| `programs/` | The GLP programs: the contracts, the Grassroots App (`social/graph/core`), and the UI structures and styles (`gce/ui`). |
| `glp_runtime/`, `networking/` | The GLP engine and the network layer (Dart). |
| `glp_multiagent/lib/main_web.dart` | The web app's entry point. |
| `glp_multiagent/lib/main_superapp.dart` | The phone app's entry point. It runs the same code. |
| `glp_multiagent/lib/ui_runtime/` | The general renderer (`described.dart`) and the routing rules (`routing.dart`). |
| `glp_multiagent/lib/relayed_network.dart` | The app's side of the relay. |
| `servers/relay/` | The relay ([its README](../../servers/relay/README.md)). |
| `glp_multiagent/bin/app_bot.dart`, `glp_multiagent/lib/app_bot.dart` | The bot and its script. |
| `servers/appbot/` | The bot as a server process, with a status page and automatic restarts ([its README](../../servers/appbot/README.md)). |

## What you need

- A Linux host with a domain name and HTTPS. The examples use [Caddy](https://caddyserver.com), which gets the
  certificate by itself.
- [Flutter](https://docs.flutter.dev/get-started/install) 3.47 (the release GLP is tested with; it includes Dart), to build the web app.
  The relay and the bot need only Dart.
- For the bot: libsodium (`sudo apt install libsodium23` on Debian or Ubuntu).

```bash
git clone --branch app-web-relay https://github.com/nimrodtalmon/GLP-nimrod.git grassroots
cd grassroots
```

The rest assumes your host is `example.org`, with the app at `/grassroots/`, the relay at `/relay/` and the bot's
page at `/appbot/`. Change them freely; only `/appbot/` is fixed, because that's where the app looks for the bot.

## 1. Run the relay

```bash
cd servers/relay
dart pub get
DATA=/var/lib/grassroots-relay dart bin/relay.dart 8787
```

It listens on 127.0.0.1:8787 and keeps waiting messages in `DATA`. To keep it running, make it a service (see the
systemd unit at the end).

## 2. Tell the app where the relay is, and build it

Write `programs/social/graph/core/relay.json`. It isn't committed, so each server has its own:

```json
{"relay": "https://example.org/relay/", "peers": []}
```

Only the path of `relay` counts in the browser: the app asks the relay at its own page's host. `peers` may list keys
that the app greets at its start, each `{"key": "<64 hex>", "name": "..."}`. You don't need to list your bot (see
step 4).

Then build. The first command compiles the GLP programs into the app's assets; run it again whenever `programs/`
changes.

```bash
cd glp_multiagent
bash tool/sync_glp_assets.sh
flutter build web --wasm --pwa-strategy=none --base-href /grassroots/ -t lib/main_web.dart
```

- `--base-href` must be the path you serve the app at, with slashes at both ends. Use `/` if it's at the root.
- `--pwa-strategy=none` keeps browsers from holding on to an old build after you deploy a new one.
- The result is `glp_multiagent/build/web/`: plain static files.

## 3. Serve it

A Caddyfile for all three parts:

```
example.org {
    handle_path /grassroots/* {
        root * /srv/grassroots/web
        file_server
    }
    handle_path /relay/* {
        reverse_proxy 127.0.0.1:8787
    }
    handle_path /appbot/* {
        reverse_proxy 127.0.0.1:5701
    }
}
```

Copy the build: `rsync -a --delete glp_multiagent/build/web/ /srv/grassroots/web/`. Then open
`https://example.org/grassroots/`.

## 4. Run the bot (optional)

```bash
cd servers/appbot
dart pub get
dart bin/appbot.dart --programs ../../glp_multiagent/assets/glp/programs --data /var/lib/grassroots-bot --port 5701
```

- `--programs` is the tree that `tool/sync_glp_assets.sh` made in step 2. It includes your `relay.json`, which is
  how the bot finds the relay.
- `--data` holds the bot's key and state, so it stays the same person across restarts.
- `--port` serves a small status page (`/appbot/`, with `?log=1` for its recent log). The web app reads the bot's key
  there, so the bot's key can change without a new build of the app.

`appbot.dart` restarts the bot if it stops. If the bot gets stuck waiting for people who left, it starts a fresh bot
with a new key. Friends of the old bot then need to befriend the new one.

## 5. Try it

1. Open `https://example.org/grassroots/?as=alice`. `?as=<name>` keeps a separate person in the same browser, and
   `?new` starts that person over.
2. Settings → "Set up my identity". When it offers to do this for you in each app you open, say Yes.
3. Settings → "Let people nearby see me".
4. People → Make friends → Grassroots Bot. Say Yes to "Make friends in each app you open".
5. Open the bot → "Trust their apps".
6. Within a minute the bot invites you to Friendship, Chess and Chat. Say yes, and each app is installed, with you
   already set up and friends with the bot in it.

To try two people, open `?as=alice` and `?as=bob` in two tabs and add each other by code (People → "Add someone by
their code"; the code is under the QR icon at the top).

## Running the relay and the bot as services

`/etc/systemd/system/grassroots-relay.service`:

```ini
[Unit]
Description=Grassroots relay
After=network-online.target

[Service]
WorkingDirectory=/opt/grassroots/servers/relay
Environment=DATA=/var/lib/grassroots-relay
ExecStart=/usr/local/bin/dart bin/relay.dart 8787
Restart=always

[Install]
WantedBy=multi-user.target
```

For the bot, use the same unit with `WorkingDirectory=/opt/grassroots/servers/appbot` and the `ExecStart` from
step 4. Then run `sudo systemctl enable --now grassroots-relay grassroots-bot`.

## Updating

```bash
git pull
cd glp_multiagent && bash tool/sync_glp_assets.sh
flutter build web --wasm --pwa-strategy=none --base-href /grassroots/ -t lib/main_web.dart
rsync -a --delete build/web/ /srv/grassroots/web/
sudo systemctl restart grassroots-relay grassroots-bot
```

## When something is off

- **No one shows up under People:** the browser has no relay. Check `relay.json` before the build, and the
  `/relay/` route. The browser console prints `RELAY ...` lines.
- **No bot:** check `https://example.org/appbot/`. It should say `"state": "running"` and give a key.
- **The page doesn't load, or shows an old version:** reload without the cache. Another web server than Caddy
  must serve `.wasm` files as `application/wasm`.
- **Tests:** in `glp_multiagent`, `flutter test test/relay_walk_test.dart test/full_walk_test.dart` runs a phone and
  a bot that talk only through a relay. In `servers/relay`, `dart test` tests the relay.
