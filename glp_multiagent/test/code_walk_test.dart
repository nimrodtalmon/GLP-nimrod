/// Adding someone by their code (grassroots_shell.dart, described.dart, relayed_network.dart): Alice and Bob on no
/// common network, each with the relay alone; Alice, by taps, types Bob's code under People, and they come to know each
/// other.  Each step is one PNG where DEMO_SHOTS names a directory.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/manifests/superapp_ui.dart';
import 'package:glp_multiagent/app_home.dart';
import 'package:glp_multiagent/grassroots_shell.dart';
import 'package:glp_multiagent/superapp_described.dart';
import 'package:glp_multiagent/superapp_host.dart';
import 'package:glp_multiagent/ui_runtime/agent_surface.dart';
import 'package:glp_multiagent/ui_runtime/bridge.dart';
import 'package:glp_multiagent/ui_runtime/look.dart';
import 'package:glp_multiagent/ui_runtime/runtime.dart';
import 'package:glp_multiagent/ui_runtime/term.dart';
import 'package:glp_runtime/multiagent/simulation_network.dart' show generateKeyPair;

import 'helpers/air.dart';
import 'helpers/gasrelay.dart';
import 'package:glp_multiagent/relayed_network.dart';
import 'package:glp_multiagent/ui_runtime/plain_look.dart';
import 'package:glp_multiagent/ui_runtime/described_names.dart';
import 'programs_dir.dart';

GList? _questionIn(GTerm v) {
  final p = questionAt(v);
  if (p != null) return p;
  final kids = v is GStruct ? v.args : v is GList ? v.items : const <GTerm>[];
  for (final a in kids) {
    final q = _questionIn(a);
    if (q != null) return q;
  }
  return null;
}

class _Phone {
  final String name;
  final SuperAppHost host;
  _Phone(this.name, this.host);
  UiRuntime get ui => host.ui;
  String get key => host.key;

