/// The package manager's channel, the third beside the screen and the
/// network (GPM, the tech report "GLP Package Manager"), connected for this
/// isolate from the environment: GLP_PACKAGE_MAP, the program's package map,
/// and GLP_PACKAGE_STORE, the store it is read from (by default `store/`
/// beside the map).  With GLP_PACKAGE_TRACE set, every call the package runs is
/// printed with its value and the fuel it spent (a value kept from an earlier
/// call is not printed again).  An app connects it from the program it
/// loads instead.
library;

import 'dart:io';

import 'package:glp_packages/glp_packages.dart';

import '../runtime/body_kernels.dart' show processPackageCaller;

/// Connects [processPackageCaller] where the environment names a package
/// map; returns the map's path, or null where it names none.
String? connectPackageManagerFromEnvironment() {
  final mapPath = Platform.environment['GLP_PACKAGE_MAP'];
  if (mapPath == null || mapPath.isEmpty) return null;
  final storePath =
      Platform.environment['GLP_PACKAGE_STORE'] ?? '${File(mapPath).parent.path}/store';
  final host = PackageHost(PackageStore(Directory(storePath)),
      PackageMap.parse(File(mapPath).readAsStringSync().trim()));
  final trace = (Platform.environment['GLP_PACKAGE_TRACE'] ?? '').isNotEmpty;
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
  return mapPath;
}
