/// Home as the App contract's own app (fork prototype for EShapiro2/GLP#189).
///
/// The super-app's home is App, the Grassroots App's contract, run as the person's first mini-app
/// (programs/apps/app) and drawn from its UI structure (programs/gce/ui/App.ui).  What the operating system does
/// for App, and the person's standing answers, are decided in GLP, programs/gce/app/os.glp: here home's screen and
/// the mini-apps' screens are read into the terms it takes, and the acts it gives are carried out, each once, and
/// again only where its effect has not come.
library;

import 'dart:async';
import 'dart:io';

import 'package:glp_runtime/runtime/terms.dart' as rt;
import 'package:glp_runtime/wire/artefact.dart' show Artefact;

import 'superapp_host.dart';
import 'ui_runtime/glp_program.dart';
import 'ui_runtime/bridge.dart';
import 'ui_runtime/runtime.dart';
import 'ui_runtime/term.dart';

/// A mini-app the phone carries, as os.glp's carries/1 has it: the name home installs it under, its title (its
/// contract's name, by which App's programs name it), and its artefact beside the super-app's program.
typedef Carry = ({String name, String title, String artefact});

/// The mini-apps the phone carries, read from os.glp (carries/1); empty where it does not load.
class Carried {
  final List<Carry> all;
  const Carried(this.all);
  static const none = Carried([]);

  static Carried read(String rootSelfGlp) {
    final os = GlpProgram.load('${File(rootSelfGlp).parent.path}/gce/app/os.glp', rootSelfGlp);
    if (os == null) return none;
    return Carried([
      for (final t in GlpProgram.list(os.run('carries(C)', 'C')))
        if (t is rt.StructTerm && t.functor == 'carry' && t.args.length == 3)
          (name: GlpProgram.text(t.args[0]), title: GlpProgram.text(t.args[1]), artefact: GlpProgram.text(t.args[2]))
    ]);
  }

  /// The name of the mini-app titled [title]; null where the phone carries none.
  String? nameOf(String title) => all.where((c) => c.title == title).firstOrNull?.name;

  /// The title of the mini-app named [name]; the name itself where the phone carries none.
  String titleOf(String name) => all.where((c) => c.name == name).firstOrNull?.title ?? name;
}

class AppHome {
  final SuperAppHost host;
  Timer? _timer;
  final Set<String> _installing = {};
  bool _placeOpen = false;
  final Map<String, DateTime> _proposed = {};
  final Set<String> _answered = {};
  final Set<String> _activated = {};

  /// Told whenever the policy acted, for a log.
  void Function(String what)? onAct;

  /// The mini-apps the phone carries (os.glp).
  final Carried carried;

  AppHome(this.host, {Carried? carried}) : carried = carried ?? Carried.read(host.rootSelfGlpPath);

