/// A phone stand-in on the real relay (fork prototype): the Grassroots App's agent with home as App, its
/// network the relay alone (no radio, no UDP), its person scripted as a person would tap; it meets the
/// peer relay.json announces, befriends it, takes the Friendship it offers, and knows it there.  Prints
/// each step, `OK <step>` or `FAIL <step>`.  For testing the relay path from a machine with only HTTPS.
///
///   dart run tool/probe/relay_probe.dart --programs assets/glp/programs [--play]
///
/// --play: then Chat and Chess, as the phone's screens: the peer writes first and answers, a game is started with
/// it, e2-e4 given by two taps on the chessboard program's board, and the peer answers with its move.
///
/// HTTPS_PROXY and SSL_CERT_FILE, where set, are used.
library;

import 'dart:async';
import 'dart:io';

import 'package:glp_multiagent/app_home.dart';
import 'package:glp_multiagent/apps/mini_app.dart';
import 'package:glp_multiagent/ui_runtime/pictures.dart';
import 'package:glp_multiagent/manifests/superapp_ui.dart';
import 'package:glp_multiagent/relayed_network.dart';
import 'package:glp_multiagent/superapp_host.dart';
import 'package:glp_multiagent/ui_runtime/bridge.dart';
import 'package:glp_multiagent/ui_runtime/term.dart';
import 'package:glp_runtime/multiagent/simulation_network.dart' show generateKeyPair;

import 'air.dart';

