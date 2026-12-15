/// A person's agent on the real network, driven as the phone's screen drives it, for testing the path a phone
/// takes to the Grassroots Bot: the app's rendezvous server and directory (core's services.json), an accepted
/// device (vouch), an invitation link opened, and the befriend card answered.  It prints what the layer and the
/// agent say.  A headless agent has no attestation: the bot meets it only where the bot accepts its key.
///
///   dart run bin/probe.dart --programs <programs> --data <dir> [--vouch <key>] [--link <address>] [--seconds 90]
///
/// --data keeps its identity (identity.json), so that its key stays the same between runs; it prints the key first.
library;

import 'dart:async';
import 'dart:io';

import 'package:glp_runtime/multiagent/glp_network.dart' as glp show Application;
import 'package:glp_runtime/wire/artefact.dart' show Artefact;
import 'package:glp_runtime/packages/package_channel.dart';
import 'package:grassroots_networking_core/grassroots_networking_core.dart' hide Application;
import 'package:grassroots_networking_core/src/headless/identity_file.dart';

import '../../../networking/glue/lib/headless_glp_network.dart';
import '../../../glp_multiagent/lib/manifests/superapp_ui.dart';
import '../../../glp_multiagent/lib/superapp_host.dart';
import '../../../glp_multiagent/lib/ui_runtime/bridge.dart' show questionAt, OpenConstruct;
import '../../../glp_multiagent/lib/ui_runtime/runtime.dart';
import '../../../glp_multiagent/lib/ui_runtime/term.dart';

final Stopwatch clock = Stopwatch()..start();
void say(String l) => stdout.writeln('[${(clock.elapsedMilliseconds / 1000).toStringAsFixed(1)}s] $l');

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