  /// The compiler keys home was told to trust, each once.
  final Set<String> _trusted = {};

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
  String? carriedOf(GTerm prog) {
    if (prog is GStruct) {
      if (prog.functor == 'utterance' && prog.args.length == 1) {
        final t = prog.args.single;
        final title = t is GString ? t.value : t is GAtom ? t.name : null;
        return title == null ? null : carried.nameOf(title);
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

  /// Whether the person's standing answers are given (on a phone; a test of the acts themselves sets it off).
  bool autopilot = true;

  /// The operating system's program, os.glp; loaded at the first tick.
  GlpProgram? _os;
  bool _osTried = false;
  String _lastObs = '';
  DateTime _lastRun = DateTime(2000);
  List<rt.Term> _acts = const [];
  final Map<String, DateTime> _cardSeen = {};

  static String _q(String s) => GlpProgram.quoted(s);
  static String _flag(bool b) => b ? 'yes' : 'no';
  static String _keys(Iterable<String> ks) => '[${ks.map(_q).join(', ')}]';

  /// A key of 64 hex digits named in [text], other than [me]; '' where none.
  static String _keyIn(String text, String me) =>
      RegExp(r'[0-9a-f]{64}').allMatches(text).map((m) => m[0]!).where((k) => k != me).firstOrNull ?? '';

  /// The carried mini-app a card's view names; 'none' where none.
  String _appIn(String text) {
    for (final a in carried.all.map((c) => c.name)) {
      if (RegExp('[(,\\s\']$a[)\',\\s]').hasMatch(text)) return a;
    }
    return 'none';
  }

  /// What App's state says, as os.glp takes it.
  String _appSeen() {
    final atoms = appAtoms;
    if (atoms == null) return 'no_app';
    String? title(GTerm prog) {
      if (prog is GStruct && prog.functor == 'utterance' && prog.args.length == 1) {
        final t = prog.args.single;
        return t is GString ? t.value : t is GAtom ? t.name : null;
      }
      if (prog is GStruct) {
        for (final a in prog.args) {
          final t = title(a);
          if (t != null) return t;
        }
      }
      return null;
    }

    final friends = <String>[], installed = <String>[], offers = <String>[], trusted = <String>[], withs = <String>[];
    for (final a in atoms) {
      if (a is! GStruct) continue;
      if (a.functor == 'friend' && a.args.length == 1) friends.add(_key(a.args.single));
      if (a.functor == 'trusts_developer' && a.args.length == 1) trusted.add(_key(a.args.single));
      if (a.functor == 'installed' && a.args.length == 2) {
        final c = carriedOf(a.args[0]);
        if (c != null) installed.add(c);
      }
      if (a.functor == 'program' && a.args.length == 2) {
        final t = title(a.args[0]);
        if (t != null) offers.add('offer(${_q(t)}, ${_q(_key(a.args[1]))})');
      }
      if (a.functor == 'participant' && a.args.length == 3) {
        final c = carriedOf(a.args[0]);
        if (c != null) withs.add('with(${_q(c)}, ${_q(_key(a.args[2]))})');
      }
    }
    return 'app(${_flag(holds(atoms, 'identity'))}, ${_flag(holds(atoms, 'open_place'))}, ${_keys(friends)}, '
        '${_keys(installed)}, [${offers.join(', ')}], ${_keys(trusted)}, [${withs.join(', ')}])';
  }

  /// The mini-apps on the phone, as os.glp takes them; each opened once, so that its agent runs.
  String _minis() {
    final out = <String>[];
    for (final app in host.apps.keys.toList()..sort()) {
      final r = host.apps[app]!;
      if (r.bridge.constructs.isEmpty && _activated.add(app)) host.activate(app);
      final st = atomsOfView(r.bridge.construct(0)?.view);
      if (st == null) continue;
      final knows = [for (final a in st) if (a is GStruct && a.functor == 'knows' && a.args.length == 1) _key(a.args.single)];
      final friends = [for (final a in st) if (a is GStruct && a.functor == 'friend' && a.args.length == 1) _key(a.args.single)];
      final qs = <String>[];
      for (final c in r.bridge.constructs) {
        if (c.id == 0 || formatTerm(c.widget).contains('social_menu') || questionIn(c.view) == null) continue;
        final v = formatTerm(c.view);
        final kind = v.contains('acquaint') ? 'acquaint' : v.contains('befriend') ? 'befriend' : 'other';
        qs.add('q(${c.id}, $kind, ${_q(_keyIn(v, me))})');
      }
      out.add('mini(${_q(app)}, ${_flag(holds(st, 'identity'))}, ${_keys(knows)}, ${_keys(friends)}, [${qs.join(', ')}])');
    }
    return '[${out.join(', ')}]';
  }

  /// Home's cards, as os.glp takes them.
  String _cardsSeen() => '[${[
        for (final kind in ['invitation', 'invited', 'nearby'])
          for (final c in _cards(kind))
            'card(${c.id}, $kind, ${_q(_appIn(formatTerm(c.view)))}, ${_q(_keyIn(formatTerm(c.view), me))})'
      ].join(', ')}]';

