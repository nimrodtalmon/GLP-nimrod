/// The functions Chess declares (programs/gce/chess/Chess-functions.glp), computed on the phone by the same
/// GLP procedures the platform calls, in an engine of their own: the first position, the position after a
/// move, its legality, the side to move and mate.  A position and a move are the texts of their terms,
/// `pos(Cells, Side, cas(WK, WQ, BK, BQ), Ep, Half, Keys, Plies)` and `mv(From, To, Promo)`, square = rank*8 + file
/// (a1 = 0, h8 = 63), a cell 0 empty or colour*10 + kind (colour 1 white, 2 black; kind 1 pawn .. 6 king).
library;

import 'package:glp_runtime/engine/glp_engine.dart';
import 'package:glp_runtime/runtime/terms.dart' as rt;

class ChessFunctions {
  final GlpEngine _engine;
  ChessFunctions._(this._engine);

  /// Loads the functions from the programs' directory; null where they do not load.
  static ChessFunctions? load(String programs) {
    try {
      final e = GlpEngine(rootSelfGlpPath: '$programs/self.glp');
      if (!e.loadFile('$programs/gce/chess/Chess-functions.glp')) return null;
      return ChessFunctions._(e);
    } catch (_) {
      return null;
    }
  }

  static String _q(String s) => "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

  rt.Term? _run(String goal, String out) {
    final g = _engine.postGoal(goal);
    g.scheduler.drainToQuiescence(maxCycles: 5000000);
    final v = g.variables[out];
    if (v == null) return null;
    final d = _engine.runtime.heap.dereference(rt.VarRef(v));
    return d is rt.VarRef ? null : d;
  }

  static String? _text(rt.Term? t) {
    if (t is rt.ConstTerm) return t.value is String ? t.value as String : '${t.value}';
    return null;
  }

  static int? _int(rt.Term? t) => t is rt.ConstTerm && t.value is int ? t.value as int : null;

  String? first() => _text(_run('first(B)', 'B'));
  String? after(String move, String board) => _text(_run('after(${_q(move)}, ${_q(board)}, C)', 'C'));
  bool legal(String move, String board) => _int(_run('legal(${_q(move)}, ${_q(board)}, V)', 'V')) == 1;
  int side(String board) => _int(_run('side(${_q(board)}, S)', 'S')) ?? 0;
  bool mate(String board) => _int(_run('mate(${_q(board)}, V)', 'V')) == 1;
  bool autodraw(String board) => _int(_run('autodraw(${_q(board)}, V)', 'V')) == 1;

  /// Today, as the compiled agents read it: the date in UTC, in whole days since 1970.
  static int today() => DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000;

  static String move(int from, int to, [int promo = 0]) => 'mv($from, $to, $promo)';
}

/// A position read for drawing: the 64 cells from a1 to h8, and the side to move (1 white, 2 black).
class ChessBoard {
  final List<int> cells;
  final int side;
  final int plies;
  const ChessBoard(this.cells, this.side, this.plies);

  static ChessBoard? read(String text) {
    final m = RegExp(r'^pos\(\[([^\]]*)\],\s*(\d+),\s*cas\([^)]*\),\s*(-?\d+),\s*(\d+),\s*\[.*\],\s*(\d+)\)$').firstMatch(text.trim());
    if (m == null) return null;
    final cells = [for (final x in m.group(1)!.split(',')) int.tryParse(x.trim()) ?? 0];
    if (cells.length != 64) return null;
    return ChessBoard(cells, int.parse(m.group(2)!), int.parse(m.group(5)!));
  }

  /// The squares a piece of the side to move might go to from [from], by how pieces move, check aside
  /// (the legality is the function's).
  List<int> targets(int from) {
    final p = cells[from];
    if (p == 0 || p ~/ 10 != side) return const [];
    final kind = p % 10, r = from ~/ 8, f = from % 8, out = <int>[];
    bool own(int s) => cells[s] != 0 && cells[s] ~/ 10 == side;
    void ray(int dr, int df, bool slide) {
      var rr = r + dr, ff = f + df;
      while (rr >= 0 && rr < 8 && ff >= 0 && ff < 8) {
        final s = rr * 8 + ff;
        if (own(s)) break;
        out.add(s);
        if (cells[s] != 0 || !slide) break;
        rr += dr;
        ff += df;
      }
    }
    switch (kind) {
      case 1:
        final up = side == 1 ? 1 : -1;
        for (final df in [-1, 0, 1]) {
          final rr = r + up, ff = f + df;
          if (rr >= 0 && rr < 8 && ff >= 0 && ff < 8) out.add(rr * 8 + ff);
        }
        if ((side == 1 && r == 1) || (side == 2 && r == 6)) out.add((r + 2 * up) * 8 + f);
      case 2:
        for (final (dr, df) in [(1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1)]) {
          ray(dr, df, false);
        }
      case 3:
        for (final (dr, df) in [(1, 1), (1, -1), (-1, 1), (-1, -1)]) {
          ray(dr, df, true);
        }
      case 4:
        for (final (dr, df) in [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
          ray(dr, df, true);
        }
      case 5:
        for (final (dr, df) in [(1, 1), (1, -1), (-1, 1), (-1, -1), (1, 0), (-1, 0), (0, 1), (0, -1)]) {
          ray(dr, df, true);
        }
      case 6:
        for (final (dr, df) in [(1, 1), (1, -1), (-1, 1), (-1, -1), (1, 0), (-1, 0), (0, 1), (0, -1)]) {
          ray(dr, df, false);
        }
        if (f == 4) {
          out.add(from + 2);
          out.add(from - 2);
        }
    }
    return out;
  }

  /// The promotion a move to [to] from [from] makes: a queen for a pawn reaching the last rank, else 0.
  int promo(int from, int to) {
    final p = cells[from];
    if (p % 10 != 1) return 0;
    final rr = to ~/ 8;
    return (rr == 7 || rr == 0) ? 5 : 0;
  }
}