Future<void> main(List<String> argv) async {
  String? opt(String n) {
    final i = argv.indexOf('--$n');
    return i >= 0 && i + 1 < argv.length ? argv[i + 1] : null;
  }

  final programs = Directory(opt('programs') ?? '../../programs').absolute.path;
  final data = Directory(opt('data') ?? 'probe-data')..createSync(recursive: true);
  final seconds = int.tryParse(opt('seconds') ?? '') ?? 90;
  final core = '$programs/social/graph/core';
  connectPackageStore('$programs/gce/chess/store');
  await runZoned(() async {
    final sodium = await initHeadlessSodium();
    final id = await loadOrCreateIdentity('${data.path}/identity.json');
    final layer = HeadlessGrassrootsNetwork(
        identity: id, sodium: sodium, outboundQueueStore: FileOutboundQueueStore('${data.path}/queue.json'));
    final host = SuperAppHost(
        agentId: 'probe',
        program: core,
        rootSelfGlpPath: '$programs/self.glp',
        network: HeadlessGlpNetwork(layer),
        manifest: superappManifest,
        services: readServices(core),
        installedApp: const glp.Application(developer: 'bot', name: 'grassroots.bot', version: 1));
    host.onOutput = (l) {
      if (l.startsWith('[ERROR]')) say('AGENT $l');
    };
    if (!await layer.start()) throw StateError('port');
    await host.start();
    final end = DateTime.now().add(const Duration(seconds: 60));
    while (!host.ui.bridge.constructs.any((c) => ctorArgs(c.widget).$1 == 'input_box') && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    say('KEY ${host.key}');
    final v = opt('vouch');
    if (v != null) say('vouch $v: ${request(host.ui, GStruct('vouch', [GAtom(v)]))}');
    final link = opt('link');
    if (link != null) {
      await Future<void>.delayed(const Duration(seconds: 5));
      final u = Uri.parse(link);
      final text = u.hasFragment ? Uri.decodeComponent(u.fragment) : link;
      say('open_link: ${request(host.ui, GStruct('open_link', [GString(text)]))}');
    }
    var seen = 0;
    final answered = <int>{};
    final stop = DateTime.now().add(Duration(seconds: seconds));
    while (DateTime.now().isBefore(stop)) {
      final ns = notices(host.ui);
      for (final n in ns.skip(seen)) {
        final t = formatTerm(n);
        say('TOLD ${t.substring(0, t.length.clamp(0, 160))}');
      }
      seen = ns.length;
      for (final c in host.ui.bridge.constructs) {
        if (ctorArgs(c.view).$1 == 'nearby' && questionIn(c.view) != null && answered.add(c.id)) {
          host.ui.bridge.grant(c.id, questionIn(c.view)!, const GAtom('befriend'));
          say('BEFRIEND ${formatTerm(c.view).substring(0, 80)}');
        }
      }
      if (ns.any((n) => ctorArgs(n).$1 == 'connected')) {
        say('FRIENDS');
        break;
      }
      if (ns.any((n) => ctorArgs(n).$1 == 'rejected')) {
        say('REFUSED');
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    final friends = notices(host.ui).where((n) => ctorArgs(n).$1 == 'connected').map((n) => displayText(ctorArgs(n).$2.single)).toList();
    var ok = friends.isNotEmpty;
    if (ok && argv.contains('--play')) ok = await play(host, core, friends.first, stop);
    await host.save();
    exit(ok ? 0 : 1);
  }, zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) {
    if (line.contains('CERTIFICATE REFUSED')) return;
    say('LAYER $line');
  }));
}


/// Chess with the friend [b], as a person plays it on the phone: Chess got from the store, the friend invited,
/// an identity set up, yes to what the friend proposes, e2-e4, and the friend's answer awaited.
Future<bool> play(SuperAppHost host, String core, String b, DateTime stop) async {
  Future<bool> until(bool Function() t) async {
    while (!t()) {
      if (DateTime.now().isAfter(stop)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return true;
  }

  final a = host.key;
  final compiler = Artefact.certifiedFromBytes(File('$core/chess.glpw').readAsBytesSync())!.certificate.compilerKey!.hex;
  request(host.ui, GStruct('trust', [GAtom(compiler)]));
  request(host.ui, const GStruct('install', [GAtom('chess'), GString('chess.glpw')]));
  if (!await until(() => host.apps.containsKey('chess'))) return _no('no Chess');
  await host.activate('chess');
  request(host.ui, GStruct('invite', [const GString('chess'), GAtom(b)]));
  say('PLAY invited the bot');
  final chess = host.apps['chess']!;
  OpenConstruct? menu() =>
      chess.bridge.constructs.where((c) => ctorArgs(c.widget).$1 == 'named' && formatTerm(c.widget).contains('social_menu') && questionAt(c.view) != null).firstOrNull;
  if (!await until(() => menu() != null)) return _no('no Chess screen');
  chess.bridge.grant(menu()!.id, questionAt(menu()!.view)!, GStruct('propose', [GStruct('establish', [GAtom(a)])]));
  say('PLAY set up my identity');
  final said = <String>{};
  final yes = Timer.periodic(const Duration(milliseconds: 300), (_) {
    for (final c in chess.bridge.constructs) {
      final q = questionIn(c.view);
      if (c.id != 0 && q != null && ctorArgs(c.view).$1 == 'approval' && said.add('${c.id} ${formatTerm(q)}')) {
        chess.bridge.grant(c.id, q, const GAtom('yes'));
        say('PLAY yes: ${formatTerm(c.view).substring(0, 70)}');
      }
    }
  });
  List<GTerm> atoms() {
    final v = chess.bridge.construct(0)?.view;
    var out = const <GTerm>[];
    if (v is GList) {
      for (final e in v.items) {
        final (f, xs) = ctorArgs(e);
        if (f == 'view' && xs.length == 5 && xs[1] is GList) out = (xs[1] as GList).items;
      }
    }
    return out;
  }

  GStruct? at() => atoms().where((x) => ctorArgs(x).$1 == 'at').firstOrNull as GStruct?;
  if (!await until(() => at() != null)) {
    yes.cancel();
    return _no('no game');
  }
  say('PLAY a game, I am white');
  final today = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000;
  final g = at()!;
  chess.bridge.grant(menu()!.id, questionAt(menu()!.view)!, GStruct('propose', [
    GStruct('move', [GAtom(a), GAtom(b), g.args[0], const GString('mv(12, 28, 0)'), g.args[2], g.args[3], const GAtom(''), GInt(today)])
  ]));
  say('PLAY e2-e4');
  int ply() {
    final m = at() == null ? null : RegExp(r', (\d+)\)$').firstMatch(displayText(at()!.args[2]));
    return m == null ? 0 : int.parse(m[1]!);
  }

  final answered = await until(() => ply() == 2);
  yes.cancel();
  if (!answered) return _no('no answer from the bot');
  say('PLAY THE BOT ANSWERED');
  return true;
}

bool _no(String why) {
  say('PLAY FAILED: $why');
  return false;
}
