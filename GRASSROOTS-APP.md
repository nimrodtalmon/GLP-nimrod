# The Grassroots App, branch `grassroots-app`

The phone app with its own screens (Home, People, Contracts, Activities, Settings), Chess and Tic-Tac-Toe, on Udi's `main` of 2026-12-30, so with Dan's networking merges (268, 271, 275). It lives on Nimrod's fork; nothing here is in Udi's repository yet. The goal of the branch: an app that works, is easy to use, stays grassroots, and has had its whole network and flow tested on real phones.

## Before you start: the Internet waits for the server

The networking layer is now at protocol version 10, and the project's rendezvous server (`162.35.126.126:9516`) still ran version 9 on 2026-12-30: the two refuse each other. Until Udi updates the server (`docs/handover-code-t50-2026-12-28.md`, item 3), **two phones meet over Bluetooth and the local network only**, and invitation links do not work. To test the Internet before that, run a server of this branch on a machine with a public address (`networking/glue/bin/rendezvous_server.dart` says how), and name it in `programs/social/graph/core/services.json`.

The bots at `nimrodtalmon/grassroots-bots` and the APK on talmonlab are still of the old version, and do not meet this app.

## Run it

- **Install:** the [test build](https://github.com/nimrodtalmon/GLP-nimrod/releases/tag/app-test), Android, 64-bit ARM. Each push that passes every check replaces it. Uninstall any build from before 2026-12-30 first; from then on a new build installs over the last, and the key and the friends stay.
- **Build:** Flutter 3.47.9 and JDK 17, then

  ```
  cd glp_multiagent
  flutter pub get
  bash tool/sync_glp_assets.sh        # after every change under programs/ or packages/
  flutter run --release               # or: flutter build apk --release --target-platform android-arm64
  ```

- **With the log service:** `GRASSROOTS=<dir> phones/tools/build.sh <adb serial>` builds the same app with its reporter on (`phones/docs/debugging.md`).
- **iPhone:** not built or tried on this branch.

## Test the network

| What | How | State on 2026-12-30 |
|---|---|---|
| The layer's own tests | `flutter test` in `networking` and `networking/glue`, `dart test` in `networking/core` | at every push |
| A person and the bot on one machine, real layer: link, friendship, an app passed on, a game, a restart | `servers/gbot/bin/e2e.dart`, as the job `tests` runs it | at every push |
| The app on an emulator, against a server and a bot of the same commit: link, friendship, Chess, a move | the job `phone`; its screenshots are the artifact `phone-shots` | at every push |
| Two phones, Bluetooth | `phones/plays/p1-two-phones-ble.md`, then `p2-ble-loss.md` | **to do** on this branch |
| Two phones, local network | `phones/plays/p1-two-phones-lan.md`, then `p2-lan-loss.md` | **to do** |
| Two phones, Internet | `phones/plays/p2-two-phones-wan.md` | **to do**, once the server is updated |
| Moving between the three, screen off, the app closed and opened, a message while away | no play covers this whole; `p2-fair-delivery.md` is the nearest | **to do** |

In the app, **Settings → Connections** shows which of Bluetooth, the local network and the Internet work on the phone and how each friend is reached now. **Copy a report** gives all of it as text: put it in the issue.

## The flow to get right

1. Two people near each other: both open **Home → Add someone** and tap **Open** under Nearby. Each then sees the other, one taps **Befriend**, the other says **Yes**.
2. Far apart: one makes an invitation link and sends it; the other pastes it under **Open a link you got**.
3. **Contracts → Get more contracts → Get**, then **People → friend → Invite**. Or **Give them an app**: the app itself passes from phone to phone, with no store.
4. Play. Close the app, open it again, and go on with the same friends and games.

## Where things are

| | |
|---|---|
| `networking/` | the layer: Bluetooth, local network, Internet, sessions, attestation |
| `glp_multiagent/lib/main_superapp.dart` | the app: starts the layer and the agent, draws the shell |
| `glp_multiagent/lib/grassroots_shell.dart`, `connections.dart` | what the shell's screens are given to draw: the person's world, the layer's state |
| `packages/examples/standard-ui/` | the package that draws every screen (Rust, compiled to WebAssembly) |
| `programs/social/graph/core/` | the app's GLP: `agent.glp`, `home.vglp` (what it asks the person), `channels.glp` and `reconnect.glp` (the channels between friends), `links.glp`, `place.glp` |
| `programs/gce/chess`, `programs/gce/tictactoe` | the two apps: contract, rules package, compiled platform |
| `programs/gce/ui/` | their screens' structure and style; `catalog.json`, what the store offers |
| `.github/phone/` | the emulator check: `steps.txt` is the script, `drive.sh` its commands |

Three things that bite:

1. `home.glp` is compiled: edit `home.vglp`, then `printf ':emit ../programs/social/graph/core\n:quit\n' | bin/glpc` in `glp_runtime`.
2. After a change to `standard-ui`: raise `version` in both its manifests (a phone keeps the packages it had, and draws with the highest version), run `packages/tool/build_examples.sh`, keep only the changed `standard-ui` and `grid-ui` files, then run `packages/tool/contracts.sh`.
3. Every rule of the app is in its GLP. The Dart code draws, and passes on what the person taps; it decides nothing for her.

## Known gaps

1. No two real phones have run this branch yet.
2. An app that crashes, as against one closed or sent to the background, starts again with its key but without its friends and games (IGLP, "Persistence").
3. A device with no attestation (a bot, an emulator) is met only by who accepts it: `vouch`, in `channels.glp`. No paper has this yet.
4. The place where the person says who she is known to others by is missing: a friend is shown by eight digits of the key until she names them.
5. The store offers Chess and Tic-Tac-Toe. Groups, a chat, is in the bundle with its screens, and not yet tried in this shell.

## Sending changes

Work on a branch off `grassroots-app`, of this fork or of your own, and open a pull request to `grassroots-app` here. A fault or a fix in `networking/`, or in anything else Udi's repository has, goes to `EShapiro2/GLP` as `CONTRIBUTING.md` says, and comes here with the next merge of its `main`.
