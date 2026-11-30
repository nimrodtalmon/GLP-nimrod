/// A bot on the real Grassroots network, with home as App (lib/app_bot.dart): the Grassroots App's
/// agent (`programs/social/graph/core`, superapp/5) in a SuperAppHost over the headless layer, its
/// person the bot's script.  To everyone else it is a person like any other, by its key.  At its first
/// start it makes an invitation link (home's invite_link, through the rendezvous server, GRV:2), prints
/// it as `LINK <link>` and writes it to --link-file, for a phone to open (System, open_link); a link
/// expiring an hour after it is made, a new one is made every 45 minutes.
///
///   dart run bin/app_bot.dart --programs <programs> [--data app-bot-data] [--link-file link.txt] [--port N]
///
/// --port: a page on 127.0.0.1:N saying how the bot is: its key and name, its link, its apps, and how many it knows.
///
/// --programs: the programs tree, holding app.glpw, gsg.glpw and gsn.glpw in social/graph/core
/// (tool/sync_glp_assets.sh builds them into the bundle, assets/glp/programs).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

// Imported by relative paths, so that a plain Dart package with no Flutter runs it too (servers/appbot): none of
// these files reaches Flutter.
import 'package:glp_runtime/multiagent/agent_state_store.dart';
import 'package:glp_runtime/multiagent/glp_network.dart' show GlpNetwork;
import 'package:grassroots_networking_core/grassroots_networking_core.dart';
import 'package:grassroots_networking_core/src/headless/identity_file.dart';

import '../../networking/glue/lib/headless_glp_network.dart';
import '../lib/app_bot.dart';
import '../lib/app_home.dart';
import '../lib/apps/bot_skills.dart';
import '../lib/manifests/superapp_ui.dart';
import '../lib/relayed_network.dart';
import '../lib/superapp_host.dart';
import '../lib/ui_runtime/bridge.dart';
import '../lib/ui_runtime/described_names.dart';
import '../lib/ui_runtime/term.dart';

