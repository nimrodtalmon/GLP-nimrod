/// A bot person on the Grassroots App with home as App (app_home.dart): a person like any other to
/// everyone else, by its key, whose answers are scripted.  It sets up its identity and opens its place
/// in App, says yes to whoever befriends it and to every question any of its apps asks, publishes the
/// mini-apps the phone carries as a developer and offers them to each friend it has in App, and sets up
/// its identity in each mini-app it installs.  For trying a phone alone (fork prototype, #189).
library;

import 'dart:async';

import 'app_home.dart';
import 'apps/bot_skills.dart';
import 'apps/mini_app.dart';
import 'chess/chess_functions.dart';
import 'ui_runtime/described_names.dart';
import 'superapp_host.dart';
import 'ui_runtime/bridge.dart';
import 'ui_runtime/runtime.dart';
import 'ui_runtime/term.dart';

class AppBot {
  final SuperAppHost host;
  final AppHome home;
  Timer? _timer;
  final Map<String, DateTime> _done = {};
  final Set<String> _activated = {};
  final Map<String, int> _tries = {};
  final Map<String, DateTime> _friendSince = {};
  final Set<String> _answered = {};
  DateTime _lastOffer = DateTime(2000);

  /// The mini-apps it publishes, by the title App's program has.
  final List<String> publishes;

  void Function(String what)? onAct;

  /// The chess functions, where the bot plays chess; null, and it does not.
  final ChessFunctions? chessFunctions;

  /// Messages it answered, kept across its restarts by whoever runs it.
  final Set<String> answered;

  late final ChatReplier chat = ChatReplier(MiniApp(host, 'groups'), personName, answered)
    ..onAct = ((w) => onAct?.call(w))
    ..onChessAsked = ((f) => chessPlayer?.invite(f));
  late final ChessPlayer? chessPlayer = chessFunctions == null
      ? null
      : (ChessPlayer(MiniApp(host, 'chess'), chessFunctions!)..onAct = ((w) => onAct?.call(w)));

  AppBot(this.host, {this.publishes = const ['Chess', 'Groups', 'Friendship'], this.chessFunctions, Set<String>? answered})
      : home = AppHome(host),
        answered = answered ?? {};

  void start() {
    home.onAct = (w) => onAct?.call(w);
    home.start();
    _timer ??= Timer.periodic(const Duration(milliseconds: 400), (_) {
      try {
        tick();
      } catch (e, st) {
        onAct?.call('ERROR $e ${st.toString().split('\n').take(3).join(' | ')}');
      }
    });
  }

  void dispose() {
    _timer?.cancel();
    home.dispose();
  }

  String get me => host.key;

  List<GTerm> get _atoms => AppHomeAtoms.of(host);

  bool _has(String f, [String? arg]) => _atoms.any((a) =>
      (a is GAtom && a.name == f && arg == null) || (a is GStruct && a.functor == f && (arg == null || formatTerm(a).contains(arg))));

  OpenConstruct? _menu(UiRuntime r) {
    for (final c in r.bridge.constructs) {
      if (c.id != 0 && formatTerm(c.widget).contains('social_menu')) return c;
    }
    return null;
  }

  bool _propose(String app, GTerm act, String once) {
    // An act whose effect has not come is proposed again after a while; offers and trusts once.
    // Offers and trusts, whose effect is the friend's or not seen here, are proposed again a few times.
    final at = _done[once];
    final limited = once.startsWith('offer') || once.startsWith('trust');
    final wait = limited ? const Duration(seconds: 40) : const Duration(seconds: 6);
    if (at != null && DateTime.now().difference(at) < wait) return false;
    if (limited && (_tries[once] ?? 0) >= (once.startsWith('offer') ? 3 : 4)) return false;
    // Offers one at a time, ten seconds apart: the machine takes one act at a time and refuses the next.
    if (once.startsWith('offer') && DateTime.now().difference(_lastOffer) < const Duration(seconds: 10)) return false;
    if (once.startsWith('offer')) _lastOffer = DateTime.now();
    _tries[once] = (_tries[once] ?? 0) + 1;
    final r = host.apps[app];
    final m = r == null ? null : _menu(r);
    if (m == null) return false;
    _done[once] = DateTime.now();
    r!.bridge.grant(m.id, questionAt(m.view) ?? const GList([]), GStruct('propose', [act]));
    onAct?.call('proposed in $app ${formatTerm(act)}');
    return true;
  }