Future<void> main(List<String> argv) async {
  final i = argv.indexOf('--programs');
  final programs = Directory(i >= 0 ? argv[i + 1] : 'assets/glp/programs').absolute.path;
  final core = '$programs/social/graph/core';
  final config = RelayConfig.read(core)!;
  final peer = config.peers.first;

  final proxy = Platform.environment['HTTPS_PROXY'] ?? Platform.environment['https_proxy'];
  final ca = Platform.environment['SSL_CERT_FILE'];
  final ctx = SecurityContext(withTrustedRoots: true);
  if (ca != null && File(ca).existsSync()) ctx.setTrustedCertificates(ca);
  final http = HttpClient(context: ctx)..connectionTimeout = const Duration(seconds: 20);
  if (proxy != null) {
    final u = Uri.parse(proxy);
    http.findProxy = (_) => 'PROXY ${u.host}:${u.port}';
  }

  final net = RelayedGlpNetwork(AirNetwork(generateKeyPair(), Air()), config, http: http)
    ..onLog = ((l) => stdout.writeln('RELAY $l'));
  final host = SuperAppHost(
    agentId: 'probe',
    program: core,
    rootSelfGlpPath: '$programs/self.glp',
    network: net,
    manifest: superappManifest,
    services: readServices(core),
  );
  host.onOutput = (l) {
    if (l.startsWith('[ERROR]')) stdout.writeln(l);
  };
  await host.start();
  net.start();
  final home = AppHome(host)..onAct = ((w) => stdout.writeln('POLICY $w'));
  home.start();
  final me = host.key;
  stdout.writeln('PROBE $me -> peer ${peer.substring(0, 12)}');

  Future<bool> until(String step, bool Function() t, {int seconds = 90}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (!t()) {
      if (DateTime.now().isAfter(end)) {
        stdout.writeln('FAIL $step');
        final v = formatTerm(host.apps['app']?.bridge.construct(0)?.view ?? const GList([]));
        stdout.writeln('APP VIEW TAIL ${v.length > 3000 ? v.substring(v.length - 3000) : v}');
        for (final c in host.apps['app']?.bridge.constructs ?? const <OpenConstruct>[]) {
          final w = formatTerm(c.widget);
          stdout.writeln('APP CONSTRUCT ${c.id} ${w.length > 200 ? w.substring(0, 200) : w}');
        }
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    stdout.writeln('OK $step');
    return true;
  }

  List<GTerm> atoms(String app) => AppHome.atomsOfView(host.apps[app]?.bridge.construct(0)?.view) ?? const [];
  bool has(String app, String f, [String? arg]) => atoms(app).any((a) =>
      (a is GAtom && a.name == f && arg == null) || (a is GStruct && a.functor == f && (arg == null || formatTerm(a).contains(arg))));
  OpenConstruct? menu(String app) => host.apps[app]?.bridge.constructs
      .where((c) => c.id != 0 && formatTerm(c.widget).contains('social_menu'))
      .firstOrNull;
  Future<bool> act(String step, String app, GTerm a, bool Function() done) async {
    final end = DateTime.now().add(const Duration(seconds: 120));
    var last = DateTime(2000);
    while (!done()) {
      if (DateTime.now().isAfter(end)) {
        stdout.writeln('FAIL $step');
        final v = formatTerm(host.apps[app]?.bridge.construct(0)?.view ?? const GList([]));
        stdout.writeln('${app.toUpperCase()} VIEW TAIL ${v.length > 3000 ? v.substring(v.length - 3000) : v}');
        for (final c in host.ui.bridge.constructs) {
          stdout.writeln('HOME CONSTRUCT ${c.id} ${formatTerm(c.view)}');
        }
        return false;
      }
      final m = menu(app);
      if (m != null && DateTime.now().difference(last) > const Duration(seconds: 20)) {
        last = DateTime.now();
        host.apps[app]!.bridge.grant(m.id, questionAt(m.view) ?? const GList([]), GStruct('propose', [a]));
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    stdout.writeln('OK $step');
    return true;
  }

  OpenConstruct? card(String kind, [String? has]) {
    for (final c in host.ui.bridge.constructs) {
      if (c.id != 0 && formatTerm(c.widget).startsWith('form($kind,') && AppHome.questionIn(c.view) != null &&
          (has == null || formatTerm(c.view).contains(has))) {
        return c;
      }
    }
    return null;
  }

  var ok = await until('App installed as home', () => host.apps['app'] != null);
  if (ok && host.apps['app']!.bridge.constructs.isEmpty) host.activate('app');
  ok = ok && await until('App opened', () => menu('app') != null);
  ok = ok && await act('identity in App', 'app', GStruct('establish', [GAtom(me)]), () => has('app', 'identity'));
  ok = ok && await act('open place in App', 'app', GStruct('open_place', [GAtom(me)]), () => has('app', 'open_place'));
  ok = ok && await until('connected with the peer', () {
    final v = formatTerm(host.ui.bridge.construct(0)?.view ?? const GList([]));
    return v.contains('connected') && v.contains(peer);
  });
  ok = ok && await until('the peer nearby in App', () => has('app', 'nearby', peer));
  ok = ok && await act('know the peer in App', 'app', GStruct('acquaint', [GAtom(me), GAtom(peer)]), () => has('app', 'knows', peer));
  ok = ok && await act('friends in App', 'app', GStruct('befriend', [GAtom(me), GAtom(peer)]), () => has('app', 'friend', peer));
  ok = ok && await until('Friendship offered (Available apps)', () => has('app', 'program', 'Friendship'));
  ok = ok && await act('trust the peer as developer', 'app', GStruct('trust', [GAtom(me), GAtom(peer)]), () => has('app', 'trusts_developer', peer));
  if (ok) {
    final prog = atoms('app').firstWhere((a) => a is GStruct && a.functor == 'program' && formatTerm(a).contains('Friendship')) as GStruct;
    ok = await act('install Friendship', 'app', GStruct('install', [GAtom(me), prog.args[0], prog.args[1]]), () => host.apps['friendship'] != null);
  }
  if (ok && host.apps['friendship']!.bridge.constructs.isEmpty) host.activate('friendship');
  ok = ok && await until('Friendship opened', () => menu('friendship') != null);
  ok = ok && await act('identity in Friendship', 'friendship', GStruct('establish', [GAtom(me)]), () => has('friendship', 'identity'));
  ok = ok && await act('know the peer in Friendship', 'friendship', GStruct('acquaint', [GAtom(me), GAtom(peer)]), () => has('friendship', 'knows', peer));
  // Chats and Chess, as the phone's tabs do: install each the peer offers, write it, play it.
  Future<bool> installOffered(String title, String app) async {
    if (!await until('$title offered', () => has('app', 'program', title))) return false;
    final prog = atoms('app').firstWhere((a) => a is GStruct && a.functor == 'program' && formatTerm(a).contains("'$title'")) as GStruct;
    if (!await act('install $title', 'app', GStruct('install', [GAtom(me), prog.args[0], prog.args[1]]), () => host.apps[app] != null)) {
      return false;
    }
    if (host.apps[app]!.bridge.constructs.isEmpty) host.activate(app);
    return until('$title opened', () => menu(app) != null);
  }

  if (argv.contains('--play')) {
    final chat = MiniApp(host, 'chat'), chess = MiniApp(host, 'chess');
    ok = ok && await installOffered('Chat', 'chat');
    ok = ok && await until('the peer a friend in Chat', () => chat.friends.contains(peer), seconds: 180);
    List<String> heard() => [
          for (final m in chat.facts('message'))
            if (m.length == 3 && textOf(m[0]) == peer) saidOf(m[1]) ?? ''
        ];
    ok = ok && await until('the peer writes first', () => heard().isNotEmpty, seconds: 120);
    if (ok) stdout.writeln('HEARD ${heard().last}');
    var n = 0;
    Future<bool> say(String text) async {
      final k = heard().length;
      chat.propose(GStruct('message', [GAtom(peer), GAtom(me), speechOf(text, me), GString('p${n++}')]));
      final r = await until('the peer answers "$text"', () => heard().length > k, seconds: 120);
      if (r) stdout.writeln('REPLY ${heard().last}');
      return r;
    }
    ok = ok && await say('hi');
    ok = ok && await installOffered('Chess', 'chess');
    ok = ok && await until('the peer a friend in Chess', () => chess.friends.contains(peer), seconds: 180);
    final today = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000;
    if (ok) {
      chess.propose(GStruct('start', [GAtom(me), GAtom(peer), const GString('Probe1'), const GAtom(''), GInt(today), const GInt(7)]));
    }
    ok = ok && await until('the game started', () => chess.facts('at').isNotEmpty, seconds: 120);
    int plies() {
      final at = chess.facts('at');
      final m = at.isEmpty ? null : RegExp(r'(\d+)\)$').firstMatch(textOf(at.first[2]));
      return m == null ? -1 : int.parse(m.group(1)!);
    }
    if (ok) {
      // The move as the person gives it: two taps on the board the drawing program chessboard draws.
      final board = Pictures(programs).of('chessboard')!;
      final a = chess.facts('at').first;
      final next = board.pick(const [12, 28], textOf(a[2]));
      ok = next is PickedValue;
      if (next is PickedValue) {
        chess.propose(GStruct('move', [GAtom(me), a[1], a[0], a[2], a[3], GString(next.value), GInt(today)]));
      }
      ok = ok && await until('e2-e4 and the peer answers', () => plies() >= 2, seconds: 180);
    }
  }
  stdout.writeln(ok ? 'ALL OK' : 'STOPPED');
  // The last messages reach the relay before the probe goes, as a phone stays on.
  await Future<void>.delayed(const Duration(seconds: 15));
  home.dispose();
  net.dispose();
  host.dispose();
  exit(ok ? 0 : 1);
}
