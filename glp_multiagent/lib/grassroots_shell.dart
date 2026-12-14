/// The Grassroots App's own screens, drawn by the standard UI package (GPM, the tech report "GLP Package
/// Manager"; programs/gce/ui/design/README.md): Home, People, Contracts and Activities, a person's page, a
/// contract's page, and an activity's page, which is the contract's own UI.  The package draws everything but
/// the activity's page, which it leaves as a slot for the mini-app's screen, and the super-app's own questions
/// (adding someone, the store), a slot for home's screen.  Nothing here is drawn for one contract: the host
/// gives the package the person's world, read from the super-app's program --- the persons it told her she is
/// connected to, the mini-apps installed, and the questions each waits on her to answer --- and the package's
/// taps move her between its pages.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:glp_packages/glp_packages.dart';

import 'ui_runtime/bridge.dart' show questionAt;
import 'ui_runtime/display_list.dart';
import 'ui_runtime/runtime.dart';
import 'ui_runtime/term.dart';

/// One installed mini-app as the shell lists it: its name, the title the person reads, its icon, and its screen.
typedef ShellApp = ({String name, String title, String icon, UiRuntime screen});

/// The questions of a screen that wait for the person's answer: those open on it that ask her to approve.
int waitingOn(UiRuntime screen) =>
    [for (final c in screen.bridge.constructs) if (c.id != 0 && ctorArgs(c.view).$1 == 'approval') c].length;

/// The persons the super-app's program told the person she is connected to, `connected(K)` on its thread.
List<String> connectedOf(UiRuntime home) {
  final v = home.bridge.construct(0)?.view;
  final out = <String>[];
  if (v is GList) {
    for (final m in v.items) {
      final args = ctorArgs(m).$2;
      if (args.length < 3) continue;
      final (f, xs) = ctorArgs(args[2]);
      if (f == 'connected' && xs.length == 1) {
        final k = displayText(xs.single);
        if (!out.contains(k)) out.add(k);
      }
    }
  }
  return out;
}

/// Ask the super-app's program [request], as the person would on its request form: the one question open on
/// [home] that takes a stream of requests (home.vglp, Request), granted the request as its next element.
/// False where no such question is open.
bool requestOf(UiRuntime home, GTerm request) {
  for (final c in home.bridge.constructs) {
    final p = questionAt(c.view);
    if (p != null && ctorArgs(c.widget).$1 == 'input_box') {
      home.bridge.grant(c.id, p, request);
      return true;
    }
  }
  return false;
}

/// The value a pick of the standard UI package names, as a request to the super-app's program:
/// `invite:<app>:<person>`, invite(App, Friend).  Null for any other.
GTerm? requestOfPick(String pick) {
  final parts = pick.split(':');
  if (parts.length == 3 && parts[0] == 'invite') return GStruct('invite', [GString(parts[1]), GAtom(parts[2])]);
  return null;
}

/// The position of the question a view marks, anywhere inside it.
GList? questionIn(GTerm v) {
  final p = questionAt(v);
  if (p != null) return p;
  final kids = v is GStruct ? v.args : (v is GList ? v.items : const <GTerm>[]);
  for (final a in kids) {
    final q = questionIn(a);
    if (q != null) return q;
  }
  return null;
}

/// The person's answer [value] to the question open on [home] as construct [id] (home.vglp: yes or no on a
/// friend's request and on an approval, befriend on a person nearby, introduce on two friends).  False where
/// no such question is open.
bool answerOf(UiRuntime home, int id, String value) {
  final c = home.bridge.construct(id);
  final q = c == null ? null : questionIn(c.view);
  if (c == null || q == null) return false;
  home.bridge.grant(id, q, GAtom(value));
  return true;
}

