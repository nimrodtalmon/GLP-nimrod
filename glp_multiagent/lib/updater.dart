/// The app's own update, for a test build that names where its builds are published: the build there, where it
/// is newer than this one, downloaded, its digest checked against the one published beside it, and handed to
/// the platform's installer, which asks the person.  Not grassroots: the builds come from one server.  A build
/// that names no place (GRASSROOTS_UPDATE_URL) offers no update.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Where the builds are published, a directory holding version.json and the APK it names.
const String updatePlace = String.fromEnvironment('GRASSROOTS_UPDATE_URL');

/// This build's number, as the place numbers its builds.
const int thisBuild = int.fromEnvironment('GRASSROOTS_BUILD');

/// A build published: its number, its file, and the SHA-256 of the file in hexadecimal.
class PublishedBuild {
  final int build;
  final String file;
  final String sha256;
  const PublishedBuild(this.build, this.file, this.sha256);
}

class Updater {
  /// What the update says now, for the person; empty where the build offers none.
  String state = updatePlace.isEmpty || !Platform.isAndroid ? '' : 'Check for a newer build (this is build $thisBuild)';
  PublishedBuild? _ready;
  bool _busy = false;

  /// One step: check where nothing newer is known; download and install a newer build found.  [changed] after
  /// each change of [state].
  Future<void> step(void Function() changed) async {
    if (state.isEmpty || _busy) return;
    _busy = true;
    void say(String s) {
      state = s;
      changed();
    }

    try {
      final ready = _ready;
      if (ready == null) {
        say('Checking…');
        final j = jsonDecode(await _get('${updatePlace}version.json')) as Map<String, dynamic>;
        final b = PublishedBuild(j['build'] as int, j['file'] as String, j['sha256'] as String);
        if (b.build <= thisBuild) {
          say('You have the newest build ($thisBuild)');
        } else {
          _ready = b;
          say('Build ${b.build} is ready: tap to install');
        }
      } else {
        say('Downloading build ${ready.build}…');
        final dir = Directory('${(await getTemporaryDirectory()).path}/updates')..createSync(recursive: true);
        final f = File('${dir.path}/update.apk');
        final bytes = await _bytes('$updatePlace${ready.file}');
        final digest = (await Sha256().hash(bytes)).bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
        if (digest != ready.sha256) {
          _ready = null;
          say('The download did not match its digest: tap to try again');
          return;
        }
        await f.writeAsBytes(bytes, flush: true);
        final r = await const MethodChannel('grassroots/update').invokeMethod<String>('install', {'path': f.path});
        say(r == 'permission'
            ? 'Allow this app to install updates, then tap again'
            : 'Build ${ready.build}: confirm in the installer');
      }
    } catch (e) {
      say('Could not reach the builds: tap to try again');
    } finally {
      _busy = false;
    }
  }

  static Future<String> _get(String url) async => utf8.decode(await _bytes(url));

  static Future<List<int>> _bytes(String url) async {
    final c = HttpClient();
    try {
      final r = await (await c.getUrl(Uri.parse(url))).close();
      if (r.statusCode != 200) throw HttpException('${r.statusCode}', uri: Uri.parse(url));
      final out = <int>[];
      await for (final chunk in r) {
        out.addAll(chunk);
      }
      return out;
    } finally {
      c.close();
    }
  }
}
