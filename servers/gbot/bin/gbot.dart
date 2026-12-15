/// The Grassroots Bot on a server: the Grassroots App's agent (programs/social/graph/core) in a SuperAppHost over
/// the headless layer, its person the bot's script (glp_multiagent/lib/grassroots_bot.dart).  To everyone else it
/// is a person like any other, by its key; it is not attested, having no secure element, so a person meets it
/// only after accepting it (More, "Accept a device without proof": vouch(K), channels.glp).  It makes an
/// invitation link, a new one every 45 minutes, since a link expires an hour after it is made.
///
///   dart run bin/gbot.dart --programs <programs> --data <dir> --port <port>
///
/// --programs: the programs tree, with chess.glpw in social/graph/core and the chess package in
/// gce/chess/store; it is copied into --data with each text file's line ends made LF, which GLP's linker needs (Git
/// on Windows may check out CRLF).  --port: a page on 127.0.0.1:<port>, the bot's key, its link, what it did.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:glp_packages/glp_packages.dart';
import 'package:glp_runtime/multiagent/agent_state_store.dart';
import 'package:glp_runtime/multiagent/glp_network.dart' show Application;
import 'package:glp_runtime/packages/package_channel.dart';
import 'package:grassroots_networking_core/grassroots_networking_core.dart' hide Application;
import 'package:grassroots_networking_core/src/headless/identity_file.dart';

// By relative paths, so that a plain Dart package with no Flutter runs them: none of them reaches Flutter.
import '../../../networking/glue/lib/headless_glp_network.dart';
import '../../../glp_multiagent/lib/grassroots_bot.dart';
import '../../../glp_multiagent/lib/manifests/superapp_ui.dart';
import '../../../glp_multiagent/lib/superapp_host.dart';
import '../../../glp_multiagent/lib/ui_runtime/bridge.dart' show questionAt;
import '../../../glp_multiagent/lib/ui_runtime/term.dart';

/// The chess package, by name and hash, as the Chess contract names it (programs/gce/chess/Chess-functions.glp).
const String chess = 'chess@fa576538de0de0c1b2634077ffd947801318cbca09ab82a85ab51681fc66e0db';

String _state = 'starting';
String? _key, _link;

/// Asks the bot's program for a new invitation link, once the bot runs (the page's /newlink).
bool Function()? _newLink;
final List<String> _log = [];

void _line(String l) {
  final t = '${DateTime.now().toUtc().toIso8601String().substring(0, 19)} $l';
  stdout.writeln(t);
  _log.add(t);
  if (_log.length > 500) _log.removeAt(0);
}

Future<void> main(List<String> argv) async {
  String? opt(String name) {
    final i = argv.indexOf('--$name');
    return i >= 0 && i + 1 < argv.length ? argv[i + 1] : null;
  }

  final port = int.tryParse(opt('port') ?? '');
  if (port != null) {
    final page = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    page.listen((req) {
      if (req.uri.path.endsWith('newlink')) {
        // A new link without a restart: a restart from saved state loses the bot's Chess (see the log).
        req.response.headers.contentType = ContentType.json;
        final asked = _newLink?.call() ?? false;
        _line('BOT asked for a new invitation link from the page: $asked');
        req.response.write(jsonEncode({'asked': asked}));
      } else if (req.uri.path.endsWith('status.json')) {
        req.response.headers.contentType = ContentType.json;
        req.response.write(const JsonEncoder.withIndent(' ').convert({'state': _state, 'key': _key, 'link': _link, 'log': _log}));
      } else {
        req.response.headers.contentType = ContentType.html;
        req.response.write(_page());
      }
      req.response.close();
    });
  }
  try {
    // What the layer prints goes on the page too, a handshake's retransmissions counted rather than each shown: they
    // tell whether the rendezvous server and the phones answer.
    var retransmits = 0;
    await runZoned(() => _run(opt('programs'), opt('data') ?? 'gbot-data'),
        zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) {
      if (line.contains('Retransmitting handshake')) {
        if (++retransmits % 50 == 1) _line('LAYER handshake retransmissions so far: $retransmits ($line)');
        return;
      }
      _line('LAYER $line');
    }));
  } catch (e, st) {
    _state = 'stopped: $e';
    _line('STOPPED $e ${st.toString().split('\n').take(6).join(' | ')}');
    // The page stays a minute, for the fault to be read; the server's runner starts the bot again.
    await Future<void>.delayed(const Duration(minutes: 1));
    exit(2);
  }
}

