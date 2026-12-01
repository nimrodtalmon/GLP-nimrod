/// A layer-2 path between phones that are not near each other (fork prototype, not for the papers):
/// a store-and-forward relay anyone may run (servers/relay: POST /send, /inbox, /ack,
/// each request signed with the sender's Ed25519 key), over HTTPS, so it passes any NAT and any network
/// that lets a browser out.
///
/// [RelayedGlpNetwork] wraps the phone's own layer: everything is the inner layer's, but a message to a
/// peer the inner layer cannot reach goes through the relay, and the relay's messages are delivered as
/// the inner layer's are, over [Underlay.wan].  The peers the relay knows of ([RelayConfig.peers], and
/// whoever writes to this phone through it) are reported to the program as found nearby on the LAN while
/// the LAN's trust is open, so the super-app's Nearby shows them.
///
/// The relay sees who writes to whom and when; the payload is the inner layer's opaque bytes, base64,
/// not encrypted end to end here (the relay is reached over TLS).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:glp_runtime/multiagent/glp_network.dart';

import 'relay_post.dart';

/// The relay and the peers announced through it: `relay.json` beside services.json, `{"relay": url,
/// "peers": [key hex, ...]}`.
class RelayConfig {
  final Uri relay;
  final List<String> peers;

  /// The names the peers are announced under, by key hex, where given: `{"key": hex, "name": text}`.
  final Map<String, String> names;
  const RelayConfig(this.relay, this.peers, [this.names = const {}]);

  static RelayConfig? read(String coreDir) {
    final f = File('$coreDir/relay.json');
    if (!f.existsSync()) return null;
    final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    final peers = <String>[], names = <String, String>{};
    for (final p in (j['peers'] as List? ?? const [])) {
      if (p is Map) {
        peers.add(p['key'] as String);
        if (p['name'] is String) names[p['key'] as String] = p['name'] as String;
      } else {
        peers.add('$p');
      }
    }
    return RelayConfig(Uri.parse(j['relay'] as String), peers, names);
  }
}

/// The relay's configuration with the key of the bot served beside it, read off the bot's page (`/appbot/` at the
/// relay's host, its `bot`): the bot may be given a new key without a new build of the app.  Where the page does not
/// answer, the configuration as it was.
Future<RelayConfig> withServedBot(RelayConfig c, {Uri? page}) async {
  final poster = RelayPoster();
  try {
    final body = await poster.get(page ?? c.relay.resolve('/appbot/'));
    final k = body == null ? null : (jsonDecode(body) as Map<String, dynamic>)['bot'];
    if (k is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(k) || c.peers.contains(k)) return c;
    final names = {...c.names};
    final old = [for (final p in c.peers) if (names[p] == 'Grassroots Bot') p];
    for (final o in old) {
      names.remove(o);
    }
    names[k] = 'Grassroots Bot';
    return RelayConfig(c.relay, [for (final p in c.peers) if (!old.contains(p)) p, k], names);
  } catch (_) {
    return c;
  } finally {
    poster.close();
  }
}

class RelayedGlpNetwork extends GlpNetwork {
  final GlpNetwork inner;
  final RelayConfig config;
  final RelayPoster _http = RelayPoster();
  static const _app = 'glp';

  /// Every peer through the relay, the inner layer reaching no one (a browser's, web/web_network.dart).
  final bool relayAll;

  /// The relay's second kind of message: "I am near you", a greeting sent to each peer the relay knows when this
  /// phone's place opens, and answered by a peer whose place is open, so that each finds the other, as two radios
  /// do, and neither finds a peer whose place is closed: one closed does not answer, and answers the next
  /// greeting, which it sends itself when it opens.  Its body says which: '' or 'hello' a greeting, 'reply' an
  /// answer, which is not answered.
  static const _near = 'near';
  final Set<String> _toldNear = {};

  /// Peers reachable through the relay: those announced, and those who wrote here.
  final Set<String> _relayPeers = {};

  /// Peers reported connected over the relay.
  final Set<String> _connected = {};

  /// Messages delivered and not yet acknowledged by the runtime: id → (app, from, relay id).
  final Map<String, List<String>> _pendingAck = {};
  int _after = 0;
  int _seq = 0;
  bool _running = false;
  bool _lanOpen = false;
  final Set<String> _discovered = {};

  /// Told each relay event, for a log.
  void Function(String line)? onLog;

