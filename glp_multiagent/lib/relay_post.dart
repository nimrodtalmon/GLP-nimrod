/// The relay's one request, a POST of a JSON body (relayed_network.dart): over dart:io's client on a phone or a
/// computer, over the browser's fetch on the web.
library;

export 'relay_post_io.dart' if (dart.library.js_interop) 'relay_post_web.dart';
