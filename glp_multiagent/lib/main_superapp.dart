/// The Grassroots App on a phone: the person's own agent over the real
/// network, Bluetooth, the local network and the Internet (GSA paper, Section 2 and
/// Appendix "The Operating System").
///
/// The app makes or reads the agent's key pair and instantiates the
/// networking layer with it, PAN, LAN and WAN (phone_network.dart); the agent runs
/// `programs/social/graph/core` from every agent's initial goal, and at its
/// first start the app sends on the person channel the act that starts the
/// Grassroots App, `superapp(Me, [])` (superapp_host.dart; GSA paper,
/// Appendix, "Boot"; IGLP, Implementation Notes, "Boot").  The person sees
/// home, the Grassroots App's own person interface, as the bridge draws the
/// constructs of its questions, and the thread of what the agent tells them:
/// opening the place (GPE:1), the persons nearby they come to know by an
/// encounter (GPE:2), and befriending (GSG:1) by picking a person nearby on
/// home's card for them, no key typed.
///
/// A debuggable build, built with the Dart define `GLP_DEBUGLOG=<password>`,
/// reports everything the app does to the log service
/// (GLP/phones/docs/debugging.md, "The phone side"; lib/debuglog/); a build
/// without it reaches none of that code, [debugLogOn] being a constant.
///
/// A scripted build runs the same app with a scripted person in place of the
/// person on the screen ([GrassrootsApp.script]; main_scripted.dart).
///
/// An invitation link the person tapped, which the phone hands the app, is
/// the person's act: the app sends on the person channel the act that opens
/// the link, as if the person had entered its text (IGLP, Implementation
/// Notes, "Boot"; invitation_link.dart).  A scripted build's person is its
/// script, and it takes no such act.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_cards.dart';
import 'app_identity.dart' show installedApp;
import 'connections.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:glp_runtime/multiagent/agent_state_store.dart';
import 'package:glp_runtime/wire/artefact.dart' show Artefact;
import 'package:path_provider/path_provider.dart';

import 'debuglog/app_reporting.dart';
import 'debuglog/device.dart' show buildCommit;
import 'glp_sources.dart';
import 'grassroots_shell.dart';
import 'invitation_link.dart';
import 'manifests/superapp_ui.dart';
import 'phone_network.dart';
import 'save_on_back.dart';
import 'saved_identity.dart';
import 'scripted_person.dart';
import 'superapp_apps.dart';
import 'superapp_host.dart';
import 'ui_runtime/agent_surface.dart';
import 'ui_runtime/app_screen.dart';
import 'ui_runtime/described.dart';
import 'ui_runtime/named_widgets.dart' show deviceNames;
import 'ui_runtime/look.dart';
import 'ui_runtime/term.dart';
import 'ui_runtime/plain_look.dart';

/// The persona's name in the seed of the agent's key pair, made once at the
/// first start (IGLP, Implementation Notes, "Boot").
const String _persona = 'person';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The app opens with the program's names in words; the bar's button shows
  // them as the program writes them (ui_runtime/plain_look.dart).
  plainLook.value = true;
  // Before runApp, so that the addresses the phone hands the app reach the
  // links before the app's navigator (invitation_link.dart, [InvitationLinks.listen]).
  runApp(GrassrootsApp(links: InvitationLinks.listen()));
}

class GrassrootsApp extends StatelessWidget {
  const GrassrootsApp({super.key, this.script, this.links});

  /// A scripted build's person, made when the app starts, where a fault in
  /// the build's defines is the app's to report; null, and the person is on
  /// the screen.
  final ScriptedPerson Function()? script;

  /// The invitation links the phone hands the app, each sent as the person's
  /// act that opens it; null, and none is taken.
  final InvitationLinks? links;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Grassroots',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true),
        home: GrassrootsScreen(script: script, links: links),
      );
}

class GrassrootsScreen extends StatefulWidget {
  const GrassrootsScreen({super.key, this.script, this.links});

  /// [GrassrootsApp.script].
  final ScriptedPerson Function()? script;

  /// [GrassrootsApp.links].
  final InvitationLinks? links;
  @override
  State<GrassrootsScreen> createState() => _GrassrootsScreenState();
}

class _GrassrootsScreenState extends State<GrassrootsScreen> {
  PhoneNetwork? _net;
  SuperAppHost? _host;
  String _status = 'Starting…';

