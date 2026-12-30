/// What the app says of the layer's state (lib/connections.dart).
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/connections.dart';
import 'package:grassroots_networking/grassroots_networking.dart';

void main() {
  final bob = 'ab' * 32, server = 'cd' * 32;
  PeerState peer(String k, {bool ble = false, bool wan = false}) => PeerState(
        publicKey: Uint8List.fromList([for (var i = 0; i < 32; i++) int.parse(k.substring(2 * i, 2 * i + 2), radix: 16)]),
        bleAuthenticated: ble,
        bleAttestation: ble ? PeerAttestation.unattested : null,
        wanAuthenticated: wan,
        wanAttestation: wan ? PeerAttestation.unattested : null,
      );

  test('a phone with nothing on: each way says why, and no one is connected', () {
    const c = Connections(AppState());
    expect([for (final w in c.ways) w.on], [false, false, false]);
    expect(c.lineOf(bob), 'Not connected now');
    expect(c.placeOpen, isFalse);
  });

  test('a friend is reached over what a session with an answered attestation stands on; the server is the Internet', () {
    final state = AppState(peers: PeersState(peers: {bob: peer(bob, ble: true, wan: true), server: peer(server, wan: true)}));
    final c = Connections(state, servers: {server});
    expect(c.lineOf(bob), 'Connected · Bluetooth, Internet');
    expect(c.ways.last, (title: 'Internet', line: 'On; the meeting server answers', on: true));
    final gone = Connections(AppState(peers: PeersState(peers: {server: peer(server, wan: true)})), servers: {server});
    expect(gone.said([bob]), isNot(c.said([bob])));
    final r = c.report(build: 'abc', key: 'ef' * 32, names: {bob: 'Bob'}, now: DateTime(2026, 12, 30));
    expect(r, contains('build abc'));
    expect(r, contains('server cdcdcdcd'));
    expect(r, contains('Bob abababab: pan connected unattested'));
  });

  test('her place is open while the trust of Bluetooth or the local network is', () {
    final s = const SettingsState().withTrustLevel(ProximityUnderlay.pan, ColdCallTrustLevel.open);
    expect(Connections(AppState(settings: s)).placeOpen, isTrue);
  });
}
