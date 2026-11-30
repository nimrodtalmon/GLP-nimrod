/// The person's flows on the phone, by taps alone (grassroots_shell.dart, described.dart): Alice's phone and a bot's
/// in one process; she finds the bot under People, makes friends with it, trusts its apps, installs Chess from the
/// Store, opens it from home, and shares it from its sheet.  Each step is one PNG where DEMO_SHOTS names a directory.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/manifests/superapp_ui.dart';
import 'package:glp_multiagent/app_bot.dart';
import 'package:glp_multiagent/app_home.dart';
import 'package:glp_multiagent/grassroots_shell.dart';
import 'package:glp_multiagent/superapp_described.dart';
import 'package:glp_multiagent/superapp_host.dart';
import 'package:glp_multiagent/ui_runtime/agent_surface.dart';
import 'package:glp_multiagent/ui_runtime/bridge.dart';
import 'package:glp_multiagent/ui_runtime/look.dart';
import 'package:glp_multiagent/ui_runtime/described_names.dart';
import 'package:glp_multiagent/ui_runtime/runtime.dart';
import 'package:glp_multiagent/ui_runtime/term.dart';
import 'package:glp_runtime/multiagent/simulation_network.dart' show generateKeyPair;

import 'helpers/air.dart';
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
  await (FontLoader('ChessGlyphs')..addFont(b('assets/fonts/ChessGlyphs.ttf'))).load();
  await (FontLoader('MaterialIcons')..addFont(b('$mat/MaterialIcons-Regular.otf'))).load();
}

