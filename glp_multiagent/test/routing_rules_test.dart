/// The person's routing rules (GUI paper, Section 2; described.dart, _applyRules and _applyJointRules): Alice and
/// Bob, friends at home, each said Yes before, in another app, to having "Set up my identity" and "Make friends" done
/// for them in each app they open.  They open Tic-Tac-Toe, and without a tap each has an identity and they are
/// friends: the screen took the first step of the way with the friend from home, and answered yes to the friend's
/// question on it.
library;

import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';


import 'package:flutter/material.dart';
import 'package:glp_runtime/packages/package_channel.dart' show connectPackageStore;

import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/isolate_protocol.dart' show runtimeTermOf, screenTermOf;
import 'package:glp_multiagent/ui_runtime/agent_surface.dart';
import 'package:glp_multiagent/ui_runtime/app_screen.dart';
import 'package:glp_multiagent/ui_runtime/bridge.dart';
import 'package:glp_multiagent/ui_runtime/described.dart';
import 'package:glp_multiagent/ui_runtime/manifest.dart';
import 'package:glp_multiagent/ui_runtime/named_widgets.dart';
import 'package:glp_multiagent/ui_runtime/runtime.dart';
import 'package:glp_multiagent/ui_runtime/term.dart';
import 'package:glp_runtime/engine/glp_engine.dart';
import 'package:glp_runtime/runtime/external_io.dart' show InputInjector;
import 'package:glp_runtime/runtime/heap_fcp.dart' show HeapCell;
import 'package:glp_runtime/runtime/scheduler.dart' show ExecutionStatus;
import 'package:glp_runtime/runtime/terms.dart' as rt;

import 'programs_dir.dart';

const Size _phone = Size(390, 844);

/// Where a PNG of both phones after the game is written, where `CHESS_SHOTS` names a file; nothing otherwise.
final String? _shot = Platform.environment['CHESS_SHOTS'];

/// Flutter's Roboto for the text, and a font with the chess glyphs (`CHESS_GLYPHS`, a .ttf), for the shot.
Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/share/flutter';
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> bytes(String f) async => ByteData.view(File(f).readAsBytesSync().buffer);
  final roboto = FontLoader('Roboto');
  for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
    roboto.addFont(bytes('$dir/$f'));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(bytes('$dir/MaterialIcons-Regular.otf'))).load();
  final glyphs = Platform.environment['CHESS_GLYPHS'];
  if (glyphs != null) {
    final g = FontLoader('ChessGlyphs')..addFont(bytes(glyphs));
    final emoji = Platform.environment['CHESS_EMOJI'];
    if (emoji != null) g.addFont(bytes(emoji));
    await g.load();
  }
}

class _Person {
  final String name;
  final InputInjector grants;
  final HeapCell draws;
  final GlobalKey shot = GlobalKey();
  final List<GTerm> unsent = [];
  int fed = 0;
  late final UiRuntime ui = UiRuntime(
      manifest: const Manifest(title: 'gsg', panels: [Panel(id: 'gsg', name: 'GSG', constructs: true)], activity: []),
      onSend: unsent.add);
  _Person(this.name, this.grants, this.draws);

  SocialState get state => SocialState.read(ui.bridge.construct(0)?.view).$2!;
  List<String> get atoms => [for (final a in state.atoms) formatTerm(a)];
  List<OpenConstruct> get approvals => [
        for (final c in ui.bridge.constructs)
          if (c.id != 0 && ctorArgs(c.view).$1 == 'approval') c
      ];
}

void main() {
  testWidgets('Routing rules: an app opened after Yes to both rules sets up the identity and makes friends with no tap',
      (tester) => _play(tester, {'establish': true, 'befriend': true}));
  testWidgets('Routing rules offered as the app first opens: one question for both, Yes, and nothing more to tap',
      (tester) => _play(tester, {}));
}

