/// The browser page (the address bar): see `web_page_web.dart`. Off the web
/// there's no page: nothing to read or change.
library;

export 'web_page_stub.dart' if (dart.library.js_interop) 'web_page_web.dart';
