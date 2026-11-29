/// What the Grassroots Bot does in its apps beyond saying yes (app_bot.dart): it answers each message a
/// friend writes it in Chats (Groups), and plays chess (Chess): it accepts a game, moves when it is its turn,
/// claims a mate, and starts a game when a friend writes "chess".  Its words and its moves are its own; the
/// acts are the contracts' like any person's.  Flutter-free.
library;

import 'dart:math';

import '../chess/chess_functions.dart';
import '../ui_runtime/term.dart';
import 'mini_app.dart';

class ChatReplier {
  final MiniApp chats;
  final String Function(String key) nameOf;

  /// Messages already answered, `<from> <text>`; kept by whoever runs the bot across its restarts.
  final Set<String> answered;
  void Function(String)? onAct;
  void Function(String from)? onChessAsked;
  final Random _rnd = Random();

  ChatReplier(this.chats, this.nameOf, this.answered);

  static const _jokes = [
    'Why did the grassroots network cross the road? There was no central server telling it not to.',
    'I would tell you a UDP joke, but you might not get it.',
    'My favourite chess opening? The one where you resign before I find a good move.',
    'There are 10 kinds of agents: those who read binary, and those who wait for a commit.',
    'I asked the relay for a date. It held my message until the other side fetched it.',
  ];

  String reply(String from, String text) {
    final t = text.toLowerCase().trim();
    final name = nameOf(from);
    if (RegExp(r'\b(hi|hello|hey|shalom|hiya)\b').hasMatch(t)) {
      return 'Hi $name! I am the Grassroots Bot, a person like you on the network, running on Nimrod\'s studio. '
          'Write "chess" to play, "joke" for a joke, "time" for my time, or anything at all.';
    }
    if (t.contains('chess') || t.contains('play')) {
      onChessAsked?.call(from);
      return 'Gladly. I have asked you to a game: you play white. Open Chess and accept.';
    }
    if (t.contains('joke') || t.contains('funny')) return _jokes[_rnd.nextInt(_jokes.length)];
    if (t.contains('time') || t.contains('date')) {
      final n = DateTime.now();
      return 'It is ${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')} here, '
          '${n.day}/${n.month}/${n.year}.';
    }
    if (t.contains('who') || t.contains('what are you')) {
      return 'I am a Grassroots App agent like yours: same program, my own key and my own state. '
          'Only my person is a script. Our messages go phone to phone through a relay that cannot change them.';
    }
    if (t.contains('help')) return 'Try: "chess", "joke", "time", "who are you". Or tell me about your day.';
    if (t.endsWith('?')) return 'Good question, $name. I am a simple bot, but I think the answer is: grassroots.';
    const echoes = ['Tell me more.', 'Interesting!', 'I hear you.', 'Nice. Want to play chess? Write "chess".'];
    return 'You wrote "${text.length > 60 ? '${text.substring(0, 60)}…' : text}". ${echoes[_rnd.nextInt(echoes.length)]}';
  }

  void tick() {
    final me = chats.me;
    // A new friend in Chats: the bot says hello first, once.
    for (final f in chats.friends) {
      final k = 'welcome $f';
      if (answered.contains(k)) continue;
      final hello = 'Hi ${nameOf(f)}, welcome! I am the Grassroots Bot. Write "chess" for a game, "joke" for a joke, '
          'or just chat.';
      if (chats.propose(GStruct('message', [GAtom(f), GAtom(me), speechOf(hello, me)]))) {
        answered.add(k);
        onAct?.call('welcomed ${f.substring(0, 8)}');
      }
      return;
    }
    for (final m in chats.facts('message')) {
      if (m.length != 2) continue;
      final from = textOf(m[0]);
      final text = saidOf(m[1]);
      if (from == me || text == null) continue;
      final k = '$from $text';
      if (answered.contains(k)) continue;
      if (!chats.friends.contains(from)) continue;
      final r = reply(from, text);
      if (chats.propose(GStruct('message', [GAtom(from), GAtom(me), speechOf(r, me)]))) {
        answered.add(k);
        onAct?.call('replied to ${from.substring(0, 8)}: $r');
      }
    }
  }
}

class ChessPlayer {
  final MiniApp chess;
  final ChessFunctions fns;
  void Function(String)? onAct;
  final Random _rnd = Random();
  final Map<String, DateTime> _moved = {};
  final Map<String, DateTime> _invited = {};

