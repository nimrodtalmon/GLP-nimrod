/// The layer of the Grassroots App in a browser (fork prototype, not for the papers): a browser has no radio and no
/// local network, so this layer reaches no one by itself; it holds the person's key pair and signs, and every
/// message goes through the relay that wraps it (relayed_network.dart), which reports the peers it reaches as found
/// nearby while the person's place is open.
library;

import 'dart:typed_data';

import 'package:glp_runtime/multiagent/glp_network.dart';
import 'package:glp_runtime/multiagent/identity.dart' show PersonIdentity;

class WebNetwork extends GlpNetwork {
  final PubKey pub;
  final Uint8List priv;

  WebNetwork(this.pub, this.priv);

  @override
  PubKey getIdentity() => pub;

  @override
  Future<String> send(PubKey pk, Uint8List payload) => Future.error(StateError('no local path to ${pk.hex}'));

  @override
  void setTrustLevel(ProximityUnderlay underlay, TrustLevel level) {}

  @override
  void acknowledge(String messageId) {}
  @override
  void putKnownPeer(PubKey pk) {}
  @override
  void removeKnownPeer(PubKey pk) {}
  @override
  bool isPeerReachable(PubKey pk) => false;
  @override
  List<Underlay> peerUnderlays(PubKey pk) => const [];
  @override
  Uint8List sign(Uint8List message) => PersonIdentity(pub, priv).sign(message);
  @override
  bool verify(PubKey signer, Uint8List message, Uint8List signature) => PersonIdentity.verify(signer, message, signature);
  @override
  List<DiscoveredPeer> getPeers() => const [];
  @override
  String? getPublicAddress() => null;
  @override
  String? networkIdentity() => null;
  @override
  void putPeerAddress(PubKey pk, String address) {}
  @override
  String? observedPeerAddress(PubKey pk) => null;
  @override
  void punchUdp(String address) {}
  @override
  void putRendezvousServer(PubKey pk, String address) {}
  @override
  void removeRendezvousServer(PubKey pk) {}
  @override
  Future<PlaceCentre?> declarePlace(String place, PlaceCentre? centre, double radiusMetres) => Future.value(null);
  @override
  Future<void> removePlace(String place) => Future.value();
}
