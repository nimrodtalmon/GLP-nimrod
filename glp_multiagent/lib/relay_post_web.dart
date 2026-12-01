/// The relay's request over the browser's fetch (relay_post.dart).
library;

import 'package:http/http.dart' as http;

/// Posts to the relay, by one client kept for the page.
class RelayPoster {
  final http.Client _http = http.Client();

  /// The status and the body of the answer to [body], JSON, posted to [url].
  Future<(int, String)> post(Uri url, String body) async {
    final res = await _http
        .post(url, headers: const {'content-type': 'application/json'}, body: body)
        .timeout(const Duration(seconds: 40));
    return (res.statusCode, res.body);
  }

  /// The body of the page at [url], or null where it does not answer.
  Future<String?> get(Uri url) async {
    try {
      final res = await _http.get(url).timeout(const Duration(seconds: 8));
      return res.statusCode == 200 ? res.body : null;
    } catch (_) {
      return null;
    }
  }

  void close() => _http.close();
}
