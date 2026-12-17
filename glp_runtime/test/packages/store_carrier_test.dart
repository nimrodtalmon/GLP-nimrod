// Packages friend to friend (GPM; the contract Packages, Offer package and
// Install package): a package carried as text from one device's store is
// taken into another's only where its bytes hash to the pin's hash and its
// name is the pin's; and the pins a program names are read from its code.
import 'dart:convert';
import 'dart:io';

import 'package:glp_packages/glp_packages.dart';
import 'package:glp_runtime/packages/package_channel.dart';
import 'package:glp_runtime/runtime/body_kernels.dart' show pinsInBytes;
import 'package:test/test.dart';

void main() {
  const chess = 'fa576538de0de0c1b2634077ffd947801318cbca09ab82a85ab51681fc66e0db';
  final source = Directory('../programs/gce/chess/store');

  late Directory empty;
  setUp(() => empty = Directory.systemTemp.createTempSync('carrier'));
  tearDown(() => empty.deleteSync(recursive: true));

  test('a package goes from one store to another by its pin', () {
    final from = StoreCarrier(PackageStore(source));
    final to = StoreCarrier(PackageStore(empty));
    final text = from.textOf('chess@$chess');
    expect(text, isNotEmpty);
    expect(to.textOf('chess@$chess'), '');
    expect(to.take('chess@$chess', text), 'ok');
    expect(PackageStore(empty).has(chess), isTrue);
    expect(to.take('chess@$chess', text), 'present');
  });

  test('a package is refused under another name or hash, or when it is no package', () {
    final text = StoreCarrier(PackageStore(source)).textOf('chess@$chess');
    final to = StoreCarrier(PackageStore(empty));
    expect(to.take('draughts@$chess', text), startsWith('package $chess is chess'));
    expect(to.take('chess@${'0' * 64}', text), startsWith('received $chess'));
    expect(to.take('chess@$chess', base64.encode(utf8.encode('not a package'))), startsWith('not a package'));
    expect(to.take('chess', text), startsWith('no pin'));
    expect(PackageStore(empty).has(chess), isFalse);
  });

  test('a device without the package has no text for it', () {
    expect(StoreCarrier(PackageStore(empty)).textOf('chess@$chess'), '');
  });

  test('the pins a program names are read from its code, each once', () {
    final code = utf8.encode("x package_call('chess@$chess', 'legal', [A], V) y "
        "package_call('chess@$chess', 'first', [], V) z 'tens@${'a' * 64}' w 'no@pin'");
    expect(pinsInBytes(code), ['chess@$chess', 'tens@${'a' * 64}']);
  });
}
