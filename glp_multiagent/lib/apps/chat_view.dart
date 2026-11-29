/// Chats: the Groups contract's messages (`message(To, From, Text)`, by From) between friends (programs/apps/gsn), drawn as a messenger: a row
/// for each friend with their last message, and a conversation with a box to write.  A person keeps the
/// messages they receive (the contract); what they wrote the phone keeps beside it, so that both sides show.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../superapp_host.dart';
import '../ui_runtime/described_names.dart';
import '../ui_runtime/term.dart';
import 'mini_app.dart';
import 'questions_bar.dart';

/// One line of a conversation.
class ChatLine {
  final String peer, text;
  final bool mine;
  final int at;
  const ChatLine(this.peer, this.text, this.mine, this.at);
  Map<String, Object> toJson() => {'peer': peer, 'text': text, 'mine': mine, 'at': at};
  static ChatLine fromJson(Map m) => ChatLine(m['peer'] as String, m['text'] as String, m['mine'] as bool, m['at'] as int);
}

/// The lines of every conversation, in the order the phone saw them: received messages when first seen in the
/// state, written ones when sent; kept in a file of the app's own where one is given.
class ChatLog {
  final File? file;
  final List<ChatLine> lines = [];
  final Set<String> _seen = {};
  /// How many lines of each conversation the person has seen.
  final Map<String, int> _read = {};
  File? get _readFile => file == null ? null : File('${file!.path}.read');

  ChatLog([this.file]) {
    try {
      final r = _readFile;
      if (r != null && r.existsSync()) {
        (jsonDecode(r.readAsStringSync()) as Map).forEach((k, v) => _read[k as String] = v as int);
      }
    } catch (_) {}
    try {
      if (file != null && file!.existsSync()) {
        for (final m in jsonDecode(file!.readAsStringSync()) as List) {
          final l = ChatLine.fromJson(m as Map);
          lines.add(l);
          if (!l.mine) _seen.add('${l.peer} ${l.text}');
        }
      }
    } catch (_) {}
  }

  void _save() {
    try {
      file?.writeAsStringSync(jsonEncode([for (final l in lines) l.toJson()]));
    } catch (_) {}
  }

  /// The received messages of [app]'s state not seen before, added.
  bool take(MiniApp app) {
    var added = false;
    for (final m in app.facts('message')) {
      if (m.length != 2) continue;
      final from = textOf(m[0]), text = saidOf(m[1]);
      if (text == null || !_seen.add('$from $text')) continue;
      lines.add(ChatLine(from, text, false, DateTime.now().millisecondsSinceEpoch));
      added = true;
    }
    if (added) _save();
    return added;
  }

  void wrote(String peer, String text) {
    lines.add(ChatLine(peer, text, true, DateTime.now().millisecondsSinceEpoch));
    _save();
  }

  List<ChatLine> with_(String peer) => [for (final l in lines) if (l.peer == peer) l];

  /// The messages of [peer] the person has not seen yet.
  int unread(String peer) {
    final ls = with_(peer);
    var n = 0;
    for (var i = _read[peer] ?? 0; i < ls.length; i++) {
      if (!ls[i].mine) n++;
    }
    return n;
  }

  int get unreadAll => {for (final l in lines) l.peer}.fold(0, (a, p) => a + unread(p));

  void seen(String peer) {
    final n = with_(peer).length;
    if (_read[peer] == n) return;
    _read[peer] = n;
    try {
      _readFile?.writeAsStringSync(jsonEncode(_read));
    } catch (_) {}
  }
}

class ChatView extends StatefulWidget {
  final SuperAppHost host;
  final ChatLog log;
  const ChatView({super.key, required this.host, required this.log});
  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  late final MiniApp app = MiniApp(widget.host, 'groups');
  String? _peer;
  final _box = TextEditingController();
  final _scroll = ScrollController();

  void _send() {
    final t = _box.text.trim(), p = _peer;
    if (t.isEmpty || p == null) return;
    if (app.propose(GStruct('message', [GAtom(p), GAtom(app.me), speechOf(t, app.me)]))) {
      widget.log.wrote(p, t);
      _box.clear();
      setState(() {});
    }
  }

  Widget _avatar(String key, {double r = 20}) {
    const colors = [Color(0xFFEF6F4F), Color(0xFF2A9D8F), Color(0xFF8E63CF), Color(0xFFE0A030), Color(0xFF3B82C4)];
    final n = personName(key);
    return CircleAvatar(
        radius: r,
        backgroundColor: colors[key.codeUnits.fold(0, (a, b) => a + b) % colors.length],
        child: Text(n[0], style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: r * .8)));
  }

  @override
  Widget build(BuildContext context) {
    widget.log.take(app);
    final theme = Theme.of(context);
    final p = _peer;
    if (p == null) {
      final friends = app.friends;
      return Scaffold(
        appBar: AppBar(title: const Text('Chats'), centerTitle: false),
        body: ListView(children: [
          QuestionsBar(app: app),
          if (friends.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Your friends appear here once they have Chats too. Make friends on Home.',
                  style: TextStyle(color: Colors.grey)),
            ),
          for (final f in friends)
            Builder(builder: (_) {
              final lines = widget.log.with_(f);
              final last = lines.isEmpty ? null : lines.last;
              return ListTile(
                leading: _avatar(f),
                title: Text(personName(f), style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(last == null ? 'Say hello' : '${last.mine ? 'You: ' : ''}${last.text}',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: widget.log.unread(f) == 0
                    ? null
                    : Badge(label: Text('${widget.log.unread(f)}'), backgroundColor: const Color(0xFF25A244)),
                onTap: () => setState(() => _peer = f),
              );
            }),
        ]),
      );
    }
    final lines = widget.log.with_(p);
    widget.log.seen(p);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _peer = null)),
        titleSpacing: 0,
        title: Row(children: [_avatar(p, r: 16), const SizedBox(width: 10), Text(personName(p))]),
      ),
      body: Column(children: [
        QuestionsBar(app: app),
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            children: [
              if (lines.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('No messages yet. Say hello!', style: TextStyle(color: Colors.grey)))),
              for (final l in lines)
                Align(
                  alignment: l.mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    constraints: const BoxConstraints(maxWidth: 290),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: l.mine ? const Color(0xFFDCF8C6) : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
                    ),
                    child: Text(l.text, style: const TextStyle(fontSize: 15)),
                  ),
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('chat:box'),
                  controller: _box,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: 'Message',
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(key: const ValueKey('chat:send'), onPressed: _send, icon: const Icon(Icons.send)),
            ]),
          ),
        ),
      ]),
      backgroundColor: theme.colorScheme.surfaceContainerLow,
    );
  }
}
