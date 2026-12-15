/// Sound effects in the browser (Web Audio): see `web_sfx_web.dart`.
/// Elsewhere these do nothing (phones use audioplayers).
library;

export 'web_sfx_stub.dart' if (dart.library.js_interop) 'web_sfx_web.dart';