  Future<void> until(bool Function() test, {int seconds = 120}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (!test()) {
      if (DateTime.now().isAfter(end)) throw StateError('$name: timed out');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  OpenConstruct? _find(UiRuntime r, bool Function(OpenConstruct c) p) {
    for (final c in r.bridge.constructs) {
      if (c.id != 0 && p(c)) return c;
    }
    return null;
  }

  OpenConstruct? form() => _find(ui, (c) => formatTerm(c.widget).startsWith('input_box(menu('));
  void request(GTerm r) => ui.bridge.grant(form()!.id, questionAt(form()!.view)!, r);
  OpenConstruct? card(String kind, [String? has]) => _find(
      ui,
      (c) =>
          formatTerm(c.widget).startsWith('form($kind,') &&
          _questionIn(c.view) != null &&
          (has == null || formatTerm(c.view).contains(has)));
  void answer(OpenConstruct c, String a) => ui.bridge.grant(c.id, _questionIn(c.view)!, GAtom(a));
  List<String> notices() {
    final v = ui.bridge.construct(0)?.view;
    return [if (v is GList) for (final m in v.items) formatTerm(m)];
  }

  UiRuntime? app(String a) => host.apps[a];
}

Future<void> _fonts() async {
  Future<ByteData> b(String p) async => ByteData.view(File(p).readAsBytesSync().buffer);
  final mat = '${Platform.environment['FLUTTER_ROOT'] ?? '/home/claude/flutter'}/bin/cache/artifacts/material_fonts';
  final r = FontLoader('Roboto')
    ..addFont(b('$mat/Roboto-Regular.ttf'))
    ..addFont(b('$mat/Roboto-Bold.ttf'))
    ..addFont(b('$mat/Roboto-Medium.ttf'));
  await r.load();
  final a = FontLoader('AppFont')
    ..addFont(b('$mat/Roboto-Regular.ttf'))
    ..addFont(b('$mat/Roboto-Bold.ttf'));
  await a.load();
  await (FontLoader('MaterialIcons')..addFont(b('$mat/MaterialIcons-Regular.otf'))).load();
}

void main() {
  final programs = programsDir();
  final shots = Platform.environment['DEMO_SHOTS'];

  testWidgets('add by code: Alice types Bob\'s code, the relay brings them together, and they know each other', (tester) async {
    await _fonts();
    tester.view.physicalSize = const Size(420, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    keyName = personName;
    addTearDown(() => keyName = null);

    await tester.runAsync(() async {
      final out = await Process.run(
          'bash', ['-c', "printf ':artefact ../programs/apps/gsg ../programs/social/graph/core\\n:artefact ../programs/apps/app ../programs/social/graph/core\\n:artefact ../programs/apps/gsn ../programs/social/graph/core\\n:quit\\n' | bin/glpc"],
          workingDirectory: Directory('$programs/../glp_runtime').absolute.path);
      expect('${out.stdout}${out.stderr}', contains('gsg.glpw'));
    });

    HttpOverrides.global = null;
    plainLook.value = true;
    final (relayServer, relayUrl) = (await tester.runAsync(startRelay))!;
    final nets = <String, RelayedGlpNetwork>{};
    final homes = <AppHome>[];
    Future<_Phone> phone(String name) async {
      final net = RelayedGlpNetwork(AirNetwork(generateKeyPair(), Air()), RelayConfig(relayUrl, const []), peerApplication: airApp)
        ..onLog = ((l) => print('$name RELAY: $l'))
        ..start();
      nets[name] = net;
      final host = SuperAppHost(
        agentId: name,
        program: '$programs/social/graph/core',
        rootSelfGlpPath: '$programs/self.glp',
        network: net,
        manifest: superappManifest,
        installedApp: airApp,
      );
      await host.start();
      final p = _Phone(name, host);
      final h = AppHome(host)..onAct = (w) => print('$name HOME: $w');
      homes.add(h);
      h.start();
      await p.until(() => p.form() != null);
      return p;
    }

    final alice = (await tester.runAsync(() => phone('alice')))!;
    final bob = (await tester.runAsync(() => phone('bob')))!;
    final looks = Looks.readSync('$programs/self.glp');
    final described = CarriedDescriptions.read(programs);
    final board = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: board,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, fontFamily: 'Roboto'),
        home: Scaffold(
          body: GrassrootsShell(
            host: alice.host,
            described: described,
            appHome: true,
            looks: looks,
            reach: nets['alice']!.greet,
            system: AgentSurface(agentId: 'alice', runtime: alice.ui, bare: true),
          ),
        ),
      ),
    ));

    Future<void> settle([int n = 5]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await tester.pump(const Duration(milliseconds: 100));
        for (final h in homes) {
          h.tick();
        }
      }
    }

