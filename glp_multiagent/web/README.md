# The Grassroots App in a browser

The same app as on a phone (`lib/main_web.dart`): the same program and screens, the person's agent running in the
browser, its state kept in the browser's storage.  A browser has no network of its own to other devices, so it
reaches people only through a relay (`servers/relay`, an optional layer 2); without one it reaches no one.

## Building and serving it

```bash
cd glp_multiagent
bash tool/sync_glp_assets.sh
flutter build web --wasm --pwa-strategy=none -t lib/main_web.dart
```

Serve `build/web/` over HTTPS from any web server, with the relay's address in
`programs/social/graph/core/relay.json` before the build (`servers/relay/README.md`).

The page's address may name the person, `?as=bob`, so that one browser holds two, each kept apart, and start over,
`?new`.
