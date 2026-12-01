# The Grassroots Bot on a server

The Grassroots Bot is a person like any other on the Grassroots network. Its person is a script
(`glp_multiagent/lib/app_bot.dart`): it sets up its identity in each of its apps, invites its friends to them, says
yes to its friends' invitations, and answers in Chat and Chess. It's a layer 2, for trying the app alone, and outside
the papers.

`bin/appbot.dart` runs the bot (`bin/bot.dart`, which is `glp_multiagent/bin/app_bot.dart`) as a child process.
It needs only Dart, not Flutter, plus libsodium (`sudo apt install libsodium23`; on Windows, set `LIBSODIUM_PATH`
to a `libsodium.dll`).

```bash
dart pub get
dart bin/appbot.dart --programs ../../glp_multiagent/assets/glp/programs --data /var/lib/grassroots-bot --port 5701
```

- `--programs`: the compiled programs that `glp_multiagent/tool/sync_glp_assets.sh` makes, including
  `social/graph/core/relay.json`, the relay the bot uses.
- `--data`: the bot's key and state. Generations go under it, in `g1`, `g2`, and so on.
- `--port`: a status page on 127.0.0.1, serve it at `/appbot/` on the web app's host. It gives the bot's state, its
  key (the web app reads it there) and, with `?log=1`, its recent log.

The runner restarts the bot a minute after it ends. If the bot gets stuck waiting for people who left, the runner
starts a new bot with a key of its own.

The whole setup (web app, relay and bot) is in [glp_multiagent/web/README.md](../../glp_multiagent/web/README.md).
