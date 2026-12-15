/// End to end over the real layer, on one machine: a rendezvous server (rv_agent.glp over a headless layer marked
/// as a server), the Grassroots Bot, and Alice, a person's agent driven as the phone's screen drives it.  Alice
/// accepts the bot (vouch), opens the bot's invitation link, and the two become friends through the server; she
/// gets Chess, invites the bot, establishes, says yes to what it asks, and moves e2-e4; the bot answers.  A headless
/// agent has no attestation, so the bot accepts Alice too, as a phone's attestation would admit her.
///
///   dart run bin/e2e.dart --programs <programs> [--minutes 6]
///
/// Prints each step and exits 0 when the bot has answered Alice's move, 1 otherwise.
library;

import 'dart:async';
import 'dart:io';

import 'package:glp_packages/glp_packages.dart';
import 'package:glp_runtime/multiagent/agent_runtime.dart';
import 'package:glp_runtime/multiagent/agent_state_store.dart';
import 'package:glp_runtime/multiagent/glp_network.dart' as glp show PubKey, Application;
import 'package:glp_runtime/packages/package_channel.dart';
import 'package:glp_runtime/wire/artefact.dart' show Artefact;
import 'package:grassroots_networking_core/grassroots_networking_core.dart' hide Application;
import 'package:grassroots_networking_core/src/headless/identity_file.dart';

import '../../../networking/glue/lib/headless_glp_network.dart';
import '../../../glp_multiagent/lib/grassroots_bot.dart';
import '../../../glp_multiagent/lib/manifests/superapp_ui.dart';
import '../../../glp_multiagent/lib/superapp_host.dart';
import '../../../glp_multiagent/lib/ui_runtime/bridge.dart' show questionAt, OpenConstruct;
import '../../../glp_multiagent/lib/ui_runtime/runtime.dart';
import '../../../glp_multiagent/lib/ui_runtime/term.dart';

const String chessPkg = 'chess@fa576538de0de0c1b2634077ffd947801318cbca09ab82a85ab51681fc66e0db';
final Stopwatch clock = Stopwatch()..start();
void say(String l) => stdout.writeln('[${(clock.elapsedMilliseconds / 1000).toStringAsFixed(1)}s] $l');