  /// The reporter and its reader of the screen, in a debuggable build; null
  /// otherwise.  Every use of them is behind the constant [debugLogOn], so
  /// that a build without `GLP_DEBUGLOG` keeps none of the reporter's code.
  DebugReporter? _reporter;
  ScreenReporter? _screen;
  AppLifecycleListener? _lifecycle;

  /// The app's going to the background, on which the agent's state is saved
  /// (IGLP d70ec2e, Implementation Notes, "Persistence": the runtime keeps
  /// the state "saving it when the application goes to the background, which
  /// the platform announces before it may kill the application, and at no
  /// other time"): `AppLifecycleState.paused`.
  AppLifecycleListener? _background;

  /// The person's screen, which a debuggable build reads as text.
  final GlobalKey _surface = GlobalKey();

  /// The look of the Grassroots App's contract, once read; null until then.
  ContractLook? _look;

  /// The device's UI packages, which the UI styles name; the cards the mini-apps' screens are drawn by
  /// (app_cards.dart), once read.
  Pictures? _pictures;
  AppCards? _cards;

  /// The standard UI package, which draws the app's own screens (grassroots_shell.dart), where the device holds
  /// it; the looks of the contracts, whose icons it shows.
  UiHost? _standard;
  Looks? _looks;

  /// The app's About page, what this build is and what in it is grassroots (programs/gce/ui/about.txt).
  List<String> _about = const [];

  /// What the person set on this phone alone (grassroots_shell.dart): her own name, the names she gave others,
  /// her theme; the device's store, listed; and her key.
  ShellSettings? _settings;

  /// The apps the app carries, which the store offers (programs/gce/ui/catalog.json), and the directory of their
  /// certified artefacts.
  List<Map<String, dynamic>> _catalog = const [];
  String? _core;
  String? _storeDir;
  String _key = '';

  /// The mini-apps begun here, once each, when the person first opens one.
  final Set<String> _begun = {};

  /// The app's own line, reported in a debuggable build.
  void _setStatus(String status) {
    _status = status;
    if (debugLogOn) _reporter?.event('app', 'status', {'line': status});
  }

  /// An exception the app catches, reported in a debuggable build.
  void _caught(Object e, StackTrace stack) {
    if (debugLogOn) {
      _reporter?.event('app', 'exception', {'error': e.toString(), 'stack': stack.toString()});
    }
  }

  /// In a debuggable build, the screen read as text once the frame being
  /// built is drawn.
  void _screenChanged() {
    if (debugLogOn) _screen?.afterFrame(() => _surface.currentContext!);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _joining?.cancel();
    _layerChanges?.cancel();
    _redraw?.cancel();
    _background?.dispose();
    _host?.dispose();
    _net?.dispose();
    if (debugLogOn) {
      _lifecycle?.dispose();
      _reporter?.close();
    }
    super.dispose();
  }

