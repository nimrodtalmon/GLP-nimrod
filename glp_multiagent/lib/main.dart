/// The phone app's default: the Grassroots App,
/// `programs/social/graph/core` at superapp/4, over the real network (GSA
/// paper, Section 2 and Appendix "The Operating System").
///
/// The entry is `main_superapp.dart`; this file names it as the default
/// build target and holds no copy of it.  The demonstration with scripted
/// peers is `main_superapp_ui.dart`.
library;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import 'main_superapp.dart' as superapp;
import 'semantics_log.dart';

/// Flutter's semantics, kept on in a build made with `--dart-define=SEMANTICS=true`: the emulator check's build
/// (the fork's .github/phone), whose drive finds what is on the screen by its words in the log (semantics_log.dart).  Null in every other build.
SemanticsHandle? keptSemantics;

void main() {
  if (const bool.fromEnvironment('SEMANTICS')) {
    WidgetsFlutterBinding.ensureInitialized();
    keptSemantics = SemanticsBinding.instance.ensureSemantics();
    startSemanticsLog();
  }
  superapp.main();
}
