import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/chess/chess_functions.dart';

import 'programs_dir.dart';

void main() {
  test('chess functions computed by the GLP library: first, e2e4 legal and after, side', () {
    final c = ChessFunctions.load(programsDir())!;
    final b = c.first()!;
    expect(b, startsWith('pos(['));
    final board = ChessBoard.read(b)!;
    expect(board.side, 1);
    final e2e4 = ChessFunctions.move(12, 28);
    expect(c.legal(e2e4, b), isTrue);
    expect(c.legal(ChessFunctions.move(12, 36), b), isFalse);
    final n = c.after(e2e4, b)!;
    expect(c.side(n), 2);
    expect(ChessBoard.read(n)!.cells[28], 11);
    final t = board.targets(6); // g1 knight
    expect(t, containsAll([21, 23]));
  });
}
