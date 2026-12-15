/// A value drawn by its UI package (pictures.dart): what the package draws for it on a canvas the width of the box,
/// and, where the person may give a value by tapping it, her taps handed to the package until they give one.
library;

import 'package:flutter/material.dart';
import 'package:glp_packages/glp_packages.dart';

import 'display_list.dart';

class PictureBox extends StatefulWidget {
  final UiHost program;

  /// The value drawn; null where there is none.
  final String? value;

  /// Told the value the taps give; null, and the picture takes no tap.
  final void Function(String value)? onPicked;
  final String keyName;

  /// The UI style's lines the package is given, the screen's colours among them.
  final String style;
  const PictureBox({super.key, required this.program, required this.value, this.onPicked, required this.keyName, this.style = ''});

  @override
  State<PictureBox> createState() => _PictureBoxState();
}

class _PictureBoxState extends State<PictureBox> {
  String _selection = '';
  String? _drawnFor;
  List<DrawOp> _ops = const [];

  /// The canvas: as wide as the box, and as high as a square and a line above it; the box is as high as what is
  /// drawn.
  static int heightFor(int w) => w + 32;

  List<DrawOp> _draw(int w) {
    final k = '${widget.value}|$_selection|$w|${widget.style}';
    if (_drawnFor != k) {
      _drawnFor = k;
      try {
        _ops = widget.program.draw(widget.value ?? '', _selection, w, heightFor(w), style: widget.style);
      } on Exception {
        _ops = const [];
      }
    }
    return _ops;
  }

  @override
  void didUpdateWidget(PictureBox old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _selection = '';
  }

  void _tap(int w, Offset at) {
    final v = widget.value, done = widget.onPicked;
    if (v == null || done == null) return;
    final TapResult r;
    try {
      r = widget.program.tap(v, _selection, w, heightFor(w), at.dx.floor(), at.dy.floor(), style: widget.style);
    } on Exception {
      return;
    }
    switch (r) {
      case TapPick(:final value):
        setState(() => _selection = '');
        done(value);
      case TapSelect(:final selection):
        setState(() => _selection = selection);
      case TapNothing() || TapSlot():
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth.isFinite ? box.maxWidth.floor() : 360;
      final ops = _draw(w);
      if (ops.isEmpty) return const SizedBox.shrink();
      var h = 0;
      for (final o in ops) {
        final bottom = switch (o) {
          RectOp(:final y, h: final oh) => y + oh,
          CircleOp(:final y, :final r) => y + r,
          TextOp(:final y, :final size) => y + size ~/ 2,
          LineOp(:final y1, :final y2) => y1 > y2 ? y1 : y2,
          ButtonOp(:final y, h: final oh) => y + oh,
          SlotOp(:final y, h: final oh) => y + oh,
          ScrollOp(:final y, h: final oh) => y + oh,
          EndOp() => 0,
        };
        if (bottom > h) h = bottom;
      }
      return GestureDetector(
        key: ValueKey('ui:pic:${widget.keyName}'),
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _tap(w, d.localPosition),
        child: SizedBox(
            width: w.toDouble(),
            height: h.toDouble(),
            child: CustomPaint(painter: DisplayListPainter(ops, Theme.of(context).textTheme.titleMedium ?? DefaultTextStyle.of(context).style))),
      );
    });
  }
}
