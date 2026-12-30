/// The Grassroots App's own screens, drawn by the standard UI package (GPM, the tech report "GLP Package
/// Manager"; programs/gce/ui/design/README.md): Home, People, Contracts and Activities, a person's page, a
/// contract's page, and an activity's page, which is the contract's own UI.  The package draws everything but
/// the activity's page, which it leaves as a slot for the mini-app's screen, and the super-app's own questions
/// (adding someone, the store), a slot for home's screen.  Nothing here is drawn for one contract: the host
/// gives the package the person's world, read from the super-app's program --- the persons it told her she is
/// connected to, the mini-apps installed, and the questions each waits on her to answer --- and the package's
/// taps move her between its pages.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:glp_packages/glp_packages.dart';

import 'connections.dart';
import 'save_on_back.dart' show BackSteps;
import 'ui_runtime/bridge.dart' show questionAt;
import 'ui_runtime/display_list.dart';
import 'ui_runtime/runtime.dart';
import 'ui_runtime/term.dart';

/// One installed mini-app as the shell lists it: its name, the title the person reads, its icon, and its screen.
typedef ShellApp = ({String name, String title, String icon, UiRuntime screen});

/// The questions of a screen that wait for the person's answer: those open on it that ask her to approve.
int waitingOn(UiRuntime screen) =>
    [for (final c in screen.bridge.constructs) if (c.id != 0 && ctorArgs(c.view).$1 == 'approval') c].length;

/// The persons who are the person's friends, as the super-app's program told her on its thread: `connected(K)`, and
/// no longer from an `unfriended(K)` after it.
List<String> connectedOf(UiRuntime home) {
  final v = home.bridge.construct(0)?.view;
  final out = <String>[];
  if (v is GList) {
    for (final m in v.items) {
      final args = ctorArgs(m).$2;
      if (args.length < 3) continue;
      final (f, xs) = ctorArgs(args[2]);
      if (f == 'connected' && xs.length == 1) {
        final k = displayText(xs.single);
        if (!out.contains(k)) out.add(k);
      } else if (f == 'unfriended' && xs.length == 1) {
        out.remove(displayText(xs.single));
      }
    }
  }
  return out;
}

/// Ask the super-app's program [request], as the person would on its request form: the one question open on
/// [home] that takes a stream of requests (home.vglp, Request), granted the request as its next element.
/// False where no such question is open.
bool requestOf(UiRuntime home, GTerm request) {
  for (final c in home.bridge.constructs) {
    final p = questionAt(c.view);
    if (p != null && ctorArgs(c.widget).$1 == 'input_box') {
      home.bridge.grant(c.id, p, request);
      return true;
    }
  }
  return false;
}

/// The value a pick of the standard UI package names, as a request to the super-app's program:
/// `invite:<app>:<person>`, invite(App, Friend), and `offer:<app>:<person>`, offer(App, Friend), GPD:3.  Null for
/// any other.
GTerm? requestOfPick(String pick) {
  final parts = pick.split(':');
  if (parts.length == 3 && (parts[0] == 'invite' || parts[0] == 'offer')) {
    return GStruct(parts[0], [GString(parts[1]), GAtom(parts[2])]);
  }
  return null;
}

/// The position of the question a view marks, anywhere inside it.
GList? questionIn(GTerm v) {
  final p = questionAt(v);
  if (p != null) return p;
  final kids = v is GStruct ? v.args : (v is GList ? v.items : const <GTerm>[]);
  for (final a in kids) {
    final q = questionIn(a);
    if (q != null) return q;
  }
  return null;
}

/// The person's answer [value] to the question open on [home] as construct [id] (home.vglp: yes or no on a
/// friend's request and on an approval, befriend on a person nearby, introduce on two friends).  False where
/// no such question is open.
bool answerOf(UiRuntime home, int id, String value) {
  final c = home.bridge.construct(id);
  final q = c == null ? null : questionIn(c.view);
  if (c == null || q == null) return false;
  home.bridge.grant(id, q, GAtom(value));
  return true;
}

