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

/// The person's world, the value the standard UI package draws the shell from.
String shellWorld(String me, UiRuntime home, List<ShellApp> apps,
    {String Function(String key)? nameOf, List<String> about = const []}) {
  String name(String k) => nameOf?.call(k) ?? (k.length > 12 ? '${k.substring(0, 8)}…' : k);
  return jsonEncode({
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
    'home': {'waiting': waitingOn(home)},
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

  void _tap(String world, int w, int h, Offset p) {
    final TapResult r;
    try {
      r = widget.standard.tap(world, _at, w, h, p.dx.floor(), p.dy.floor(), style: widget.style);
    } on Exception {
      return;
    }
    switch (r) {
      case TapSelect(:final selection):
        setState(() => _at = selection.isEmpty ? 'home' : selection);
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
            child: CustomPaint(painter: DisplayListPainter(ops, text)),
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
