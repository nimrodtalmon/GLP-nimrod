/// The emulator check's semantics log (lib/semantics_log.dart): a button's centre in physical pixels.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/semantics_log.dart';

void main() {
  testWidgets('a labelled button at its centre, in physical pixels', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Stack(children: [
      Positioned(left: 100, top: 200, width: 120, height: 40, child: TextButton(onPressed: () {}, child: const Text('Go'))),
    ]))));
    final line = semanticsLines().firstWhere((l) => l.endsWith(' Go'));
    // The centre (160, 220) logical, times 2.625.
    expect(line, '420 578 Go');
    handle.dispose();
  });
}
