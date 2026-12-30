/// What the networking layer has at this moment, for the person and for whoever tests the app: which of Bluetooth,
/// the local network and the Internet work on this phone, whether her place is open, and by which of them each person
/// is reached.  It is read off the layer's own state and changes nothing in it: People and a person's page say how
/// each friend is reached, Settings' page Connections shows it all, and its Copy report gives it as text, for an issue
/// on GitHub (phones/docs/contributors.md).
library;

import 'package:grassroots_networking/grassroots_networking.dart';

/// An underlay in a person's words.
String underlayName(Underlay u) => switch (u) {
      Underlay.pan => 'Bluetooth',
      Underlay.lan => 'local network',
      Underlay.wan => 'Internet',
    };

/// The state of the layer, in the person's words.
class Connections {
  final AppState state;

  /// The keys of the servers the app is configured with, which are no persons (services.json).
  final Set<String> servers;
  const Connections(this.state, {this.servers = const {}});

  /// The underlays the person of key [k] is reached over now, an attested or unattested session standing on each.
  Set<Underlay> pathsTo(String k) => state.peers.peers[k]?.reachableUnderlays ?? const {};

  /// How [k] is reached now, in words.
  String lineOf(String k) {
    final ps = pathsTo(k);
    return ps.isEmpty ? 'Not connected now' : 'Connected · ${ps.map(underlayName).join(', ')}';
  }

  /// Whether her place is open: the trust of the proximity underlays (GPE:1).
  bool get placeOpen =>
      ProximityUnderlay.values.any((u) => state.settings.trustLevelOf(u) == ColdCallTrustLevel.open);

  bool get _server => servers.any((k) => pathsTo(k).contains(Underlay.wan));

  /// The ways this phone has, each with its state in words and whether it works.
  List<({String title, String line, bool on})> get ways {
    final t = state.transports;
    final ble = t.bleState == TransportState.active;
    final udp = t.udpState == TransportState.active;
    final lan = udp && state.localNetwork.network.networkId != null;
    final public = t.publicAddress;
    return [
      (
        title: 'Bluetooth',
        line: ble ? 'On' : 'Off: turn Bluetooth on, and allow it for this app',
        on: ble
      ),
      (title: 'Local network', line: lan ? 'On this Wi-Fi' : 'Not on a local network', on: lan),
      (
        title: 'Internet',
        line: _server
            ? 'On; the meeting server answers'
            : udp
                ? 'The meeting server has not answered yet'
                : 'Off',
        on: _server || public != null
      ),
    ];
  }

  /// What the screens say of it, of the persons [ks]: the same text, the same screens.
  String said(Iterable<String> ks) => [
        placeOpen,
        for (final w in ways) '${w.line} ${w.on}',
        for (final k in ks) lineOf(k),
      ].join('|');

  /// All of it as text, with [names] of the persons to tell of, the app's [build] and the phone's [key].
  String report({required String build, required String key, required Map<String, String> names, required DateTime now}) {
    final t = state.transports;
    String ago(DateTime? d) => d == null ? 'never' : '${now.difference(d).inSeconds}s ago';
    final b = StringBuffer()
      ..writeln('Grassroots App, connections, ${now.toUtc().toIso8601String()}')
      ..writeln('build $build')
      ..writeln('key $key')
      ..writeln('bluetooth ${t.bleState.name}${t.bleError == null ? '' : ' (${t.bleError})'}, scanning ${t.bleScanning}')
      ..writeln('udp ${t.udpState.name}${t.udpError == null ? '' : ' (${t.udpError})'}, network ${t.networkConnectionType.name}')
      ..writeln('local network ${state.localNetwork.network.networkId ?? 'none'}, public address ${t.publicAddress ?? 'none'}')
      ..writeln('place ${placeOpen ? 'open' : 'closed'}');
    void peer(String k, String who) {
      final p = state.peers.peers[k];
      b.writeln('$who ${k.length > 8 ? k.substring(0, 8) : k}: ${p == null ? 'no state' : [
          for (final u in Underlay.values)
            '${u.name} ${pathsTo(k).contains(u) ? 'connected' : p.isAuthenticatedOn(u) ? 'session, not attested' : 'none'}'
                '${p.attestationFor(u) == null ? '' : p.attestationFor(u)!.isAttested ? ' attested' : ' unattested'}'
                ' (seen ${ago(p.lastSeenOn(u))})'
        ].join('; ')}${p?.udpAddress == null ? '' : '; address ${p!.udpAddress}'}');
    }

    for (final k in servers) {
      peer(k, 'server');
    }
    names.forEach((k, n) => peer(k, n));
    return b.toString();
  }
}
