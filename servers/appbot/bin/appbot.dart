/// The Grassroots Bot's runner on a server: it serves a page on 127.0.0.1:--port at once, saying how the bot is, and
/// runs the bot (bin/bot.dart, glp_multiagent/bin/app_bot.dart) as a process of its own with the other arguments,
/// starting it again a minute after it ends.  The page: the bot's state, its key and link as it prints them, and,
/// with ?log=1, the last lines it printed.  Only dart:io here, so that the page comes up whatever the bot's fault.
///
/// The bot is given a copy of --programs with each text file's line ends made LF, in --data: GLP's linker does not
/// read sources with CRLF line ends, which Git on Windows may check out.
///
/// A bot whose acts wait for people who left (it says so, "BOT acts wait for ones who left") answers no one new: the
/// runner then starts a new bot, a new person with a key of its own, in a fresh directory under --data, g1, g2, ...,
/// the generation kept in --data/generation.txt.  The page gives the new key, and the apps read it there.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> argv) async {
  final i = argv.indexOf('--port');
  final port = i >= 0 && i + 1 < argv.length ? int.parse(argv[i + 1]) : 5701;
  final args = [...argv]..removeRange(i >= 0 ? i : 0, i >= 0 ? i + 2 : 0);
  final log = <String>[];
  var state = 'starting', runs = 0;
  String? key, link;
  DateTime? since;

  void line(String l) {
    // The layer's retries of a handshake to a phone gone away come every few seconds and say nothing new: they are
    // left out, so that the page keeps what the bot did.
    if (l.contains('Retransmitting handshake')) return;
    log.add('${DateTime.now().toUtc().toIso8601String().substring(0, 19)} $l');
    if (log.length > 1000) log.removeAt(0);
    final r = RegExp(r'^READY \S+ ([0-9a-f]{64})').firstMatch(l);
    if (r != null) {
      key = r.group(1);
      state = 'running';
    }
    if (l.startsWith('LINK ')) link = l.substring(5).trim();
  }

  final page = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  page.listen((req) {
    req.response.headers.contentType = ContentType.json;
    req.response.write(const JsonEncoder.withIndent(' ').convert({
      'state': state,
      'runs': runs,
      'since': since?.toIso8601String(),
      'bot': key,
      'link': link,
      if (req.uri.queryParameters['log'] == '1') 'log': log,
    }));
    req.response.close();
  });

  // The programs, their text files with LF line ends, in the bot's data directory.
  final pi = args.indexOf('--programs'), di = args.indexOf('--data');
  if (pi >= 0 && pi + 1 < args.length) {
    final from = Directory(args[pi + 1]).absolute;
    final to = Directory('${di >= 0 && di + 1 < args.length ? args[di + 1] : 'app-bot-data'}${Platform.pathSeparator}programs');
    final n = await _copyLf(from, to);
    line('runner: programs copied with LF line ends ($n files) to ${to.path}');
    args[pi + 1] = to.path;
  }

  // The bot's own directory: a generation of it under --data.
  final base = di >= 0 && di + 1 < args.length ? args[di + 1] : 'app-bot-data';
  final genFile = File('$base${Platform.pathSeparator}generation.txt');
  var gen = genFile.existsSync() ? int.tryParse(genFile.readAsStringSync().trim()) ?? 1 : 1;
  Process? bot;
  var wedged = false;
  void watch(String l) {
    line(l);
    if (l.startsWith('BOT acts wait for ones who left') && !wedged) {
      wedged = true;
      gen++;
      genFile.writeAsStringSync('$gen\n');
      line('runner: the bot waits for ones who left; a new bot, generation $gen');
      bot?.kill();
    }
  }

  while (true) {
    runs++;
    wedged = false;
    if (di >= 0 && di + 1 < args.length) args[di + 1] = '$base${Platform.pathSeparator}g$gen';
    since = DateTime.now().toUtc();
    state = 'starting';
    line('runner: starting the bot (run $runs)');
    try {
      final p = bot = await Process.start(Platform.resolvedExecutable, ['run', 'bin/bot.dart', ...args]);
      p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(watch);
      p.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((l) => line('ERR $l'));
      final code = await p.exitCode;
      line('runner: the bot ended with $code');
      state = 'ended with $code, starting again in a minute';
    } catch (e) {
      line('runner: $e');
      state = 'could not start: $e';
    }
    if (!wedged) await Future<void>.delayed(const Duration(minutes: 1));
  }
}

/// Copies [from] into [to], afresh, each .glp, .vglp, .json and .txt file with CRLF made LF; the number of files.
Future<int> _copyLf(Directory from, Directory to) async {
  if (to.existsSync()) to.deleteSync(recursive: true);
  var n = 0;
  final base = from.path.length;
  await for (final e in from.list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final out = File('${to.path}${e.path.substring(base)}')..parent.createSync(recursive: true);
    final text = RegExp(r'\.(glp|vglp|json|txt)$').hasMatch(e.path);
    if (text) {
      out.writeAsStringSync(e.readAsStringSync().replaceAll('\r\n', '\n'));
    } else {
      e.copySync(out.path);
    }
    n++;
  }
  return n;
}