  Future<void> _start() async {
    if (debugLogOn && _reporter == null) {
      // made once, so a second _start does not open a second reporter
      final reporter = await startDebugReporter();
      if (reporter != null) {
        _reporter = reporter;
        _screen = ScreenReporter(reporter);
        _lifecycle = reportLifecycle(reporter);
      }
    }
    try {
      final make = widget.script;
      final script = make?.call();
      if (debugLogOn && script != null) {
        _reporter?.event('app', 'script', {'mode': script.mode, 'known': script.known});
      }
      final glp = await resolveGlpPaths();
      // The look the person's screen is drawn in, its contract's
      // ([superappContract]); a fault in reading it leaves the screen in the
      // plain theme and is reported, and the agent starts all the same.
      Looks? looks;
      try {
        looks = await Looks.read(glp.rootSelfGlp);
        _look = looks.of(superappContract);
      } catch (e, stack) {
        _caught(e, stack);
      }
      // The device's UI packages, and the cards of the mini-apps' screens.
      try {
        if (glp.storeDir != null) _pictures = Pictures(glp.storeDir!);
        _cards = AppCards.readSync(glp.rootSelfGlp, pictures: _pictures, looks: looks, onFault: _caught);
        _storeDir = glp.storeDir;
        _settings = ShellSettings(File('${(await getApplicationSupportDirectory()).path}/shell.json'));
        _standard = _pictures?.of(_settings!.layout) ?? _pictures?.of('standard-ui');
        // The names she gave the persons she knows, shown in every app's screens.
        deviceNames = (k) => _settings?.names[k];
        if (_settings!.linked.isNotEmpty) {
          _watchJoining();
        }
        _looks = looks;
        final about = File('${File(glp.rootSelfGlp).parent.path}/gce/ui/about.txt');
        if (about.existsSync()) _about = about.readAsLinesSync();
        final catalog = File('${File(glp.rootSelfGlp).parent.path}/gce/ui/catalog.json');
        if (catalog.existsSync())
          _catalog = (jsonDecode(catalog.readAsStringSync()) as List).cast<Map<String, dynamic>>();
        _core = glp.coreDir;
      } catch (e, stack) {
        _caught(e, stack);
      }
      final reporter = debugLogOn ? _reporter : null;
      final net = await PhoneNetwork.open(
          persona: _persona,
          askNewIdentity: _askNewIdentity,
          middleware: debugLogOn && reporter != null ? [layerActions(reporter)] : const []);
      _net = net;
      _watchLayer(net);
      _key = net.key.hex;
      if (debugLogOn) reporter?.setPhone(net.key.hex);
      // The agent's local state is kept across the termination of the app by
      // a store in the app's own directory, which the person does not see
      // (IGLP, Implementation Notes, "Persistence": "a store the host gives
      // it"): a launch after the first goes on from it.  A scripted build
      // keeps its agent's state apart, one store for each scripted person.
      final support = await getApplicationSupportDirectory();
      final kept = script == null ? _persona : '$_persona-${script.mode}';
      final store = FileAgentStateStore(
          '${agentsDirectory(support).path}/$kept.state');
      // The app installed, as the platform names it, which the runtime keeps
      // with the program and self_app/2 assigns (app_identity.dart).  On a
      // phone an app always names its identity: where the platform names
      // none, installedApp throws, and the app does not start, its status
      // the reason.
      final installed = await installedApp();
      final host = SuperAppHost(
        agentId: _persona,
        program: glp.coreDir,
        rootSelfGlpPath: glp.rootSelfGlp,
        network: debugLogOn && reporter != null ? ReportingGlpNetwork(net.network, reporter) : net.network,
        manifest: superappManifest,
        services: readServices(glp.coreDir),
        firstAct: script?.firstAct,
        stateStore: store,
        installedApp: installed,
      );
      if (debugLogOn) {
        final screen = _screen;
        if (reporter != null && screen != null) {
          reportHost(reporter, host, screen);
        }
      }
      host.onAppsChange = () {
        if (mounted) setState(() {});
      };
      host.ui.onChange = () {
        // A link the phone handed the app is sent once the request form is
        // on the screen (invitation_link.dart).
        widget.links?.deliver(host.ui.bridge);
        _tellNotices(host);
        _answerByLink(host);
        if (mounted) setState(() {});
        _screenChanged();
      };
      host.onOutput = (line) {
        if (debugLogOn) reporter?.runtimeOutput(line);
        if (line.startsWith('[ERROR]') && mounted) {
          setState(() => _setStatus(line));
        }
      };
      setState(() {
        _host = host;
        _setStatus(net.transports ? 'Ready' : 'Ready, with neither Bluetooth nor the local network');
      });
      // The agent's state is saved when the app goes to the background, and
      // at no other time: a phone ends an application in the background with
      // no notice, so the save there makes the end a graceful exit (IGLP
      // eb40e65, Implementation Notes, "Persistence", When; [SuperAppHost.save]).
      // A crash erases the local state: the agent restarts afresh, under the
      // same key pair, in the next incarnation (Persistence, Restart).
      _background = AppLifecycleListener(onStateChange: (state) {
        if (state == AppLifecycleState.paused) {
          host.save().catchError((Object e, StackTrace stack) {
            _caught(e, stack);
            return false;
          });
        } else if (state == AppLifecycleState.resumed) {
          // The suspension ends: the agent takes events again, and the
          // running mark is set (IGLP db0a117, Persistence, When).
          host.resume().catchError((Object e, StackTrace stack) {
            _caught(e, stack);
          });
        }
      });
      try {
        await host.start();
      } finally {
        // The layer attests the version of the app whose program the agent
        // runs, which the runtime decided at its start (IGLP, Implementation
        // Notes, "The contract"); no session was attested before it.
        await net.attestation.give(host.agent.runningApp);
      }
      if (mounted) setState(() {});
      _screenChanged();
    } on SavedIdentityRefused catch (e, stack) {
      _caught(e, stack);
      if (mounted) setState(() => _setStatus('$e'));
    } catch (e, stack) {
      _caught(e, stack);
      if (mounted) setState(() => _setStatus('Error: $e'));
    }
  }