Future<void> until(bool Function() test, String what, Duration within) async {
  final end = DateTime.now().add(within);
  while (!test()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('waited for $what');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// The question of a stream the person writes: input(P) in its view, or at the tail after the elements drawn.
GList? streamQuestion(GTerm view) {
  var v = view;
  while (v is GStruct && v.functor == '.' && v.args.length == 2) {
    v = v.args[1];
  }
  return questionAt(v);
}

GList? questionIn(GTerm v) {
  final p = questionAt(v);
  if (p != null) return p;
  final kids = v is GStruct ? v.args : (v is GList ? v.items : const <GTerm>[]);
  for (final a in kids) {
    final q = questionIn(a);
    if (q != null) return q;
  }
  return null;
}

bool request(UiRuntime home, GTerm r) {
  for (final c in home.bridge.constructs) {
    if (ctorArgs(c.widget).$1 != 'input_box') continue;
    final p = streamQuestion(c.view);
    if (p == null) continue;
    home.bridge.grant(c.id, p, r);
    return true;
  }
  return false;
}

List<GTerm> notices(UiRuntime home) {
  final v = home.bridge.construct(0)?.view;
  return [
    if (v is GList)
      for (final m in v.items)
        if (ctorArgs(m).$2.length >= 3) ctorArgs(m).$2[2]
  ];
}

List<GTerm> atoms(UiRuntime r) {
  final v = r.bridge.construct(0)?.view;
  var out = const <GTerm>[];
  if (v is GList) {
    for (final e in v.items) {
      final (f, xs) = ctorArgs(e);
      if (f == 'view' && xs.length == 5 && xs[1] is GList) out = (xs[1] as GList).items;
    }
  }
  return out;
}

String widgetName(GTerm w) {
  final (f, xs) = ctorArgs(w);
  return f == 'named' && xs.isNotEmpty ? ctorArgs(xs.first).$1 : f;
}

Future<void> main(List<String> argv) async {
  String? opt(String n) {
    final i = argv.indexOf('--$n');
    return i >= 0 && i + 1 < argv.length ? argv[i + 1] : null;
  }

  final programs = Directory(opt('programs') ?? '../../programs').absolute.path;
  final minutes = int.tryParse(opt('minutes') ?? '') ?? 6;
  final core = '$programs/social/graph/core';
  final store = '$programs/gce/chess/store';
  connectPackageStore(store);
  final tmp = Directory.systemTemp.createTempSync('gbot-e2e');
  final sodium = await initHeadlessSodium();
  var ok = false;
  try {
    await runZoned(() async {
      // The rendezvous server: one of our own on this machine, or, with --real-server, the app's (services.json).
      final real = argv.contains('--real-server');
      final rvId = await loadOrCreateIdentity('${tmp.path}/rv.json');
      final rvLayer = HeadlessGrassrootsNetwork(
          identity: rvId,
          serverAddress: ServerAddress(listenPort: 19516, publicAddress: '127.0.0.1:19516'),
          rendezvousServer: true,
          sodium: sodium,
          outboundQueueStore: FileOutboundQueueStore('${tmp.path}/rvq.json'));
      final rv = AgentRuntime(
          agentId: 'rendezvous',
          program: '$programs/examples/rendezvous/rv_agent.glp',
          rootSelfGlpPath: '$programs/self.glp',
          network: HeadlessGlpNetwork(rvLayer),
          stateStore: FileAgentStateStore('${tmp.path}/rv.state'));
      late final List<Service> services;
      if (real) {
        services = readServices(core);
        say('the app\'s services: ${services.map((s) => '${s.kind.name} ${s.key.substring(0, 8)} ${s.address}').join(', ')}');
      } else {
        await rv.initialize();
        if (!await rvLayer.start()) throw StateError('rv port');
        final rvKey = glp.PubKey.fromList(rvId.publicKey).hex;
        say('rendezvous server $rvKey');
        services = <Service>[(kind: ServiceKind.rendezvous, key: rvKey, address: '127.0.0.1:19516')];
      }

      Future<(SuperAppHost, HeadlessGrassrootsNetwork)> person(String name) async {
        final id = await loadOrCreateIdentity('${tmp.path}/$name.json');
        final store = name == 'bot' ? FileAgentStateStore('${tmp.path}/bot.state') : null;
        final layer = HeadlessGrassrootsNetwork(
            identity: id, sodium: sodium, outboundQueueStore: FileOutboundQueueStore('${tmp.path}/$name-q.json'));
        final host = SuperAppHost(
            agentId: name,
            program: core,
            rootSelfGlpPath: '$programs/self.glp',
            network: HeadlessGlpNetwork(layer),
            manifest: superappManifest,
            services: services,
            stateStore: store,
            installedApp: const glp.Application(developer: 'bot', name: 'grassroots.bot', version: 1));
        host.onOutput = (l) {
          if (l.startsWith('[ERROR]')) say('$name $l');
        };
        if (!await layer.start()) throw StateError('$name port');
        await host.start();
        await until(() => host.ui.bridge.constructs.any((c) => ctorArgs(c.widget).$1 == 'input_box'), '$name home',
            const Duration(seconds: 60));
        say('$name ${host.key.substring(0, 8)} ready');
        return (host, layer);
      }

      var (botHost, botLayer) = await person('bot');
      if (argv.contains('--restart-bot')) {
        // The bot as on a server after a restart: it gets Chess and begins it, is saved, stopped, and started again
        // from its saved state.
        final first = GrassrootsBot(botHost, core: core, chess: chessPkg, packages: PackageHost(PackageStore(Directory(store)), null));
        first.onAct = (l) => say('BOT(before) $l');
        first.start();
        await until(() => botHost.apps['chess']?.bridge.constructs.isNotEmpty ?? false, 'chess at the bot', const Duration(seconds: 60));
        await Future<void>.delayed(const Duration(seconds: 15));
        say('bot saved: ${await botHost.save()}');
        first.dispose();
        botHost.dispose();
        await botLayer.dispose();
        (botHost, botLayer) = await person('bot');
        say('bot restarted');
      }
      final (alice, _) = await person('alice');
      final b = botHost.key, a = alice.key;
      final bot = GrassrootsBot(botHost, core: core, chess: chessPkg, packages: PackageHost(PackageStore(Directory(store)), null));
      String? link;
      bot.onAct = (l) {
        if (l.startsWith('LINK ')) link = l.substring(5);
        say('BOT $l');
      };
      bot.start();
      // Each accepts the other: the bot is a server's agent, and Alice, headless here, has no attestation either.
      say('alice vouch: ${request(alice.ui, GStruct('vouch', [GAtom(b)]))}');
      say('bot vouch: ${request(botHost.ui, GStruct('vouch', [GAtom(a)]))}');
      await until(() => link != null, 'the bot\'s link', const Duration(seconds: 60));
      final text = Uri.decodeComponent(Uri.parse(link!).fragment);
      // --wait N: Alice opens the link N seconds after the bot registered it, as a person does who copies it from
      // the bot's page some minutes later.
      final wait = int.tryParse(opt('wait') ?? '') ?? 0;
      // --save: the bot saves its state first and resumes, as gbot.dart does every three minutes.
      if (argv.contains('--save')) {
        say('bot saved: ${await botHost.save()}');
        await botHost.resume();
      }
      if (wait > 0) {
        say('alice waits ${wait}s');
        await Future<void>.delayed(Duration(seconds: wait));
      }
      say('alice open_link: ${request(alice.ui, GStruct('open_link', [GString(text)]))}');
      var seen = 0;
      Timer.periodic(const Duration(milliseconds: 300), (t) {
        final ns = notices(alice.ui);
        for (final n in ns.skip(seen)) {
          say('ALICE told ${formatTerm(n).substring(0, formatTerm(n).length.clamp(0, 140))}');
        }
        seen = ns.length;
      });
      // Knowing each other, Alice befriends the bot on the card home offers her for it, as the phone's Befriend does.
      OpenConstruct? card() => alice.ui.bridge.constructs
          .where((c) => ctorArgs(c.view).$1 == 'nearby' && formatTerm(c.view).contains(b.substring(1)) && questionIn(c.view) != null)
          .firstOrNull;
      await until(() => card() != null, 'a befriend card for the bot', const Duration(seconds: 60));
      alice.ui.bridge.grant(card()!.id, questionIn(card()!.view)!, const GAtom('befriend'));
      say('ALICE befriend');
      await until(() => notices(alice.ui).any((n) => ctorArgs(n).$1 == 'connected' && displayText(ctorArgs(n).$2.single) == b),
          'friends with the bot', const Duration(seconds: 90));
      say('FRIENDS by link');
      // The bot's renewal, as gbot.dart's timer asks it: a new link must follow.
      final first = link;
      var asked = false;
      for (final c in botHost.ui.bridge.constructs) {
        final p = questionAt(c.view);
        if (p != null && ctorArgs(c.widget).$1 == 'input_box') {
          botHost.ui.bridge.grant(c.id, p, const GAtom('invite_link'));
          asked = true;
          break;
        }
      }
      say('renewal asked (timer path): $asked');
      try {
        await until(() => link != first, 'a renewed link', const Duration(seconds: 15));
        say('RENEWED');
      } catch (_) {
        say('NOT RENEWED by the timer path; stream-tail path: ${request(botHost.ui, const GAtom('invite_link'))}');
        try {
          await until(() => link != first, 'a renewed link', const Duration(seconds: 15));
          say('RENEWED by the stream-tail path');
        } catch (_) {
          say('NOT RENEWED at all; notices: ${notices(botHost.ui).map(formatTerm).map((t) => t.substring(0, t.length.clamp(0, 60))).join(' | ')}');
        }
      }

      final compiler = Artefact.certifiedFromBytes(File('$core/chess.glpw').readAsBytesSync())!.certificate.compilerKey!.hex;
      request(alice.ui, GStruct('trust', [GAtom(compiler)]));
      request(alice.ui, const GStruct('install', [GAtom('chess'), GString('chess.glpw')]));
      await until(() => alice.apps.containsKey('chess'), 'Chess at Alice', const Duration(seconds: 60));
      await alice.activate('chess');
      await until(() => botHost.apps.containsKey('chess'), 'Chess at the bot', const Duration(seconds: 60));
      request(alice.ui, GStruct('invite', [const GString('chess'), GAtom(b)]));
      final chess = alice.apps['chess']!;
      OpenConstruct? menu() =>
          chess.bridge.constructs.where((c) => widgetName(c.widget) == 'social_menu' && questionAt(c.view) != null).firstOrNull;
      await until(() => menu() != null, 'Chess drawn at Alice', const Duration(seconds: 60));
      chess.bridge.grant(menu()!.id, questionAt(menu()!.view)!, GStruct('propose', [GStruct('establish', [GAtom(a)])]));
      final said = <String>{};
      Timer.periodic(const Duration(milliseconds: 300), (t) {
        for (final c in chess.bridge.constructs) {
          final q = questionIn(c.view);
          if (c.id != 0 && q != null && ctorArgs(c.view).$1 == 'approval' && said.add('${c.id} ${formatTerm(q)}')) {
            chess.bridge.grant(c.id, q, const GAtom('yes'));
            say('ALICE yes in chess');
          }
        }
      });
      bool has(String p) => atoms(chess).any((x) => formatTerm(x).startsWith(p));
      await until(() => has('at('), 'a game', Duration(minutes: minutes));
      say('GAME started');
      final at = atoms(chess).firstWhere((x) => ctorArgs(x).$1 == 'at') as GStruct;
      final today = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000;
      chess.bridge.grant(menu()!.id, questionAt(menu()!.view)!, GStruct('propose', [
        GStruct('move', [GAtom(a), GAtom(b), at.args[0], const GString('mv(12, 28, 0)'), at.args[2], at.args[3], const GAtom(''), GInt(today)])
      ]));
      int ply() {
        final x = atoms(chess).where((x) => ctorArgs(x).$1 == 'at').firstOrNull;
        final m = x == null ? null : RegExp(r', (\d+)\)$').firstMatch(displayText((x as GStruct).args[2]));
        return m == null ? 0 : int.parse(m[1]!);
      }

      await until(() => ply() == 2, 'the bot\'s answer', Duration(minutes: minutes));
      say('THE BOT ANSWERED: ${displayText((atoms(chess).firstWhere((x) => ctorArgs(x).$1 == 'at') as GStruct).args[2])}');
      ok = true;
    }, zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) {
      if (line.contains('Retransmitting handshake') || line.contains('CERTIFICATE REFUSED')) return;
      if (Platform.environment['E2E_LAYER'] != null) say('LAYER $line');
    }));
  } catch (e) {
    say('FAILED $e');
  }
  exit(ok ? 0 : 1);
}
