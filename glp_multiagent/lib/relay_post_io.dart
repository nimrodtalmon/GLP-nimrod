/// The relay's request over dart:io (relay_post.dart).
library;

import 'dart:convert';
import 'dart:io';

/// Posts to the relay, by one client kept for the process.
class RelayPoster {
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 20);

  /// The status and the body of the answer to [body], JSON, posted to [url].
  Future<(int, String)> post(Uri url, String body) async {
    final req = await _http.postUrl(url);
    req.headers.contentType = ContentType.json;
    req.write(body);
    final res = await req.close().timeout(const Duration(seconds: 40));
    return (res.statusCode, await res.transform(utf8.decoder).join());
  }

  /// The body of the page at [url], or null where it does not answer.
  Future<String?> get(Uri url) async {
    try {
      final req = await _http.getUrl(url).timeout(const Duration(seconds: 8));
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  }

  void close() => _http.close(force: true);
}