  /// Home's own screen, as the super-app's program draws it: its questions, trust and install among them.
  Widget _homeSurface(SuperAppHost host) => _look == null
      ? AgentSurface(agentId: _persona, runtime: host.ui)
      : Theme(data: _look!.theme(), child: AgentSurface(agentId: _persona, runtime: host.ui, icon: _look!.icon));

  /// The app's own screens drawn by the standard UI package: each installed mini-app an activity, its page
  /// the mini-app's screen, drawn from its description where it carries one; and home's own questions.
  Widget _shell(SuperAppHost host, UiHost standard) {
    List<ShellApp> apps() => [
          for (final e in host.apps.entries)
            (
              name: e.key,
              title: carriedTitles[e.key] ?? e.key,
              icon: _looks?.of(carriedTitles[e.key] ?? e.key).icon ?? '•',
              screen: e.value
            )
        ];
    return GrassrootsShell(
      standard: standard,
      world: () {
        final (pkgs, themes) = storeListing(_storeDir);
        final st = _settings;
        return shellWorld(st?.me ?? 'Me', host.ui, apps(),
            about: _about,
            key: _key,
            linkHost: 'https://$invitationHost$invitationPath#',
            nameOf: st == null ? null : (k) => st.names[k] ?? (k.length > 12 ? '${k.substring(0, 8)}…' : k),
            titleOf: (a) => carriedTitles[a] ?? a,
            packages: pkgs,
            catalog: [
              for (final c in _catalog)
                {
                  'name': c['name'] as String,
                  'title': c['title'] as String,
                  'line': c['line'] as String,
                  'icon': _looks?.of(c['title'] as String).icon ?? '•',
                  'installed': host.apps.containsKey(c['name']),
                }
            ],
            layouts: themes,
            layout: st?.layout ?? 'standard-ui',
            colour: st?.colour ?? 'night',
            vouched: st?.vouched ?? const [],
            joining: st == null
                ? const []
                : joiningOf(host.ui, st.linked, (k) => st.names[k] ?? (k.length > 12 ? '${k.substring(0, 8)}…' : k),
                    DateTime.now()),
            net: _connections(host));
      },
      style: colourStyle(_settings?.colour ?? 'night'),
      slot: (i) {
        final as = apps();
        if (i >= as.length) return _homeSurface(host);
        final a = as[i];
        // The app's own header goes back to the shell: its start screen's back arrow is the shell's back.  Its
        // screens are drawn by the same UI package as the shell's, in the colours the person chose.
        return Builder(
            builder: (ctx) =>
                _cards?.drawn(a.name, AgentSurface(agentId: host.agentId, runtime: a.screen),
                    host: DescribedHost(
                        exit: ShellBack.of(ctx),
                        drawer: AppDrawer(standard, colourStyle(_settings?.colour ?? 'night')),
                        friends: () => connectedOf(host.ui)),
                    where: [a.title],
                    rules: _settings?.rules) ??
                AgentSurface(agentId: host.agentId, runtime: a.screen));
      },
      onPick: (pick) {
        _pick(host, pick);
        // Inviting someone to an app opens the app, where the invitation is answered and the game played.
        final inv = RegExp(r'^invite:([^:]+):').firstMatch(pick);
        return inv == null ? null : 'activities/act:${inv[1]}';
      },
      onOpen: (i) {
        final as = apps();
        if (i < as.length && as[i].screen.bridge.constructs.isEmpty && _begun.add(as[i].name)) {
          host.activate(as[i].name);
        }
      },
    );
  }

  /// What the networking layer has now (connections.dart).
  Connections? _connections(SuperAppHost host) {
    final net = _net;
    return net == null
        ? null
        : Connections(net.layer.store.state, servers: {for (final s in host.services) s.key});
  }

