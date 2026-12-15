/// Chess on two phones, drawn from its description (programs/gce/ui/Chess.ui and .style, compiled into
/// Chess.ui.json): the mini-app of programs/gce/chess/chess, whose functions call the chess logic package by name
/// and hash through the device's package manager, and the board drawn by the UI package chess-board from the
/// device's store.  Alice and Bob become friends, Alice starts a game, and moves e2-e4 by two taps on the board.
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

/// Where a PNG of both phones after e2-e4 is written, where `CHESS_SHOTS` names a file; nothing otherwise.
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
  testWidgets('Chess on two phones: friends, a game, e2-e4 tapped on the board', (tester) async {
    final programs = programsDir();
    if (_shot != null) await _loadFonts();
    final all = GlobalKey();
    connectPackageStore('$programs/gce/chess/store');
    final ui = UiDescription.parse(File('$programs/gce/ui/Chess.ui.json').readAsStringSync());
    final pictures = Pictures('$programs/gce/ui/store');
    final engine = GlpEngine(rootSelfGlpPath: '$programs/self.glp');
    expect(engine.loadProgram('$programs/gce/chess/chess'), isTrue);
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
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _shot == null ? null : ThemeData(fontFamily: 'Roboto', useMaterial3: true),
      home: Scaffold(
        body: DescribedUi(
          ui: ui,
          pictures: pictures,
          child: RepaintBoundary(key: all, child: Row(children: [
            for (final p in persons)
              RepaintBoundary(
                key: p.shot,
                child: SizedBox.fromSize(size: _phone, child: AgentSurface(agentId: p.name, runtime: p.ui, muteNotices: true)),
              ),
          ])),
        ),
      ),
    ));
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

    Future<void> yes(_Person p) async {
      expect(p.approvals, hasLength(1), reason: '${p.name}: one question');
      await tap(p, on(p, find.descendant(
          of: find.byKey(constructKey(p.approvals.single.id)),
          matching: find.byWidgetPredicate((w) => w is ElevatedButton && w.child is Text && (w.child! as Text).data == 'yes'))));
    }


    await tap(alice, on(alice, find.byKey(describedKey('act:establish'))));
    await tap(bob, on(bob, find.byKey(describedKey('act:establish'))));
    await tap(alice, on(alice, find.byKey(describedKey('act:acquaint'))));
    await tester.enterText(find.byKey(describedKey('field:2')), 'bob');
    await tester.pumpAndSettle();
    await tap(alice, find.byKey(describedKey('submit')));
    await yes(bob);
    expect(alice.atoms, contains('knows(bob)'));
    await tap(alice, on(alice, find.byKey(describedKey('row:bob'))));
    await tap(alice, on(alice, find.byKey(describedKey('act:befriend:bob'))));
    await yes(bob);
    expect(alice.atoms, contains('friend(bob)'));
    await tap(alice, on(alice, find.byKey(describedKey('act:start:bob'))));
    // ignore: avoid_print
    // The new game's form: its name and the days a move, then the request; Bob is asked.
    await tester.enterText(find.byKey(describedKey('field:3')), 'g1');
    await tester.enterText(find.byKey(describedKey('field:6')), '7');
    await tester.pumpAndSettle();
    await tap(alice, find.byKey(describedKey('submit')));
    await yes(bob);
    expect(alice.atoms.where((a) => a.startsWith('at(g1, bob, ')), hasLength(1));
    expect(alice.atoms, contains('colour(g1, 1)'));
    // Alice is on the game's screen, its board drawn by chess-board: a tap on e2 and one on e4 propose the move.
    final board = on(alice, find.byKey(const ValueKey('ui:pic:Board')));
    expect(board, findsOneWidget);
    final o = tester.getTopLeft(board), side = tester.getSize(board).width / 8;
    Offset square(int sq) => o + Offset((sq % 8 + .5) * side, 32 + (7 - sq ~/ 8 + .5) * side);
    await tester.tapAt(square(12));
    await tester.pumpAndSettle();
    await tester.tapAt(square(28));
    await tester.pumpAndSettle();
    await settle();
    expect(alice.atoms, contains("made(g1, 'mv(12, 28, 0)')"));
    final after = bob.atoms.where((a) => a.startsWith('at(g1, alice, ')).single;
    expect(after, contains('11, 11, 11, 11, 0, 11, 11, 11'), reason: 'the pawn left e2');
    expect(after, contains('], 2, cas(1, 1, 1, 1), 20, 0, [], 1)'), reason: 'black to move, en passant on e3');
    if (_shot != null) {
      await tester.tap(on(bob, find.byKey(describedKey('row:alice'))).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      final b = all.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await tester.runAsync(() async {
        final image = await b.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: dui.ImageByteFormat.png);
        image.dispose();
        return data!.buffer.asUint8List();
      });
      File(_shot!).writeAsBytesSync(png!);
    }

    // The same game in the Grassroots App's own screens, drawn by the standard UI package: Home, and the
    // activity's page, the game's own screen in its slot.
    if (_shot != null) {
      final standard = Pictures('$programs/gce/ui/store').of('standard-ui')!;
      final apps = <ShellApp>[
        (name: 'groups', title: 'Groups', icon: '💬', screen: _Person('x', alice.grants, alice.draws).ui),
        (name: 'chess', title: 'Chess', icon: '♟', screen: alice.ui),
      ];
      final shells = [GlobalKey(), GlobalKey()];
      Widget phone(int k) => RepaintBoundary(
          key: shells[k],
          child: SizedBox.fromSize(
              size: _phone,
              child: GrassrootsShell(
                standard: standard,
                world: () => shellWorld('Alice', bob.ui, apps),
                style: k == 0 ? 'COLOR IS NIGHT.' : '',
                slot: (i) => i == 1
                    ? Builder(
                        builder: (ctx) => DescribedUi(
                            ui: ui,
                            pictures: pictures,
                            host: DescribedHost(exit: ShellBack.of(ctx)),
                            where: const ['Chess'],
                            child: AgentSurface(agentId: 'alice', runtime: alice.ui, muteNotices: true)))
                    : const SizedBox(),
              )));
      await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Roboto', useMaterial3: true),
          home: Scaffold(body: Row(children: [phone(0), phone(1)]))));
      await tester.pumpAndSettle();
      final o = tester.getTopLeft(find.byKey(shells[1]));
      await tester.tapAt(o + Offset(_phone.width * 7 / 10, _phone.height - 30));
      await tester.pumpAndSettle();
      await tester.tapAt(o + const Offset(150, 64 + 72 + 36));
      await tester.pumpAndSettle();
      final png = await tester.runAsync(() async {
        final images = [
          for (final k in shells) await (k.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2)
        ];
        final rec = dui.PictureRecorder();
        final c = Canvas(rec);
        c.drawImage(images[0], Offset.zero, Paint());
        c.drawImage(images[1], Offset(images[0].width.toDouble() + 20, 0), Paint());
        final img = await rec.endRecording().toImage(images[0].width * 2 + 20, images[0].height);
        final data = await img.toByteData(format: dui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File(_shot!.replaceAll('.png', '-shell.png')).writeAsBytesSync(png!);
    }
  }, timeout: Timeout.none);
}
