/// The Grassroots App in a browser (fork prototype, not for the papers): the same program, the same screens and the
/// same device as on a phone (grassroots_shell.dart), its files in memory and its state in the browser's storage
/// (web/web_files.dart), and every message through the relay (relayed_network.dart, web/web_network.dart).
///
///     flutter build web --wasm --pwa-strategy=none -t lib/main_web.dart
///
/// The page's address may name the person, `?as=bob`, so that one browser holds two (each kept apart), and start
/// over, `?new`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:glp_runtime/multiagent/glp_network.dart' show Application, PubKey;
import 'package:glp_runtime/multiagent/simulation_network.dart' show generateKeyPair;
import 'package:web/web.dart' as web;

import 'app_home.dart';
import 'grassroots_shell.dart';
import 'manifests/superapp_ui.dart';
import 'relayed_network.dart';
import 'superapp_described.dart';
import 'superapp_host.dart';
import 'ui_runtime/agent_surface.dart';
import 'ui_runtime/described_names.dart';
import 'ui_runtime/look.dart';
import 'ui_runtime/plain_look.dart';
import 'ui_runtime/routing.dart';
import 'ui_runtime/term.dart' show keyName;
import 'web/web_files.dart';
import 'web/web_network.dart';

/// Whether the page was asked to start over (`?new`): the agent's state in the database is forgotten too.
bool _fresh = false;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  plainLook.value = true;
  keyName = personName;
  final q = Uri.base.queryParameters;
  WebKept.scope = (q['as'] ?? '').replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
  if (q.containsKey('new')) {
    WebKept.clear();
    _fresh = true;
  }
  useMemoryFiles();
  runApp(const WebApp());
  // The page's own line, which said the app was opening, goes.
  web.document.getElementById('loading')?.remove();
}

class WebApp extends StatelessWidget {
  const WebApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Grassroots',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, fontFamily: 'Roboto'),
        home: const _Frame(child: WebScreen()),
      );
}

/// On a wide screen the app is drawn as a phone, in the middle; on a phone's screen it fills it.
class _Frame extends StatelessWidget {
  final Widget child;
  const _Frame({required this.child});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    if (size.width < 600) return Scaffold(body: SafeArea(child: child));
    final h = (size.height - 48).clamp(560.0, 900.0);
    return Scaffold(
      backgroundColor: const Color(0xFF1F2430),
      body: Center(
        child: Container(
          width: h * .48,
          height: h,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(44), boxShadow: const [
            BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 12)),
          ]),
          child: ClipRRect(borderRadius: BorderRadius.circular(34), child: Material(child: child)),
        ),
      ),
    );
  }
}

class WebScreen extends StatefulWidget {
  const WebScreen({super.key});
  @override
  State<WebScreen> createState() => _WebScreenState();
}

class _WebScreenState extends State<WebScreen> {
  String _status = 'Starting…';
  SuperAppHost? _host;
  AppHome? _appHome;
  RelayedGlpNetwork? _relay;
  ContractLook? _look;
  Looks? _looks;
  CarriedDescriptions _described = CarriedDescriptions.none;