    var n = 0;
    Future<void> shot(String what) async {
      await settle();
      n++;
      // ignore: avoid_print
      print('STEP $n: $what');
      if (shots == null) return;
      final boundary = board.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 1.5);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        return d!.buffer.asUint8List();
      });
      Directory(shots).createSync(recursive: true);
      File('$shots/${n.toString().padLeft(2, '0')}.png').writeAsBytesSync(bytes!);
    }

    Future<void> until(String what, bool Function() t, {int seconds = 120}) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (!t()) {
        if (DateTime.now().isAfter(end)) {
          for (final p in [alice, bob]) {
            for (final c in p.ui.bridge.constructs) {
              final t = formatTerm(c.view);
              // ignore: avoid_print
              print('DUMP ${p.name} home #${c.id}: ${t.length > 600 ? t.substring(0, 300) + " ... " + t.substring(t.length - 1500 < 300 ? 300 : t.length - 1500) : t}');
            }
            for (final c in p.host.apps['app']?.bridge.constructs ?? const <OpenConstruct>[]) {
              final t = formatTerm(c.view);
              // ignore: avoid_print
              print('DUMP ${p.name} app #${c.id}: ${t.length > 600 ? t.substring(0, 300) + " ... " + t.substring(t.length - 1500 < 300 ? 300 : t.length - 1500) : t}');
            }
          }
          await shot('TIMED OUT: $what');
          throw StateError('timed out: $what');
        }
        await settle(1);
      }
    }

    bool seen(Finder f) => f.evaluate().isNotEmpty;
    Future<void> tap(Finder f, String what) async {
      await until('to see $what', () => seen(f));
      await tester.tap(f.last);
      await settle(3);
    }

    bool knows(_Phone p, String other) =>
        AppHomeAtoms.of(p.host).any((a) => a is GStruct && a.functor == 'knows' && formatTerm(a).contains(other));

    bool holds(_Phone p, String f) => AppHomeAtoms.of(p.host).any((a) => (a is GAtom && a.name == f) || (a is GStruct && a.functor == f));
    // Bob sets up his identity and lets people near him see him, in App, himself (his phone takes no act of his);
    // while his place is open, his phone answers a request to connect.
    void propose(_Phone p, String act) {
      final r = p.host.apps['app'], m = r == null ? null : AppHome.menuOf(r);
      if (m != null) r!.bridge.grant(m.id, questionAt(m.view) ?? const GList([]), GStruct('propose', [GStruct(act, [GAtom(p.host.key)])]));
    }
    void establish(_Phone p) => propose(p, 'establish');
    // Bob says yes to what Alice asks of him in App.
    final answered = <String>{};
    void bobYes() {
      final r = bob.host.apps['app'];
      if (r == null) return;
      for (final c in r.bridge.constructs) {
        if (c.id == 0 || formatTerm(c.widget).contains('social_menu')) continue;
        final q = AppHome.questionIn(c.view);
        if (q != null && answered.add('${c.id} ${formatTerm(q)}')) r.bridge.grant(c.id, q, const GAtom('yes'));
      }
    }

    await until('home', () => seen(find.byKey(const ValueKey('ui:landmark:People'))));
    var last = DateTime(2000);
    bool every5() {
      if (DateTime.now().difference(last) < const Duration(seconds: 5)) return false;
      last = DateTime.now();
      return true;
    }
    await until('Bob\'s identity', () {
      if (!holds(bob, 'identity') && every5()) establish(bob);
      return holds(bob, 'identity');
    });
    await until('Bob\'s place open', () {
      if (!holds(bob, 'open_place') && every5()) propose(bob, 'open_place');
      return holds(bob, 'open_place');
    });
    // Alice sets up hers by taps, in Settings.
    await tap(find.byKey(const ValueKey('ui:landmark:Settings')), 'Settings');
    await tap(find.text('Set up my identity'), 'Set up my identity');
    await until('Alice\'s identity', () => holds(alice, 'identity'));
    await tap(find.byKey(const ValueKey('ui:rule:no')), 'no to the rule');
    await tap(find.text('Let people nearby see me'), 'Let people nearby see me');
    await until('Alice\'s place open', () => holds(alice, 'open_place'));
    await tap(find.byKey(const ValueKey('ui:back')), 'back home');
    await tap(find.byKey(const ValueKey('ui:landmark:People')), 'People');
    await tap(find.text('Add someone by their code'), 'Add someone by their code');
    await shot('the code sheet');
    await tester.enterText(find.byType(TextField).last, bob.key);
    await settle(2);
    await tap(find.byKey(const ValueKey('ui:submit')), 'add');
    await shot('reaching Bob');
    await until('Alice knows Bob', () {
      bobYes();
      return knows(alice, bob.key);
    }, seconds: 180);
    await until('Bob knows Alice', () => knows(bob, alice.key), seconds: 60);
    await shot('Alice and Bob know each other');
    expect(find.text(personName(bob.key)), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    for (final h in homes) {
      h.dispose();
    }
    for (final net in nets.values) {
      net.dispose();
    }
    alice.host.dispose();
    bob.host.dispose();
    await tester.runAsync(() => relayServer.close(force: true));
    // The timers of the screens and the relay, set in the test's zone, run out.
    await tester.pump(const Duration(seconds: 10));
  }, timeout: const Timeout(Duration(minutes: 8)));
}
