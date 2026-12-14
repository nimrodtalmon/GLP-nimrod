/// The Grassroots Bot (lib/grassroots_bot.dart) and a phone in one process, over the simulated layer
/// (test/helpers/air.dart): the bot unattested, as a server's agent is; Alice accepts it (vouch), the two meet in
/// Nearby and become friends, Alice gets Chess and invites the bot, the bot comes to know her in Chess, befriends
/// her and offers a game with itself black; Alice says yes to each, moves e2-e4, and the bot answers with a legal
/// move, which the chess package finds.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glp_packages/glp_packages.dart';
import 'package:glp_runtime/packages/package_channel.dart';
import 'package:glp_runtime/wire/artefact.dart' show Artefact;
import 'package:glp_runtime/multiagent/simulation_network.dart' show generateKeyPair;
import 'package:glp_multiagent/grassroots_bot.dart';
import 'package:glp_multiagent/manifests/superapp_ui.dart';
import 'package:glp_multiagent/superapp_host.dart';
import 'package:glp_multiagent/ui_runtime/bridge.dart';
import 'package:glp_multiagent/ui_runtime/runtime.dart';
import 'package:glp_multiagent/ui_runtime/term.dart';

import 'helpers/air.dart';
import 'programs_dir.dart';

const String _chess = 'chess@fa576538de0de0c1b2634077ffd947801318cbca09ab82a85ab51681fc66e0db';

/// The name of a construct's widget: its functor, or, for named(W, D), W's.
String _widgetName(GTerm w) {
  final (f, xs) = ctorArgs(w);
  return f == 'named' && xs.isNotEmpty ? ctorArgs(xs.first).$1 : f;
}

GList? _questionIn(GTerm v) {
  final p = questionAt(v);
  if (p != null) return p;
  final kids = v is GStruct ? v.args : (v is GList ? v.items : const <GTerm>[]);
  for (final a in kids) {
    final q = _questionIn(a);
    if (q != null) return q;
  }
  return null;
}

