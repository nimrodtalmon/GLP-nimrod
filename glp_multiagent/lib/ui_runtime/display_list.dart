/// A display list a UI package gives (GPM, the tech report "GLP Package Manager"): shapes and text, painted on a
/// canvas, the text in the screen's own font at the size and color the package gives.  Shared by the value a UI
/// style draws by a UI package (picture_box.dart) and the Grassroots App's own screens (grassroots_shell.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:glp_packages/glp_packages.dart';

Color _color(String hex) => Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

class DisplayListPainter extends CustomPainter {
  final List<DrawOp> ops;

  /// The screen's text style, which text is drawn in, at the size and color the package gives.
  final TextStyle textStyle;

  /// The offset of the region that scrolls, where there is one ([ScrollOp]).
  final int scroll;

  /// A tap at a place of the canvas, where the canvas takes taps: each text and button drawn is then a node of the
  /// semantics tree, labelled by its words and tapped at its centre, so that a screen reader reads the screen and
  /// acts on it, as a finger does.
  final void Function(Offset at)? onTap;
  DisplayListPainter(this.ops, this.textStyle, {this.scroll = 0, this.onTap});

  @override
  void paint(Canvas canvas, Size size) {
    for (final o in ops) {
      switch (o) {
        case ScrollOp(:final x, :final y, :final w, :final h, :final from):
          canvas.save();
          canvas.clipRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()));
          canvas.translate(0, (y - from - scroll.clamp(0, o.most)).toDouble());
        case EndOp():
          canvas.restore();
        case RectOp(:final x, :final y, :final w, :final h, :final r, :final fill):
          final rect = Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble());
          final paint = Paint()..color = _color(fill);
          if (r > 0) {
            canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(r.toDouble())), paint);
          } else {
            canvas.drawRect(rect, paint);
          }
        case CircleOp(:final x, :final y, :final r, :final fill):
          canvas.drawCircle(Offset(x.toDouble(), y.toDouble()), r.toDouble(), Paint()..color = _color(fill));
        case LineOp(:final x1, :final y1, :final x2, :final y2, :final stroke, :final width):
          canvas.drawLine(Offset(x1.toDouble(), y1.toDouble()), Offset(x2.toDouble(), y2.toDouble()),
              Paint()
                ..color = _color(stroke)
                ..strokeWidth = width.toDouble());
        case TextOp(:final x, :final y, :final size, :final fill, :final text, :final left, :final bold):
          final tp = TextPainter(
              text: TextSpan(
                  text: text,
                  style: textStyle.copyWith(
                      fontSize: size.toDouble(),
                      height: 1,
                      color: _color(fill),
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                      fontFamilyFallback: const ['ChessGlyphs'])),
              textDirection: TextDirection.ltr)
            ..layout();
          tp.paint(canvas, Offset(left ? x.toDouble() : x - tp.width / 2, y - tp.height / 2));
        case ButtonOp() || SlotOp():
          break;
      }
    }
  }

  @override
  bool shouldRepaint(DisplayListPainter old) => old.ops != ops || old.scroll != scroll;

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
        final nodes = <CustomPainterSemantics>[];
        var dy = 0.0;
        Rect? window;
        void add(String label, Rect rect, {bool button = false}) {
          final r = rect.shift(Offset(0, dy));
          if (label.trim().isEmpty || (window != null && !window.overlaps(r))) return;
          final at = r.center;
          nodes.add(CustomPainterSemantics(
            key: ValueKey('${nodes.length}:$label'),
            rect: window == null ? r : r.intersect(window),
            properties: SemanticsProperties(
                label: label, textDirection: TextDirection.ltr, button: button, onTap: onTap == null ? null : () => onTap!(at)),
          ));
        }

        for (final o in ops) {
          switch (o) {
            case ScrollOp(:final x, :final y, :final w, :final h, :final from):
              window = Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble());
              dy = (y - from - scroll.clamp(0, o.most)).toDouble();
            case EndOp():
              window = null;
              dy = 0;
            case TextOp(:final x, :final y, :final size, :final text, :final left):
              final w = text.length * size * 0.55, h = size.toDouble() * 1.2;
              add(text, Rect.fromLTWH(left ? x.toDouble() : x - w / 2, y - h / 2, w, h));
            case ButtonOp(:final x, :final y, :final w, :final h, :final label):
              add(label, Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble()), button: true);
            default:
              break;
          }
        }
        return nodes;
      };

  @override
  bool shouldRebuildSemantics(DisplayListPainter oldDelegate) => shouldRepaint(oldDelegate);
}