  /// The person's routing rules (ui_runtime/routing.dart).
  RoutingRules _rules = RoutingRules();
  Timer? _saver;
  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _saver?.cancel();
    _life?.dispose();
    _appHome?.dispose();
    _relay?.dispose();
    _host?.dispose();
    super.dispose();
  }

  void _say(String s) {
    if (mounted) setState(() => _status = s);
  }

  /// The person's key pair: kept in the browser, made at the first start.
  ({PubKey pub, Uint8List priv}) _keyPair() {
    final kept = WebKept.get('key');
    if (kept != null) {
      try {
        // An Ed25519 private key of 64 bytes is its seed and then its public key.
        final priv = Uint8List.fromList(base64Decode(kept));
        if (priv.length == 64) return (pub: PubKey.fromList(priv.sublist(32)), priv: priv);
      } catch (_) {}
    }
    final kp = generateKeyPair();
    WebKept.set('key', base64Encode(kp.priv));
    return kp;
  }

  Future<void> _start() async {
    try {
      _say('Getting your phone ready…');
      final root = await layOutBundle(progress: (d, n) => _say('Getting your phone ready… ${(100 * d / n).round()}%'));
      final programs = File(root).parent.path;
      final core = '$programs/social/graph/core';
      try {
        _looks = await Looks.read(root);
        _look = _looks!.of(superappContract);
      } catch (_) {}
      try {
        _described = CarriedDescriptions.read(programs);
      } catch (_) {}
      final kp = _keyPair();
      final read = RelayConfig.read(core);
      // The page is served beside the relay (talmonlab: /grassroots/web/ and /gasrelay/), so it is asked at the
      // page's own origin, and the browser asks no leave of another.
      // A tester may name more peers, `?peer=<key>`, a bot of their own.
      final more = Uri.base.queryParametersAll['peer'] ?? const <String>[];
      // The bot served beside the page says its key on its page (/appbot/).
      final served = read == null ? null : await withServedBot(read, page: Uri.base.resolve('/appbot/'));
      final config = served == null ? null : RelayConfig(Uri.base.resolve(served.relay.path), [...served.peers, ...more], served.names);
      if (config != null) PersonNames.names.addAll(config.names);
      final inner = WebNetwork(kp.pub, kp.priv);
      if (_fresh) await WebStateStore.forget();
      final store = await WebStateStore.open();
      // A browser has no attestation of the app it runs: the web app names itself, its version the build's, and
      // the relay reports every peer as running an app of that version, unverified (layer 2).
      const webApp = Application(developer: 'web', name: 'grassroots.web', version: 1);
      final relay = config == null ? null : RelayedGlpNetwork(inner, config, relayAll: true, peerApplication: webApp);
      _relay = relay;
      // The relay's events in the browser's console, for whoever looks.
      relay?.onLog = (l) => debugPrint('RELAY $l');
      final host = SuperAppHost(
        agentId: 'person',
        program: core,
        rootSelfGlpPath: root,
        network: relay ?? inner,
        manifest: superappManifest,
        services: readServices(core),
        stateStore: store,
        installedApp: webApp,
      );
      // What the agent says, and what home does for the person, in the browser's console.
      host.onOutput = (l) => debugPrint('AGENT $l');
      if (Uri.base.queryParameters.containsKey('trace')) {
        host.onLog = (tag, m) {
          if (RegExp(r'nearby|presence|MAD').hasMatch(m)) debugPrint('TRACE $tag ${m.length > 300 ? m.substring(0, 300) : m}');
        };
      }
      host.onUserOutput = (t) => debugPrint('USER ${t.toString().substring(0, t.toString().length.clamp(0, 300))}');
      host.ui.onChange = () {
        if (mounted) setState(() {});
      };
      _say('Starting your agent…');
      await host.start();
      relay?.start();
      // The person's routing rules, kept in the browser's storage, and the script that follows them in the apps she
      // opens (ui_runtime/routing.dart); nothing is taken for her unless she chose it.
      _rules = RoutingRules.fromJson(WebKept.get('rules')).keptBy((j) => WebKept.set('rules', j));
      final routing = RoutingScript(_rules);
      final home = AppHome(host)
        ..onAct = (w) {
          debugPrint('HOME $w');
        }
        ..afterTick = () {
          routing.runAll(host.apps, _described.byApp, together: _appHome?.together);
        };
      home.start();
      _appHome = home;
      // The agent's state is kept when the page is hidden or left, as a phone keeps it when the app goes to the
      // background (the running mark cleared, so that the next start is not taken for a crash, which retires every
      // link); it takes events again when the page is seen again.  And every minute, in case the browser ends the
      // page with no word.
      var hidden = false;
      void hide() {
        if (hidden) return;
        hidden = true;
        debugPrint('PAGE hidden: saving');
        unawaited(host.save().then((ok) => debugPrint('PAGE saved: $ok')));
      }
      void show() {
        if (!hidden) return;
        hidden = false;
        unawaited(host.resume());
      }
      web.document.addEventListener(
          'visibilitychange', ((web.Event _) => web.document.visibilityState == 'hidden' ? hide() : show()).toJS);
      web.window.addEventListener('pagehide', ((web.Event _) => hide()).toJS);
      _saver = Timer.periodic(const Duration(minutes: 1), (_) {
        if (!hidden) unawaited(host.save().then((_) => host.resume()));
      });
      setState(() => _host = host);
    } catch (e, st) {
      _say('Could not start: $e\n${st.toString().split('\n').take(4).join('\n')}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final host = _host;
    if (host == null) {
      return Center(
          child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(_status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
      ));
    }
    final system = AgentSurface(agentId: 'person', runtime: host.ui, bare: true);
    return GrassrootsShell(
      host: host,
      described: _described,
      rules: _rules,
      appHome: true,
      looks: _looks,
      reach: _relay?.greet,
      system: _look == null ? system : Theme(data: _look!.theme(), child: system),
    );
  }
}
