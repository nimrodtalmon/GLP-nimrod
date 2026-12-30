/// A mini-app's screen drawn by the standard UI package (packages/examples/standard-ui/src/app.rs), in the look of
/// the Grassroots App's own screens: the host reads the screen off the app's UI description ([AppScreenModel], built
/// by the described screen, described.dart) and the package draws it.  A tap on what the screen offers calls what it
/// does; a value the UI style draws by its own UI package (a chess board) is a slot, its widget placed where the
/// package leaves room for it, and scrolled with the page.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:glp_packages/glp_packages.dart';

import 'display_list.dart';

/// The package that draws a mini-app's screens, and the person's colours, the UI style's lines it is given.
class AppDrawer {
  final UiHost ui;
  final String style;
  const AppDrawer(this.ui, this.style);
}

/// A screen as the package reads it, and what each of its picks does.
class AppScreenModel {
  final Map<String, Object?> value = {'kind': 'app', 'open': true};
  final List<Map<String, Object?>> blocks = [];
  final List<Map<String, Object?>> primary = [];
  final List<Map<String, Object?>> notes = [];
  final Map<String, VoidCallback> does = {};

  /// The values drawn by their own UI packages, in the order of the screen's pictures.
  final List<Widget> slots = [];

  /// The name of a pick that calls [go].
  String pick(VoidCallback go) {
    final k = 'd${does.length}';
    does[k] = go;
    return k;
  }

  String json() => jsonEncode({...value, 'blocks': blocks, 'primary': primary, 'notes': notes});
}

class AppScreenView extends StatefulWidget {
  final AppDrawer drawer;
  final AppScreenModel model;
  const AppScreenView({super.key, required this.drawer, required this.model});

  @override
  State<AppScreenView> createState() => _AppScreenViewState();
}

class _AppScreenViewState extends State<AppScreenView> {
  int _scroll = 0;
  int _most = 0;
  String? _title;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.titleMedium ?? DefaultTextStyle.of(context).style;
    final m = widget.model;
    // A new screen starts at its top.
    final title = '${m.value['title']}|${m.value['sub']}';
    if (title != _title) {
      _title = title;
      _scroll = 0;
    }
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth.floor(), h = box.maxHeight.floor();
      final value = m.json();
      List<DrawOp> ops;
      try {
        ops = widget.drawer.ui.draw(value, '', w, h, style: widget.drawer.style);
      } on Exception catch (e) {
        // A screen the package cannot draw is blank: said in the log, for whoever looks.
        debugPrint('[ui] not drawn: $e');
        ops = const [];
      }
      final sc = scrollOf(ops);
      _most = sc?.most ?? 0;
      if (_scroll > _most) _scroll = _most;
      final slots = ops.whereType<SlotOp>().where((s) => s.index < m.slots.length).toList();
      void tap(Offset p) {
        final TapResult r;
        try {
          r = widget.drawer.ui.tap(value, '', w, h, p.dx.floor(), p.dy.floor(), style: widget.drawer.style, scroll: _scroll);
        } on Exception {
          return;
        }
        if (r case TapPick(:final value)) m.does[value]?.call();
      }

      // A slot inside the region that scrolls is placed in its window, moved by the offset.
      Widget placed(SlotOp s, {int dy = 0}) => Positioned(
          key: ValueKey('app:slot:${s.index}'),
          left: s.x.toDouble(),
          top: (s.y + dy).toDouble(),
          width: s.w.toDouble(),
          height: s.h.toDouble(),
          child: m.slots[s.index]);
      final inRegion = sc == null ? const <SlotOp>[] : [for (final s in slots) if (s.y >= sc.from) s];
      final outside = [for (final s in slots) if (!inRegion.contains(s)) s];
      return Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            key: const ValueKey('app:screen'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => tap(d.localPosition),
            onVerticalDragUpdate: _most == 0 ? null : (d) => setState(() => _scroll = (_scroll - d.delta.dy.round()).clamp(0, _most)),
            child: CustomPaint(painter: DisplayListPainter(ops, text, scroll: _scroll, onTap: tap)),
          ),
        ),
        if (sc != null && inRegion.isNotEmpty)
          Positioned(
            left: sc.x.toDouble(),
            top: sc.y.toDouble(),
            width: sc.w.toDouble(),
            height: sc.h.toDouble(),
            child: ClipRect(
              child: GestureDetector(
                onVerticalDragUpdate:
                    _most == 0 ? null : (d) => setState(() => _scroll = (_scroll - d.delta.dy.round()).clamp(0, _most)),
                child: Stack(clipBehavior: Clip.hardEdge, children: [
                  for (final s in inRegion) placed(s, dy: -sc.from - _scroll),
                ]),
              ),
            ),
          ),
        for (final s in outside) placed(s),
      ]);
    });
  }
}