  /// The zone it was made in, where its reports are made, whoever calls it.
  final Zone _zone = Zone.current;

  void _later(void Function() f) => _zone.run(() => Timer.run(f));

  /// The app a peer reached through the relay is reported running: the relay carries no attestation (it is a layer
  /// 2, outside the papers), so the person's own app, assumed of every peer, unverified; null, unattested, and the
  /// operating system adopts no channel to the peer (GSA, Appendix "The Operating System").
  final Application? peerApplication;

  RelayedGlpNetwork(this.inner, this.config, {this.relayAll = false, this.peerApplication}) {
    _relayPeers.addAll(config.peers);
    inner.onPeerConnected = (pk, u, app) => onPeerConnected?.call(pk, u, app);
    inner.onPeerDisconnected = (pk, u) => onPeerDisconnected?.call(pk, u);
    inner.onMessageReceived = (s, p, id, sid, u) => onMessageReceived?.call(s, p, id, sid, u);
    inner.onPeerDiscovered = (pk, u) => onPeerDiscovered?.call(pk, u);
    inner.onPeerLost = (pk, u) => onPeerLost?.call(pk, u);
    inner.onNetworkChanged = (a, b) => onNetworkChanged?.call(a, b);
    // A layer with no geofence backend refuses a place-event listener (the phone's has none): places then
    // go unreported, as without the relay.
    try {
      inner.onPlaceEvent = (p, e) => onPlaceEvent?.call(p, e);
    } on StateError {
      // no places on this layer
    }
  }

  /// Starts the long poll of this phone's inbox at the relay.
  void start() {
    if (_running) return;
    _running = true;
    unawaited(_poll());
    // While the place is open, each peer the relay knows is greeted again now and then, so that each knows the
    // other is still there (lastHeard).
    _heartbeat = Timer.periodic(const Duration(seconds: 90), (_) {
      if (!_lanOpen) return;
      // Only peers heard in the last half hour: one long gone is greeted again when it greets.
      for (final h in _relayPeers.toList()) {
        if (h != _me && heardWithin(h, const Duration(minutes: 30))) _sayNear(h, again: true);
      }
    });
  }

  Timer? _heartbeat;

  /// When each peer was last heard through the relay: a greeting, an answer or a message.
  final Map<String, DateTime> lastHeard = {};

  /// Whether [hex] was heard through the relay within [within].
  bool heardWithin(String hex, Duration within) {
    final t = lastHeard[hex];
    return t != null && DateTime.now().difference(t) < within;
  }

  void dispose() {
    _running = false;
    _heartbeat?.cancel();
    _http.close();
  }

  String get _me => inner.getIdentity().hex;

