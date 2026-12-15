/// The browser's side of the debug menu: see `web_info_web.dart`.
/// Elsewhere these say nothing.
library;

export 'web_info_stub.dart' if (dart.library.js_interop) 'web_info_web.dart';
