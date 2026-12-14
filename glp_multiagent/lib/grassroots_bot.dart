/// The Grassroots Bot: a person on the Grassroots network like any other, by its key, whose person is a script.
/// Its agent is the super-app (programs/social/graph/core), run on a server; it is unattested, having no secure
/// element, so a person meets it only after accepting it, vouch(K) (channels.glp).  The script:
///
///  1. On home: says yes to every friend who asks to connect and to every approval, an invitation to a mini-app
///     among them; gets Chess as a person gets it from the store (trusts the compiler its certificate names and
///     installs it); makes an invitation link, which it prints, `LINK <address>`.
///  2. In each mini-app it has: begins it, as a phone's screen begins it on first opening.
///  3. In Chess: establishes its identity; comes to know and befriends each friend of its super-app; offers a game,
///     itself black, to each friend with no game going with it; says yes to every approval; and, at its turn,
///     plays a legal move, which the chess package finds (legal/2, after/2), a capture where there is one, or
///     claims the game where the friend is mated, or resigns where it is.
///
/// Plain Dart: no Flutter (bin/grassroots_bot.dart runs it on a server).
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:glp_packages/glp_packages.dart';
import 'package:glp_runtime/wire/artefact.dart' show Artefact;

import 'superapp_host.dart';
import 'ui_runtime/bridge.dart' show OpenConstruct, questionAt;
import 'ui_runtime/runtime.dart';
import 'ui_runtime/term.dart';

/// The position of the question a view marks, anywhere inside it.
/// The name of a construct's widget: its functor, or, for named(W, D), W's.
String _widgetName(GTerm w) {
  final (f, xs) = ctorArgs(w);
  return f == 'named' && xs.isNotEmpty ? ctorArgs(xs.first).$1 : f;
}

GList? _questionIn(GTerm v) {
  final p = questionAt(v);
  if (p != null) return p;
  final kids = v is GStruct ? v.args : (v is GList ? v.items : const <GTerm>[]);
  for (final a in kids) {
    final q = _questionIn(a);
    if (q != null) return q;
  }
  return null;
}

class GrassrootsBot {
  final SuperAppHost host;

  /// The directory of the certified mini-apps (the core program's), where chess.glpw is.
  final String core;

  /// The chess package, by name and hash, as the Chess contract names it (programs/gce/chess/Chess-functions.glp).
  final String chess;
  final PackageHost packages;

  /// What it did, a line each.
  void Function(String line)? onAct;

  Timer? _timer;
  final Set<String> _answered = {};
  final Map<String, DateTime> _tried = {};
  final Set<String> _activated = {};
  final Random _random = Random();
  bool _linkAsked = false;
  String? _link;

  GrassrootsBot(this.host, {required this.core, required this.chess, required this.packages});

  /// When it started: after a restart its apps are drawn again only after a while, and none is installed before.
  final DateTime _started = DateTime.now();

