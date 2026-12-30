/// The Grassroots App's own screens drawn by the standard UI package (lib/grassroots_shell.dart): Home sums up
/// her world, the tabs move between People, Contracts and Activities, and an activity's page is the mini-app's
/// own screen, in the slot the package leaves for it, begun when she first opens it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/grassroots_shell.dart';
import 'package:glp_multiagent/save_on_back.dart';
import 'package:glp_multiagent/ui_runtime/manifest.dart';
import 'package:glp_multiagent/ui_runtime/pictures.dart';
import 'package:glp_multiagent/ui_runtime/runtime.dart';
import 'package:glp_multiagent/ui_runtime/term.dart';

import 'programs_dir.dart';

UiRuntime screen(String name) => UiRuntime(
    manifest: Manifest(title: name, panels: [Panel(id: name, name: name, constructs: true)], activity: const []),
    onSend: (_) {});

void main() {
  testWidgets('Home, the tabs, and an activity opened in its slot', (tester) async {
    final standard = Pictures('${programsDir()}/gce/ui/store').of('standard-ui')!;
    final home = screen('home');
    final apps = <ShellApp>[
      (name: 'groups', title: 'Groups', icon: '💬', screen: screen('groups')),
      (name: 'chess', title: 'Chess', icon: '♟', screen: screen('chess')),
    ];
    final opened = <int>[];
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GrassrootsShell(
          standard: standard,
          world: () => shellWorld('Alice', home, apps),
          // The app's own screen, its own header's back going back to the shell (ShellBack).
          slot: (i) => Builder(
              builder: (ctx) => Column(children: [
                    TextButton(onPressed: ShellBack.of(ctx), child: const Text('back')),
                    Text(i < apps.length ? 'the screen of ${apps[i].title}' : 'home', key: ValueKey('slot$i')),
                  ])),
          onOpen: opened.add,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('slot1')), findsNothing);

    // The Activities tab, at the foot: five tabs across 390, Settings the last.
    await tester.tapAt(const Offset(390 * 7 / 10, 800 - 30));
    await tester.pumpAndSettle();
    // Its first row, Groups (nothing waits on either, so the order is the apps').
    await tester.tapAt(const Offset(150, 64 + 36));
    await tester.pumpAndSettle();
    expect(find.text('the screen of Groups'), findsOneWidget);
    expect(opened, contains(0));
    // Back, by the app's own header.
    await tester.tap(find.text('back'));
    await tester.pumpAndSettle();
    expect(find.text('the screen of Groups'), findsNothing);
    await tester.tapAt(const Offset(150, 64 + 72 + 36));
    await tester.pumpAndSettle();
    expect(find.text('the screen of Chess'), findsOneWidget);
    // Android's Back goes up a page at a time, and leaves the app only from Home.
    expect(BackSteps.take(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('the screen of Chess'), findsNothing);
    expect(BackSteps.take(), isTrue);
    await tester.pumpAndSettle();
    expect(BackSteps.take(), isFalse);
  });

  test("a pick of the package as the super-app's request, on its request form", () {
    final r = requestOfPick('invite:chess:bob')! as GStruct;
    expect(r.functor, 'invite');
    expect(r.args[0], isA<GString>());
    expect(r.args[1], isA<GAtom>());
    expect(formatTerm(r), 'invite(chess, bob)');
    expect(requestOfPick('elsewhere'), isNull);
    final sent = <GTerm>[];
    final home = UiRuntime(
        manifest: const Manifest(title: 'home', panels: [Panel(id: 'home', name: 'home', constructs: true)], activity: []),
        onSend: sent.add);
    expect(requestOf(home, requestOfPick('invite:chess:bob')!), isFalse);
    home.handle(GStruct('draw', [GInt(3), GStruct('input_box', [GStruct('menu', [GList([])])]), GStruct('input', [GList([])])]));
    expect(requestOf(home, requestOfPick('invite:chess:bob')!), isTrue);
    expect(sent.map(formatTerm), ['input(3, [], invite(chess, bob))']);
  });

  test('People holds her friends: one told connected, and no longer one told unfriended after it', () {
    final home = screen('home');
    GTerm told(String f, String k) =>
        GStruct('msg', [const GAtom('agent'), const GAtom('person'), GStruct(f, [GAtom(k)])]);
    void show(List<GTerm> notices) => home.handle(GStruct('draw',
        [const GInt(0), GStruct('thread', [const GAtom('shown')]), GStruct('output', [GList(notices)])]));
    show([told('connected', 'bob'), told('connected', 'carol')]);
    expect(connectedOf(home), ['bob', 'carol']);
    show([told('connected', 'bob'), told('connected', 'carol'), told('unfriended', 'bob')]);
    expect(connectedOf(home), ['carol']);
    show([told('connected', 'bob'), told('unfriended', 'bob'), told('connected', 'bob')]);
    expect(connectedOf(home), ['bob']);
  });

  test('the world: no one yet, two contracts, nothing waiting', () {
    final w = shellWorld('Alice', screen('home'), [(name: 'chess', title: 'Chess', icon: '♟', screen: screen('chess'))]);
    expect(w, contains('"people":[]'));
    expect(w, contains('"name":"Chess"'));
    expect(w, contains('"waiting":0'));
  });
}