Future<void> _until(bool Function() test, String what, {Duration within = const Duration(seconds: 120)}) async {
  final end = DateTime.now().add(within);
  while (!test()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('waited for $what');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void _request(UiRuntime home, GTerm r) {
  final c = home.bridge.constructs.firstWhere((c) => ctorArgs(c.widget).$1 == 'input_box' && questionAt(c.view) != null);
  home.bridge.grant(c.id, questionAt(c.view)!, r);
}

List<GTerm> _notices(UiRuntime home) {
  final v = home.bridge.construct(0)?.view;
  return [
    if (v is GList)
      for (final m in v.items)
        if (ctorArgs(m).$2.length >= 3) ctorArgs(m).$2[2]
  ];
}

List<GTerm> _atoms(UiRuntime r) {
  final v = r.bridge.construct(0)?.view;
  var atoms = const <GTerm>[];
  if (v is GList) {
    for (final e in v.items) {
      final (f, xs) = ctorArgs(e);
      if (f == 'view' && xs.length == 5 && xs[1] is GList) atoms = (xs[1] as GList).items;
    }
  }
  return atoms;
}

void main() {
  test('the bot plays chess with a person who accepted it', () async {
    final programs = programsDir();
    final core = '$programs/social/graph/core';
    final out = await Process.run(
        'bash', ['-c', "printf ':artefact ../programs/gce/chess/chess ../programs/social/graph/core\\n:quit\\n' | bin/glpc"],
        workingDirectory: '${Directory(programs).parent.path}/glp_runtime');
    expect('${out.stdout}${out.stderr}', contains('chess.glpw'));
    connectPackageStore('$programs/gce/chess/store');
    final air = Air();
    final lines = <String>[];
    Future<SuperAppHost> phone(String name, {bool unattested = false}) async {
      final kp = generateKeyPair();
      if (unattested) air.unattested.add(kp.pub.hex);
      final host = SuperAppHost(
        agentId: name,
        program: core,
        rootSelfGlpPath: '$programs/self.glp',
        network: AirNetwork(kp, air),
        manifest: superappManifest,
        installedApp: air.application,
      );
      host.onOutput = (l) {
        if (l.startsWith('[ERROR]')) lines.add('$name $l');
      };
      await host.start();
      await _until(() => host.ui.bridge.constructs.any((c) => ctorArgs(c.widget).$1 == 'input_box'), '$name home');
      return host;
    }

    final alice = await phone('alice');
    final botHost = await phone('bot', unattested: true);
    final bot = GrassrootsBot(botHost, core: core, chess: _chess, packages: PackageHost(PackageStore(Directory('$programs/gce/chess/store')), null));
    final acts = <String>[];
    bot.onAct = acts.add;
    bot.start();
    addTearDown(() {
      bot.dispose();
      alice.dispose();
      botHost.dispose();
    });
    final b = botHost.key;

    // Alice accepts the bot, and the two meet in Nearby; she befriends it, and it says yes.
    _request(alice.ui, GStruct('vouch', [GAtom(b)]));
    _request(alice.ui, const GAtom('open_place'));
    _request(botHost.ui, const GAtom('open_place'));
    OpenConstruct? near() => alice.ui.bridge.constructs
        .where((c) => ctorArgs(c.view).$1 == 'nearby' && formatTerm(c.view).contains(b.substring(1)) && _questionIn(c.view) != null)
        .firstOrNull;
    await _until(() => near() != null, 'the bot nearby');
    alice.ui.bridge.grant(near()!.id, _questionIn(near()!.view)!, const GAtom('befriend'));
    try {
      await _until(() => _notices(alice.ui).any((n) => ctorArgs(n).$1 == 'connected' && displayText(ctorArgs(n).$2.single) == b), 'friends', within: const Duration(seconds: 40));
    } catch (_) {
      print('ACTS ${acts.join('\n')}');
      for (final c in botHost.ui.bridge.constructs) {
        print('BOT ${c.id} ${formatTerm(c.view).substring(0, formatTerm(c.view).length.clamp(0, 300))}');
      }
      for (final c in alice.ui.bridge.constructs) {
        print('ALICE ${c.id} ${formatTerm(c.view).substring(0, formatTerm(c.view).length.clamp(0, 300))}');
      }
      rethrow;
    }

    // Alice gets Chess, begins it, and invites the bot, which has it too.
    final compiler = Artefact.certifiedFromBytes(File('$core/chess.glpw').readAsBytesSync())!.certificate.compilerKey!.hex;
    _request(alice.ui, GStruct('trust', [GAtom(compiler)]));
    _request(alice.ui, const GStruct('install', [GAtom('chess'), GString('chess.glpw')]));
    await _until(() => alice.apps.containsKey('chess'), 'Chess at Alice');
    await alice.activate('chess');
    await _until(() => botHost.apps.containsKey('chess'), 'Chess at the bot');
    _request(alice.ui, GStruct('invite', [const GString('chess'), GAtom(b)]));
    final chess = alice.apps['chess']!;
    final a = alice.key;
    bool has(String prefix) => _atoms(chess).any((x) => formatTerm(x).startsWith(prefix));

    // In Chess: Alice establishes her identity, and says yes to whatever the bot asks of her.
    try {
      await _until(() => chess.bridge.constructs.any((c) => _widgetName(c.widget) == 'social_menu'), 'Chess drawn at Alice', within: const Duration(seconds: 30));
    } catch (_) {
      for (final c in chess.bridge.constructs) {
        final w = formatTerm(c.widget), v = formatTerm(c.view);
        print('CHESS ${c.id} ${w.substring(0, w.length.clamp(0, 120))} || ${v.substring(0, v.length.clamp(0, 200))}');
      }
      print('ACTS ${acts.join('\n')}');
      for (final c in botHost.ui.bridge.constructs) {
        print('BOT ${c.id} ${formatTerm(c.view).substring(0, formatTerm(c.view).length.clamp(0, 300))}');
      }
      for (final c in alice.ui.bridge.constructs) {
        print('ALICE ${c.id} ${formatTerm(c.view).substring(0, formatTerm(c.view).length.clamp(0, 300))}');
      }
      rethrow;
    }
    OpenConstruct menu() => chess.bridge.constructs.firstWhere((c) => _widgetName(c.widget) == 'social_menu' && questionAt(c.view) != null);
    chess.bridge.grant(menu().id, questionAt(menu().view)!, GStruct('propose', [GStruct('establish', [GAtom(a)])]));
    final said = <String>{};
    Timer.periodic(const Duration(milliseconds: 200), (t) {
      for (final c in chess.bridge.constructs) {
        final q = _questionIn(c.view);
        if (c.id != 0 && q != null && ctorArgs(c.view).$1 == 'approval' && said.add('${c.id} ${formatTerm(q)}')) {
          chess.bridge.grant(c.id, q, const GAtom('yes'));
        }
      }
      if (has('won(')) t.cancel();
    });
    await _until(() => has('at('), 'a game started', within: const Duration(minutes: 3));
    expect(has('colour(game1, 1)'), isTrue, reason: 'Alice white: ${_atoms(chess).map(formatTerm)}');

    // Alice moves e2-e4; the bot answers.
    final at = _atoms(chess).firstWhere((x) => ctorArgs(x).$1 == 'at') as GStruct;
    final board = at.args[2], day = at.args[3];
    final today = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000;
    chess.bridge.grant(menu().id, questionAt(menu().view)!, GStruct('propose', [
      GStruct('move', [GAtom(a), GAtom(b), at.args[0], const GString('mv(12, 28, 0)'), board, day, const GAtom(''), GInt(today)])
    ]));
    String boardNow() => displayText((_atoms(chess).firstWhere((x) => ctorArgs(x).$1 == 'at') as GStruct).args[2]);
    final host = PackageHost(PackageStore(Directory('$programs/gce/chess/store')), null);
    int ply(String b) => int.parse(RegExp(r', (\d+)\)$').firstMatch(b)![1]!);
    await _until(() => has('at(') && ply(boardNow()) == 2, 'the bot\'s move', within: const Duration(minutes: 2));
    expect(host.call(_chess, 'side', [boardNow()]), [1], reason: 'white to move again');
    expect(acts.where((x) => x.startsWith('proposed in chess move(')), isNotEmpty, reason: acts.join('\n'));
    expect(lines, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
