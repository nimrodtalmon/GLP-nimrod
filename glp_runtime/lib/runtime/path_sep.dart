/// The separator of a path's parts: the platform's, and '/' where there is no platform to ask (a browser, whose
/// files the app keeps in memory, by POSIX paths).
library;

import 'dart:io' show Platform;

final String pathSep = () {
  try {
    return Platform.pathSeparator;
  } catch (_) {
    return '/';
  }
}();
