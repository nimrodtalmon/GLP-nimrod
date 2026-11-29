/// Chess: the Chess contract's games (programs/gce/chess), drawn as its UI style says, "Board IS DRAWN BY
/// chessboard" and "Move IS PICKED ON chessboard": the games on the first screen, and a game's board, on which
/// the person taps a piece and a square.  The legality, the position after a move and mate are the contract's
/// declared functions, computed on the phone by the same GLP procedures the platform checks them with
/// (chess_functions.dart).
library;

import 'package:flutter/material.dart';

import '../chess/chess_functions.dart';
import '../superapp_host.dart';
import '../ui_runtime/described_names.dart';
import '../ui_runtime/term.dart';
import 'mini_app.dart';
import 'questions_bar.dart';

class ChessView extends StatefulWidget {
  final SuperAppHost host;
  final ChessFunctions? fns;
  const ChessView({super.key, required this.host, required this.fns});
  @override
  State<ChessView> createState() => _ChessViewState();

  /// The games waiting for the person's move, and the games they are asked to.
  static int waiting(SuperAppHost host) {
    final app = MiniApp(host, 'chess');
    final colours = {for (final c in app.facts('colour')) if (c.length == 2 && c[1] is GInt) textOf(c[0]): (c[1] as GInt).value};
    var n = app.questions.length;
    for (final a in app.facts('at')) {
      if (a.length != 4) continue;
      final pos = ChessBoard.read(textOf(a[2]));
      if (pos != null && pos.side == colours[textOf(a[0])]) n++;
    }
    return n;
  }
}

class _Game {
  final GTerm game, opp, board, day;
  final int colour;
  const _Game(this.game, this.opp, this.board, this.day, this.colour);
  String get name => textOf(game);
  String get oppKey => textOf(opp);
  String get position => textOf(board);
}

class _ChessViewState extends State<ChessView> {
  late final MiniApp app = MiniApp(widget.host, 'chess');
  String? _open;
  int? _from;
  List<int> _targets = const [];
  String? _sent;
  String? _note;

  /// The solid shape of each kind, drawn white with a dark outline for white and dark for black.
  static const _glyph = {1: '♟', 2: '♞', 3: '♝', 4: '♜', 5: '♛', 6: '♚'};

  /// The position each game was at when last drawn, and the squares the last move changed.
  final Map<String, String> _seen = {};
  final Map<String, Set<int>> _changed = {};
  final Map<String, String?> _said = {};
  final Map<String, String> _oppOf = {};

  static String _sq(int i) => '${'abcdefgh'[i % 8]}${i ~/ 8 + 1}';

  /// The squares that differ between two positions, and the move they read as, "e7–e5".
  (Set<int>, String?) _diff(ChessBoard a, ChessBoard b) {
    final ch = <int>{for (var i = 0; i < 64; i++) if (a.cells[i] != b.cells[i]) i};
    int? from, to;
    for (final i in ch) {
      if (b.cells[i] == 0 && a.cells[i] != 0 && (from == null || a.cells[i] % 10 == 6)) from = i;
    }
    if (from != null) {
      final mover = a.cells[from] ~/ 10;
      for (final i in ch) {
        if (b.cells[i] != 0 && b.cells[i] ~/ 10 == mover && (to == null || b.cells[i] % 10 == 6)) to = i;
      }
    }
    return (ch, from == null || to == null ? null : '${_sq(from)}–${_sq(to)}');
  }