Future<void> _run(String? programsArg, String dataArg) async {
  if (programsArg == null) throw ArgumentError('--programs is needed');
  final data = Directory(dataArg)..createSync(recursive: true);
  final sep = Platform.pathSeparator;
  final programs = '${data.absolute.path}${sep}programs';
  _state = 'copying the programs';
  await _copyLf(Directory(programsArg).absolute, Directory(programs));
  final core = [programs, 'social', 'graph', 'core'].join(sep);
  final store = [programs, 'gce', 'chess', 'store'].join(sep);
  connectPackageStore(store);

  _state = 'loading libsodium';
  final sodium = await initHeadlessSodium();
  _state = 'starting the network layer';
  final identity = await loadOrCreateIdentity('${data.path}${sep}identity.json');
  final layer = HeadlessGrassrootsNetwork(
    identity: identity,
    sodium: sodium,
    outboundQueueStore: FileOutboundQueueStore('${data.path}${sep}queue.json'),
  );
  final network = HeadlessGlpNetwork(layer);
  // A server has no attestation of the app it runs: the bot names its own, version 1, the earliest the Grassroots
  // App is compatible with (place.glp, earliest/1), so that its channels' version step passes.
  const botApp = Application(developer: 'bot', name: 'grassroots.bot', version: 1);
  final host = SuperAppHost(
    agentId: 'bot',
    program: core,
    rootSelfGlpPath: '$programs${sep}self.glp',
    network: network,
    manifest: superappManifest,
    services: readServices(core),
    stateStore: FileAgentStateStore('${data.path}${sep}state.bin'),
    installedApp: botApp,
  );
  host.onOutput = (l) {
    if (l.startsWith('[ERROR]')) _line(l);
  };
  host.agent.onPeerConnected = (pk, underlay, _) => _line('CONNECTED ${pk.hex} ${underlay.name}');
  if (!await layer.start()) throw StateError('could not bind the UDP port');
  _state = 'starting the agent';
  await host.start();
  _key = network.getIdentity().hex;
  _line('READY ${layer.boundPort} $_key');

  final bot = GrassrootsBot(host, core: core, chess: chess, packages: PackageHost(PackageStore(Directory(store)), null))
    ..onAct = ((w) {
      if (w.startsWith('LINK ')) _link = w.substring(5).trim();
      _line('BOT $w');
    });
  bot.start();
  _state = 'running';

  // The keys the bot accepts without proof, a line each in accept.txt beside its data: a test person's headless
  // agent, which has no attestation as a phone has.  Read again every 20 seconds, a key added being accepted then.
  final accept = File('${data.path}${sep}accept.txt');
  final accepted = <String>{};
  Timer.periodic(const Duration(seconds: 20), (_) {
    if (!accept.existsSync()) return;
    for (final k in accept.readAsLinesSync().map((l) => l.trim()).where((l) => RegExp(r'^[0-9a-f]{64}$').hasMatch(l))) {
      if (accepted.add(k)) _line('BOT accepts $k: ${_request(host, GStruct('vouch', [GAtom(k)]))}');
    }
  });

  _newLink = () => _request(host, const GAtom('invite_link'));

  // A new invitation link every 45 minutes, one expiring an hour after it is made; and one at once after a new
  // friend, a link admitting one first contact only.
  Timer.periodic(const Duration(minutes: 45), (_) {
    _line('BOT asked for a new invitation link: ${_request(host, const GAtom('invite_link'))}');
  });
  var friends = bot.friends.length;
  Timer.periodic(const Duration(seconds: 5), (_) {
    final now = bot.friends.length;
    if (now > friends) {
      _line('BOT has a new friend; asked for a new invitation link: ${_request(host, const GAtom('invite_link'))}');
    }
    friends = now;
  });
  // Its state saved every few minutes, so that a restart goes on with its friends and games.
  // A save is the platform's suspension (AgentRuntime.save: the agent takes no event until it resumes), so the bot
  // resumes at once after each: without it the bot stopped answering three minutes after it started.
  Timer.periodic(const Duration(minutes: 3), (_) async {
    await host.save();
    await host.resume();
  });
  await Completer<void>().future;
}