/// What home asks of the person, from the questions open on it (home.vglp): `asks`, a friend's request and
/// the approvals, each with its words and its answers; `nearby`, the persons nearby whom she may befriend;
/// `introduce`, the two friends she may introduce; and `link`, the last invitation link made, as an address
/// (GNA, Section 6).
Map<String, Object> homeAsks(UiRuntime home, String Function(String key) name,
    {String? linkHost, String Function(String app)? title}) {
  String key(GTerm t) => displayText(t);
  final asks = <Map<String, Object>>[], nearby = <Map<String, Object>>[], introduce = <Map<String, Object>>[];
  for (final c in home.bridge.constructs) {
    if (c.id == 0 || questionIn(c.view) == null) continue;
    final (f, xs) = ctorArgs(c.view);
    if (f == 'from' && xs.isNotEmpty) {
      final k = key(xs[0]);
      asks.add({'cid': '${c.id}', 'who': k, 'name': name(k), 'text': '${name(k)} wants to be your friend.', 'answers': ['yes', 'no']});
    } else if (f == 'approval' && xs.length >= 2 && ctorArgs(xs[0]).$1 == 'offered' && ctorArgs(xs[0]).$2.length == 2) {
      // A friend's offer of an app (GPD:3), in a few plain words: who gives what, and whom she trusts by taking it.
      final (_, ys) = ctorArgs(xs[0]);
      final k = key(ys[0]), t = title?.call(displayText(ys[1])) ?? displayText(ys[1]);
      asks.add({'cid': '${c.id}', 'who': k, 'name': name(k), 'text': '${name(k)} gives you $t. Install it? You trust them as its maker.', 'answers': ['yes', 'no']});
    } else if (f == 'approval' && xs.length >= 2 && xs[1] is GList) {
      var who = '';
      final words = StringBuffer();
      for (final w in (xs[1] as GList).items) {
        final (g, ys) = ctorArgs(w);
        if (g == 'person' && ys.length == 1) {
          final k = key(ys.single);
          if (who.isEmpty) who = k;
          words.write(name(k));
        } else if (g == 'text' && ys.length == 1) {
          words.write(displayText(ys.single));
        }
      }
      asks.add({'cid': '${c.id}', 'who': who, 'name': name(who), 'text': words.toString().trim(), 'answers': ['yes', 'no']});
    } else if (f == 'nearby' && xs.isNotEmpty) {
      final k = key(xs[0]);
      nearby.add({'cid': '${c.id}', 'id': k, 'name': name(k)});
    } else if (f == 'introduction' && xs.length >= 2) {
      final a = key(xs[0]), b = key(xs[1]);
      introduce.add({'cid': '${c.id}', 'a': a, 'name': name(a), 'text': '${name(a)} and ${name(b)}'});
    }
  }
  var link = '';
  final notes = <String>[];
  final v = home.bridge.construct(0)?.view;
  if (v is GList) {
    for (final m in v.items) {
      final args = ctorArgs(m).$2;
      if (args.length < 3) continue;
      final (f, xs) = ctorArgs(args[2]);
      if (f == 'invitation' && xs.length == 1) {
        final t = displayText(xs.single);
        link = linkHost == null || t.startsWith('https://') ? t : '$linkHost${Uri.encodeComponent(t)}';
      }
      // What the agent told her that is not a question (home.vglp; self.glp, AgentContent), in words.
      final note = noticeText(f, xs, (t) => name(key(t)));
      if (note != null) notes.add(note);
    }
  }
  return {
    'asks': asks,
    'nearby': nearby,
    'introduce': introduce,
    'link': link,
    'notes': notes.length > 5 ? notes.sublist(notes.length - 5) : notes,
  };
}

