// The Grassroots App's own screens as the standard UI package draws them
// (examples/standard-ui/src/shell.rs; programs/gce/ui/design/README.md):
// Home a summary with what waits first, the tabs at the foot, a person's and
// a contract's pages, and an activity's page, the contract's own UI in a slot.
import 'dart:convert';
import 'dart:io';

import 'package:glp_packages/glp_packages.dart';
import 'package:test/test.dart';

import 'helpers.dart';

final world = jsonEncode({
  'kind': 'shell',
  'me': 'Alice',
  'people': [
    {'id': 'bob', 'name': 'Bob', 'waiting': 0},
    {'id': 'dana', 'name': 'Dana', 'waiting': 0},
  ],
  'contracts': [
    {'id': 'groups', 'name': 'Groups', 'icon': '💬', 'waiting': 0, 'line': ''},
    {'id': 'chess', 'name': 'Chess', 'icon': '♟', 'waiting': 1, 'line': '1 question waits for you'},
  ],
  'home': {'waiting': 0},
  'about': ['About this app', 'This is a test build.', 'What is grassroots here', 'Your phone runs your own agent.'],
});

void main() {
  final ui = UiHost(examplePackage('standard-ui'));
  const w = 390, h = 800;
  List<String> texts(String sel) =>
      [for (final o in ui.draw(world, sel, w, h)) if (o is TextOp) o.text];
  String tap(String sel, int x, int y) => switch (ui.tap(world, sel, w, h, x, y)) {
        TapSelect(:final selection) => 'sel:$selection',
        TapPick(:final value) => 'pick:$value',
        _ => 'nothing',
      };

  test('home: who she is, a summary, what waits first, her world', () {
    final t = texts('');
    expect(t, containsAll(['Alice', 'Welcome to Grassroots', 'WAITING FOR YOU', 'Chess', 'YOUR WORLD']));
    expect(t.where((x) => x.startsWith('You have 2 people, 2 contracts')), hasLength(1));
    expect(t, containsAll(['Home', 'People', 'Contracts', 'Activities']));
    final ops = ui.draw(world, '', w, h);
    Directory('build').createSync(recursive: true);
    File('build/shell-home.svg').writeAsStringSync(toSvg(ops, w, h));
  });

  test('the tabs at the foot go to their starts', () {
    expect(tap('', w ~/ 8 * 3, h - 30), 'sel:people');
    expect(tap('people/person:bob', w ~/ 8 * 3, h - 30), 'sel:people');
    expect(tap('people', 20, h - 30), 'sel:home');
  });

  test('a list puts what waits first; a row opens its page; back goes up', () {
    final t = texts('activities');
    expect(t.indexOf('Chess'), lessThan(t.indexOf('Groups')));
    expect(tap('activities', 100, 64 + 30), 'sel:activities/act:chess');
    expect(tap('activities/act:chess', 10, 30), 'sel:activities');
  });

  test("an activity's page is the contract's own UI, in a slot", () {
    final slot = ui.draw(world, 'activities/act:chess', w, h).whereType<SlotOp>().single;
    expect(slot.index, 1);
    expect(slot.y, 64);
    expect(slot.h, h - 64 - 64);
  });

  test("a person's page and a contract's page; adding someone is the app's own questions", () {
    expect(texts('people/person:bob'), containsAll(['Bob', 'START SOMETHING', 'Invite Bob']));
    expect(tap('people/person:bob', 150, 64 + 4 + 36 + 36), 'pick:invite:chess:bob', reason: 'what waits first');
    expect(texts('contracts/contract:chess'), containsAll(['Chess', 'contract']));
    final add = ui.draw(world, 'people/add', w, h).whereType<SlotOp>().single;
    expect(add.index, 2);
  });

  test('the About page, from Home: its title, headings, and paragraphs', () {
    expect(tap('', w - 30, 32), 'sel:home/about');
    expect(texts('home/about'), containsAll(['About this app', 'WHAT IS GRASSROOTS HERE', 'This is a test build.']));
  });

  test('the tabs the style keeps', () {
    final t = [
      for (final o in ui.draw(world, '', w, h, style: 'TABS ARE People.')) if (o is TextOp) o.text
    ];
    expect(t, contains('People'));
    expect(t, isNot(contains('Contracts')));
  });
}
