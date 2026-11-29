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
/// In the proposal on #189 the same mapping is the operating system's part of App, in GLP; here it is
/// a Dart policy beside the host, so the phone can be tried before the paper says it.
library;

import 'dart:async';

import 'superapp_host.dart';
import 'ui_runtime/bridge.dart';
import 'ui_runtime/runtime.dart';
import 'ui_runtime/term.dart';

/// The mini-apps the phone carries, by the name App's program has (its utterance) and home installs.
const Map<String, String> carriedByTitle = {'Friendship': 'friendship', 'Groups': 'groups', 'Coins': 'coins'};

class AppHome {
  final SuperAppHost host;
  Timer? _timer;
  bool _installAsked = false;
  final Set<String> _installing = {};
  bool _placeOpen = false;
  final Map<String, DateTime> _participantSince = {};
  final Set<String> _connecting = {};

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