/// What the agent told the person, in words, where it is news to her and not a question: a link opened or
/// refused, a person come to know or befriended, a request refused, the directory's answers (home.vglp; self.glp,
/// AgentContent).  Null for anything else.
String? noticeText(String f, List<GTerm> xs, String Function(GTerm key) name) => switch ((f, xs.length)) {
      ('verify', 1) => 'The directory sent a mail to ${displayText(xs.single)}: open it to be listed.',
      ('listed', 1) => 'You are listed in the directory as ${displayText(xs.single)}.',
      ('rejected', 1) => switch (displayText(xs.single)) {
          'open_link' => 'This link is not valid here: it has expired, or it is not whole. Ask for a new one.',
          'link_refused' => 'The server refused the link: it was used already, or it is not known there. Ask for a new one.',
          'invite_link' => 'The server refused your invitation link. Try again.',
          'no_rendezvous_server' => 'No server to make a link with is set up in this app.',
          'no_directory' => 'No directory is set up in this app.',
          final r => 'A request of yours was refused ($r).',
        },
      ('rejected', _) => 'A request of yours was refused.',
      ('not_a_friend', 1) => '${name(xs.single)} is not your friend, so nothing was sent.',
      ('unfriended', 1) => '${name(xs.single)} ended the friendship.',
      ('known', 1) => 'You and ${name(xs.single)} now know each other.',
      ('connected', 1) => 'You and ${name(xs.single)} are friends now.',
      _ => null,
    };

/// The notices of [home] in words, in the order told ([noticeText]).
List<String> noticesOf(UiRuntime home, String Function(String key) name) {
  final out = <String>[];
  final v = home.bridge.construct(0)?.view;
  if (v is GList) {
    for (final m in v.items) {
      final args = ctorArgs(m).$2;
      if (args.length < 3) continue;
      final (f, xs) = ctorArgs(args[2]);
      final t = noticeText(f, xs, (k) => name(displayText(k)));
      if (t != null) out.add(t);
    }
  }
  return out;
}

/// The layouts: the UI packages that draw the app's screens, as the person picks among them.
const Map<String, (String, String)> layoutTitles = {
  'standard-ui': ('List', 'tabs at the foot'),
  'grid-ui': ('Grid', 'apps as tiles'),
};

/// The colours: a line of the UI style each, which every layout reads.
const List<(String, String)> colourChoices = [('night', 'Night'), ('light', 'Light'), ('paper', 'Paper'), ('rose', 'Rose')];

/// The UI style's line for the colour [c].
String colourStyle(String c) =>
    switch (c) { 'night' => 'COLOR IS NIGHT.', 'paper' => 'COLOR IS PAPER.', 'rose' => 'COLOR IS ROSE.', _ => '' };

/// What the person set on this phone alone, which no one else sees and the agent does not read: the name she
/// sees for herself, the names she gave the persons she knows, the layout (a UI package that draws the app's
/// screens), the colours (a line of the UI style), and the devices she accepted without proof, as she asked
/// (the agent keeps the acceptance itself), and her routing rules, her answers to "Do … for you in each app you
/// open?" (described.dart, DescribedScreen.rules).  Kept in a file of the app's own directory.
class ShellSettings {
  final File file;
  String me = 'Me';
  String layout = 'standard-ui';
  String colour = 'night';
  final Map<String, String> names = {};
  final List<String> vouched = [];

  /// The devices she accepted by their link, to befriend them: when she accepted each (milliseconds since 1970),
  /// and the link, opened again when she asks to try again.
  final Map<String, int> linked = {};
  final Map<String, String> links = {};

