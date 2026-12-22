/// The HTTP client for calls to the referee: see `referee_client_io.dart`
/// (phones: connections kept open between calls) and
/// `referee_client_web.dart` (the browser keeps its own).
library;

export 'referee_client_web.dart' if (dart.library.io) 'referee_client_io.dart';
