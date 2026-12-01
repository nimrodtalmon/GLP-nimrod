# A relay for phones and browsers that are not near each other

An optional layer 2, outside the papers: phones that cannot reach each other directly (no common network, no
Bluetooth, a browser) can pass their messages through a relay.  Anyone can run one, for the people who choose it;
no relay is configured by default.

- Every request is signed by the sender's key, and the relay is reached over HTTPS.
- Messages are not yet encrypted end to end: the relay can read what passes through it, and sees who sends to whom,
  when, and how much.  Use only a relay you trust.

## Running one

```bash
cd servers/relay
dart pub get
DATA=/var/lib/grassroots-relay dart bin/relay.dart 8787
```

Put it behind HTTPS (for example Caddy, `reverse_proxy 127.0.0.1:8787`), so that browsers may use it.

## Using it

Give the app the relay's address before building it, in `programs/social/graph/core/relay.json` (not committed):

```json
{"relay": "https://your.host/relay/", "peers": []}
```

`peers` may list keys the app greets through the relay at its start, each `{"key": "<64 hex>", "name": "..."}`.
The phone app (`lib/main_superapp.dart`) and the web app (`lib/main_web.dart`) read it; without it the phone uses
only its own networks, and the web app reaches no one.

`dart test` runs `test/relay_test.dart`.
