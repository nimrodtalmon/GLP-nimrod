/// The Grassroots App on the real entry, two and three phones in one process:
/// each phone a [SuperAppPhone], the app's own host (lib/superapp_host.dart),
/// its agent over a network in this process, and its person acting on the
/// constructs home draws, as on a phone.  Not the boot form: no person is
/// scripted in GLP; each agent starts from every agent's initial goal, and
/// the application's first act, `superapp(Me, [], [])`, no peer known and no
/// rendezvous server configured, starts superapp/5 (GSA
/// paper, Appendix "The Operating System", "Boot"; IGLP, Implementation
/// Notes, "Boot").
///
/// The network carries payloads between keys, and reports discovery as GNA's
/// layer does: an agent on a proximity underlay contacts another it does not
/// know only while the trust of that underlay is open at both (GNA, "Trust
/// levels": "Open: The agent completes the ANNOUNCE exchange and the Noise XX
/// handshake with any unknown contact"; "Closed: The agent answers only an IK
/// handshake from a known key"), and then each is told the other,
/// `onPeerDiscovered(pk)` on that underlay (GNA, Section "Proximity").  So the
/// phones meet only once both persons open the place, GPE:1, which the
/// operating system turns into `declare(trust(pan, open))` and
/// `declare(trust(lan, open))` (GSA paper, Appendix, "Nearby").
///
/// What each person does and sees, as nearby_boot.glp and nearby3_boot.glp
/// have it under :boot: at start each operating system declares both trusts
/// closed (GSA paper, Appendix, "Nearby": "At start the operating system
/// declares the trust of pan and of lan closed"); both open the place; each is
/// nearby the other and the operating system with the smaller key puts the
/// encounter, GPE:2, each consenting while the place is open; each declares
/// the other to the layer a known peer ("The operating system declares to the
/// layer, as a known peer, every person its person knows"); home shows each
/// the other, `nearby([K])`, with a card for them and the button befriend;
/// alice befriends bob, GSG:1, by picking befriend on his card, no key typed
/// ("the person befriends one by picking them there"), bob says yes on his
/// card, and both are told `connected(K)`.  With three, carol opens her place
/// after alice and bob are friends, and meets both.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/grassroots_shell.dart';
import 'package:glp_multiagent/ui_runtime/term.dart';

import 'helpers/air.dart';
import 'helpers/superapp_phone.dart';
import 'programs_dir.dart';