  void start() {
    _timer ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
      try {
        tick();
      } catch (e, st) {
        onAct?.call('ERROR $e ${st.toString().split('\n').take(3).join(' | ')}');
      }
    });
  }

  void dispose() => _timer?.cancel();

  String get me => host.key;

  /// Once per [what] in [every]: false where it was done within that time.
  bool _once(String what, Duration every) {
    final at = _tried[what];
    if (at != null && DateTime.now().difference(at) < every) return false;
    _tried[what] = DateTime.now();
    return true;
  }

  void _request(GTerm r) {
    for (final c in host.ui.bridge.constructs) {
      final p = questionAt(c.view);
      if (p != null && ctorArgs(c.widget).$1 == 'input_box') {
        host.ui.bridge.grant(c.id, p, r);
        onAct?.call('requested ${formatTerm(r)}');
        return;
      }
    }
  }

  /// Yes to each question of [r] whose view is one of [kinds], each once.
  void _yes(UiRuntime r, String where, Set<String> kinds) {
    for (final c in r.bridge.constructs) {
      if (c.id == 0) continue;
      final q = _questionIn(c.view);
      if (q == null || !kinds.contains(ctorArgs(c.view).$1)) continue;
      if (_answered.add('$where ${c.id} ${formatTerm(q)}')) {
        r.bridge.grant(c.id, q, const GAtom('yes'));
        onAct?.call('yes in $where: ${formatTerm(c.view).split('input(').first}');
      }
    }
  }

  /// The notices home wrote on construct 0, each its content.
  List<GTerm> _notices() {
    final v = host.ui.bridge.construct(0)?.view;
    return [
      if (v is GList)
        for (final m in v.items)
          if (ctorArgs(m).$2.length >= 3) ctorArgs(m).$2[2]
    ];
  }

  List<String> get friends => {
        for (final n in _notices())
          if (ctorArgs(n) case ('connected', [final k])) displayText(k)
      }.toList();

  void tick() {
    _yes(host.ui, 'home', {'from', 'approval'});
    // Chess, got as a person gets it from the store.
    final settled = DateTime.now().difference(_started) > const Duration(seconds: 20);
    if (settled && !host.apps.containsKey('chess') && _once('install chess', const Duration(minutes: 2))) {
      final f = File('$core${Platform.pathSeparator}chess.glpw');
      if (f.existsSync()) {
        final compiler = Artefact.certifiedFromBytes(f.readAsBytesSync())?.certificate.compilerKey?.hex;
        if (compiler != null) _request(GStruct('trust', [GAtom(compiler)]));
        _request(GStruct('install', [const GAtom('chess'), const GString('chess.glpw')]));
      }
    }
    // Its invitation link, made once and printed.
    if (settled && !_linkAsked) {
      _linkAsked = true;
      _request(const GAtom('invite_link'));
    }
    // The last link made: one made again replaces it.
    String? last;
    for (final n in _notices()) {
      if (ctorArgs(n) case ('invitation', [final t])) {
        final text = displayText(t);
        last = text.startsWith('https://') ? text : 'https://peoplesweb.org/i#${Uri.encodeComponent(text)}';
      }
    }
    if (last != null && last != _link) {
      _link = last;
      onAct?.call('LINK $last');
    }
    for (final e in host.apps.entries) {
      if (e.value.bridge.constructs.isEmpty && _activated.add(e.key)) {
        host.activate(e.key);
        onAct?.call('began ${e.key}');
      }
    }
    final c = host.apps['chess'];
    if (c != null) _chess(c);
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Chess
  // ---------------------------------------------------------------------------------------------------------------

  /// The last view the chess agent wrote, view(Me, Atoms, Known, Pending, Tabs): its atoms.
  List<GTerm>? _atoms(UiRuntime r) {
    final v = r.bridge.construct(0)?.view;
    List<GTerm>? atoms;
    if (v is GList) {
      for (final e in v.items) {
        final (f, xs) = ctorArgs(e);
        if (f == 'view' && xs.length == 5 && xs[1] is GList) atoms = (xs[1] as GList).items;
      }
    }
    return atoms;
  }

  OpenConstruct? _menu(UiRuntime r) {
    for (final c in r.bridge.constructs) {
      if (c.id != 0 && _widgetName(c.widget) == 'social_menu' && questionAt(c.view) != null) return c;
    }
    return null;
  }

  void _propose(UiRuntime r, GTerm act, String once, Duration every) {
    final m = _menu(r);
    if (m == null || !_once(once, every)) return;
    r.bridge.grant(m.id, questionAt(m.view)!, GStruct('propose', [act]));
    onAct?.call('proposed in chess ${formatTerm(act)}');
  }

  int _call(String fn, List<Object> args) {
    final r = packages.call(chess, fn, args);
    return r.isEmpty ? 0 : r.first as int;
  }

  String _text(String fn, List<Object> args) {
    final r = packages.call(chess, fn, args);
    return r.isEmpty ? '' : r.first as String;
  }

  static int today() => DateTime.now().toUtc().millisecondsSinceEpoch ~/ 86400000;

  void _chess(UiRuntime r) {
    final atoms = _atoms(r);
    if (atoms == null) return;
    final meA = GAtom(me);
    bool has(String f, [String? arg]) => atoms.any((a) {
          final (g, xs) = ctorArgs(a);
          return (g == f || (a is GAtom && a.name == f)) && (arg == null || (xs.isNotEmpty && displayText(xs[0]) == arg));
        });
    if (!has('identity')) {
      _propose(r, GStruct('establish', [meA]), 'establish', const Duration(seconds: 10));
      return;
    }
    _yes(r, 'chess', {'approval'});
    // Each friend of its super-app: known, befriended, and offered a game where none is going with it.
    final going = {
      for (final a in atoms)
        if (ctorArgs(a) case ('at', [_, final opp, _, _])) displayText(opp)
    };
    final started = atoms.where((a) => ctorArgs(a).$1 == 'started').length;
    for (final f in friends) {
      final fa = GAtom(f);
      if (!has('knows', f)) {
        _propose(r, GStruct('acquaint', [meA, fa]), 'acquaint $f', const Duration(seconds: 30));
      } else if (!has('friend', f)) {
        _propose(r, GStruct('befriend', [meA, fa]), 'befriend $f', const Duration(seconds: 30));
      } else if (!going.contains(f)) {
        _propose(
            r,
            GStruct('start_as_black',
                [meA, fa, GString('game${started + 1}'), const GAtom(''), GInt(today()), const GInt(7)]),
            'start $f ${started + 1}',
            const Duration(minutes: 5));
      }
    }
    // Each game going: its move where it is its turn.
    for (final a in atoms) {
      if (ctorArgs(a) case ('at', [final game, final opp, final board, final day])) {
        final b = displayText(board);
        final colour = atoms.firstWhere(
            (x) => ctorArgs(x).$1 == 'colour' && ctorArgs(x).$2.length == 2 && displayText(ctorArgs(x).$2[0]) == displayText(game),
            orElse: () => const GAtom(''));
        if (colour is! GStruct) continue;
        final mine = (colour.args[1] as GInt).value;
        final side = _call('side', [b]);
        final args = [meA, opp, game];
        if (side == mine) {
          if (_call('mate', [b]) == 1) {
            _propose(r, GStruct('resign', [...args, board, day]), 'resign $b', const Duration(minutes: 1));
            continue;
          }
          final ply = _choose(b);
          if (ply == null) continue;
          final next = _text('after', [ply, b]);
          final act = _call('autodraw', [next]) == 1
              ? GStruct('drawing_move', [...args, GString(ply), board, day, const GAtom('')])
              : GStruct('move', [...args, GString(ply), board, day, const GAtom(''), GInt(today())]);
          _propose(r, act, 'move $b', const Duration(minutes: 1));
        } else if (_call('mate', [b]) == 1) {
          _propose(r, GStruct('win', [...args, board, day]), 'win $b', const Duration(minutes: 1));
        }
      }
    }
  }

  /// A legal move of the side to move in [board]: a capture where there is one, otherwise any, at random; a pawn
  /// to the last rank made a queen.  Null where there is none.
  String? _choose(String board) {
    final m = RegExp(r'^pos\(\[([^\]]*)\]').firstMatch(board);
    if (m == null) return null;
    final cells = [for (final x in m[1]!.split(',')) int.parse(x.trim())];
    final side = _call('side', [board]);
    final mine = [for (var i = 0; i < cells.length; i++) if (cells[i] ~/ 10 == side) i]..shuffle(_random);
    final captures = <String>[], quiet = <String>[];
    for (final f in mine) {
      for (var t = 0; t < 64; t++) {
        if (t == f || (cells[t] != 0 && cells[t] ~/ 10 == side)) continue;
        for (final pr in [0, 5]) {
          final ply = 'mv($f, $t, $pr)';
          if (_call('legal', [ply, board]) == 1) {
            (cells[t] != 0 ? captures : quiet).add(ply);
            break;
          }
        }
      }
      if (captures.isNotEmpty) break;
    }
    final all = captures.isNotEmpty ? captures : quiet;
    return all.isEmpty ? null : all[_random.nextInt(all.length)];
  }
}