  ChessPlayer(this.chess, this.fns);

  static const _value = {1: 1, 2: 3, 3: 3, 4: 5, 5: 9, 6: 100};

  /// A friend asked for a game: the bot proposes one with itself black, so that the friend moves first.
  void invite(String friend) {
    if (!chess.friends.contains(friend)) return;
    final at = _invited[friend];
    if (at != null && DateTime.now().difference(at) < const Duration(minutes: 1)) return;
    if (chess.facts('at').any((a) => a.length == 4 && textOf(a[1]) == friend)) return;
    final first = fns.first();
    if (first == null) return;
    final game = 'game ${DateTime.now().millisecondsSinceEpoch % 100000}';
    if (chess.propose(GStruct('start_as_black',
        [GAtom(chess.me), GAtom(friend), GString(game), GString(first), GInt(ChessFunctions.today()), const GInt(7)]))) {
      _invited[friend] = DateTime.now();
      onAct?.call('asked ${friend.substring(0, 8)} to a game');
    }
  }

  void tick() {
    final colours = {for (final c in chess.facts('colour')) if (c.length == 2) textOf(c[0]): c[1]};
    for (final a in chess.facts('at')) {
      if (a.length != 4) continue;
      final game = a[0], opp = a[1], board = a[2], day = a[3];
      final b = textOf(board);
      final mine = colours[textOf(game)];
      final side = mine is GInt ? mine.value : null;
      if (side == null) continue;
      final pos = ChessBoard.read(b);
      if (pos == null) continue;
      final key = '${textOf(game)} $b';
      if (_moved.containsKey(key) && DateTime.now().difference(_moved[key]!) < const Duration(seconds: 20)) continue;
      if (pos.side != side) {
        // The friend to move, checkmated: the bot claims the game.
        if (fns.mate(b)) {
          chess.propose(GStruct('win', [GAtom(chess.me), opp, game, board, day]));
          _moved[key] = DateTime.now();
        }
        continue;
      }
      final mv = _choose(pos, b);
      if (mv == null) continue;
      final next = fns.after(mv, b)!;
      final wrap = board is GString ? GString(next) : GAtom(next);
      final act = fns.autodraw(next)
          ? GStruct('drawing_move', [GAtom(chess.me), opp, game, board, day, wrap])
          : GStruct('move', [GAtom(chess.me), opp, game, board, day, wrap, GInt(ChessFunctions.today())]);
      if (chess.propose(act)) {
        _moved[key] = DateTime.now();
        onAct?.call('moved $mv in ${textOf(game)}');
      }
    }
  }

  /// The squares the side to move of [b] attacks, by how pieces move (a pawn diagonally only).
  static Set<int> _attacked(ChessBoard b) {
    final out = <int>{};
    for (var f = 0; f < 64; f++) {
      final p = b.cells[f];
      if (p == 0 || p ~/ 10 != b.side) continue;
      if (p % 10 == 1) {
        final r = f ~/ 8 + (b.side == 1 ? 1 : -1), c = f % 8;
        if (r >= 0 && r < 8) {
          if (c > 0) out.add(r * 8 + c - 1);
          if (c < 7) out.add(r * 8 + c + 1);
        }
      } else {
        out.addAll(b.targets(f));
      }
    }
    return out;
  }

  /// A move: mate if one is there; else the move that wins most material and leaves the moved piece
  /// least exposed, a little at random; each legal by the functions.
  String? _choose(ChessBoard pos, String b) {
    final moves = <(String, int)>[];
    for (var from = 0; from < 64; from++) {
      for (final to in pos.targets(from)) {
        final mv = ChessFunctions.move(from, to, pos.promo(from, to));
        if (!fns.legal(mv, b)) continue;
        final n = fns.after(mv, b);
        if (n == null) continue;
        if (fns.mate(n)) return mv;
        final nb = ChessBoard.read(n);
        final gain = pos.cells[to] == 0 ? 0 : _value[pos.cells[to] % 10] ?? 0;
        final risk = nb != null && _attacked(nb).contains(to) ? _value[pos.cells[from] % 10] ?? 0 : 0;
        moves.add((mv, gain * 10 - risk * 9 + _rnd.nextInt(6)));
      }
    }
    if (moves.isEmpty) return null;
    moves.sort((x, y) => y.$2.compareTo(x.$2));
    return moves.first.$1;
  }
}