  /// The screen drawn again when what it says of the layer changes, looked at no more than once a second: the
  /// layer's state changes at every packet.
  StreamSubscription<Object?>? _layerChanges;
  Timer? _redraw;
  String _drawnOfLayer = '';
  void _watchLayer(PhoneNetwork net) {
    _layerChanges = net.layer.store.onChange.listen((_) {
      _redraw ??= Timer(const Duration(seconds: 1), () {
        _redraw = null;
        final host = _host;
        final now = host == null ? '' : _connections(host)?.said(connectedOf(host.ui)) ?? '';
        if (mounted && now != _drawnOfLayer) setState(() => _drawnOfLayer = now);
      });
    });
  }

  /// A pick of the standard UI package: a request or an answer to the super-app's program, or the host's own
  /// (grassroots_shell.dart; the package's picks, packages/examples/standard-ui/src/shell.rs).
  Future<void> _pick(SuperAppHost host, String pick) async {
    final i = pick.indexOf(':');
    final (what, rest) = i < 0 ? (pick, '') : (pick.substring(0, i), pick.substring(i + 1));
    final st = _settings;
    switch (what) {
      case 'invite':
        final r = requestOfPick(pick);
        if (r != null) requestOf(host.ui, r);
      case 'offer':
        final r = requestOfPick(pick);
        if (r != null && requestOf(host.ui, r)) _tell('Sent. They can install it from their Home.');
      case 'answer':
        final j = rest.indexOf(':');
        if (j > 0) answerOf(host.ui, int.parse(rest.substring(0, j)), rest.substring(j + 1));
      case 'copy':
        await Clipboard.setData(ClipboardData(text: rest));
        _tell('Copied.');
      case 'net-report':
        final c = _connections(host);
        if (c == null) return;
        await Clipboard.setData(ClipboardData(
            text: c.report(
                build: await buildCommit(),
                key: _key,
                names: {for (final k in {...connectedOf(host.ui), ...?st?.linked.keys}) k: st?.names[k] ?? 'person'},
                now: DateTime.now())));
        _tell('Copied. Paste it where you tell what went wrong.');
      case 'paste-link':
        final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
        final uri = Uri.tryParse(t);
        final link = (uri == null ? null : invitationLinkText(uri)) ?? t;
        if (link.isEmpty) {
          _tell('Copy a Grassroots link first, then tap Paste.');
        } else if (requestOf(host.ui, GStruct('open_link', [GString(link)]))) {
          _tell('Opening the link…');
        } else {
          _tell('The app is not ready yet. Try again in a moment.');
        }
      case 'request':
        if (requestOf(host.ui, GAtom(rest))) {
          final said = switch (rest) {
            'invite_link' => 'Making a link…',
            'open_place' => 'Your place is open: people near you can find you.',
            'close_place' => 'Your place is closed.',
            _ => null,
          };
          if (said != null) _tell(said);
        }
      case 'get':
        // Get an app the app carries: trust the compiler its certificate names, then install it (home.vglp,
        // trust and install), as the person would on home's form.
        final c = _catalog.where((c) => c['name'] == rest).firstOrNull;
        final core = _core;
        if (c == null || core == null) return;
        final file = File('$core/${c['file']}');
        final compiler =
            file.existsSync() ? Artefact.certifiedFromBytes(file.readAsBytesSync())?.certificate.compilerKey : null;
        if (compiler != null) requestOf(host.ui, GStruct('trust', [GAtom(compiler.hex)]));
        requestOf(host.ui, GStruct('install', [GAtom(rest), GString(c['file'] as String)]));
      case 'ask':
        // A request whose arguments the person types: `ask:<request>:<label>/<t|k>,...`, t a text, k a key or name.
        final j = rest.indexOf(':');
        if (j < 0) return;
        final fields = [for (final f in rest.substring(j + 1).split(',')) f.split('/')];
        final typed = await _askAll(fields.map((f) => f[0]).toList());
        // What she typed or pasted, without the spaces and line ends a paste brings.
        final got = typed?.map((g) => g.trim()).toList();
        if (got == null || got.any((g) => g.isEmpty)) return;
        final req = rest.substring(0, j);
        // Accept a device, given its key or its link: a link is accepted by the key that signed it and opened.
        if (req == 'vouch') {
          final a = acceptWithLink(got[0]);
          if (a.link != null) {
            if (!requestOf(host.ui, GStruct('vouch', [GAtom(a.key)]))) return _tell('The app is not ready yet. Try again in a moment.');
            if (st != null && !st.vouched.contains(a.key)) {
              st.vouched.add(a.key);
              st.save();
            }
            // Named first, so that what she is told of it says its name.
            if (st != null) {
              final t = await _ask('Name it', st.names[a.key] ?? '', hint: 'Chess bot');
              if (t != null && t.isNotEmpty) st.names[a.key] = t;
            }
            requestOf(host.ui, GStruct('open_link', [GString(a.link!)]));
            // Accepted by its link, to be her friend: Home shows where it stands until it is, and its questions on
            // the way are answered by this choice of hers.
            if (st != null) {
              st.linked[a.key] = DateTime.now().millisecondsSinceEpoch;
              st.links[a.key] = a.link!;
              st.save();
              _watchJoining();
              if (mounted) setState(() {});
            }
            return;
          }
        }
        if (req == 'open_link') {
          // The link as sent, an address or the signed term's text: taken apart as an address where it is one.
          final uri = Uri.tryParse(got[0]);
          final link = (uri == null ? null : invitationLinkText(uri)) ?? got[0];
          _tell(requestOf(host.ui, GStruct('open_link', [GString(link)]))
              ? 'Opening the link…'
              : 'The app is not ready yet. Try again in a moment.');
          return;
        }
        final sent = requestOf(
            host.ui,
            GStruct(req, [
              for (var k = 0; k < fields.length; k++)
                fields[k].length > 1 && fields[k][1] == 'k' ? GAtom(got[k]) : GString(got[k])
            ]));
        if (!sent) {
          _tell('The app is not ready yet. Try again in a moment.');
        } else if (req == 'vouch' && st != null) {
          // The person's acceptance, kept by the agent; the shell lists it for her.
          if (!st.vouched.contains(got[0])) st.vouched.add(got[0]);
          st.save();
          _tell(
              'Accepted ${got[0].length > 12 ? '${got[0].substring(0, 8)}…' : got[0]}. You can now meet it, by its link.');
        } else {
          _tell('Sent.');
        }
      case 'retry':
        // Try again to reach a device she accepted by its link: its link opened again, and the wait begun again.
        final link = st?.links[rest];
        if (st != null && link != null && requestOf(host.ui, GStruct('open_link', [GString(link)]))) {
          st.linked[rest] = DateTime.now().millisecondsSinceEpoch;
          st.save();
          _watchJoining();
        }
      case 'layout':
        if (st != null && _pictures?.of(rest) != null) {
          st.layout = rest;
          st.save();
          _standard = _pictures!.of(rest);
        }
      case 'color':
        if (st != null) {
          st.colour = rest;
          st.save();
        }
      case 'input':
        if (st == null) return;
        final person = rest.startsWith('person:') ? rest.substring(7) : null;
        final now = person == null ? st.me : (st.names[person] ?? '');
        final t = await _ask(person == null ? 'Your name' : 'Their name', now);
        if (t == null) return;
        if (person == null) {
          st.me = t.isEmpty ? 'Me' : t;
        } else if (t.isEmpty) {
          st.names.remove(person);
        } else {
          st.names[person] = t;
        }
        st.save();
    }
    if (mounted) setState(() {});
  }