/// What home asks of the person, from the questions open on it (home.vglp): `asks`, a friend's request and
/// the approvals, each with its words and its answers; `nearby`, the persons nearby whom she may befriend;
/// `introduce`, the two friends she may introduce; and `link`, the last invitation link made, as an address
/// (GNA, Section 6).
Map<String, Object> homeAsks(UiRuntime home, String Function(String key) name, {String? linkHost}) {
  String key(GTerm t) => displayText(t);
  final asks = <Map<String, Object>>[], nearby = <Map<String, Object>>[], introduce = <Map<String, Object>>[];
  for (final c in home.bridge.constructs) {
    if (c.id == 0 || questionIn(c.view) == null) continue;
    final (f, xs) = ctorArgs(c.view);
    if (f == 'from' && xs.isNotEmpty) {
      final k = key(xs[0]);
      asks.add({'cid': '${c.id}', 'who': k, 'name': name(k), 'text': '${name(k)} wants to be your friend.', 'answers': ['yes', 'no']});
    } else if (f == 'approval' && xs.length >= 2 && xs[1] is GList) {
      var who = '';
      final words = StringBuffer();
      for (final w in (xs[1] as GList).items) {
        final (g, ys) = ctorArgs(w);
        if (g == 'person' && ys.length == 1) {
          final k = key(ys.single);
          if (who.isEmpty) who = k;
          words.write(name(k));
        } else if (g == 'text' && ys.length == 1) {
          words.write(displayText(ys.single));
        }
      }
      asks.add({'cid': '${c.id}', 'who': who, 'name': name(who), 'text': words.toString().trim(), 'answers': ['yes', 'no']});
    } else if (f == 'nearby' && xs.isNotEmpty) {
      final k = key(xs[0]);
      nearby.add({'cid': '${c.id}', 'id': k, 'name': name(k)});
    } else if (f == 'introduction' && xs.length >= 2) {
      final a = key(xs[0]), b = key(xs[1]);
      introduce.add({'cid': '${c.id}', 'a': a, 'name': name(a), 'text': '${name(a)} and ${name(b)}'});
    }
  }
  var link = '';
  final notes = <String>[];
  final v = home.bridge.construct(0)?.view;
  if (v is GList) {
    for (final m in v.items) {
      final args = ctorArgs(m).$2;
      if (args.length < 3) continue;
      final (f, xs) = ctorArgs(args[2]);
      if (f == 'invitation' && xs.length == 1) {
        final t = displayText(xs.single);
        link = linkHost == null ? t : '$linkHost${Uri.encodeComponent(t)}';
      }
      // What the agent told her that is not a question (home.vglp; self.glp, AgentContent), in words.
      final note = switch ((f, xs.length)) {
        ('verify', 1) => 'The directory sent a mail to ${displayText(xs.single)}: open it to be listed.',
        ('listed', 1) => 'You are listed in the directory as ${displayText(xs.single)}.',
        ('rejected', _) => 'A request of yours was refused.',
        ('not_a_friend', 1) => '${name(key(xs.single))} is not your friend, so nothing was sent.',
        ('unfriended', 1) => '${name(key(xs.single))} ended the friendship.',
        ('known', 1) => 'You and ${name(key(xs.single))} now know each other.',
        _ => null,
      };
      if (note != null) notes.add(note);
    }
  }
  return {
    'asks': asks,
    'nearby': nearby,
    'introduce': introduce,
    'link': link,
    'notes': notes.length > 5 ? notes.sublist(notes.length - 5) : notes,
  };
}

/// What the person set on this phone alone, which no one else sees and the agent does not read: the name she
/// sees for herself, the names she gave the persons she knows, and the theme, a UI package that draws the
/// app's screens.  Kept in a file of the app's own directory.
class ShellSettings {
  final File file;
  String me = 'Me';
  String theme = 'standard-ui';
  final Map<String, String> names = {};
  ShellSettings(this.file) {
    try {
      final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      me = j['me'] as String? ?? me;
      theme = j['theme'] as String? ?? theme;
      names.addAll((j['names'] as Map<String, dynamic>? ?? const {}).cast<String, String>());
    } catch (_) {}
  }
  void save() {
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode({'me': me, 'theme': theme, 'names': names}));
    } catch (_) {}
  }
}

/// The packages of the device's store, as the shell lists them, and its themes: the UI packages that draw the
/// app's screens.
(List<Map<String, Object>>, List<Map<String, Object>>) storeListing(String? storeDir) {
  final pkgs = <Map<String, Object>>[], themes = <Map<String, Object>>[];
  if (storeDir == null) return (pkgs, themes);
  final all = PackageStore(Directory(storeDir)).all()..sort((a, b) => a.manifest.name.compareTo(b.manifest.name));
  for (final p in all) {
    final m = p.manifest;
    final ui = m.kind == PackageKind.ui;
    pkgs.add({
      'name': m.name,
      'version': m.version.toString(),
      'kind': ui ? 'ui' : 'logic',
      'what': ui ? 'draws ${m.draws}' : '${m.functions.length} functions',
      'hash': p.hash,
      'size': '${(p.bytes.length / 1024).ceil()} KB',
    });
    if (ui && m.draws == 'Screen') {
      final stem = m.name.endsWith('-ui') ? m.name.substring(0, m.name.length - 3) : m.name;
      themes.add({'name': m.name, 'title': stem.isEmpty ? m.name : stem[0].toUpperCase() + stem.substring(1)});
    }
  }
  return (pkgs, themes);
}

