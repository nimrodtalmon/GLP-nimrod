/// A value drawn by its UI package (pictures.dart): what the package draws for it on a canvas the width of the box,
/// and, where the person may give a value by tapping it, her taps handed to the package until they give one.
library;

import 'package:flutter/material.dart';
import 'package:glp_packages/glp_packages.dart';

class PictureBox extends StatefulWidget {
  final UiHost program;

  /// The value drawn; null where there is none.
  final String? value;

  /// Told the value the taps give; null, and the picture takes no tap.
  final void Function(String value)? onPicked;
  final String keyName;
  const PictureBox({super.key, required this.program, required this.value, this.onPicked, required this.keyName});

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
    final k = '${widget.value}|$_selection|$w';
    if (_drawnFor != k) {
      _drawnFor = k;
      try {
        _ops = widget.program.draw(widget.value ?? '', _selection, w, heightFor(w));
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
      r = widget.program.tap(v, _selection, w, heightFor(w), at.dx.floor(), at.dy.floor());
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
            child: CustomPaint(painter: _Ops(ops, Theme.of(context).textTheme.titleMedium ?? DefaultTextStyle.of(context).style))),
      );
    });
  }
}

Color _color(String hex) => Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

class _Ops extends CustomPainter {
  final List<DrawOp> ops;

  /// The screen's text style, which text is drawn in, at the size and color the package gives.
  final TextStyle textStyle;
  _Ops(this.ops, this.textStyle);

  @override
  void paint(Canvas canvas, Size size) {
    for (final o in ops) {
      switch (o) {
        case RectOp(:final x, :final y, :final w, :final h, :final fill):
          canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()), Paint()..color = _color(fill));
        case CircleOp(:final x, :final y, :final r, :final fill):
          canvas.drawCircle(Offset(x.toDouble(), y.toDouble()), r.toDouble(), Paint()..color = _color(fill));
        case LineOp(:final x1, :final y1, :final x2, :final y2, :final stroke, :final width):
          canvas.drawLine(Offset(x1.toDouble(), y1.toDouble()), Offset(x2.toDouble(), y2.toDouble()),
              Paint()
                ..color = _color(stroke)
                ..strokeWidth = width.toDouble());
        case TextOp(:final x, :final y, :final size, :final fill, :final text):
          final tp = TextPainter(
              text: TextSpan(
                  text: text,
                  style: textStyle.copyWith(
                      fontSize: size.toDouble(), height: 1, color: _color(fill), fontFamilyFallback: const ['ChessGlyphs'])),
              textDirection: TextDirection.ltr)
            ..layout();
          tp.paint(canvas, Offset(x - tp.width / 2, y - tp.height / 2));
        case ButtonOp() || SlotOp():
          break;
      }
    }
  }

  @override
  bool shouldRepaint(_Ops old) => old.ops != ops;
}
