/// The package host: the third channel of the GLP virtual machine, beside the
/// screen and the network.  The VM asks it to call a function of a type
/// package pinned in the program's lock; the host finds the package by its
/// hash, runs the function in a fresh instance with a fixed amount of fuel,
/// and returns its value or fails, the same on every device.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'lock.dart';
import 'manifest.dart';
import 'package.dart';
import 'profile.dart';
import 'store.dart';
import 'wasm/interpreter.dart';
import 'wasm/module.dart';
import 'wasm/numeric.dart';

/// A call that has no value: the arguments are not of the declared types,
/// the package traps, or the fuel runs out.  The GLP kernel turns it into an
/// abort.
class PackageCallError implements Exception {
  final String message;
  PackageCallError(this.message);
  @override
  String toString() => 'PackageCallError: $message';
}

/// The settings the core fixes for every type package, so that a call costs
/// and does the same everywhere; they belong to the core version that the
/// lock names.
class CoreSettings {
  final int fuelPerCall;
  final int maxPages;
  final int maxCallDepth;
  const CoreSettings({this.fuelPerCall = 50000000, this.maxPages = 256, this.maxCallDepth = 1000});
  static const v1 = CoreSettings();
}

class _Loaded {
  final Manifest manifest;
  final WasmModule module;
  _Loaded(this.manifest, this.module);
}

class PackageHost {
  final PackageStore store;
  final Lock lock;
  final CoreSettings settings;
  final Map<String, _Loaded> _loaded = {};

  /// The core version this host implements.
  static const coreVersion = '1';

  PackageHost(this.store, this.lock, {this.settings = CoreSettings.v1}) {
    if (lock.core != coreVersion) {
      throw PackageCallError(
        'the program was compiled for core ${lock.core}; this is core $coreVersion',
      );
    }
  }

  _Loaded _load(String name) {
    final cached = _loaded[name];
    if (cached != null) return cached;
    final pin = lock[name];
    if (pin == null) throw PackageCallError('$name is not in the program\'s lock');
    final Package p;
    try {
      p = store.get(pin.hash);
    } on StoreError catch (e) {
      throw PackageCallError(e.message);
    }
    if (p.manifest.name != name || p.manifest.version != pin.version) {
      throw PackageCallError('package ${pin.hash} is not $name ${pin.version}');
    }
    if (p.manifest.kind != PackageKind.type) throw PackageCallError('$name is not a type package');
    if (p.manifest.language != PackageLanguage.wasm) {
      throw PackageCallError(
        '$name is a GLP package: the compiler links it, the host does not run it',
      );
    }
    final l = _Loaded(p.manifest, checkProfile(p.manifest, p.code));
    return _loaded[name] = l;
  }

  /// Calls [function] of the type package [package] with [args]: an `int`
  /// for an `Integer`, a `double` for a `Real`, a `String` for a `String` or
  /// a kind.  Returns one Dart value for each declared result.
  List<Object> call(String package, String function, List<Object> args) {
    final l = _load(package);
    final decl = l.manifest.functions.where((f) => f.name == function).firstOrNull;
    if (decl == null) throw PackageCallError('$package has no function $function');
    final r = callIn(l.module, decl, args, settings);
    lastFuel = r.fuel;
    return r.values;
  }

  /// The fuel the last call spent.
  int lastFuel = 0;
}

/// Runs [decl] of [module] in a fresh instance: no state survives from one
/// call to the next, so a call's value depends on its arguments alone.
({List<Object> values, int fuel}) callIn(
  WasmModule module,
  FunctionDecl decl,
  List<Object> args,
  CoreSettings settings,
) {
  if (args.length != decl.params.length) {
    throw PackageCallError('${decl.name} takes ${decl.params.length} arguments');
  }
  try {
    final inst = WasmInstance.instantiate(
      module,
      maxPages: settings.maxPages,
      maxCallDepth: settings.maxCallDepth,
      fuel: settings.fuelPerCall,
    );
    final raw = <int>[];
    var fuel = settings.fuelPerCall;
    for (var i = 0; i < args.length; i++) {
      final t = decl.params[i];
      final a = args[i];
      switch (t.name) {
        case 'Integer':
          if (a is! int) {
            throw PackageCallError('argument ${i + 1} of ${decl.name} is not an integer');
          }
          raw.add(a);
          break;
        case 'Real':
          if (a is! double) {
            throw PackageCallError('argument ${i + 1} of ${decl.name} is not a real');
          }
          raw.add(f64RawBits(a));
          break;
        default:
          if (a is! String) {
            throw PackageCallError('argument ${i + 1} of ${decl.name} is not a string');
          }
          final bytes = utf8.encode(a);
          final ptr = inst.invoke('gpm_alloc', [bytes.length], fuel: fuel).single;
          fuel -= inst.fuelUsed;
          _write(inst, ptr, bytes);
          raw
            ..add(ptr)
            ..add(bytes.length);
      }
    }
    final out = inst.invoke(decl.name, raw, fuel: fuel);
    final spent = settings.fuelPerCall - fuel + inst.fuelUsed;
    final results = <Object>[];
    for (var i = 0; i < decl.results.length; i++) {
      final t = decl.results[i];
      switch (t.name) {
        case 'Integer':
          results.add(out[i]);
          break;
        case 'Real':
          final v = f64Value(out[i]);
          if (!v.isFinite) {
            throw PackageCallError('${decl.name} gave ${v.isNaN ? 'no number' : 'an infinity'}');
          }
          results.add(v);
          break;
        default:
          results.add(readText(inst, out[i]));
      }
    }
    return (values: results, fuel: spent);
  } on WasmTrap catch (e) {
    throw PackageCallError('${decl.name}: ${e.message}');
  }
}

void _write(WasmInstance inst, int ptr, List<int> bytes) {
  final p = u32(ptr);
  if (p + bytes.length > inst.memory.length) throw WasmTrap('gpm_alloc gave memory out of bounds');
  inst.memory.setRange(p, p + bytes.length, bytes);
}

/// The text a packed result names (address times 2^32 plus length).
String readText(WasmInstance inst, int packed) {
  final ptr = (packed >> 32) & 0xFFFFFFFF;
  final len = packed & 0xFFFFFFFF;
  if (ptr + len > inst.memory.length) throw WasmTrap('result text out of bounds');
  try {
    return utf8.decode(Uint8List.sublistView(inst.memory, ptr, ptr + len));
  } on FormatException {
    throw WasmTrap('result text is not UTF-8');
  }
}

/// Places [s] in [inst]'s memory by its `gpm_alloc`; returns its address.
int placeText(WasmInstance inst, String s, int fuel) {
  final bytes = utf8.encode(s);
  final ptr = inst.invoke('gpm_alloc', [bytes.length], fuel: fuel).single;
  _write(inst, ptr, bytes);
  return ptr;
}