  Widget _piece(int p, double s) {
    final g = _glyph[p % 10] ?? '?';
    final white = p ~/ 10 == 1;
    final style = TextStyle(fontFamily: 'ChessGlyphs', fontSize: s * .78, height: 1);
    return Stack(alignment: Alignment.center, children: [
      Text(g,
          style: style.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = s * .06
                ..color = white ? const Color(0xFF222222) : const Color(0xFF111111))),
      Text(g, style: style.copyWith(color: white ? const Color(0xFFFAFAFA) : const Color(0xFF1E1E1E))),
    ]);
  }

  List<_Game> get _games {
    final gs = _games0;
    for (final g in gs) {
      _oppOf[g.name] = g.oppKey;
    }
    return gs;
  }

  List<_Game> get _games0 {
    final colours = {for (final c in app.facts('colour')) if (c.length == 2 && c[1] is GInt) textOf(c[0]): (c[1] as GInt).value};
    return [
      for (final a in app.facts('at'))
        if (a.length == 4) _Game(a[0], a[1], a[2], a[3], colours[textOf(a[0])] ?? 1)
    ];
  }

  void _newGame(String friend, {bool black = false}) {
    final first = widget.fns?.first();
    if (first == null) return;
    final game = 'game ${DateTime.now().millisecondsSinceEpoch % 100000}';
    app.propose(GStruct(black ? 'start_as_black' : 'start',
        [GAtom(app.me), GAtom(friend), GString(game), GString(first), GInt(ChessFunctions.today()), const GInt(7)]));
    setState(() => _note = 'Asked ${personName(friend)} to play. The game appears once they say yes.');
  }

  void _tap(_Game g, ChessBoard pos, int sq) {
    final fns = widget.fns;
    if (fns == null || pos.side != g.colour) return;
    final p = pos.cells[sq];
    if (_from == null || (p != 0 && p ~/ 10 == g.colour)) {
      if (p == 0 || p ~/ 10 != g.colour) return;
      setState(() {
        _from = sq;
        _targets = [
          for (final t in pos.targets(sq))
            if (fns.legal(ChessFunctions.move(sq, t, pos.promo(sq, t)), g.position)) t
        ];
      });
      return;
    }
    if (!_targets.contains(sq)) {
      setState(() {
        _from = null;
        _targets = const [];
      });
      return;
    }
    final mv = ChessFunctions.move(_from!, sq, pos.promo(_from!, sq));
    final next = fns.after(mv, g.position);
    if (next == null) return;
    final wrap = g.board is GString ? GString(next) : GAtom(next);
    final act = fns.autodraw(next)
        ? GStruct('drawing_move', [GAtom(app.me), g.opp, g.game, g.board, g.day, wrap])
        : GStruct('move', [GAtom(app.me), g.opp, g.game, g.board, g.day, wrap, GInt(ChessFunctions.today())]);
    app.propose(act);
    setState(() {
      _sent = g.position;
      _from = null;
      _targets = const [];
    });
  }

  Widget _board(_Game g, ChessBoard pos) {
    final flip = g.colour == 2;
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(builder: (context, box) {
        final s = box.maxWidth / 8;
        return Stack(children: [
          for (var row = 0; row < 8; row++)
            for (var col = 0; col < 8; col++)
              Builder(builder: (_) {
                final rank = flip ? row : 7 - row, file = flip ? 7 - col : col, sq = rank * 8 + file;
                final light = (rank + file) % 2 == 1;
                final sel = _from == sq, tgt = _targets.contains(sq);
                final last = (_changed[g.name] ?? const {}).contains(sq);
                final piece = pos.cells[sq];
                return Positioned(
                  left: col * s,
                  top: row * s,
                  width: s,
                  height: s,
                  child: GestureDetector(
                    key: ValueKey('chess:sq:$sq'),
                    onTap: () => _tap(g, pos, sq),
                    child: Container(
                      color: sel
                          ? const Color(0xFFF6E27A)
                          : last
                              ? (light ? const Color(0xFFCDD26A) : const Color(0xFFAAA23A))
                              : light
                                  ? const Color(0xFFF0D9B5)
                                  : const Color(0xFFB58863),
                      child: Stack(alignment: Alignment.center, children: [
                        if (col == 0)
                          Positioned(
                              left: 2,
                              top: 1,
                              child: Text('${rank + 1}',
                                  style: TextStyle(fontSize: s * .16, color: light ? const Color(0xFFB58863) : const Color(0xFFF0D9B5)))),
                        if (row == 7)
                          Positioned(
                              right: 3,
                              bottom: 1,
                              child: Text('abcdefgh'[file],
                                  style: TextStyle(fontSize: s * .16, color: light ? const Color(0xFFB58863) : const Color(0xFFF0D9B5)))),
                        if (piece != 0) _piece(piece, s),
                        if (tgt)
                          Container(
                              width: piece == 0 ? s * .3 : s * .9,
                              height: piece == 0 ? s * .3 : s * .9,
                              decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: piece == 0 ? const Color(0x66000000) : null,
                                  border: piece == 0 ? null : Border.all(color: const Color(0x88000000), width: 3))),
                      ]),
                    ),
                  ),
                );
              }),
        ]);
      }),
    );
  }

  Widget _gameScreen(_Game g) {
    final fns = widget.fns;
    final pos = ChessBoard.read(g.position);
    final theme = Theme.of(context);
    if (pos == null) return const Center(child: Text('This position cannot be read.'));
    final mine = pos.side == g.colour;
    final waiting = _sent == g.position;
    final mated = fns != null && fns.mate(g.position);
    String? lastMove;
    final before = _seen[g.name];
    if (before != g.position) {
      final b0 = before == null ? null : ChessBoard.read(before);
      if (b0 != null) {
        final (ch, mv) = _diff(b0, pos);
        _changed[g.name] = ch;
        _said[g.name] = mv == null ? null : (mine ? '${personName(g.oppKey)} played $mv' : 'You played $mv');
      }
      _seen[g.name] = g.position;
    }
    lastMove = _said[g.name];
    final status = mated
        ? (mine ? 'Checkmate. You lost.' : 'Checkmate! Claim the win.')
        : waiting
            ? 'Sending your move…'
            : mine
                ? 'Your move'
                : '${personName(g.oppKey)} is thinking…';
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _open = null)),
        title: Text('vs ${personName(g.oppKey)}'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (w) {
              if (w == 'resign') app.propose(GStruct('resign', [GAtom(app.me), g.opp, g.game, g.board, g.day]));
              if (w == 'draw') {
                app.propose(GStruct('draw', [GAtom(app.me), g.opp, g.game, g.board, g.day]));
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'draw', child: Text('Offer a draw')),
              PopupMenuItem(value: 'resign', child: Text('Resign')),
            ],
          ),
        ],
      ),
      body: ListView(children: [
        QuestionsBar(app: app),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(children: [
            Icon(mine ? Icons.circle : Icons.circle_outlined, size: 14, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Text(status, style: theme.textTheme.titleMedium),
            const Spacer(),
            Text('move ${pos.plies ~/ 2 + 1}', style: const TextStyle(color: Colors.grey)),
          ]),
        ),
        if (lastMove != null)
          Padding(
              padding: const EdgeInsets.fromLTRB(38, 0, 16, 8),
              child: Text(lastMove, style: const TextStyle(color: Colors.grey))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: _board(g, pos)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Row(children: [
            Text(g.colour == 1 ? 'You play white' : 'You play black', style: const TextStyle(color: Colors.grey)),
            const Spacer(),
            if (mated && !mine)
              FilledButton(
                  onPressed: () => app.propose(GStruct('win', [GAtom(app.me), g.opp, g.game, g.board, g.day])),
                  child: const Text('Claim the win')),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final games = _games;
    final open = _open == null ? null : games.where((g) => g.name == _open).firstOrNull;
    if (open != null) return _gameScreen(open);
    if (_open != null) {
      final ended = _open!;
      final w = app.facts('won').where((f) => f.length == 2 && textOf(f[0]) == ended).firstOrNull;
      final d = app.facts('drawn').where((f) => f.length == 2 && textOf(f[0]) == ended).firstOrNull;
      final opp = _oppOf[ended];
      final text = w != null ? 'You won! ♛' : d != null ? 'A draw.' : 'The game is over.';
      return Scaffold(
        appBar: AppBar(
            leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _open = null)),
            title: Text(opp == null ? 'Game over' : 'vs ${personName(opp)}')),
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 20),
            if (opp != null)
              FilledButton(
                  onPressed: () {
                    setState(() => _open = null);
                    _newGame(opp);
                  },
                  child: const Text('Play again')),
            TextButton(onPressed: () => setState(() => _open = null), child: const Text('Back to games')),
          ]),
        ),
      );
    }
    final theme = Theme.of(context);
    final friends = app.friends;
    final won = app.facts('won'), drawn = app.facts('drawn');
    return Scaffold(
      appBar: AppBar(title: const Text('Chess'), centerTitle: false),
      body: ListView(children: [
        QuestionsBar(app: app),
        if (_note != null) Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 0), child: Text(_note!, style: const TextStyle(color: Colors.grey))),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
          child: Text('GAMES', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: .9, color: Colors.grey.shade600)),
        ),
        if (games.isEmpty)
          const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 6), child: Text('No games yet. Start one with a friend below.', style: TextStyle(color: Colors.grey))),
        for (final g in games)
          Builder(builder: (_) {
            final pos = ChessBoard.read(g.position);
            final mine = pos != null && pos.side == g.colour;
            return ListTile(
              key: ValueKey('chess:game:${g.name}'),
              leading: CircleAvatar(child: Text(g.colour == 1 ? '♔' : '♚', style: const TextStyle(fontSize: 20))),
              title: Text('vs ${personName(g.oppKey)}'),
              subtitle: Text(mine ? 'Your move' : 'Their move'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _open = g.name;
                _from = null;
                _targets = const [];
              }),
            );
          }),
        if (won.isNotEmpty || drawn.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: Text('FINISHED', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: .9, color: Colors.grey.shade600)),
          ),
          for (final (f, r) in [for (final w in won) (w, 'Won'), for (final d in drawn) (d, 'Drawn')])
            if (f.length == 2)
              ListTile(
                dense: true,
                leading: Icon(r == 'Won' ? Icons.emoji_events_outlined : Icons.handshake_outlined),
                title: Text('$r vs ${personName(textOf(f[1]))}'),
                trailing: TextButton(onPressed: () => _newGame(textOf(f[1])), child: const Text('Rematch')),
              ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
          child: Text('PLAY WITH', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: .9, color: Colors.grey.shade600)),
        ),
        if (friends.isEmpty)
          const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 6), child: Text('Your friends appear here once they have Chess too.', style: TextStyle(color: Colors.grey))),
        for (final f in friends)
          ListTile(
            leading: CircleAvatar(child: Text(personName(f)[0])),
            title: Text(personName(f)),
            subtitle: Text('${won.where((w) => w.length == 2 && textOf(w[1]) == f).length} won, '
                '${drawn.where((w) => w.length == 2 && textOf(w[1]) == f).length} drawn'),
            trailing: FilledButton.tonal(key: ValueKey('chess:new:$f'), onPressed: () => _newGame(f), child: const Text('New game')),
          ),
      ]),
    );
  }
}