/// Alice and Bob open Tic-Tac-Toe with the routing rules [start]; where they answered none yet, each is asked both at
/// once and says Yes.
Future<void> _play(WidgetTester tester, Map<String, bool> start) async {
  {
    final programs = programsDir();
    if (_shot != null) await _loadFonts();
    final all = GlobalKey();
    connectPackageStore('$programs/gce/tictactoe/store');
    final ui = UiDescription.parse(File('$programs/gce/ui/Tic-Tac-Toe.ui.json').readAsStringSync());
    final pictures = Pictures('$programs/gce/ui/store');
    final standard = pictures.of('standard-ui')!;
    final engine = GlpEngine(rootSelfGlpPath: '$programs/self.glp');
    expect(engine.loadProgram('$programs/gce/tictactoe/tictactoe'), isTrue);
    final play = engine.postGoal(
        'miniapp(alice, ch(G0?, D0), ch([conversation(bob, ch(C_bob_alice?, C_alice_bob))], U0)), '
        'miniapp(bob, ch(G1?, D1), ch([conversation(alice, ch(C_alice_bob?, C_bob_alice))], U1))',
        inputs: ['G0', 'G1']);
    final alice = _Person('alice', play.inputs['G0']!, play.variables['D0']!);
    final bob = _Person('bob', play.inputs['G1']!, play.variables['D1']!);
    final persons = [alice, bob];

    void drain() {
      final r = play.scheduler.drainToQuiescence(maxCycles: 200000000);
      expect(r.status, isNot(ExecutionStatus.failed));
    }

    rt.Term deep(rt.Term t) {
      final d = engine.runtime.heap.dereference(t);
      return d is rt.StructTerm ? rt.StructTerm(d.functor, [for (final a in d.args) deep(a)]) : d;
    }

    void feed() {
      for (final p in persons) {
        var cell = engine.runtime.heap.dereference(rt.VarRef(p.draws));
        var i = 0;
        while (cell is rt.StructTerm && cell.functor == '.' && cell.args.length == 2) {
          if (i++ >= p.fed) {
            p.ui.handle(screenTermOf(deep(cell.args[0])));
            p.fed++;
          }
          cell = engine.runtime.heap.dereference(cell.args[1]);
        }
      }
    }

    Future<void> settle() async {
      for (var more = true; more;) {
        more = false;
        for (final p in persons) {
          while (p.unsent.isNotEmpty) {
            more = true;
            p.grants.inject(runtimeTermOf(p.unsent.removeAt(0))).forEach(engine.runtime.gq.enqueue);
            drain();
          }
        }
        feed();
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    tester.view.physicalSize = Size(2 * _phone.width, _phone.height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    drain();
    feed();
    final whole = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: whole, child: MaterialApp(
      debugShowCheckedModeBanner: false,
      // Dark, as the super-app's theme is in Night: the sheets Flutter draws over the package's screens follow it.
      theme: _shot == null ? null : ThemeData(fontFamily: 'Roboto', useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3DDC84), brightness: Brightness.dark)),
      home: Scaffold(
        body: DescribedUi(
          ui: ui,
          pictures: pictures,
          where: const ['Tic-Tac-Toe'],
          child: RepaintBoundary(key: all, child: Row(children: [
            // Alice's colours Night, Bob's Rose: the screens are the package's, in each person's colours.
            for (final (p, style) in [(alice, 'COLOR IS NIGHT.'), (bob, 'COLOR IS ROSE.')])
              DescribedUi(
                ui: ui,
                pictures: pictures,
                host: DescribedHost(exit: () {}, drawer: AppDrawer(standard, style), friends: () => [p == alice ? 'bob' : 'alice']),
                where: const ['Tic-Tac-Toe'],
                // Each said Yes before, in another app, to "Do “Set up my identity” for you in each app you open?"
                // and to "Do “Make friends” for you in each app you open?": her routing rules, which the super-app
                // keeps and gives every app.
                rules: ValueNotifier({...start}),
                child: RepaintBoundary(
                  key: p.shot,
                  child: SizedBox.fromSize(size: _phone, child: AgentSurface(agentId: p.name, runtime: p.ui, muteNotices: true)),
                ),
              ),
          ])),
        ),
      ),
    )));
    await tester.pumpAndSettle();

    Finder on(_Person p, Finder f) => find.descendant(of: find.byKey(p.shot), matching: f);
    // What the package draws for a person: her screen's model, and a pick of what it offers by its label.
    AppScreenModel model(_Person p) => tester.widget<AppScreenView>(on(p, find.byType(AppScreenView))).model;
    expect(model(alice).value['title'], 'Tic-Tac-Toe');
    expect(model(alice).value['back'], isNotNull, reason: 'the start screen goes back to the device');
    if (start.isEmpty) {
      for (final p in persons) {
        final m = model(p);
        final ask = [...m.blocks].firstWhere((b) => b['t'] == 'ask', orElse: () => const {});
        expect(ask['text'], 'Do “Set up my identity” and “Make friends” for you, here and in each app you open?');
        final yes = (ask['answers'] as List).firstWhere((a) => (a as Map)['label'] == 'Yes') as Map;
        m.does[yes['does']]!();
        await tester.pumpAndSettle();
      }
    }
    await settle();
    for (var k = 0; k < 20 && !(alice.atoms.contains('friend(bob)') && bob.atoms.contains('friend(alice)')); k++) {
      await settle();
    }
    expect(alice.atoms, containsAll(['identity', 'friend(bob)']));
    expect(bob.atoms, containsAll(['identity', 'friend(alice)']));
    expect(alice.approvals, isEmpty, reason: 'every question on the way answered by her rule');
    expect(bob.approvals, isEmpty);
  }
}
