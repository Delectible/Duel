/// This device's [GamesHub] (the plugin isn't part of the browser build).
library;

export 'make_hub_none.dart' if (dart.library.io) 'plugin_hub.dart' show makeHub;