  GTerm _speech(String title) => GStruct('speech', [GStruct('utterance', [GString(title)]), GAtom(me)]);

  void tick() {
    // Home's cards: yes to whoever asks to connect.
    for (final c in host.ui.bridge.constructs) {
      final w = formatTerm(c.widget);
      if (c.id != 0 && w.startsWith('form(from,') && AppHome.questionIn(c.view) != null) {
        host.ui.bridge.grant(c.id, AppHome.questionIn(c.view)!, const GAtom('yes'));
        onAct?.call('yes to a friend request');
      }
    }
    // Every question of every app: yes.
    for (final e in host.apps.entries) {
      for (final c in e.value.bridge.constructs) {
        if (c.id == 0 || formatTerm(c.widget).contains('social_menu')) continue;
        final q = AppHome.questionIn(c.view);
        // Each question once: a yes waits for the act's commit, and the question may show till then.
        if (q != null && _answered.add('${e.key} ${c.id} ${formatTerm(q)}')) {
          e.value.bridge.grant(c.id, q, const GAtom('yes'));
          onAct?.call('yes in ${e.key}');
        }
      }
    }
    // Each mini-app it has, App among them: opened once (a phone's screen opens it; the bot has none).
    for (final app in host.apps.keys.toList()) {
      if (host.apps[app]!.bridge.constructs.isEmpty && _activated.add(app)) {
        host.activate(app);
        onAct?.call('opened $app');
      }
    }
    if (!host.apps.containsKey('app') || _menu(host.apps['app']!) == null) return;
    if (!_has('identity')) {
      _propose('app', GStruct('establish', [GAtom(me)]), 'establish');
      return;
    }
    if (!_has('open_place')) _propose('app', GStruct('open_place', [GAtom(me)]), 'open_place');
    for (final t in publishes) {
      if (!_has('program', t)) _propose('app', GStruct('publish', [GAtom(me), _speech(t)]), 'publish $t');
    }
    for (final t in publishes) {
      if (_has('program', t) && !_has('installed', t)) {
        _propose('app', GStruct('install_own', [GAtom(me), _speech(t)]), 'install_own $t');
      }
    }
    // Home's invitations to a mini-app: yes.
    for (final c in host.ui.bridge.constructs) {
      if (c.id != 0 && formatTerm(c.widget).startsWith('form(invited,') && AppHome.questionIn(c.view) != null) {
        host.ui.bridge.grant(c.id, AppHome.questionIn(c.view)!, const GAtom('yes'));
        onAct?.call('yes to an invitation');
      }
    }
    // Each friend in App, a few seconds a friend: offered each program it published, one offer at a time and
    // none while an act of its waits for an answer (an act waits for every party, and one who left stops the
    // next; bin/app_bot.dart restarts the bot then).
    final pending = AppHome.pendingOfView(host.apps['app']!.bridge.construct(0)?.view);
    final now = DateTime.now();
    for (final a in _atoms) {
      if (a is GStruct && a.functor == 'friend' && a.args.length == 1) {
        final f = a.args.single;
        final since = _friendSince.putIfAbsent(formatTerm(f), () => now);
        if (pending.isEmpty && now.difference(since) > const Duration(seconds: 3)) {
          for (final t in publishes) {
            if (_propose('app', GStruct('offer', [f, GAtom(me), _speech(t), GAtom(me)]), 'offer $t ${formatTerm(f)}')) break;
          }
        }
      }
      if (a is GStruct && a.functor == 'knows' && a.args.length == 1 && !_has('trusts_developer', formatTerm(a.args.single))) {
        _propose('app', GStruct('trust', [GAtom(me), a.args.single]), 'trust ${formatTerm(a.args.single)}');
      }
    }
    // Its chats answered, its games played.
    if (host.apps.containsKey('groups')) chat.tick();
    if (host.apps.containsKey('chess')) chessPlayer?.tick();
    // Each mini-app it has: its identity set up there.
    for (final app in host.apps.keys.toList()) {
      if (app == 'app') continue;
      final st = AppHome.atomsOfView(host.apps[app]!.bridge.construct(0)?.view);
      if (st != null && !st.any((a) => a is GAtom && a.name == 'identity')) _propose(app, GStruct('establish', [GAtom(me)]), 'establish in $app');
    }
  }
}