  /// Her routing rules, by the act's schema: Yes or No, as she answered once; kept here and given every app.
  final ValueNotifier<Map<String, bool>> rules = ValueNotifier(<String, bool>{});
  ShellSettings(this.file) {
    try {
      final j = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      me = j['me'] as String? ?? me;
      // An earlier build kept one theme: a layout, or a colour of the standard one.
      switch (j['theme']) {
        case 'grid-ui':
          layout = 'grid-ui';
        case 'night-ui':
          colour = 'night';
        case 'paper-ui':
          colour = 'paper';
      }
      layout = j['layout'] as String? ?? layout;
      colour = j['colour'] as String? ?? colour;
      names.addAll((j['names'] as Map<String, dynamic>? ?? const {}).cast<String, String>());
      vouched.addAll((j['vouched'] as List<dynamic>? ?? const []).cast<String>());
      linked.addAll((j['linked'] as Map<String, dynamic>? ?? const {}).cast<String, int>());
      links.addAll((j['links'] as Map<String, dynamic>? ?? const {}).cast<String, String>());
      rules.value = (j['rules'] as Map<String, dynamic>? ?? const {}).cast<String, bool>();
    } catch (_) {}
    rules.addListener(save);
  }
  void save() {
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode({'me': me, 'layout': layout, 'colour': colour, 'names': names, 'vouched': vouched, 'linked': linked, 'links': links, 'rules': rules.value}));
    } catch (_) {}
  }
}

/// The packages of the device's store, as the shell lists them, and its layouts: the UI packages that draw the
/// app's screens.
(List<Map<String, Object>>, List<Map<String, Object>>) storeListing(String? storeDir) {
  final pkgs = <Map<String, Object>>[], themes = <Map<String, Object>>[];
  if (storeDir == null) return (pkgs, themes);
  final all = PackageStore(Directory(storeDir)).all()..sort((a, b) => a.manifest.name.compareTo(b.manifest.name));
  for (final p in all) {
    final m = p.manifest;
    final ui = m.kind == PackageKind.ui;
    pkgs.add({
      'name': m.name,
      'version': m.version.toString(),
      'kind': ui ? 'ui' : 'logic',
      'what': ui ? 'draws ${m.draws}' : '${m.functions.length} functions',
      'hash': p.hash,
      'size': '${(p.bytes.length / 1024).ceil()} KB',
    });
    if (ui && m.draws == 'Screen') {
      final stem = m.name.endsWith('-ui') ? m.name.substring(0, m.name.length - 3) : m.name;
      final (title, line) = layoutTitles[m.name] ?? (stem.isEmpty ? m.name : stem[0].toUpperCase() + stem.substring(1), '');
      themes.add({'name': m.name, 'title': title, 'line': line});
    }
  }
  return (pkgs, themes);
}

/// How long the app waits to hear from a device she accepted by its link before it tells her that it cannot be
/// reached from her network.
const Duration reachWithin = Duration(seconds: 40);

/// The devices she accepted by their link and is not yet friends with, each with where it stands, for Home: not
/// heard from yet (`reaching`), not heard from within [reachWithin] (`unreachable`, which she may try again), or
/// heard from, the friendship on its way (`befriending`): it told her it knows her, asks her, or is nearby.
List<Map<String, Object>> joiningOf(UiRuntime home, Map<String, int> linked, String Function(String key) name, DateTime now) {
  final friends = connectedOf(home).toSet();
  final heard = <String>{};
  final v = home.bridge.construct(0)?.view;
  if (v is GList) {
    for (final m in v.items) {
      final args = ctorArgs(m).$2;
      if (args.length < 3) continue;
      final (f, xs) = ctorArgs(args[2]);
      if ((f == 'known' || f == 'acquaint' || f == 'befriend') && xs.length == 1) heard.add(displayText(xs.single));
    }
  }
  for (final c in home.bridge.constructs) {
    if (c.id == 0 || questionIn(c.view) == null) continue;
    final (f, xs) = ctorArgs(c.view);
    if ((f == 'from' || f == 'nearby') && xs.isNotEmpty) heard.add(displayText(xs[0]));
  }
  return [
    for (final MapEntry(:key, :value) in linked.entries)
      if (!friends.contains(key))
        if (heard.contains(key))
          {'id': key, 'name': name(key), 'state': 'befriending', 'line': 'Found it. Making friends…'}
        else if (now.difference(DateTime.fromMillisecondsSinceEpoch(value)) < reachWithin)
          {'id': key, 'name': name(key), 'state': 'reaching', 'line': 'Reaching it…'}
        else
          {
            'id': key,
            'name': name(key),
            'state': 'unreachable',
            'line': "Can't reach it from this network. Try mobile data, then Try again."
          }
  ];
}