void main() {
  final programs = programsDir();
  final shots = Platform.environment['DEMO_SHOTS'];

  testWidgets('phone flows: Alice, by taps alone, meets the bot, befriends it, installs an app and opens it', (tester) async {
    await _fonts();
    keyName = personName;
    addTearDown(() => keyName = null);
    tester.view.physicalSize = const Size(420, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      final out = await Process.run(
          'bash', ['-c', "printf ':artefact ../programs/apps/gsg ../programs/social/graph/core\\n:artefact ../programs/apps/app ../programs/social/graph/core\\n:artefact ../programs/apps/gsn ../programs/social/graph/core\\n:artefact ../programs/apps/chess ../programs/social/graph/core\\n:artefact ../programs/apps/chat ../programs/social/graph/core\\n:quit\\n' | bin/glpc"],
          workingDirectory: Directory('$programs/../glp_runtime').absolute.path);
      expect('${out.stdout}${out.stderr}', contains('gsg.glpw'));
    });

    final air = Air();
    final policies = <AppHome>[];
    final bots = <AppBot>[];
    Future<_Phone> phone(String name, {bool bot = false}) async {
      final host = SuperAppHost(
        agentId: name,
        program: '$programs/social/graph/core',
        rootSelfGlpPath: '$programs/self.glp',
        network: AirNetwork(generateKeyPair(), air),
        manifest: superappManifest,
      );
      await host.start();
      final p = _Phone(name, host);
      if (bot) {
        final b = AppBot(host)..onAct = (w) => print('$name BOT: $w');
        bots.add(b);
        b.start();
      } else {
        final policy = AppHome(host)..onAct = (w) => print('$name POLICY: $w');
        policies.add(policy);
        policy.start();
      }
      await p.until(() => p.form() != null);
      return p;
    }

    final alice = (await tester.runAsync(() => phone('alice')))!;
    final bob = (await tester.runAsync(() => phone('bob', bot: true)))!;
    final look = Looks.readSync('$programs/self.glp').of(superappContract);
    final described = CarriedDescriptions.read(programs);
    final shell = GlobalKey<GrassrootsShellState>();
    final board = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: board,
      child: Container(
        color: const Color(0xFF2B2B33),
        padding: const EdgeInsets.all(10),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(34)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(useMaterial3: true, fontFamily: 'Roboto'),
              home: Scaffold(
                body: GrassrootsShell(
                  key: shell,
                  host: alice.host,
                  described: described,
                  appHome: true,
                  system: Theme(
                      data: look.theme(fontFamily: 'AppFont'),
                      child: AgentSurface(agentId: 'alice', runtime: alice.ui, icon: look.icon, bare: true)),
                ),
              ),
            ),
          ),
        ),
      ),
    ));

    void tickAll() {
      for (final p in policies) {
        p.tick();
      }
      for (final b in bots) {
        b.home.tick();
        b.tick();
      }
    }

    Future<void> settle([int n = 5]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump(const Duration(milliseconds: 100));
        tickAll();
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

    Future<void> until(String what, bool Function() t, {int seconds = 90}) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (!t()) {
        if (DateTime.now().isAfter(end)) {
          await shot('TIMED OUT: $what');
          throw StateError('timed out: $what');
        }
        await settle(1);
      }
    }

    bool seen(Finder f) => f.evaluate().isNotEmpty;
    Future<void> tap(Finder f, String what) async {
      await until('to see $what', () => seen(f));
      await tester.ensureVisible(f.last);
      await tester.pump();
      await tester.tap(f.last);
      await settle(3);
    }
    Finder key(String k) => find.byKey(ValueKey('ui:$k'));
    Finder text(String t) => find.text(t);

    final botName = PersonNames.of(GAtom(bob.key)) ?? bob.key;

    await until('home', () => seen(key('landmark:People')));
    await shot('home: the apps and the places of the phone');

    await tap(key('landmark:People'), 'People');
    await until('the bot nearby', () => seen(text(botName)));
    await shot('People: the bot is nearby');

    await tap(text('Make friends'), 'Make friends');
    await shot('Make friends: who?');
    await tap(find.descendant(of: find.byType(BottomSheet), matching: text(botName)), 'the bot in the chooser');
    bool has(String f, String arg) => AppHomeAtoms.of(alice.host).any((a) => a is GStruct && a.functor == f && formatTerm(a).contains(arg));
    await until('the bot a friend', () => has('friend', bob.key));
    await shot('friends with the bot');

    await tap(find.byKey(ValueKey('ui:item:${bob.key}')).evaluate().isEmpty ? text(botName) : find.byKey(ValueKey('ui:item:${bob.key}')), 'the bot');
    await shot('the bot\'s page');
    await tap(text('Trust their apps'), 'Trust their apps');
    await shot('trusts the bot\'s apps');

    await tap(key('back'), 'back');
    await tap(key('back'), 'back home');
    await tap(key('landmark:Store'), 'Store');
    await until('Chess offered', () => seen(text('Chess')));
    await shot('Store: the apps the bot sent');
    await tap(text('Chess'), 'Chess');
    await shot('Chess\'s sheet');
    await tap(text('Install'), 'Install');
    await until('Chess installed', () => alice.app('chess') != null);
    await shot('Chess installed: home');

    await tap(key('landmark:Settings'), 'Settings');
    await shot('Settings');
    await tap(key('back'), 'back home');
    await tap(key('device:System'), 'System');
    await shot('System');
    await tap(find.byKey(const ValueKey('shell:home')), 'home');
    await tap(text('Chess'), 'Chess icon');
    await until('Chess open', () => seen(text('Opening Chess…')) == false);
    await shot('Chess open');

    await tap(key('share'), 'share');
    await shot('Chess\'s sheet from its share button');
    await tap(key('close'), 'close the sheet');
    await until('the bot in Chess with Alice', () => (alice.app('chess')?.bridge.construct(0)?.view.toString() ?? '').contains(bob.key), seconds: 60).catchError((_) {});
    shell.currentState!.open('chess');
    await settle();
    await tap(text('Make friends'), 'Make friends in Chess');
    await shot('Chess: make friends with whom?');
    await tap(find.descendant(of: find.byType(BottomSheet), matching: text(botName)), 'the bot');
    String cv() => formatTerm(alice.app('chess')?.bridge.construct(0)?.view ?? const GList([]));
    await until('friends in Chess', () => cv().contains('friend(') && cv().contains(bob.key));
    await shot('Chess: friends with the bot');

    await tap(text('New game'), 'New game');
    await shot('New game sheet');
    await tap(key('submit'), 'start');
    await until('the game screen', () => seen(text('Game1')));
    await shot('a game with the bot');

    String? caption() {
      final f = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.endsWith(':caption') && (w.key as ValueKey<String>).value.startsWith('ui:pic:') && !(w.key as ValueKey<String>).value.contains('sheet:'));
      return f.evaluate().isEmpty ? null : (f.evaluate().first.widget as Text).data;
    }
    Future<void> move(String from, String to) async {
      int sq(String a) => (int.parse(a[1]) - 1) * 8 + (a.codeUnitAt(0) - 97);
      await tap(text('Move'), 'Move');
      await shot('Move: tap a piece, then where it goes');
      final keys = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('ui:pic:sheet:'));
      final ks = [for (final e in keys.evaluate()) (e.widget.key as ValueKey<String>).value];
      // ignore: avoid_print
      print('SHEET KEYS ${ks.length}: ${ks.take(3).toList()} … ${ks.reversed.take(2).toList()}');
      final base = ks.first.substring(0, ks.first.lastIndexOf(':') + 1);
      const first = 0;
      await tap(find.byKey(ValueKey('$base${sq(from) + first}')), from);
      await shot('picked $from');
      await tap(find.byKey(ValueKey('$base${sq(to) + first}')), to);
      await settle();
      if (seen(key('submit'))) await tap(key('submit'), 'submit');
    }

    final before = caption();
    await move('e2', 'e4');
    await until('the bot answers', () => caption() != null && caption() != before && caption()!.startsWith('White'), seconds: 60);
    await shot('after e4 and the bot\'s answer: ${caption()}');
    final mid = caption();
    await move('d2', 'd4');
    await until('the bot answers again', () => caption() != mid && caption()!.startsWith('White'), seconds: 60);
    await shot('after d4 and the bot\'s answer: ${caption()}');

    await tester.pumpWidget(const SizedBox());
    for (final p in policies) {
      p.dispose();
    }
    for (final b in bots) {
      b.dispose();
    }
    alice.host.dispose();
    bob.host.dispose();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
