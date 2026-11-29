/// The questions a mini-app asks its person, as cards with the words the contract gives them and two buttons:
/// for the screens drawn for an app (chat_view.dart, chess_view.dart).
library;

import 'package:flutter/material.dart';

import '../ui_runtime/named_widgets.dart' show ApprovalWording;
import '../ui_runtime/described_names.dart';
import '../ui_runtime/term.dart';
import 'mini_app.dart';

class QuestionsBar extends StatelessWidget {
  final MiniApp app;
  const QuestionsBar({super.key, required this.app});

  /// The words of the acts the apps drawn here ask about most, in plain words.
  static String? _plain(GTerm? act) {
    if (act is! GStruct || act.args.isEmpty) return null;
    final who = personName(textOf(act.args[0]));
    switch (act.functor) {
      case 'start':
        return '$who asks you to play chess. $who plays white, you play black.';
      case 'start_as_black':
        return '$who asks you to play chess. You play white: you move first.';
      case 'draw':
        return '$who offers a draw.';
      case 'befriend':
        return '$who asks to be your friend.';
      case 'acquaint':
        return '$who wishes that you know each other.';
      case 'join':
      case 'invite':
        return '$who asks you to join.';
    }
    return null;
  }

  static String _wordsOf(GTerm? attempt) {
    if (attempt == null) return 'A request';
    final plain = _plain(MiniApp.actOf(attempt));
    if (plain != null) return plain;
    final w = ApprovalWording.of(attempt);
    var s = w?.sentence ?? formatTerm(MiniApp.actOf(attempt) ?? attempt);
    // Keys read as names.
    s = s.replaceAllMapped(RegExp(r'[0-9a-f]{64}'), (m) => personName(m.group(0)!));
    // A chess position reads as "the board".
    s = s.replaceAll(RegExp(r'[Pp]os\(\[[^\]]*\][^)]*\)[^)]*\)'), 'the board');
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final qs = app.questions;
    if (qs.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(children: [
      for (final q in qs)
        Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_wordsOf(q.attempt), style: theme.textTheme.bodyLarge),
              const SizedBox(height: 6),
              Row(children: [
                FilledButton(onPressed: () => app.answer(q.c, q.path, true), child: const Text('Yes')),
                const SizedBox(width: 8),
                TextButton(onPressed: () => app.answer(q.c, q.path, false), child: const Text('No')),
              ]),
            ]),
          ),
        ),
    ]);
  }
}