  /// A short message at the foot of the screen.
  void _tell(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      // Above the bar at the foot, never over it.
      ..showSnackBar(SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 76)));
  }

  /// The notices of home already told the person as a message.
  int _told = -1;

  /// Each new notice of home told as a message ([noticesOf]): a link refused, a person come to know or befriended.
  void _tellNotices(SuperAppHost host) {
    final st = _settings;
    final ns = noticesOf(host.ui, (k) => st?.names[k] ?? (k.length > 12 ? '${k.substring(0, 8)}…' : k));
    if (_told < 0) {
      _told = ns.length; // what was told before this start is not news
      return;
    }
    if (ns.length > _told) {
      final fresh = ns.sublist(_told);
      _told = ns.length;
      WidgetsBinding.instance.addPostFrameCallback((_) => _tell(fresh.last));
    }
  }

  /// Her friend request from a device she accepted by its link, and Befriend on it nearby: answered by that choice.
  final Set<String> _answered = {};
  void _answerByLink(SuperAppHost host) {
    final st = _settings;
    if (st == null || st.linked.isEmpty) return;
    for (final (id, a) in answeredByLink(host.ui, st.linked.keys.toSet())) {
      if (_answered.add('$id $a')) answerOf(host.ui, id, a);
    }
    // A device become her friend is no longer waited for.
    final friends = connectedOf(host.ui).toSet();
    if (st.linked.keys.any(friends.contains)) {
      st.linked.removeWhere((k, _) => friends.contains(k));
      st.save();
    }
  }

  /// Home redrawn while a device she accepted by its link is waited for, so that she sees when it cannot be reached.
  Timer? _joining;
  void _watchJoining() {
    _joining ??= Timer.periodic(const Duration(seconds: 5), (t) {
      if (_settings?.linked.isEmpty ?? true) {
        t.cancel();
        _joining = null;
      }
      if (mounted) setState(() {});
    });
  }

  /// The fields [labels] the person types, or null where she cancels.
  Future<List<String>?> _askAll(List<String> labels) {
    final cs = [for (final _ in labels) TextEditingController()];
    return showDialog<List<String>>(
        context: context,
        builder: (ctx) => Theme(data: _colours.$1, child: AlertDialog(
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                for (var k = 0; k < labels.length; k++)
                  TextField(controller: cs[k], autofocus: k == 0, decoration: InputDecoration(labelText: labels[k])),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                TextButton(
                    onPressed: () => Navigator.pop(ctx, [for (final c in cs) c.text.trim()]),
                    child: const Text('Send')),
              ],
            )));
  }

  /// A name the person types, or null where she cancels.
  Future<String?> _ask(String title, String now, {String? hint}) {
    final c = TextEditingController(text: now);
    return showDialog<String>(
        context: context,
        builder: (ctx) => Theme(data: _colours.$1, child: AlertDialog(
              title: Text(title),
              content: TextField(
                  controller: c,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(hintText: hint)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
              ],
            )));
  }

  /// The person's answer where the app refuses the saved identity
  /// (saved_identity.dart); false where the screen is gone.
  Future<bool> _askNewIdentity() async =>
      mounted && await askNewIdentity(context);

  /// The colours the person chose, for what Flutter draws around the UI package's screens: the mini-apps' screens in
  /// their slots, the dialogs and the messages; and what is behind them.
  (ThemeData, Color) get _colours {
    final (seed, back, dark) = switch (_settings?.colour ?? 'night') {
      'paper' => (const Color(0xFFB5542D), const Color(0xFFF4EFE6), false),
      'rose' => (const Color(0xFFC81E1E), const Color(0xFFFDE8E8), false),
      'light' => (const Color(0xFF0F8A4A), const Color(0xFFEEF0F3), false),
      _ => (const Color(0xFF3DDC84), const Color(0xFF0F1115), true),
    };
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: dark ? Brightness.dark : Brightness.light);
    return (ThemeData(useMaterial3: true, colorScheme: scheme), back);
  }

  @override
  Widget build(BuildContext context) {
    final host = _host;
    // The person sees what the program draws (GSA paper, Appendix "The
    // Operating System", "The person"); the app shows its own line only
    // while the agent is not running, or where the layer or the agent fails.
    final (theme, back) = _colours;
    return Theme(
      data: theme,
      // The platform's clock and signs at the top, light on a dark colour and dark on a light one.
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: theme.brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: SaveOnBack(
        save: host?.save,
        child: Scaffold(
        backgroundColor: back,
        body: SafeArea(
          child: host == null
              ? Center(child: Text(_status, style: const TextStyle(color: Colors.grey)))
              : Column(
                  children: [
                    if (_status != 'Ready')
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        child: Text(_status, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ),
                    Expanded(
                      child: KeyedSubtree(
                        key: _surface,
                        // Home, and each mini-app the person installed on a screen of its own
                        // (superapp_apps.dart).
                        child: _standard == null
                            ? SuperAppScreens(host: host, appScreen: _cards?.screen, home: _homeSurface(host))
                            : _shell(host, _standard!),
                      ),
                    ),
                  ],
                ),
        ),
      ),
      ),
      ),
    );
  }
}
