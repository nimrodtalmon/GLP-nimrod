/// Tic-Tac-Toe on two phones, as the super-app draws it: its screens read off its description
/// (programs/gce/ui/Tic-Tac-Toe.ui and .style) and drawn by the standard UI package, the board by tictactoe-board in a
/// slot of the screen (app_screen.dart).  Alice and Bob become friends, Alice starts a game, and they play by taps on
/// the board, each tap a mark, until Alice's crosses fill the top row and she claims the game.  With `CHESS_SHOTS`
/// naming a .png, the screens are written there (as -ttt-N.png).
library;

import 'dart:io';
import 'dart:ui' as dui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';


import 'package:flutter/material.dart';
import 'package:glp_runtime/packages/package_channel.dart' show connectPackageStore;

import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/grassroots_shell.dart';
import 'package:glp_multiagent/isolate_protocol.dart' show runtimeTermOf, screenTermOf;
import 'package:glp_multiagent/ui_runtime/agent_surface.dart';
import 'package:glp_multiagent/ui_runtime/app_screen.dart';
import 'package:glp_multiagent/ui_runtime/bridge.dart';
import 'package:glp_multiagent/ui_runtime/construct_family.dart';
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
  testWidgets('Tic-Tac-Toe drawn by the standard UI package: friends, a game, a line of crosses, the win', (tester) async {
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
                host: DescribedHost(exit: () {}, drawer: AppDrawer(standard, style)),
                where: const ['Tic-Tac-Toe'],
                // Each said Yes before, in another app, to "Do “Set up my identity” for you in each app you open?":
                // her routing rule, which the super-app keeps and gives every app.
                rules: ValueNotifier({'establish': true}),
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
    Future<void> tap(_Person p, Finder f) async {
      expect(f, findsOneWidget, reason: '${p.name}: $f');
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
      await settle();
    }

    // What the package draws for a person: her screen's model, and a pick of what it offers by its label.
    AppScreenModel model(_Person p) => tester.widget<AppScreenView>(on(p, find.byType(AppScreenView))).model;
    Future<void> pick(_Person p, String label) async {
      final m = model(p);
      String? does;
      for (final b in [...m.blocks, ...m.primary]) {
        if (b['label'] == label) does = b['does'] as String?;
        for (final r in [...(b['rows'] as List? ?? const []), ...(b['answers'] as List? ?? const [])]) {
          if ((r as Map)['label'] == label) does = r['does'] as String?;
        }
        if (b['t'] == 'row' && b['title'] == label) does = b['does'] as String?;
      }
      expect(does, isNotNull, reason: '${p.name}: no “$label” on ${m.json()}');
      m.does[does]!();
      await tester.pumpAndSettle();
      await settle();
    }

    Future<void> yes(_Person p) async {
      expect(p.approvals, hasLength(1), reason: '${p.name}: one question');
      await pick(p, 'yes');
    }


    expect(model(alice).value['title'], 'Tic-Tac-Toe');
    expect(model(alice).value['back'], isNotNull, reason: 'the start screen goes back to the device');
    // Each one's identity is set up as the app opens, by her routing rule (described.dart, _applyRules): the act of
    // herself alone that every other act needs, which she chose to have done for her in each app.
    await settle();
    expect(alice.atoms, contains('identity'));
    expect(bob.atoms, contains('identity'));
    await pick(alice, 'Add a contact (no friendship)');
    await tester.enterText(find.byKey(describedKey('field:2')), 'bob');
    await tester.pumpAndSettle();
    await tap(alice, find.byKey(describedKey('submit')));
    await yes(bob);
    expect(alice.atoms, contains('knows(bob)'));
    await pick(alice, 'Bob');
    expect(model(alice).value['mark'], isNotNull, reason: 'Bob’s screen shows him');
    await pick(alice, 'Befriend');
    await yes(bob);
    expect(alice.atoms, contains('friend(bob)'));
    await pick(alice, 'New game');
    if (_shot != null) {
      final b = whole.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await tester.runAsync(() async {
        final image = await b.toImage(pixelRatio: 1);
        final data = await image.toByteData(format: dui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File(_shot!.replaceAll('.png', '-ttt-sheet.png')).writeAsBytesSync(png!);
    }
    // ignore: avoid_print
    // The new game's form: its name and the days a move, then the request; Bob is asked.
    await tester.enterText(find.byKey(describedKey('field:3')), 'g1');
    await tester.pumpAndSettle();
    await tap(alice, find.byKey(describedKey('submit')));
    await yes(bob);
    expect(alice.atoms.where((a) => a.startsWith('at(g1, bob, ')), hasLength(1));
    expect(alice.atoms, contains('mark(g1, 1)'));
    Future<void> mark(_Person p, int cell) async {
      final board = on(p, find.byKey(const ValueKey('ui:pic:Board')));
      expect(board, findsOneWidget, reason: '${p.name}: the board');
      final o = tester.getTopLeft(board), side = tester.getSize(board).width / 3;
      await tester.tapAt(o + Offset((cell % 3 + .5) * side, (cell ~/ 3 + .5) * side));
      await tester.pumpAndSettle();
      await settle();
    }

    // Bob opens the game from his list of games.
    final rows = [for (final b in model(bob).blocks) if (b['t'] == 'row' && (b['does'] as String).isNotEmpty) b];
    expect(rows, isNotEmpty, reason: 'Bob lists the game');
    model(bob).does[rows.first['does']]!();
    await tester.pumpAndSettle();
    expect(model(alice).slots, hasLength(1), reason: 'the board, in a slot');
    String board() => alice.atoms.where((a) => a.startsWith('at(g1, bob, ')).single;
    await mark(alice, 0);
    expect(board(), contains('x........'));
    await mark(bob, 3);
    await mark(alice, 1);
    await mark(bob, 4);
    await mark(alice, 2);
    expect(board(), contains('xxxoo....'));
    if (_shot != null) {
      final b = all.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await tester.runAsync(() async {
        final image = await b.toImage(pixelRatio: 1);
        final data = await image.toByteData(format: dui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File(_shot!.replaceAll('.png', '-ttt-board.png')).writeAsBytesSync(png!);
    }
    await pick(alice, 'Claim the win');
    expect(alice.atoms.where((a) => a.startsWith('won(g1, ')), hasLength(1), reason: 'Alice has won');
    if (_shot != null) {
      Future<void> shoot(String name) async {
        final b = all.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final png = await tester.runAsync(() async {
          final image = await b.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: dui.ImageByteFormat.png);
          image.dispose();
          return data!.buffer.asUint8List();
        });
        File(_shot!.replaceAll('.png', '-ttt-$name.png')).writeAsBytesSync(png!);
      }

      await shoot('game');
      final back = model(bob).value['back'] as String?;
      if (back != null) {
        model(bob).does[back]!();
        await tester.pumpAndSettle();
      }
      await shoot('back');
    }
  }, timeout: Timeout.none);
}
