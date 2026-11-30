/// The Grassroots Bot's runner on a server: it serves a page on 127.0.0.1:--port at once, saying how the bot is, and
/// runs the bot (bin/bot.dart, glp_multiagent/bin/app_bot.dart) as a process of its own with the other arguments,
/// starting it again a minute after it ends.  The page: the bot's state, its key and link as it prints them, and,
/// with ?log=1, the last lines it printed.  Only dart:io here, so that the page comes up whatever the bot's fault.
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
    log.add('${DateTime.now().toUtc().toIso8601String().substring(0, 19)} $l');
    if (log.length > 200) log.removeAt(0);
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

  while (true) {
    runs++;
    since = DateTime.now().toUtc();
    state = 'starting';
    line('runner: starting the bot (run $runs)');
    try {
      final p = await Process.start(Platform.resolvedExecutable, ['run', 'bin/bot.dart', ...args]);
      p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(line);
      p.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((l) => line('ERR $l'));
      final code = await p.exitCode;
      line('runner: the bot ended with $code');
      state = 'ended with $code, starting again in a minute';
    } catch (e) {
      line('runner: $e');
      state = 'could not start: $e';
    }
    await Future<void>.delayed(const Duration(minutes: 1));
  }
}