/// Ask the super-app's program [r], on its request form: the question of the stream of requests, at its tail after
/// the requests already made.  False where none is open.
bool _request(SuperAppHost host, GTerm r) {
  for (final c in host.ui.bridge.constructs) {
    if (ctorArgs(c.widget).$1 != 'input_box') continue;
    var v = c.view;
    while (v is GStruct && v.functor == '.' && v.args.length == 2) {
      v = v.args[1];
    }
    final p = questionAt(v);
    if (p == null) continue;
    host.ui.bridge.grant(c.id, p, r);
    return true;
  }
  return false;
}

/// [from] copied into [to], each text file's line ends made LF.
Future<void> _copyLf(Directory from, Directory to) async {
  if (to.existsSync()) to.deleteSync(recursive: true);
  for (final e in from.listSync(recursive: true)) {
    if (e is! File) continue;
    final rel = e.path.substring(from.path.length + 1);
    final out = File('${to.path}${Platform.pathSeparator}$rel')..parent.createSync(recursive: true);
    final text = rel.endsWith('.glp') || rel.endsWith('.vglp') || rel.endsWith('.json') || rel.endsWith('.txt');
    if (text) {
      out.writeAsStringSync(e.readAsStringSync().replaceAll('\r\n', '\n'));
    } else {
      e.copySync(out.path);
    }
  }
}

String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

String _page() => '''<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Grassroots Bot</title>
<style>body{font-family:system-ui,sans-serif;max-width:640px;margin:24px auto;padding:0 16px;color:#111}
code{word-break:break-all;background:#f3f4f6;padding:2px 4px;border-radius:4px}button{margin:6px 0;padding:8px 14px;border-radius:18px;border:0;background:#0f8a4a;color:#fff;font-size:15px}
.mut{color:#6b7280;font-size:14px}li{margin:6px 0}pre{font-size:11px;white-space:pre-wrap;color:#374151}</style></head><body>
<h2>Grassroots Bot</h2>
<p class="mut">A person on the Grassroots network whose person is a script, run on Nimrod Talmon's server at Ben-Gurion University. It plays Chess with its friends: legal moves, found by the chess package. State: ${_esc(_state)}.</p>
<ol>
<li>Copy its key: <button onclick="navigator.clipboard.writeText('${_esc(_key ?? '')}')">Copy key</button><br><code>${_esc(_key ?? '…')}</code></li>
<li>In the Grassroots App: More, then "Accept a device without proof", and paste the key. A server cannot prove its app, so you accept it yourself.</li>
<li>Copy its invitation link: <button onclick="navigator.clipboard.writeText('${_esc(_link ?? '')}')">Copy link</button></li>
<li>In the app: Add someone, then "Open a link you got": Paste. The bot says yes.</li>
<li>Get Chess and invite the bot. It comes to know you there, befriends you and offers a game, you white: say yes, and move.</li>
</ol>
<p class="mut">What it did lately:</p><pre>${_esc(_log.reversed.take(30).join('\n'))}</pre>
</body></html>''';