void main() {
  final programs = programsDir();
  final air = Air();
  final phones = <SuperAppPhone>[];

  Future<SuperAppPhone> phone(String name, {bool unattested = false}) async {
    final p = await SuperAppPhone.start(name, air, programs, unattested: unattested);
    phones.add(p);
    return p;
  }

  tearDownAll(() {
    for (final p in phones) {
      p.host.dispose();
    }
  });

  late SuperAppPhone alice, bob;

  test('two phones: the first act superapp(Me, [], []) starts the Grassroots '
      'App, and home is drawn with Open place, Close place, Invite by link and '
      'the opening of a link', () async {
    alice = await phone('alice');
    bob = await phone('bob');
    for (final p in [alice, bob]) {
      final w = formatTerm(p.form()!.widget);
      // No form takes a key typed: a person is known by an encounter, a link
      // or an introduction, and befriended by picking them in Nearby (GSA #2,
      // 2026-11-08 08:07 UTC, item 2).
      expect(w, isNot(contains('form(connect,')));
      // Invite by link (GRV's interface pragma Registration) a button, and
      // the opening of a link a form with the link's text (GDS's
      // implementation pragma Contact), and List, List unlisted and Unlist
      // (GDS's interface pragma Listing), and Acquaint, a person picked
      // (Knowledge:2's interface pragma, programs/gsc/Knowledge.txt).
      expect(
          w,
          endsWith('button(open_place), button(close_place), '
              "button(invite_link), form(open_link, [field('Link', text)]), "
              "form(list, [field('Email', text), field('Name', text)]), "
              "form(list_unlisted, [field('Email', text), field('Name', text)]), "
              "button(unlist), form(acquaint, [field('Person', peer)]), "
              "form(vouch, [field('Person', peer)])]))"));
      await p.host.idle;
      expect(p.net.declared, ['pan closed', 'lan closed'],
          reason: 'both trusts are declared closed at start, and stay so '
              'until the place is opened');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('both open the place (GPE:1): each meets the other (GPE:2) and home '
      'shows each the other nearby', () async {
    alice.request(const GAtom('open_place'));
    bob.request(const GAtom('open_place'));
    await alice.until(() => alice.notices().contains('nearby([${bob.key}])'));
    await bob.until(() => bob.notices().contains('nearby([${alice.key}])'));
    for (final p in [alice, bob]) {
      expect(p.net.declared,
          ['pan closed', 'lan closed', 'pan open', 'lan open']);
      expect(p.errors, isEmpty);
    }
    // Each knows the other now, and declared them a known peer.
    expect(alice.net.known, contains(bob.key));
    expect(bob.net.known, contains(alice.key));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('alice befriends bob (GSG:1) by picking him in Nearby, no key typed; '
      'bob says yes on his card, and both are told they are friends', () async {
    await alice.until(() => alice.nearbyCard(bob.key) != null);
    expect(formatTerm(alice.nearbyCard(bob.key)!.widget),
        "form(nearby, [field('Friend', shown), field('Befriend', button(befriend))])");
    alice.befriend(bob.key);
    await bob.until(() => bob.card() != null);
    bob.yes();
    await alice.until(() => alice.notices().contains('connected(${bob.key})'));
    await bob.until(() => bob.notices().contains('connected(${alice.key})'));
    expect(alice.errors, isEmpty);
    expect(bob.errors, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a third phone: carol opens her place, and she, alice and bob each see '
      'the other two nearby', () async {
    final carol = await phone('carol');
    carol.request(const GAtom('open_place'));
    final both = ([alice.key, bob.key]..sort()).join(', ');
    await carol.until(() => carol.notices().contains('nearby([$both])'));
    final ac = ([alice.key, carol.key]..sort()).join(', ');
    final bc = ([bob.key, carol.key]..sort()).join(', ');
    // Home shows the persons nearby in the order of their keys (place.glp,
    // nearby(Ks)).
    await alice.until(() => alice.notices().contains('nearby([$bc])'));
    await bob.until(() => bob.notices().contains('nearby([$ac])'));
    expect(carol.errors, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('the standard UI package\'s world (grassroots_shell.dart): carol sees '
      'alice and bob nearby, befriends alice by the answer befriend, alice is '
      'asked and answers yes, and both are told they are friends', () async {
    final carol = phones.last;
    String name(String k) => k == alice.key ? 'Alice' : k == carol.key ? 'Carol' : 'Bob';
    await carol.until(() => (homeAsks(carol.ui, name)['nearby'] as List).length == 2);
    final near = homeAsks(carol.ui, name)['nearby'] as List;
    expect([for (final n in near) (n as Map)['id']]..sort(), [alice.key, bob.key]..sort());
    final toAlice = near.firstWhere((n) => (n as Map)['id'] == alice.key) as Map;
    expect(toAlice['cid'], '${carol.nearbyCard(alice.key)!.id}');
    expect(answerOf(carol.ui, int.parse(toAlice['cid'] as String), 'befriend'), isTrue);
    await alice.until(() => (homeAsks(alice.ui, name)['asks'] as List).isNotEmpty);
    final ask = (homeAsks(alice.ui, name)['asks'] as List).single as Map;
    expect(ask['who'], carol.key);
    expect(ask['text'], 'Carol wants to be your friend.');
    expect(ask['answers'], ['yes', 'no']);
    expect(answerOf(alice.ui, int.parse(ask['cid'] as String), 'yes'), isTrue);
    await alice.until(() => alice.notices().contains('connected(${carol.key})'));
    await carol.until(() => carol.notices().contains('connected(${alice.key})'));
    expect(homeAsks(alice.ui, name)['asks'], isEmpty);
    expect(carol.errors, isEmpty);
    expect(alice.errors, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a device accepted by its link (main_superapp.dart, Accept a device): Home shows it reaching, then '
      'unreachable after a while with no word from it, then making friends once it is met; Befriend on it and its '
      'friend request are answered by her choice; once friends it is no longer shown', () async {
    final carol = phones[2];
    String name(String k) => k == bob.key ? 'Bot' : 'Carol';
    final now = DateTime.now();
    // Not heard from: reaching, and unreachable once the wait is over.
    final stranger = 'ab' * 32;
    expect(joiningOf(carol.ui, {stranger: now.millisecondsSinceEpoch}, name, now).single['state'], 'reaching');
    expect(
        joiningOf(carol.ui, {stranger: now.subtract(reachWithin).millisecondsSinceEpoch}, name, now).single['state'],
        'unreachable');
    // Carol and bob met nearby, not friends yet: bob, accepted by carol by his link, is on his way to be her friend.
    final linked = {bob.key: now.millisecondsSinceEpoch};
    final j = joiningOf(carol.ui, linked, name, now).single;
    expect(j['id'], bob.key);
    expect(j['state'], 'befriending');
    final mine = answeredByLink(carol.ui, {bob.key});
    expect(mine, [(carol.nearbyCard(bob.key)!.id, 'befriend')]);
    for (final (id, a) in mine) {
      expect(answerOf(carol.ui, id, a), isTrue);
    }
    // Bob, who accepted carol by her link as well, says yes by that choice.
    await bob.until(() => bob.card() != null);
    final his = answeredByLink(bob.ui, {carol.key});
    expect(his, contains((bob.card()!.id, 'yes')));
    for (final (id, a) in his) {
      expect(answerOf(bob.ui, id, a), isTrue);
    }
    await carol.until(() => carol.notices().contains('connected(${bob.key})'));
    expect(joiningOf(carol.ui, linked, name, DateTime.now()), isEmpty);
    expect(carol.errors, isEmpty);
    expect(bob.errors, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('alice closes the place (GPE:1): the trust of both underlays is '
      'declared closed again', () async {
    alice.request(const GAtom('close_place'));
    await alice.host.idle;
    expect(alice.net.declared, [
      'pan closed', 'lan closed', 'pan open', 'lan open', 'pan closed',
      'lan closed'
    ]);
    expect(alice.errors, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('an unattested agent (a server\'s, with no secure element) is met only by '
      'a person who accepts it (vouch): alice accepts dave, both open the place, '
      'each meets the other, alice befriends dave and dave says yes; carol, who '
      'did not accept him, does not meet him', () async {
    final carol = phones[2];
    final dave = await phone('dave', unattested: true);
    alice.request(GStruct('vouch', [GAtom(dave.key)]));
    alice.request(const GAtom('open_place'));
    dave.request(const GAtom('open_place'));
    await alice.until(() => alice.nearbyCard(dave.key) != null);
    await dave.until(() => dave.nearbyCard(alice.key) != null);
    alice.befriend(dave.key);
    await dave.until(() => dave.card() != null);
    dave.yes();
    await alice.until(() => alice.notices().contains('connected(${dave.key})'));
    await dave.until(() => dave.notices().contains('connected(${alice.key})'));
    await carol.host.idle;
    expect(carol.nearbyCard(dave.key), isNull);
    expect(alice.errors, isEmpty);
    expect(dave.errors, isEmpty);
    expect(carol.errors, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