/// The person's world, the value the standard UI package draws the shell from.
String shellWorld(String me, UiRuntime home, List<ShellApp> apps,
    {String Function(String key)? nameOf,
    List<String> about = const [],
    String key = '',
    String? linkHost,
    List<Map<String, Object>> themes = const [],
    String theme = '',
    List<Map<String, Object>> packages = const [],
    List<Map<String, Object>> catalog = const [],
    String update = ''}) {
  String name(String k) => nameOf?.call(k) ?? (k.length > 12 ? '${k.substring(0, 8)}…' : k);
  final asked = homeAsks(home, name, linkHost: linkHost);
  return jsonEncode({
    'key': key,
    'themes': themes,
    'theme': theme,
    'packages': packages,
    'catalog': catalog,
    'update': update,
    'kind': 'shell',
    'me': me,
    'people': [
      for (final k in connectedOf(home)) {'id': k, 'name': name(k), 'waiting': 0}
    ],
    'contracts': [
      for (final a in apps)
        {
          'id': a.name,
          'name': a.title,
          'icon': a.icon,
          'waiting': waitingOn(a.screen),
          'line': switch (waitingOn(a.screen)) {
            0 => '',
            1 => '1 question waits for you',
            final n => '$n questions wait for you',
          },
        }
    ],
    'home': {...asked, 'waiting': (asked['asks'] as List).length},
    if (about.isNotEmpty) 'about': about,
  });
}

/// The shell: the standard UI package's drawing of [world] at the person's place in it, with [slots], the
/// screens it leaves room for, by their index, built when shown.
class GrassrootsShell extends StatefulWidget {
  final UiHost standard;
  final String Function() world;
  final Widget Function(int index) slot;

  /// Told the slots the person opens, by index: the host begins an activity she opens for the first time.
  final void Function(int index)? onOpen;

  /// Told what the person's taps pick: a request for the super-app's program ([requestOfPick]).
  final void Function(String pick)? onPick;

  /// The UI style's lines, the package's settings.
  final String style;
  const GrassrootsShell(
      {super.key,
      required this.standard,
      required this.world,
      required this.slot,
      this.onOpen,
      this.onPick,
      this.style = ''});

  @override
  State<GrassrootsShell> createState() => _GrassrootsShellState();
}

class _GrassrootsShellState extends State<GrassrootsShell> {
  String _at = 'home';

  /// How far the page is scrolled, where it scrolls; a new page starts at its top.
  int _scroll = 0;
  int _most = 0;

  void _tap(String world, int w, int h, Offset p) {
    final TapResult r;
    try {
      r = widget.standard.tap(world, _at, w, h, p.dx.floor(), p.dy.floor(), style: widget.style, scroll: _scroll);
    } on Exception {
      return;
    }
    switch (r) {
      case TapSelect(:final selection):
        setState(() {
          _at = selection.isEmpty ? 'home' : selection;
          _scroll = 0;
        });
      case TapPick(:final value):
        widget.onPick?.call(value);
      case TapNothing() || TapSlot():
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.titleMedium ?? DefaultTextStyle.of(context).style;
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth.floor(), h = box.maxHeight.floor();
      final world = widget.world();
      List<DrawOp> ops;
      try {
        ops = widget.standard.draw(world, _at, w, h, style: widget.style);
      } on Exception {
        ops = const [];
      }
      _most = scrollOf(ops)?.most ?? 0;
      if (_scroll > _most) _scroll = _most;
      final slots = ops.whereType<SlotOp>().toList();
      for (final s in slots) {
        WidgetsBinding.instance.addPostFrameCallback((_) => widget.onOpen?.call(s.index));
      }
      return Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            key: const ValueKey('shell'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _tap(world, w, h, d.localPosition),
            onVerticalDragUpdate: _most == 0
                ? null
                : (d) => setState(() => _scroll = (_scroll - d.delta.dy.round()).clamp(0, _most)),
            child: CustomPaint(painter: DisplayListPainter(ops, text, scroll: _scroll)),
          ),
        ),
        for (final s in slots)
          Positioned(
            key: ValueKey('shell:slot:${s.index}'),
            left: s.x.toDouble(),
            top: s.y.toDouble(),
            width: s.w.toDouble(),
            height: s.h.toDouble(),
            child: widget.slot(s.index),
          ),
      ]);
    });
  }
}