Future<void> main(List<String> argv) async {
  String? opt(String name) {
    final i = argv.indexOf('--$name');
    return i >= 0 && i + 1 < argv.length ? argv[i + 1] : null;
  }

  if (opt('programs') == null) {
    stdout.writeln('dart run bin/app_bot.dart --programs <programs> [--data app-bot-data] [--link-file link.txt]');
    return;
  }
  final programs = Directory(opt('programs')!).absolute.path;
  final data = Directory(opt('data') ?? 'app-bot-data')..createSync(recursive: true);
  final core = '$programs/social/graph/core';

  final sodium = await initHeadlessSodium();
  final identity = await loadOrCreateIdentity('${data.path}/identity.json');
  final layer = HeadlessGrassrootsNetwork(
    identity: identity,
    sodium: sodium,
    outboundQueueStore: FileOutboundQueueStore('${data.path}/queue.json'),
  );
  final headless = HeadlessGlpNetwork(layer);
  // Phones not near it reach it through the relay relay.json names (relayed_network.dart).
  final relayConfig = RelayConfig.read(core);
  final relay = relayConfig == null ? null : RelayedGlpNetwork(headless, relayConfig)
    ?..onLog = ((l) => stdout.writeln('RELAY $l'));
  final GlpNetwork network = relay ?? headless;
  final host = SuperAppHost(
    agentId: 'bot',
    program: core,
    rootSelfGlpPath: '$programs/self.glp',
    network: network,
    manifest: superappManifest,
    services: readServices(core),
    stateStore: FileAgentStateStore('${data.path}/state.bin'),
  );
  host.onOutput = (line) {
    if (line.startsWith('[ERROR]')) stderr.writeln(line);
  };
  host.agent.onPeerConnected = (pk, underlay, _) => stdout.writeln('CONNECTED ${pk.hex} ${underlay.name}');

  if (!await layer.start()) {
    stderr.writeln('could not bind the UDP port');
    exit(1);
  }
  await host.start();
  relay?.start();
  final key = network.getIdentity().hex;
  stdout.writeln('READY ${layer.boundPort} $key');

  // The messages it answered, kept across its restarts, so that it answers each once.
  final answeredFile = File('${data.path}/answered.json');
  final answered = <String>{};
  try {
    if (answeredFile.existsSync()) answered.addAll((jsonDecode(answeredFile.readAsStringSync()) as List).cast<String>());
  } catch (_) {}
  var answeredSaved = answered.length;
  final bot = AppBot(host, mind: BotMind.load(programs), answered: answered)
    ..onAct = (w) => stdout.writeln('BOT $w');
  bot.start();
  final answeredTimer = Timer.periodic(const Duration(seconds: 5), (_) {
    if (answered.length == answeredSaved) return;
    answeredSaved = answered.length;
    try {
      answeredFile.writeAsStringSync(jsonEncode(answered.toList()));
    } catch (_) {}
  });

  // The invitation link: asked for once home's form is up, read off home's notices.
  // A link expires an hour after it is made: a new one every 45 minutes.
  var asked = false;
  var askedAt = DateTime.now();
  String? link;
  final linkTimer = Timer.periodic(const Duration(seconds: 1), (_) {
    if (asked && DateTime.now().difference(askedAt) > const Duration(minutes: 45)) asked = false;
    for (final c in host.ui.bridge.constructs) {
      final w = formatTerm(c.widget);
      if (!asked && c.id != 0 && w.startsWith('input_box(menu(') && questionAt(c.view) != null) {
        asked = true;
        askedAt = DateTime.now();
        host.ui.bridge.grant(c.id, questionAt(c.view)!, const GAtom('invite_link'));
        stdout.writeln('BOT asked for an invitation link');
      }
    }
    final v = formatTerm(host.ui.bridge.construct(0)?.view ?? const GList([]));
    final ms = RegExp(r'https://peoplesweb\.org/i#[^\s,)\x27"]+').allMatches(v);
    final m = ms.isEmpty ? null : ms.last;
    if (m != null && m.group(0) != link) {
      link = m.group(0);
      stdout.writeln('LINK $link');
      final f = opt('link-file');
      if (f != null) File(f).writeAsStringSync('$link\n');
    }
  });

  // App's last view, written where --view-file names a file, every 20 seconds: for looking at the bot.
  final viewFile = opt('view-file');
  final viewTimer = viewFile == null
      ? null
      : Timer.periodic(const Duration(seconds: 20), (_) {
          final v = host.apps['app']?.bridge.construct(0)?.view;
          final views = v is GList ? v.items.where((x) => x is GStruct && x.functor == 'view').toList() : const <GTerm>[];
          File(viewFile).writeAsStringSync(views.isEmpty ? '' : formatTerm(views.last));
        });

  // An act that waits more than two minutes for a party's answer waits for one who left, and stops every
  // act after it: the bot saves and ends with 3, and its runner starts it again.
  var waiting = '';
  var waitingSince = DateTime.now();
  final watchdog = Timer.periodic(const Duration(seconds: 10), (_) async {
    final p = [
      for (final e in host.apps.entries)
        for (final a in AppHome.pendingOfView(e.value.bridge.construct(0)?.view)) '${e.key}:${formatTerm(a)}'
    ].join(';');
    if (p != waiting) {
      waiting = p;
      waitingSince = DateTime.now();
    } else if (p.isNotEmpty && DateTime.now().difference(waitingSince) > const Duration(minutes: 2)) {
      stdout.writeln('BOT an act waits for one who left ($p): restarting');
      await host.save();
      exit(3);
    }
  });

  // How the bot is, on a page of its own where --port names a port: for looking at it from afar.
  final port = int.tryParse(opt('port') ?? '');
  final started = DateTime.now().toUtc();
  final page = port == null ? null : await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  page?.listen((req) {
    final atoms = AppHome.atomsOfView(host.apps['app']?.bridge.construct(0)?.view) ?? const <GTerm>[];
    List<String> keys(String f) => [
          for (final a in atoms)
            if (a is GStruct && a.functor == f && a.args.length == 1) formatTerm(a.args.single).replaceAll("'", '')
        ];
    req.response.headers.contentType = ContentType.json;
    req.response.write(const JsonEncoder.withIndent(' ').convert({
      'bot': key,
      'name': PersonNames.names[key] ?? personName(key),
      'since': started.toIso8601String(),
      'link': link,
      'apps': host.apps.keys.toList(),
      'friends': keys('friend').length,
      'knows': keys('knows').length,
      'nearby': keys('nearby').length,
    }));
    req.response.close();
  });

  final done = Completer<void>();
  void shutDown(ProcessSignal _) {
    if (!done.isCompleted) done.complete();
  }

  final subs = [
    ProcessSignal.sigint.watch().listen(shutDown),
    if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(shutDown)
  ];
  await done.future;
  linkTimer.cancel();
  viewTimer?.cancel();
  watchdog.cancel();
  answeredTimer.cancel();
  for (final s in subs) {
    await s.cancel();
  }
  await page?.close(force: true);
  bot.dispose();
  await host.save();
  host.dispose();
  relay?.dispose();
  await layer.dispose();
  exit(0);
}
