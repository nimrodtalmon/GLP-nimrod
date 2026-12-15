/// The UI packages a UI style names (GPM, the tech report "GLP Package Manager"; paper The Grassroots UI Layer,
/// "The UI Style"): "Board IS DRAWN BY chess-board" draws a value by the package, and "Ply IS PICKED ON chess-board
/// FROM Board" lets the person give a value by tapping it.  A UI package is personal WebAssembly in the device's
/// store, run by the package manager's UI host: given the value, its selection so far and the canvas, it gives what
/// to draw and what a tap does (a new selection, or the value picked).  The device draws only what it is given, and
/// the package decides nothing of the contract: the value it gives is proposed as any other.
library;

import 'dart:io';

import 'package:glp_packages/glp_packages.dart';

export 'package:glp_packages/glp_packages.dart' show UiHost;

/// The UI packages of the device's store, each by its name: the latest version installed, loaded when first named.
class Pictures {
  final String store;
  final Map<String, UiHost?> _loaded = {};
  Pictures(this.store);

  UiHost? of(String name) => _loaded.putIfAbsent(name, () {
        Package? best;
        for (final p in PackageStore(Directory(store)).all()) {
          final m = p.manifest;
          if (m.kind != PackageKind.ui || m.name != name) continue;
          if (best == null || m.version.compareTo(best.manifest.version) > 0) best = p;
        }
        return best == null ? null : UiHost(best);
      });
}
