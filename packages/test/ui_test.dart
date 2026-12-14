import 'dart:io';

import 'package:glp_packages/glp_packages.dart';
import 'package:test/test.dart';

import 'helpers.dart';

/// The first position, as Chess-functions.glp prints it (`first(X)` in the
/// REPL at GLP 6fb9f1e).
const first =
    'pos([14, 12, 13, 15, 16, 13, 12, 14, 11, 11, 11, 11, 11, 11, 11, 11, '
    '0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, '
    '0, 0, 0, 0, 0, 0, 0, 0, 21, 21, 21, 21, 21, 21, 21, 21, '
    '24, 22, 23, 25, 26, 23, 22, 24], 1, cas(1, 1, 1, 1), -1, 0, [], 0)';

void main() {
  final view = UiHost(examplePackage('chess-board'));

  test('the UI package draws and picks the kinds its manifest names', () {
    expect(view.draws, 'chess.Position');
    expect(view.picks, 'chess.Move');
  });

  test('draws the board: 64 squares and 32 pieces, white ones outlined', () {
    final ops = view.draw(first, '', 400, 400);
    expect(ops.whereType<RectOp>().length, 64);
    expect(ops.whereType<TextOp>().where((t) => t.fill == '#ffffff').length, 16);
    expect(ops.whereType<TextOp>().length, 16 + 16 * 5);
    final a8 = ops.whereType<RectOp>().firstWhere((r) => r.x == 0 && r.y == 0);
    expect(a8.fill, '#f0d9b5');
    Directory('build').createSync();
    File('build/chess-board.svg').writeAsStringSync(toSvg(ops, 400, 400));
  });

  test('two taps pick a move: the piece, then its square', () {
    // e2 is square 12: file 4, rank 1, drawn at (200..250, 300..350).
    final t1 = view.tap(first, '', 400, 400, 225, 325);
    expect(t1, isA<TapSelect>().having((s) => s.selection, 'selection', '12'));
    final marked = view.draw(first, '12', 400, 400).whereType<RectOp>();
    expect(marked.where((r) => r.fill == '#f6f669').length, 1);
    final t2 = view.tap(first, '12', 400, 400, 225, 225);
    expect(t2, isA<TapPick>().having((p) => p.value, 'value', 'mv(12, 28, 0)'));
  });

  test("a tap on an empty square or the other side's piece does nothing", () {
    expect(view.tap(first, '', 400, 400, 225, 225), isA<TapNothing>());
    expect(view.tap(first, '', 400, 400, 225, 25), isA<TapNothing>());
    expect(view.tap(first, '', 400, 400, 450, 25), isA<TapNothing>());
  });

  test('a tap on the selected piece clears the selection', () {
    expect(
      view.tap(first, '12', 400, 400, 225, 325),
      isA<TapSelect>().having((s) => s.selection, 'selection', ''),
    );
  });

  test('text that is no position is drawn as such', () {
    final ops = view.draw('nonsense', '', 400, 400);
    expect(ops.single, isA<TextOp>());
  });

  test('a UI package is not a logic package', () {
    expect(() => UiHost(examplePackage('sinsq')), throwsA(anything));
  });
}
