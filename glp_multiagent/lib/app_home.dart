/// Home as the App contract's own app (fork prototype for EShapiro2/GLP#189).
///
/// The super-app's home is App, the Grassroots App's contract, run as the person's first mini-app
/// (programs/apps/app) and drawn from its UI structure (programs/gce/ui/App.ui).  The acts of App that
/// the operating system must carry out are carried out here when App's state shows them:
///
/// - App is installed at the first start, and connected with every friend: home's card inviting a
///   friend to App is answered invite, and a friend's invitation to App is answered yes.
/// - installed(P, D) added to App installs the certified mini-app of that name, the phone carrying it.
/// - open_place added to App opens the phone's place (Nearby), and its end closes it; while it is open, each
///   person found nearby is connected with (the system's befriend), so App reaches them.
/// - Friends in App reach each other in the mini-apps each installed through App: home's card inviting
///   such a friend to such a mini-app is answered invite, and such a friend's invitation is answered yes.
///
/// And, so that a person reaches what they want in a few taps (the fork's demo; each is the person's own act,
/// taken for them where the person would always take it):
///
/// - their identity is set up, in App and in each mini-app, when it is opened, and their place opens in App;
/// - a friend who offers them an app is trusted as its developer;
/// - in each mini-app two friends in App both have, they come to know each other and become friends there too:
///   the one with the smaller key proposes it, and the other says yes.
///
/// In the proposal on #189 the same mapping is the operating system's part of App, in GLP; here it is
/// a Dart policy beside the host, so the phone can be tried before the paper says it.
library;

import 'dart:async';

import 'superapp_host.dart';
import 'ui_runtime/bridge.dart';
import 'ui_runtime/runtime.dart';
import 'ui_runtime/term.dart';

/// The mini-apps the phone carries, by the name App's program has (its utterance) and home installs.
const Map<String, String> carriedByTitle = {'Friendship': 'friendship', 'Groups': 'groups', 'Coins': 'coins', 'Chess': 'chess'};

class AppHome {
  final SuperAppHost host;
  Timer? _timer;
  bool _installAsked = false;
  final Set<String> _installing = {};
  bool _placeOpen = false;
  final Map<String, DateTime> _participantSince = {};
  final Set<String> _connecting = {};
  final Map<String, DateTime> _proposed = {};
  final Set<String> _answered = {};
  final Set<String> _activated = {};

  /// Told whenever the policy acted, for a log.
  void Function(String what)? onAct;

  AppHome(this.host);

  void start() {
    _timer ??= Timer.periodic(const Duration(milliseconds: 300), (_) {
      try {
        tick();
      } catch (e, st) {
        onAct?.call('ERROR $e ${st.toString().split('\n').take(3).join(' | ')}');
      }
    });
  }

  void dispose() => _timer?.cancel();

  // ---------- home's screen ----------

  OpenConstruct? _find(UiRuntime r, bool Function(OpenConstruct c) p) {
    for (final c in r.bridge.constructs) {
      if (c.id != 0 && p(c)) return c;
    }
    return null;
  }

  static GList? questionIn(GTerm v) {
    final p = questionAt(v);
    if (p != null) return p;
    final kids = v is GStruct ? v.args : v is GList ? v.items : const <GTerm>[];
    for (final a in kids) {
      final q = questionIn(a);
      if (q != null) return q;
    }
    return null;
  }

  OpenConstruct? get _form => _find(host.ui, (c) => formatTerm(c.widget).startsWith('input_box(menu('));

  void _request(GTerm r) {
    final f = _form;
    if (f == null) return;
    final q = questionAt(f.view);
    if (q == null) return;
    host.ui.bridge.grant(f.id, q, r);
    onAct?.call('home request ${formatTerm(r)}');
  }

  List<OpenConstruct> _cards(String kind) => [
        for (final c in host.ui.bridge.constructs)
          if (c.id != 0 && formatTerm(c.widget).startsWith('form($kind,') && questionIn(c.view) != null) c
      ];

