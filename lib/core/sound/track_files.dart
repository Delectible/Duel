/// The Store's music isn't in the phone apps (24 MB): it comes from Duel's
/// own site the first time it's played and stays on the phone. The browser
/// plays straight from the site and needs none of this.
library;

export 'track_files_web.dart' if (dart.library.io) 'track_files_io.dart';