  static String _hexOf(Uint8List b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();

  Future<Map<String, dynamic>> _post(String path, Map<String, Object?> body) async {
    final b = jsonEncode(body);
    final t = DateTime.now().millisecondsSinceEpoch;
    final sig = inner.sign(Uint8List.fromList(utf8.encode('gasrelay1\n$path\n$_me\n$t\n$b')));
    final (status, text) =
        await _http.post(config.relay.resolve(path.substring(1)), jsonEncode({'key': _me, 't': t, 'b': b, 'sig': _hexOf(sig)}));
    final j = jsonDecode(text) as Map<String, dynamic>;
    if (status != 200) throw StateError('relay $path: ${j['error'] ?? status}');
    return j;
  }

  Future<void> _poll() async {
    var backoff = 1;
    while (_running) {
      try {
        final j = await _post('/inbox', {'apps': [_app, _near], 'after': _after, 'wait': 20});
        backoff = 1;
        for (final m in (j['msgs'] as List? ?? const [])) {
          if (m['app'] == _near) {
            final seq = m['seq'] as int;
            if (seq > _after) _after = seq;
            final from = m['from'] as String;
            lastHeard[from] = DateTime.now();
            unawaited(_post('/ack', {
              'acks': [
                [_near, from, m['id']]
              ]
            }).catchError((Object _) => <String, dynamic>{}));
            // The peer's place is open: it is near, where this phone's is open too; a greeting is answered.
            if (_lanOpen) {
              _met(from);
              if (m['box'] != 'reply') _sayNear(from, reply: true);
            } else {
              _relayPeers.add(from);
            }
            continue;
          }
          // None is taken before the runtime listens: the relay holds it till then.
          if (onMessageReceived == null) break;
          final seq = m['seq'] as int;
          if (seq > _after) _after = seq;
          final from = m['from'] as String;
          lastHeard[from] = DateTime.now();
          final id = 'relay-${m['seq']}';
          _pendingAck[id] = [_app, from, m['id'] as String];
          final pk = PubKey.fromHex(from);
          // A sender not met before is reported found first, and its message given a moment after, so that
          // the program has taken in that it is near, as when a radio finds a peer before it hears it.
          final fresh = !_discovered.contains(from);
          _met(from);
          // After the sender is reported found and connected, in the order a layer reports them.
          final first = _connected.add(from);
          final payload = base64Decode(m['box'] as String);
          final sid = m['id'] as String;
          void give() {
            if (first) onPeerConnected?.call(pk, Underlay.wan, peerApplication);
            onMessageReceived?.call(pk, payload, id, sid, Underlay.wan);
          }
          if (fresh && _lanOpen) {
            _zone.run(() => Timer(const Duration(milliseconds: 800), give));
          } else {
            _later(give);
          }
        }
      } catch (e) {
        onLog?.call('relay poll: $e');
        await Future<void>.delayed(Duration(seconds: backoff));
        backoff = (backoff * 2).clamp(1, 30);
      }
    }
  }

  /// A peer reachable through the relay: found nearby on the LAN where its trust is open.
  void _met(String hex) {
    _relayPeers.add(hex);
    // Reported in a later turn of the event loop, as a layer reports, not inside the program's own call.
    if (_lanOpen && _discovered.add(hex)) {
      onLog?.call('found ${hex.substring(0, 8)} on the relay');
      _later(() {
        onLog?.call('reporting ${hex.substring(0, 8)} found (${onPeerDiscovered == null ? 'no one listens' : 'told'})');
        try {
          if (_lanOpen) onPeerDiscovered?.call(PubKey.fromHex(hex), ProximityUnderlay.lan);
        } catch (e, st) {
          onLog?.call('reporting ${hex.substring(0, 8)} failed: $e ${st.toString().split('\n').take(4).join(' | ')}');
        }
      });
    }
  }

  /// Tells [hex] through the relay that this phone is near it: a greeting once while the place is open, or an
  /// answer to its greeting.
  /// Greets [hex] through the relay, a person added by their code: they answer, and each finds the other as if nearby.
  /// True once the two are friends, the program having declared them a known peer ([putKnownPeer]), within
  /// [wait]: an act put to one who is not yet a friend would wait for a link that is not there.  The greeting is
  /// said again every few seconds, the relay dropping one now and then.
  Future<bool> greet(String hex, {Duration wait = const Duration(seconds: 90)}) async {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex) || hex == _me) return false;
    _relayPeers.add(hex);
    final end = DateTime.now().add(wait);
    var said = DateTime(2000);
    while (DateTime.now().isBefore(end)) {
      if (_known.contains(hex)) return true;
      if (!heardWithin(hex, const Duration(minutes: 2)) && DateTime.now().difference(said) > const Duration(seconds: 8)) {
        said = DateTime.now();
        _sayNear(hex, again: true);
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return false;
  }

  /// The peers the program declared known: its friends.
  final Set<String> _known = {};

  void _sayNear(String hex, {bool reply = false, bool again = false}) {
    if (!reply && !_toldNear.add(hex) && !again) return;
    // Said again, a few times, where the relay drops it (a gateway error now and then).
    Future<void> say(int attempt) async {
      try {
        await _post('/send', {
          'msgs': [
            {'to': hex, 'app': _near, 'id': 'near-${DateTime.now().microsecondsSinceEpoch}', 'nonce': '-', 'box': reply ? 'reply' : 'hello'}
          ]
        });
      } catch (e) {
        onLog?.call('relay near: $e');
        if (attempt < 5) {
          await Future<void>.delayed(Duration(seconds: 2 * attempt));
          return say(attempt + 1);
        }
        if (!reply && !again) _toldNear.remove(hex);
      }
    }

    unawaited(say(1));
  }

  @override
  PubKey getIdentity() => inner.getIdentity();

  @override
  void putKnownPeer(PubKey pk) {
    inner.putKnownPeer(pk);
    _known.add(pk.hex);
    // A friend reached through the relay is reported connected over it, again if it was reported before it was a
    // friend: a report then, of a stranger, is not taken as the friend's.
    if (_relayPeers.contains(pk.hex) && !inner.isPeerReachable(pk)) {
      _connected.add(pk.hex);
      _later(() => onPeerConnected?.call(pk, Underlay.wan, peerApplication));
    }
  }

  @override
  void removeKnownPeer(PubKey pk) => inner.removeKnownPeer(pk);

  @override
  bool isPeerReachable(PubKey pk) => inner.isPeerReachable(pk) || _relayPeers.contains(pk.hex);

  @override
  List<Underlay> peerUnderlays(PubKey pk) {
    final u = inner.peerUnderlays(pk);
    if (u.isNotEmpty || !_relayPeers.contains(pk.hex)) return u;
    return const [Underlay.wan];
  }

  @override
  Future<String> send(PubKey pk, Uint8List payload) async {
    // Through the inner layer; a peer it cannot reach that the relay knows goes through the relay.
    // The inner layer where it reaches the peer; else the relay, for anyone: a peer added by their code may be
    // nowhere near (a browser, a phone on another network).
    if (!relayAll && inner.isPeerReachable(pk)) return inner.send(pk, payload);
    _relayPeers.add(pk.hex);
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_seq++}';
    // A send the network drops is tried again, a few times, with the same id: a message lost would hold an act
    // that waits for it.
    for (var attempt = 1;; attempt++) {
      try {
        await _post('/send', {
          'msgs': [
            {'to': pk.hex, 'app': _app, 'id': id, 'nonce': '-', 'box': base64Encode(payload)}
          ]
        });
        break;
      } catch (e) {
        if (attempt >= 5) rethrow;
        onLog?.call('relay send to ${pk.hex.substring(0, 8)}: $e; again');
        await Future<void>.delayed(Duration(seconds: attempt * 2));
      }
    }
    if (_connected.add(pk.hex)) _later(() => onPeerConnected?.call(pk, Underlay.wan, peerApplication));
    return id;
  }

