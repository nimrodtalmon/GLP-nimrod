/// The package manager's channel, the third beside the screen and the
/// network (GPM, the tech report "GLP Package Manager").  A program names
/// each package it calls by name and hash, `name@hash`; the device has one
/// store of packages, and one host calls into it for every program.  It is
/// connected for this isolate from the environment: GLP_PACKAGE_STORE, the
/// store, and GLP_PACKAGE_MAP, a program's package map, which is checked
/// first (a program whose packages are not all installed is refused) and
/// whose store is by default `store/` beside it.  With GLP_PACKAGE_TRACE set, every call the package runs is
/// printed with its value and the fuel it spent (a value kept from an earlier
/// call is not printed again).  An app connects it from the program it
/// loads instead.
library;

import 'dart:io';

import 'package:glp_packages/glp_packages.dart';

import 'dart:convert';

import '../runtime/body_kernels.dart' show PackageCarrier, processPackageCaller, processPackageCarrier;

/// Connects [processPackageCaller] where the environment names a store or a
/// package map; returns the store's path, or null where it names neither.
String? connectPackageManagerFromEnvironment() {
  final env = Platform.environment;
  final mapPath = env['GLP_PACKAGE_MAP'] ?? '';
  var storePath = env['GLP_PACKAGE_STORE'] ?? '';
  if (storePath.isEmpty && mapPath.isNotEmpty) storePath = '${File(mapPath).parent.path}/store';
  if (storePath.isEmpty) return null;
  connectPackageStore(storePath,
      map: mapPath.isEmpty ? null : PackageMap.parse(File(mapPath).readAsStringSync().trim()),
      trace: (env['GLP_PACKAGE_TRACE'] ?? '').isNotEmpty);
  return storePath;
}

/// Connects [processPackageCaller] to the store of packages at [storePath],
/// the device's: every program's calls go to it.  With [map], a program's
/// package map, the program is refused unless every package it pins is
/// installed.  With [trace], every call computed is printed.
void connectPackageStore(String storePath, {PackageMap? map, bool trace = false}) {
  final host = PackageHost(PackageStore(Directory(storePath)), map);
  processPackageCarrier = StoreCarrier(host.store);
  processPackageCaller = !trace
      ? host.call
      : (String p, String f, List<Object> args) {
          String show(Object v) => v is String ? "'$v'" : '$v';
          try {
            final out = host.call(p, f, args);
            if (!host.lastCached) {
              print('[package] $p.$f(${args.map(show).join(', ')}) = '
                  '${out.map(show).join(', ')}   (fuel ${host.lastFuel})');
            }
            return out;
          } catch (e) {
            print('[package] $p.$f(${args.map(show).join(', ')}): no value: $e');
            rethrow;
          }
        };
}


/// The store as programs carry its packages friend to friend: a package's
/// bytes as base64 text by its pin, and a package taken from such text only
/// where its bytes hash to the pin's hash, its name is the pin's, and a logic
/// package passes the package profile.
class StoreCarrier implements PackageCarrier {
  final PackageStore store;
  StoreCarrier(this.store);

  static (String, String)? _split(String pin) {
    final at = pin.indexOf('@');
    return at <= 0 ? null : (pin.substring(0, at), pin.substring(at + 1));
  }

  @override
  String textOf(String pin) {
    final s = _split(pin);
    if (s == null || !store.has(s.$2)) return '';
    return base64.encode(store.get(s.$2).bytes);
  }

  @override
  String take(String pin, String text) {
    final s = _split(pin);
    if (s == null) return 'no pin: $pin';
    final (name, hash) = s;
    if (store.has(hash)) return 'present';
    final Package p;
    try {
      p = Package.read(base64.decode(text));
    } catch (e) {
      return 'not a package: $e';
    }
    if (p.hash != hash) return 'received ${p.hash}, the pin names $hash';
    if (p.manifest.name != name) return 'package $hash is ${p.manifest.name}, the pin names $name';
    if (p.manifest.kind == PackageKind.logic) {
      try {
        checkProfile(p.manifest, p.code);
      } catch (e) {
        return 'outside the package profile: $e';
      }
    }
    store.put(p);
    return 'ok';
  }
}
