/// The mini-apps the Grassroots App draws from a description of their screens (superapp_apps.dart): Chess, from
/// programs/gce/ui/Chess.ui.json, its board drawn by the UI package its UI style names, chess-board, from the
/// device's store; every other mini-app draws its own screens.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/superapp_apps.dart';
import 'package:glp_multiagent/ui_runtime/described.dart';

import 'programs_dir.dart';

void main() {
  test('Chess and Tic-Tac-Toe are described, their boards drawn by their UI packages; the other apps are not', () {
    final d = describedApps('${programsDir()}/self.glp');
    expect(d.keys, ['Chess', 'Tic-Tac-Toe']);
    expect(d['Chess']!.pictures['Board'], 'chess-board');
    expect(d['Tic-Tac-Toe']!.pictures['Board'], 'tictactoe-board');
    expect(carriedTitles['chess'], 'Chess');
    expect(carriedTitles['tictactoe'], 'Tic-Tac-Toe');
    expect(Pictures('${programsDir()}/gce/ui/store').of(d['Chess']!.pictures['Board']!), isNotNull);
  });

  testWidgets('a described mini-app is wrapped in its description; another is drawn as it is', (tester) async {
    final d = describedApps('${programsDir()}/self.glp');
    const surface = SizedBox(key: ValueKey('surface'));
    final w = describedScreen(d['Chess'], null, surface);
    expect(w, isA<DescribedUi>());
    expect(describedScreen(d['Groups'], null, surface), same(surface));
  });
}
