/// The Grassroots App's own contract, App, on two phones, as the super-app draws a mini-app: App's printed platform
/// (programs/gce/app/grassapp), its screens read off programs/gce/ui/App.ui and App.style and drawn by the standard UI
/// package (app_screen.dart) --- a first step of the compiled home (GSA's docs/compiled-home.md, step 2): Home, People
/// and Settings from App's UI structure.  Alice and Bob each set up an identity, Alice adds Bob by his code and
/// befriends him, each act App's own.  With `CHESS_SHOTS` naming a .png, the screens are written there (-app-N.png).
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
  testWidgets('App drawn from its UI structure: identity, a contact by code, a friend', (tester) async {
    final programs = programsDir();
    if (_shot != null) await _loadFonts();
    final all = GlobalKey();
        final ui = UiDescription.parse(File('$programs/gce/ui/App.ui.json').readAsStringSync());
    final pictures = Pictures('$programs/gce/ui/store');
    final standard = pictures.of('standard-ui')!;
    final engine = GlpEngine(rootSelfGlpPath: '$programs/self.glp');
    expect(engine.loadProgram('$programs/gce/app/grassapp'), isTrue);
    final play = engine.postGoal(
        'miniapp(alice, ch(G0?, D0), ch([conversation(bob, ch(C_bob_alice?, C_alice_bob))], U0)), '
        'miniapp(bob, ch(G1?, D1), ch([conversation(alice, ch(C_alice_bob?, C_bob_alice))], U1))',
        inputs: ['G0', 'G1']);
    final alice = _Person('alice', play.inputs['G0']!, play.variables['D0']!);
    final bob = _Person('bob', play.inputs['G1']!, play.variables['D1']!);
    final persons = [alice, bob];

    void drain() {
      final r = play.scheduler.drainToQuiescence(maxCycles: 200000000);
      // ignore: avoid_print
      if (Platform.environment['APP_DEBUG'] != null) print('DRAIN ${r.status} ${r.goalsRun} ${r.suspendedGoals.take(6).map((g) => g.length > 160 ? g.substring(0, 160) : g).toList()}');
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
          where: const ['Grassroots'],
          child: RepaintBoundary(key: all, child: Row(children: [
            // Alice's colours Night, Bob's Rose: the screens are the package's, in each person's colours.
            for (final (p, style) in [(alice, 'COLOR IS NIGHT.'), (bob, 'COLOR IS ROSE.')])
              DescribedUi(
                ui: ui,
                pictures: pictures,
                host: DescribedHost(exit: () {}, drawer: AppDrawer(standard, style)),
                where: const ['Grassroots'],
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



    Future<void> shoot(String name) async {
      if (_shot == null) return;
      final b = whole.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await tester.runAsync(() async {
        final image = await b.toImage(pixelRatio: 1);
        final data = await image.toByteData(format: dui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File(_shot!.replaceAll('.png', '-app-$name.png')).writeAsBytesSync(png!);
    }

    List<String> labels(_Person p) {
      final m = model(p), out = <String>[];
      for (final b in [...m.blocks, ...m.primary]) {
        if (b['label'] != null) out.add('${b['label']}');
        if (b['title'] != null) out.add('${b['title']}');
        for (final r in [...(b['rows'] as List? ?? const []), ...(b['answers'] as List? ?? const [])]) {
          if ((r as Map)['label'] != null) out.add('${r['label']}');
        }
      }
      return out;
    }

    List<String> texts(_Person p) => [
          for (final w in tester.widgetList<Text>(on(p, find.byType(Text)))) w.data ?? w.textSpan?.toPlainText() ?? ''
        ];
    await shoot('home');

    // Each person sets up an identity, from Settings: Home's dock is drawn by the general renderer, Settings by the package.
    Future<void> tapText(_Person p, String t) async {
      final f = on(p, find.text(t));
      if (f.evaluate().isEmpty) fail('${p.name}: no “$t” in ${texts(p)}');
      await tap(p, f.first);
    }
    String seen(_Person p) => on(p, find.byType(AppScreenView)).evaluate().isEmpty ? '${texts(p)}' : '${labels(p)}';
    void say(String what) {
      if (Platform.environment['APP_DEBUG'] == null) return;
      // ignore: avoid_print
      print('$what: alice ${seen(alice)} | bob ${seen(bob)} | alice atoms ${alice.atoms} | bob atoms ${bob.atoms}');
    }
    for (final p in persons) {
      await tapText(p, 'Settings');
      await pick(p, 'Set up my identity');
      say('ESTABLISH ${p.name}');
      if (p.approvals.isNotEmpty) await yes(p);
      say('ESTABLISHED ${p.name}');
    }
    await shoot('identity');
    Future<void> back(_Person p) async {
      final m = model(p);
      m.does[m.value['back'] as String]!();
      await tester.pumpAndSettle();
      await settle();
    }
    for (final p in persons) {
      await back(p);
    }
    say('BACK');
    await tapText(alice, 'People');
    say('PEOPLE');
    await shoot('people');
    // Through the semantics tree, as a screen reader does: the package's painted screen labels what it draws and
    // takes a tap on it.
    final reader = tester.ensureSemantics();
    final row = find.semantics.byLabel('Add someone by their code');
    expect(row, findsOne);
    tester.semantics.tap(row);
    await tester.pumpAndSettle();
    await settle();
    reader.dispose();
    await shoot('code');
    await tester.enterText(find.byType(TextField), 'bob');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add someone by their code').last);
    await tester.pumpAndSettle();
    await settle();
    say('ASKED');
    await tapText(bob, 'yes');
    say('ACQUAINTED');
    expect(alice.atoms.any((a) => a.startsWith('knows')), isTrue, reason: '${alice.atoms}');
    await shoot('acquainted');
    await pick(alice, 'Bob');
    say('PERSON');
    await pick(alice, 'Befriend');
    say('BEFRIEND ASKED');
    await tapText(bob, 'yes');
    say('FRIENDS');
    expect(alice.atoms, contains('friend(bob)'));
    expect(bob.atoms, contains('friend(alice)'));
    await shoot('friends');
  });
}
