import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../legal.dart';

/// Music kept on the phone, fetched once ([get]). In the cache folder: a
/// phone short of room may clear it, and then it's fetched again.
abstract final class TrackFiles {
  @visibleForTesting
  static http.Client Function() client = http.Client.new;
  @visibleForTesting
  static Future<Directory> Function() folder = getApplicationCacheDirectory;

  static final _coming = <String, Future<Uri?>>{};

  /// Where [asset] ('assets/music/shelf/…') is on the phone, fetching it if
  /// it isn't yet. Null if it can't be had right now.
  static Future<Uri?> get(String asset) => _coming[asset] ??= _get(asset).whenComplete(() {
    // (Not returned: it would wait for itself.)
    _coming.remove(asset);
  });

  static Future<Uri?> _get(String asset) async {
    try {
      final dir = Directory('${(await folder()).path}/music');
      final file = File('${dir.path}/${asset.split('/').last}');
      if (file.existsSync() && file.lengthSync() > 0) return file.uri;
      final c = client();
      final Uint8List got;
      try {
        // (Flutter's site keeps assets under a folder of the same name.)
        final r = await c.get(Uri.parse('${Legal.site}/assets/$asset')).timeout(const Duration(seconds: 60));
        got = r.bodyBytes;
        // The site answers a wrong address with Duel's own page: only an
        // mp4 will do.
        if (r.statusCode != 200 || !_mp4(got)) return null;
      } finally {
        c.close();
      }
      await dir.create(recursive: true);
      // Whole or not at all.
      final part = File('${file.path}.part');
      await part.writeAsBytes(got, flush: true);
      return (await part.rename(file.path)).uri;
    } on Object catch (e) {
      debugPrint('music: $asset not fetched ($e)');
      return null;
    }
  }

  static bool _mp4(Uint8List b) => b.length > 1024 && String.fromCharCodes(b, 4, 8) == 'ftyp';
}