/// The questions on Home that the person answered already by accepting a device by its link: its friend request
/// and Befriend on it nearby, each the construct and her answer.
List<(int, String)> answeredByLink(UiRuntime home, Set<String> linked) => [
      for (final c in home.bridge.constructs)
        if (c.id != 0 && questionIn(c.view) != null)
          if (ctorArgs(c.view) case ('from', [final k, ...]) when linked.contains(displayText(k)))
            (c.id, 'yes')
          else if (ctorArgs(c.view) case ('nearby', [final k, ...]) when linked.contains(displayText(k)))
            (c.id, 'befriend')
    ];

/// The person's world, the value the standard UI package draws the shell from.
String shellWorld(String me, UiRuntime home, List<ShellApp> apps,
    {String Function(String key)? nameOf,
    String Function(String app)? titleOf,
    List<String> about = const [],
    String key = '',
    String? linkHost,
    List<Map<String, Object>> layouts = const [],
    String layout = '',
    String colour = 'light',
    List<String> vouched = const [],
    List<Map<String, Object>> joining = const [],
    List<Map<String, Object>> packages = const [],
    List<Map<String, Object>> catalog = const [],
    Connections? net}) {
  String name(String k) => nameOf?.call(k) ?? (k.length > 12 ? '${k.substring(0, 8)}…' : k);
  final asked = homeAsks(home, name, linkHost: linkHost, title: (a) => [for (final x in apps) if (x.name == a) x.title].firstOrNull ?? titleOf?.call(a) ?? a);
  return jsonEncode({
    'key': key,
    'layouts': layouts,
    'layout': layout,
    'colors': [
      for (final (c, t) in colourChoices) {'name': c, 'title': t, 'line': ''}
    ],
    'color': colour,
    'vouched': [
      for (final k in vouched) {'id': k, 'name': name(k)}
    ],
    'packages': packages,
    'catalog': catalog,
    'kind': 'shell',
    'me': me,
    'people': [
      for (final k in connectedOf(home))
        {
          'id': k,
          'name': name(k),
          'waiting': 0,
          if (net != null) ...{'line': net.lineOf(k), 'on': net.pathsTo(k).isNotEmpty},
        }
    ],
    if (net != null)
      'net': {
        'line': [for (final w in net.ways) if (w.on) w.title].join(', '),
        'place': net.placeOpen ? 'open' : 'closed',
        'ways': [
          for (final w in net.ways)
            {'title': w.title, 'icon': switch (w.title) { 'Bluetooth' => 'ᛒ', 'Internet' => '◎', _ => '≋' }, 'line': w.line, 'on': w.on}
        ],
      },
    'contracts': [
      for (final a in apps)
        {
          'id': a.name,
          'name': a.title,
          'icon': a.icon,
          'waiting': waitingOn(a.screen),
          'line': switch (waitingOn(a.screen)) {
            0 => '',
            1 => '1 question waits for you',
            final n => '$n questions wait for you',
          },
        }
    ],
    'home': {...asked, 'joining': joining, 'waiting': (asked['asks'] as List).length + (asked['nearby'] as List).length},
    if (about.isNotEmpty) 'about': about,
  });
}

/// Back from an activity's page, the contract's own UI, to the shell's page it was opened from: what the app's own
/// header does with its back arrow ([ShellBack.of]).
class ShellBack extends InheritedWidget {
  final VoidCallback back;
  const ShellBack({super.key, required this.back, required super.child});
  static VoidCallback? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ShellBack>()?.back;
  @override
  bool updateShouldNotify(ShellBack old) => false;
}