  @override
  void acknowledge(String messageId) {
    final a = _pendingAck.remove(messageId);
    if (a == null) {
      inner.acknowledge(messageId);
      return;
    }
    unawaited(_post('/ack', {
      'acks': [a]
    }).catchError((Object e) {
      onLog?.call('relay ack: $e');
      return <String, dynamic>{};
    }));
  }

  @override
  Uint8List sign(Uint8List message) => inner.sign(message);

  @override
  bool verify(PubKey signer, Uint8List message, Uint8List signature) => inner.verify(signer, message, signature);

  @override
  List<DiscoveredPeer> getPeers() => [
        ...inner.getPeers(),
        if (_lanOpen)
          for (final h in _discovered) DiscoveredPeer(PubKey.fromHex(h), ProximityUnderlay.lan),
      ];

  @override
  void setTrustLevel(ProximityUnderlay underlay, TrustLevel level) {
    inner.setTrustLevel(underlay, level);
    onLog?.call('trust ${underlay.name} ${level.name}');
    if (underlay != ProximityUnderlay.lan) return;
    final open = level == TrustLevel.open;
    if (open == _lanOpen) return;
    _lanOpen = open;
    if (open) {
      _toldNear.clear();
      // Each peer the relay knows is greeted; it is found when it answers, its place open.
      for (final h in _relayPeers.toList()) {
        if (h == _me) continue;
        _sayNear(h);
      }
    } else {
      final lost = _discovered.toList();
      _discovered.clear();
      _later(() {
        for (final h in lost) {
          onPeerLost?.call(PubKey.fromHex(h), ProximityUnderlay.lan);
        }
      });
    }
  }

  @override
  String? getPublicAddress() => inner.getPublicAddress();
  @override
  String? networkIdentity() => inner.networkIdentity();
  @override
  void putPeerAddress(PubKey pk, String address) => inner.putPeerAddress(pk, address);
  @override
  void putRendezvousServer(PubKey pk, String address) => inner.putRendezvousServer(pk, address);
  @override
  void removeRendezvousServer(PubKey pk) => inner.removeRendezvousServer(pk);
  @override
  String? observedPeerAddress(PubKey pk) => inner.observedPeerAddress(pk);
  @override
  void punchUdp(String address) => inner.punchUdp(address);
  @override
  Future<PlaceCentre?> declarePlace(String place, PlaceCentre? centre, double radiusMetres) =>
      inner.declarePlace(place, centre, radiusMetres);
  @override
  Future<void> removePlace(String place) => inner.removePlace(place);
}