  void _answer(OpenConstruct c, String a) {
    host.ui.bridge.grant(c.id, questionIn(c.view)!, GAtom(a));
    onAct?.call('answered $a on ${formatTerm(c.widget).split('(').take(2).join('(')}');
  }

  // ---------- App's state ----------

  /// App's machine state, its atoms; null before its first view.
  List<GTerm>? get appAtoms => atomsOfView(host.apps['app']?.bridge.construct(0)?.view);

  /// The approvals pending in the last view a mini-app wrote on construct 0, `view(Me, S, K, A, Ts)`'s A.
  static List<GTerm> pendingOfView(GTerm? output) {
    if (output is! GList) return const [];
    List<GTerm> pending = const [];
    for (final e in output.items) {
      if (e is GStruct && e.functor == 'view' && e.args.length == 5 && e.args[3] is GList) {
        pending = (e.args[3] as GList).items;
      }
    }
    return pending;
  }

  /// The machine state of the last view a mini-app wrote on construct 0, `view(Me, S, K, A, Ts)`'s S
  /// (vGLP, Section 5.4, "The compilation"); null before the first.
  static List<GTerm>? atomsOfView(GTerm? output) {
    if (output is! GList) return null;
    List<GTerm>? atoms;
    for (final e in output.items) {
      if (e is GStruct && e.functor == 'view' && e.args.length == 5 && e.args[1] is GList) {
        atoms = (e.args[1] as GList).items;
      }
    }
    return atoms;
  }

  /// The carried mini-app a program term names: the utterance inside it, by title.
  static String? carriedOf(GTerm prog) {
    if (prog is GStruct) {
      if (prog.functor == 'utterance' && prog.args.length == 1) {
        final t = prog.args.single;
        final title = t is GString ? t.value : t is GAtom ? t.name : null;
        return title == null ? null : carriedByTitle[title];
      }
      for (final a in prog.args) {
        final c = carriedOf(a);
        if (c != null) return c;
      }
    }
    return null;
  }

  static String _key(GTerm t) => t is GAtom ? t.name : t is GString ? t.value : formatTerm(t);


  // ---------- the person's acts in a mini-app ----------

  String get me => host.key;

  static OpenConstruct? menuOf(UiRuntime r) {
    for (final c in r.bridge.constructs) {
      if (c.id != 0 && formatTerm(c.widget).contains('social_menu')) return c;
    }
    return null;
  }

  /// Proposes [act] in the mini-app [app] once, and again after [again] where its effect has not come.
  bool propose(String app, GTerm act, String once, {Duration again = const Duration(seconds: 15)}) {
    final at = _proposed[once];
    if (at != null && DateTime.now().difference(at) < again) return false;
    final r = host.apps[app];
    final m = r == null ? null : menuOf(r);
    if (m == null) return false;
    _proposed[once] = DateTime.now();
    r!.bridge.grant(m.id, questionAt(m.view) ?? const GList([]), GStruct('propose', [act]));
    onAct?.call('proposed in $app ${formatTerm(act)}');
    return true;
  }

  static List<GTerm> atomsOf(SuperAppHost host, String app) =>
      atomsOfView(host.apps[app]?.bridge.construct(0)?.view) ?? const [];

  static bool holds(List<GTerm> atoms, String f, [String? arg]) => atoms.any((a) =>
      (a is GAtom && a.name == f && arg == null) || (a is GStruct && a.functor == f && (arg == null || a.args.any((x) => _key(x) == arg))));

  /// The mini-apps that are friends' apps: a friend in App and this phone both reach each other in them.
  void _autopilot(List<GTerm> appAtoms, Set<String> friends) {
    // Each mini-app opened once, so that its agent runs; its identity set up.
    for (final app in host.apps.keys.toList()) {
      final r = host.apps[app]!;
      if (r.bridge.constructs.isEmpty && _activated.add(app)) host.activate(app);
      final st = atomsOfView(r.bridge.construct(0)?.view);
      if (st == null) continue;
      if (!holds(st, 'identity')) {
        propose(app, GStruct('establish', [GAtom(me)]), 'establish $app');
        continue;
      }
      if (app == 'app') continue;
      // Friends in App known and befriended here too: the smaller key proposes.
      for (final f in friends) {
        if (me.compareTo(f) > 0) continue;
        if (!holds(st, 'knows', f)) {
          propose(app, GStruct('acquaint', [GAtom(me), GAtom(f)]), 'acquaint $app $f');
        } else if (!holds(st, 'friend', f)) {
          propose(app, GStruct('befriend', [GAtom(me), GAtom(f)]), 'befriend $app $f');
        }
      }
      // A friend in App asking to know or befriend: yes.
      for (final c in r.bridge.constructs) {
        if (c.id == 0 || formatTerm(c.widget).contains('social_menu')) continue;
        final q = questionIn(c.view);
        if (q == null) continue;
        final v = formatTerm(c.view);
        if (!(v.contains('acquaint') || v.contains('befriend'))) continue;
        if (!friends.any(v.contains)) continue;
        if (_answered.add('$app ${c.id} ${formatTerm(q)}')) {
          r.bridge.grant(c.id, q, const GAtom('yes'));
          onAct?.call('yes in $app to a friend');
        }
      }
    }
    if (!holds(appAtoms, 'identity')) return;
    if (!holds(appAtoms, 'open_place')) propose('app', GStruct('open_place', [GAtom(me)]), 'open_place');
    // A friend offering an app: trusted as its developer.
    for (final a in appAtoms) {
      if (a is GStruct && a.functor == 'program' && a.args.length == 2) {
        final d = _key(a.args[1]);
        if (d != me && friends.contains(d) && !holds(appAtoms, 'trusts_developer', d)) {
          propose('app', GStruct('trust', [GAtom(me), GAtom(d)]), 'trust $d');
        }
      }
    }
  }

  /// Whether the person's acts are taken for them as above (on a phone; a test of the acts themselves sets it off).
  bool autopilot = true;

  void tick() {
    if (_form == null) return;
    // App installed at the first start.
    if (!host.apps.containsKey('app')) {
      if (!_installAsked) {
        _installAsked = true;
        _request(const GStruct('install_carried', [GAtom('app')]));
      }
    }
    final atoms = appAtoms ?? const <GTerm>[];
    // installed(P, D): the mini-app P names, installed by home.
    final participants = <(String, String)>{};
    var open = false;
    for (final a in atoms) {
      if (a is GAtom && a.name == 'open_place') open = true;
      if (a is! GStruct) continue;
      if (a.functor == 'installed' && a.args.length == 2) {
        final app = carriedOf(a.args[0]);
        if (app != null && !host.apps.containsKey(app) && _installing.add(app)) {
          _request(GStruct('install_carried', [GAtom(app)]));
        }
      }
      if (a.functor == 'participant' && a.args.length == 3) {
        final app = carriedOf(a.args[0]);
        if (app != null) participants.add((app, _key(a.args[2])));
      }
    }
    // While the place is open in App, each person the system finds nearby is connected with at the system's
    // level (its befriend on the System screen), so that App reaches them and shows them under People.
    if (open) {
      for (final c in _cards('nearby')) {
        if (_connecting.add(formatTerm(c.view))) _answer(c, 'befriend');
      }
    }
    if (open != _placeOpen) {
      _placeOpen = open;
      _request(GAtom(open ? 'open_place' : 'close_place'));
    }
    // Friends in App, and the mini-apps installed through App: those friends reach each other in them.
    final friends = <String>{
      for (final a in atoms)
        if (a is GStruct && a.functor == 'friend' && a.args.length == 1) _key(a.args.single)
    };
    final viaApp = <String>{
      for (final a in atoms)
        if (a is GStruct && a.functor == 'installed' && a.args.length == 2 && carriedOf(a.args[0]) != null)
          carriedOf(a.args[0])!
    };
    for (final app in viaApp) {
      for (final f in friends) {
        participants.add((app, f));
      }
    }
    if (autopilot) _autopilot(atoms, friends);
    final now = DateTime.now();
    for (final p in participants) {
      _participantSince.putIfAbsent('${p.$1} ${p.$2}', () => now);
    }
    // Cards inviting a friend: to App always; to another mini-app installed through App, a friend in App,
    // a moment after, so that the friend's phone has installed it.
    for (final c in _cards('invitation')) {
      final v = formatTerm(c.view);
      if (v.contains("'app'") || RegExp(r'[(,\s]app[),\s]').hasMatch(v)) {
        _answer(c, 'invite');
        continue;
      }
      for (final p in participants) {
        final since = _participantSince['${p.$1} ${p.$2}']!;
        if (v.contains(p.$1) && v.contains(p.$2) && now.difference(since) > const Duration(seconds: 3)) {
          _answer(c, 'invite');
          break;
        }
      }
    }
    // A friend's invitation: to App always; to another mini-app installed through App, from a friend in App.
    for (final c in _cards('invited')) {
      final v = formatTerm(c.view);
      if (RegExp(r'[(,\s]app[),\s]').hasMatch(v) || v.contains("'app'")) {
        _answer(c, 'yes');
        continue;
      }
      for (final p in participants) {
        if (v.contains(p.$1) && v.contains(p.$2)) {
          _answer(c, 'yes');
          break;
        }
      }
    }
  }
}

/// App's atoms of a host, for tests and tools.
class AppHomeAtoms {
  static List<GTerm> of(SuperAppHost host) => AppHome.atomsOfView(host.apps['app']?.bridge.construct(0)?.view) ?? const [];
}
