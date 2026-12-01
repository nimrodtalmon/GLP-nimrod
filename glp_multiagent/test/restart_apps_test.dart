/// The phone's restart with mini-apps installed: App, Chess and Chats set up, the state saved, the app ended;
/// started again from the same store under the same key, home and each mini-app are drawn again with the
/// identity they had (each mini-app granted refresh under its name).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glp_multiagent/app_home.dart';
import 'package:glp_multiagent/apps/mini_app.dart';
import 'package:glp_multiagent/manifests/superapp_ui.dart';
import 'package:glp_multiagent/superapp_host.dart';
import 'package:glp_multiagent/ui_runtime/bridge.dart';
import 'package:glp_multiagent/ui_runtime/term.dart';
import 'package:glp_runtime/multiagent/agent_state_store.dart';
import 'package:glp_runtime/multiagent/simulation_network.dart' show generateKeyPair;

import 'helpers/carried.dart';
import 'helpers/air.dart';
import 'programs_dir.dart';

void main() {
  test('a restart keeps home and the mini-apps working', () async {
    final programs = programsDir();
    final dir = Directory.systemTemp.createTempSync('restart');
    final keys = generateKeyPair();
    Future<void> until(String what, bool Function() t, {int s = 120}) async {
      final end = DateTime.now().add(Duration(seconds: s));
      while (!t()) {
        if (DateTime.now().isAfter(end)) throw StateError('timed out: $what');
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      print('OK $what');
    }

    Future<(SuperAppHost, AppHome)> launch() async {
      final h = SuperAppHost(agentId: 'a', program: '$programs/social/graph/core', rootSelfGlpPath: '$programs/self.glp',
          network: AirNetwork(keys, Air()), manifest: superappManifest, installedApp: airApp, stateStore: FileAgentStateStore('${dir.path}/state.bin'));
      h.onOutput = (l) { if (l.contains('ERROR')) print('OUT $l'); };
      await h.start();
      final p = AppHome(h)..onAct = (w) => print('POLICY $w');
      p.start();
      return (h, p);
    }

    var (h, p) = await launch();
    // The person sets up her identity in each app herself (the device takes no act of hers).
    Future<void> establish(String a) async {
      final end = DateTime.now().add(const Duration(seconds: 120));
      var last = DateTime(2000);
      while (!MiniApp(h, a).holds('identity')) {
        if (DateTime.now().isAfter(end)) throw StateError('timed out: $a identity');
        if (DateTime.now().difference(last) > const Duration(seconds: 5) && MiniApp(h, a).menu != null) {
          last = DateTime.now();
          MiniApp(h, a).propose(GStruct('establish', [GAtom(h.key)]));
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      print('OK $a identity');
    }

    await until('App', () => h.apps['app'] != null);
    await establish('app');
    OpenConstruct? form() => h.ui.bridge.constructs.where((c) => c.id != 0 && formatTerm(c.widget).startsWith('input_box(menu(')).firstOrNull;
    for (final a in ['chess', 'groups']) {
      await until('form', () => form() != null);
      for (final r in installCarried(programsDir(), a)) {
        h.ui.bridge.grant(form()!.id, questionAt(form()!.view)!, r);
      }
      await until('$a installed', () => h.apps[a] != null);
      await establish(a);
    }
    expect(await h.save(), isTrue);
    p.dispose();
    h.dispose();
    await Future<void>.delayed(const Duration(seconds: 1));

    (h, p) = await launch();
    await until('App again', () => MiniApp(h, 'app').holds('identity'), s: 60);
    await until('chess again', () => MiniApp(h, 'chess').holds('identity'), s: 60);
    await until('groups again', () => MiniApp(h, 'groups').holds('identity'), s: 60);
    p.dispose();
    h.dispose();
  }, timeout: const Timeout(Duration(minutes: 6)));
}