  static GTerm _g(rt.Term t) {
    if (t is rt.StructTerm) return GStruct(t.functor, [for (final a in t.args) _g(a)]);
    if (t is rt.ConstTerm) {
      final v = t.value;
      if (v is int) return GInt(v);
      return GAtom('$v');
    }
    return GAtom('$t');
  }

  /// The compiler's key the certificate of the artefact [file] beside the super-app's program carries.
  String? _compilerKey(String file) {
    try {
      final f = File('${host.program}/$file');
      return Artefact.certifiedFromBytes(f.readAsBytesSync())?.certificate.compilerKey?.hex;
    } catch (_) {
      return null;
    }
  }

  void tick() {
    if (_form == null) return;
    if (!_osTried) {
      _osTried = true;
      final programs = File(host.rootSelfGlpPath).parent.path;
      _os = GlpProgram.load('$programs/gce/app/os.glp', host.rootSelfGlpPath);
      if (_os == null) onAct?.call('ERROR os.glp did not load');
    }
    final os = _os;
    if (os == null) return;
    final obs = 'decide(${_q(me)}, ${_keys(host.apps.keys)}, ${_appSeen()}, ${_flag(_placeOpen)}, ${_minis()}, '
        '${_cardsSeen()}, ${_flag(autopilot)}, Acts)';
    final now = DateTime.now();
    if (obs != _lastObs || now.difference(_lastRun) > const Duration(seconds: 3)) {
      _lastObs = obs;
      _lastRun = now;
      _acts = GlpProgram.list(os.run(obs, 'Acts'));
    }
    for (final t in _acts) {
      final a = _g(t);
      if (a is! GStruct) continue;
      switch (a.functor) {
        case 'install':
          // Home's two requests (home.vglp, trust and install): the compiler's key the artefact's certificate
          // carries trusted, then the artefact installed under its name (GSG Programs:4).
          final n = _key(a.args[0]), file = _key(a.args[1]);
          if (_installing.contains(n)) break;
          final key = _compilerKey(file);
          if (key == null) {
            onAct?.call('ERROR $file carries no certified compiler key');
            _installing.add(n);
            break;
          }
          if (_trusted.add(key)) _request(GStruct('trust', [GAtom(key)]));
          _installing.add(n);
          _request(GStruct('install', [GAtom(n), GString(file)]));
        case 'place':
          final open = _key(a.args[0]) == 'open';
          if (open != _placeOpen) {
            _placeOpen = open;
            _request(GAtom(open ? 'open_place' : 'close_place'));
          }
        case 'answer':
          final id = (a.args[0] as GInt).value, ans = _key(a.args[1]);
          final c = host.ui.bridge.constructs.where((x) => x.id == id).firstOrNull;
          final q = c == null ? null : questionIn(c.view);
          if (c == null || q == null) break;
          final k = '$id ${formatTerm(c.view)}';
          // An invitation to a mini-app is answered a moment after it is seen, so that the friend's phone has it.
          final seen = _cardSeen.putIfAbsent(k, () => now);
          if (ans == 'invite' && _appIn(formatTerm(c.view)) != 'app' && now.difference(seen) < const Duration(seconds: 3)) break;
          if (_answered.add(k)) _answer(c, ans);
        case 'propose':
          final app = _key(a.args[0]), p = a.args[1];
          propose(app, p, '$app ${formatTerm(p)}');
        case 'yes':
          final app = _key(a.args[0]), id = (a.args[1] as GInt).value;
          final r = host.apps[app];
          final c = r?.bridge.constructs.where((x) => x.id == id).firstOrNull;
          final q = c == null ? null : questionIn(c.view);
          if (r == null || c == null || q == null) break;
          if (_answered.add('$app $id ${formatTerm(q)}')) {
            r.bridge.grant(c.id, q, const GAtom('yes'));
            onAct?.call('yes in $app to a friend');
          }
      }
    }
  }
}

/// App's atoms of a host, for tests and tools.
class AppHomeAtoms {
  static List<GTerm> of(SuperAppHost host) => AppHome.atomsOfView(host.apps['app']?.bridge.construct(0)?.view) ?? const [];
}
