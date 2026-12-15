import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/ui_runtime/picture_box.dart';
import 'package:glp_multiagent/ui_runtime/pictures.dart';
import 'package:glp_packages/glp_packages.dart';

import 'programs_dir.dart';

const first = 'pos([14, 12, 13, 15, 16, 13, 12, 14, 11, 11, 11, 11, 11, 11, 11, 11, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, '
    '0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 21, 21, 21, 21, 21, 21, 21, 21, '
    '24, 22, 23, 25, 26, 23, 22, 24], 1, cas(1, 1, 1, 1), -1, 0, [], 0)';

/// The UI packages of the GCE UI styles, in the store beside them (programs/gce/ui/store).
Pictures gce() => Pictures('${programsDir()}/gce/ui/store');

void main() {
  test('the UI packages a UI style names, by name, from the store', () {
    final p = gce();
    expect(p.of('chess-board')!.draws, 'chess.Position');
    expect(p.of('tens')!.picks, 'Integer');
    expect(p.of('chessboard'), isNull);
  });

  test('chess-board: the first position, a piece tapped, a move picked', () {
    final b = gce().of('chess-board')!;
    final ops = b.draw(first, '12', 400, 432);
    expect(ops.whereType<TextOp>().first.text, 'White to move · move 1');
    expect(ops.whereType<RectOp>().where((r) => r.fill == '#b9d98a').length, 2);
    expect(b.tap(first, '', 400, 432, 225, 357), isA<TapSelect>().having((s) => s.selection, 'selection', '12'));
    expect(b.tap(first, '12', 400, 432, 225, 257), isA<TapPick>().having((p) => p.value, 'value', 'mv(12, 28, 0)'));
  });

  testWidgets('PictureBox: two taps on the board give the move', (tester) async {
    final picked = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 400,
          child: PictureBox(program: gce().of('chess-board')!, value: first, onPicked: picked.add, keyName: 'Board'),
        ),
      ),
    ));
    final box = find.byKey(const ValueKey('ui:pic:Board'));
    expect(tester.getSize(box), const Size(400, 432));
    final o = tester.getTopLeft(box);
    await tester.tapAt(o + const Offset(225, 357)); // e2
    await tester.pump();
    await tester.tapAt(o + const Offset(225, 257)); // e4
    await tester.pump();
    expect(picked, ['mv(12, 28, 0)']);
  });
}
