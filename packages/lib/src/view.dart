/// View packages: personal packages that draw a value of one kind on a
/// canvas and turn a person's taps into a value of that kind.
///
/// A view is a pure function, run in a fresh instance on each call: it is
/// given the value, the selection so far (text it chose itself, empty at the
/// start), and the canvas size; `view_draw` returns a display list, and
/// `view_tap` returns what a tap at (x, y) does: nothing (empty text), a new
/// selection (`sel:` and the selection) or a pick (`pick:` and the value).
/// The host draws display lists with its own widgets; the view never reaches
/// the screen, the network or the GLP program.
library;

import 'dart:convert';

import 'host.dart';
import 'manifest.dart';
import 'package.dart';
import 'profile.dart';
import 'wasm/interpreter.dart';
import 'wasm/module.dart';

class DisplayListError implements Exception {
  final String message;
  DisplayListError(this.message);
  @override
  String toString() => 'DisplayListError: $message';
}

/// One drawing operation, in canvas units (integers), colors as `#rrggbb`.
sealed class DrawOp {
  const DrawOp();
  static DrawOp fromJson(Map<String, Object?> j) {
    int n(String k) {
      final v = j[k];
      if (v is! int) throw DisplayListError('$k is not an integer');
      return v;
    }

    String color(String k) {
      final v = j[k];
      if (v is! String || !RegExp(r'^#[0-9a-f]{6}$').hasMatch(v)) {
        throw DisplayListError('$k is not a color #rrggbb');
      }
      return v;
    }

    switch (j['op']) {
      case 'rect':
        return RectOp(n('x'), n('y'), n('w'), n('h'), color('fill'));
      case 'circle':
        return CircleOp(n('x'), n('y'), n('r'), color('fill'));
      case 'line':
        return LineOp(n('x1'), n('y1'), n('x2'), n('y2'), color('stroke'), n('width'));
      case 'text':
        final t = j['text'];
        if (t is! String) throw DisplayListError('text is not a string');
        return TextOp(n('x'), n('y'), n('size'), color('fill'), t);
      default:
        throw DisplayListError('unknown operation ${j['op']}');
    }
  }
}

class RectOp extends DrawOp {
  final int x, y, w, h;
  final String fill;
  const RectOp(this.x, this.y, this.w, this.h, this.fill);
}

class CircleOp extends DrawOp {
  final int x, y, r;
  final String fill;
  const CircleOp(this.x, this.y, this.r, this.fill);
}

class LineOp extends DrawOp {
  final int x1, y1, x2, y2, width;
  final String stroke;
  const LineOp(this.x1, this.y1, this.x2, this.y2, this.stroke, this.width);
}

/// Text centered on (x, y).
class TextOp extends DrawOp {
  final int x, y, size;
  final String fill, text;
  const TextOp(this.x, this.y, this.size, this.fill, this.text);
}

List<DrawOp> parseDisplayList(String text) {
  final Object? j;
  try {
    j = jsonDecode(text);
  } on FormatException {
    throw DisplayListError('not JSON');
  }
  if (j is! List) throw DisplayListError('not a list');
  return j.map((e) {
    if (e is! Map) throw DisplayListError('an operation is not an object');
    return DrawOp.fromJson(e.cast<String, Object?>());
  }).toList();
}

/// [ops] as an SVG document, for tests and for hosts without a canvas.
String toSvg(List<DrawOp> ops, int width, int height) {
  String esc(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  final b = StringBuffer(
    '<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="$height" viewBox="0 0 $width $height">',
  );
  for (final o in ops) {
    switch (o) {
      case RectOp():
        b.write('<rect x="${o.x}" y="${o.y}" width="${o.w}" height="${o.h}" fill="${o.fill}"/>');
      case CircleOp():
        b.write('<circle cx="${o.x}" cy="${o.y}" r="${o.r}" fill="${o.fill}"/>');
      case LineOp():
        b.write(
          '<line x1="${o.x1}" y1="${o.y1}" x2="${o.x2}" y2="${o.y2}" '
          'stroke="${o.stroke}" stroke-width="${o.width}"/>',
        );
      case TextOp():
        b.write(
          '<text x="${o.x}" y="${o.y}" font-size="${o.size}" fill="${o.fill}" '
          'text-anchor="middle" dominant-baseline="central" font-family="sans-serif">${esc(o.text)}</text>',
        );
    }
  }
  b.write('</svg>');
  return b.toString();
}

sealed class TapResult {
  const TapResult();
}

class TapNothing extends TapResult {
  const TapNothing();
}

class TapSelect extends TapResult {
  final String selection;
  const TapSelect(this.selection);
}

class TapPick extends TapResult {
  final String value;
  const TapPick(this.value);
}

class ViewHost {
  final Package package;
  final WasmModule _module;
  final CoreSettings settings;

  ViewHost(this.package, {this.settings = const CoreSettings(fuelPerCall: 20000000)})
    : _module = checkProfile(package.manifest, package.code) {
    if (package.manifest.kind != PackageKind.view) {
      throw PackageCallError('${package.manifest.name} is not a view package');
    }
  }

  /// The kind the view draws, `package.Kind`.
  String get draws => package.manifest.draws!;

  /// The kind its taps pick.
  String get picks => package.manifest.picks ?? draws;

  WasmInstance _fresh() => WasmInstance.instantiate(
    _module,
    maxPages: settings.maxPages,
    maxCallDepth: settings.maxCallDepth,
    fuel: settings.fuelPerCall,
  );

  String _run(String fn, String value, String selection, List<int> rest) {
    try {
      final inst = _fresh();
      final v = placeText(inst, value, settings.fuelPerCall);
      final s = placeText(inst, selection, settings.fuelPerCall);
      final out = inst.invoke(fn, [
        v,
        _len(value),
        s,
        _len(selection),
        ...rest,
      ], fuel: settings.fuelPerCall);
      return readText(inst, out.single);
    } on WasmTrap catch (e) {
      throw PackageCallError('${package.manifest.name}.$fn: ${e.message}');
    }
  }

  List<DrawOp> draw(String value, String selection, int width, int height) =>
      parseDisplayList(_run('view_draw', value, selection, [width, height]));

  TapResult tap(String value, String selection, int width, int height, int x, int y) {
    final r = _run('view_tap', value, selection, [width, height, x, y]);
    if (r.isEmpty) return const TapNothing();
    if (r.startsWith('sel:')) return TapSelect(r.substring(4));
    if (r.startsWith('pick:')) return TapPick(r.substring(5));
    throw PackageCallError('${package.manifest.name}.view_tap returned "$r"');
  }
}

int _len(String s) => utf8.encode(s).length;