/// The shell: the standard UI package's drawing of [world] at the person's place in it, with [slots], the
/// screens it leaves room for, by their index, built when shown.
class GrassrootsShell extends StatefulWidget {
  final UiHost standard;
  final String Function() world;
  final Widget Function(int index) slot;

  /// Told the slots the person opens, by index: the host begins an activity she opens for the first time.
  final void Function(int index)? onOpen;

  /// Told what the person's taps pick: a request for the super-app's program ([requestOfPick]).  It may name the page
  /// to go to after it, as an app's page after inviting someone to it; null stays where she is.
  final String? Function(String pick)? onPick;

  /// The UI style's lines, the package's settings.
  final String style;
  const GrassrootsShell(
      {super.key,
      required this.standard,
      required this.world,
      required this.slot,
      this.onOpen,
      this.onPick,
      this.style = ''});

  @override
  State<GrassrootsShell> createState() => _GrassrootsShellState();
}

class _GrassrootsShellState extends State<GrassrootsShell> {
  String _at = 'home';

  /// How far the page is scrolled, where it scrolls; a new page starts at its top.
  int _scroll = 0;
  int _most = 0;

  late final VoidCallback _noBack;

  @override
  void initState() {
    super.initState();
    _noBack = BackSteps.add(_up);
  }

  @override
  void dispose() {
    _noBack();
    super.dispose();
  }

  /// One page up; false on the page the app opens on.
  bool _up() {
    if (_at == 'home') return false;
    setState(() {
      final up = _at.split('/')..removeLast();
      _at = up.isEmpty ? 'home' : up.join('/');
      _scroll = 0;
    });
    return true;
  }

  void _tap(String world, int w, int h, Offset p) {
    final TapResult r;
    try {
      r = widget.standard.tap(world, _at, w, h, p.dx.floor(), p.dy.floor(), style: widget.style, scroll: _scroll);
    } on Exception {
      return;
    }
    switch (r) {
      case TapSelect(:final selection):
        setState(() {
          _at = selection.isEmpty ? 'home' : selection;
          _scroll = 0;
        });
      case TapPick(:final value):
        final to = widget.onPick?.call(value);
        if (to != null) {
          setState(() {
            _at = to;
            _scroll = 0;
          });
        }
      case TapNothing() || TapSlot():
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.titleMedium ?? DefaultTextStyle.of(context).style;
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth.floor(), h = box.maxHeight.floor();
      final world = widget.world();
      List<DrawOp> ops;
      try {
        ops = widget.standard.draw(world, _at, w, h, style: widget.style);
      } on Exception catch (e) {
        // A screen the package cannot draw is blank: said in the log, for whoever looks.
        debugPrint('[ui] not drawn: $e');
        ops = const [];
      }
      _most = scrollOf(ops)?.most ?? 0;
      if (_scroll > _most) _scroll = _most;
      final slots = ops.whereType<SlotOp>().toList();
      for (final s in slots) {
        WidgetsBinding.instance.addPostFrameCallback((_) => widget.onOpen?.call(s.index));
      }
      return Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            key: const ValueKey('shell'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _tap(world, w, h, d.localPosition),
            onVerticalDragUpdate: _most == 0
                ? null
                : (d) => setState(() => _scroll = (_scroll - d.delta.dy.round()).clamp(0, _most)),
            child: CustomPaint(painter: DisplayListPainter(ops, text, scroll: _scroll, onTap: (at) => _tap(world, w, h, at))),
          ),
        ),
        for (final s in slots)
          Positioned(
            key: ValueKey('shell:slot:${s.index}'),
            left: s.x.toDouble(),
            top: s.y.toDouble(),
            width: s.w.toDouble(),
            height: s.h.toDouble(),
            child: ShellBack(
                back: _up,
                child: widget.slot(s.index)),
          ),
      ]);
    });
  }
}
