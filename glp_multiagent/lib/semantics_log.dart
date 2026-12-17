/// What is on the screen, by its words, written to the log every two seconds where it changed: a line
/// `[ui N] X Y LABEL` for each labelled semantics node, X and Y the centre of its rectangle in physical pixels, then
/// `[ui N end]`.  Only in the emulator check's build (main.dart, `SEMANTICS=true`), whose drive taps by words
/// (the fork's .github/phone): Android builds the accessibility tree only for a connected accessibility service,
/// which an emulator on a build machine has not.
library;

import 'dart:async';

import 'package:flutter/rendering.dart';

/// The labelled nodes on the screen, `X Y LABEL` each, X and Y in physical pixels.
List<String> semanticsLines() {
  final views = RendererBinding.instance.renderViews;
  final root = views.isEmpty ? null : views.first.owner?.semanticsOwner?.rootSemanticsNode;
  final lines = <String>[];
  if (root == null) return lines;
  void visit(SemanticsNode node, Matrix4 above) {
    final here = node.transform == null ? above : above.multiplied(node.transform!);
    final label = node.label.replaceAll('\n', ' ').trim();
    if (label.isNotEmpty && !node.isInvisible) {
      final r = MatrixUtils.transformRect(here, node.rect);
      lines.add('${r.center.dx.round()} ${r.center.dy.round()} $label');
    }
    node.visitChildren((c) {
      visit(c, here);
      return true;
    });
  }

  visit(root, Matrix4.identity());
  return lines;
}

void startSemanticsLog() {
  var n = 0;
  var last = '';
  Timer.periodic(const Duration(seconds: 2), (_) {
    final lines = semanticsLines();
    if (lines.isEmpty) return;
    final text = lines.join('\n');
    if (text == last) return;
    last = text;
    n++;
    for (final l in lines) {
      debugPrint('[ui $n] $l');
    }
    debugPrint('[ui $n end]');
  });
}
