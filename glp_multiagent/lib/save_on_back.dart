/// The end of the app by Android's Back: a graceful exit, so the agent's state
/// is saved first.
///
/// "The host saves the state at a graceful exit of the application", and an
/// application "exits gracefully when it ends after the runtime has saved the
/// local state of its agent, the agent having taken no transition since the
/// save" (IGLP, Implementation Notes, "Persistence", and Definition "Graceful
/// Exit, Crash").  Back on the app's one screen ends the app: the platform
/// announces that it goes to the background and, 6 ms later on a Pixel, that it
/// ends, before the save made at the first announcement is on the disc.  So
/// until 2026-12-29 the next start found the running mark set, and followed a
/// crash (GLP issue 221).  Home and the other apps leave the app in the
/// background, and the save made there has its time.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The steps back within the app, the innermost last: Android's Back takes one of these where one is to be taken,
/// as the arrow in the header does, and ends the app only from the page it opens on.  A screen with pages of its own
/// (the shell, a mini-app's described screens) adds its step while it is shown.
class BackSteps {
  BackSteps._();
  static final List<bool Function()> _steps = [];

  /// Adds [step], which goes one page back and says whether there was one; what this returns takes it out again.
  static VoidCallback add(bool Function() step) {
    _steps.add(step);
    return () => _steps.remove(step);
  }

  /// One page back, the innermost screen's that has one; false where the app is on the page it opens on.
  static bool take() {
    for (final step in _steps.reversed.toList()) {
      if (step()) return true;
    }
    return false;
  }
}

/// [child], the app's screen, on which Back takes a step back within the app
/// ([BackSteps]), and where there is none saves the agent's state by [save]
/// and, once that has ended, ends the app; with no [save], where no agent runs,
/// Back ends the app at once.  A save that fails ends the app too, the store
/// keeping the state saved before it: the runtime reports the failure
/// (`AgentRuntime.save`).
class SaveOnBack extends StatefulWidget {
  final Future<bool> Function()? save;
  final Widget child;

  const SaveOnBack({super.key, required this.save, required this.child});

  @override
  State<SaveOnBack> createState() => _SaveOnBackState();
}

class _SaveOnBackState extends State<SaveOnBack> {
  /// Whether a Back is being taken: another, before the app ends, does nothing.
  bool _ending = false;

  Future<void> _end() async {
    final save = widget.save;
    if (_ending) return;
    _ending = true;
    try {
      await save?.call();
    } finally {
      _ending = false;
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !BackSteps.take()) _end();
        },
        child: widget.child,
      );
}
