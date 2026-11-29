/// The BOT build of the Grassroots App (main_superapp.dart, `--dart-define=BOT=true`): the person and a
/// bot on one network in the app's process; the app starts, home is App, and the bot is up.  Run with
/// `flutter test --dart-define=BOT=true test/bot_build_test.dart`; without the define it checks nothing.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/main_superapp.dart';

void main() {
  testWidgets('BOT build: the app starts with App as home and a bot', (tester) async {
    if (!const bool.fromEnvironment('BOT')) return;
    final mat = '${Platform.environment['FLUTTER_ROOT'] ?? '/home/claude/flutter'}/bin/cache/artifacts/material_fonts';
    Future<ByteData> b(String p) async => ByteData.view(File(p).readAsBytesSync().buffer);
    await (FontLoader('Roboto')..addFont(b('$mat/Roboto-Regular.ttf'))..addFont(b('$mat/Roboto-Bold.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(b('$mat/MaterialIcons-Regular.otf'))).load();
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const GrassrootsApp()));
    for (var i = 0; i < 150 && find.text('System').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('System'), findsOneWidget);
    final shots = Platform.environment['DEMO_SHOTS'];
    if (shots != null) {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 2.0);
        return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      });
      Directory(shots).createSync(recursive: true);
      File('$shots/bot_build.png').writeAsBytesSync(bytes!);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
