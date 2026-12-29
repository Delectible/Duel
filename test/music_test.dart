import 'dart:io';
import 'dart:typed_data';

import 'package:duel/core/sound/sound.dart';
import 'package:duel/core/sound/track_files_io.dart';
import 'package:duel/core/store/shop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('every track has its gapless loop', () {
    for (final t in Track.values) {
      final file = File(Music.asset(t));
      expect(file.existsSync(), isTrue, reason: Music.asset(t));
      // tool/music/encode_loop.py: one edit, starting after the encoder's
      // priming and our 2048-sample run-up, a whole number of AAC frames
      // long, so the end runs straight into the start.
      final b = file.readAsBytesSync();
      final at = _find(b, 'elst');
      expect(at, greaterThan(0), reason: '${t.name}: no edit list');
      final d = ByteData.sublistView(b);
      expect(d.getUint32(at + 8), 1, reason: '${t.name}: one edit');
      final length = d.getUint32(at + 12);
      expect(d.getInt32(at + 16), 1024 + 2048, reason: '${t.name}: start');
      expect(length % 1024, 0, reason: '${t.name}: whole frames');
    }
  });

  test('the phone apps carry only the free tracks', () {
    final spec = File('pubspec.yaml').readAsStringSync();
    expect(spec, contains('- path: assets/music/shelf/\n      platforms: [web]'));
    final inApp = Directory(
      'assets/music',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.m4a'));
    expect(inApp, hasLength(Track.values.where((t) => !t.onShelf).length));
  });

  group('a Store track', () {
    late Directory dir;
    var asked = <Uri>[];
    var answer = http.Response('', 500);
    setUp(() {
      dir = Directory.systemTemp.createTempSync('duel_music');
      asked = [];
      TrackFiles.folder = () async => dir;
      TrackFiles.client = () => MockClient((r) async {
        asked.add(r.url);
        return answer;
      });
    });
    tearDown(() => dir.deleteSync(recursive: true));
    final track = Music.asset(Track.lateDeal);

    test('is fetched from the site once, then kept', () async {
      final whole = File(track).readAsBytesSync();
      answer = http.Response.bytes(whole, 200);
      final both = await Future.wait([TrackFiles.get(track), TrackFiles.get(track)]);
      expect(File.fromUri(both.first!).readAsBytesSync(), whole);
      expect(await TrackFiles.get(track), both.first);
      expect(asked, [Uri.parse('https://duel.dingodigital.app/assets/$track')]);
    });

    test('isn’t kept if the site sends a page, or nothing', () async {
      answer = http.Response('<!DOCTYPE html>${' ' * 4000}', 200);
      expect(await TrackFiles.get(track), isNull);
      answer = http.Response('', 404);
      expect(await TrackFiles.get(track), isNull);
      answer = http.Response.bytes(File(track).readAsBytesSync(), 200);
      expect(await TrackFiles.get(track), isNotNull, reason: 'the next try has it');
      expect(asked, hasLength(3));
    });
  });

  test('the first five tracks are free, the rest 2,500', () {
    for (final t in Track.values) {
      expect(ShopItem.ofTrack(t).price, t.index < Track.lateDeal.index ? 0 : 2500, reason: t.name);
    }
  });
}

/// Where a box's type starts in an mp4 file (after its 4-byte size).
int _find(Uint8List b, String type) {
  final c = type.codeUnits;
  for (var i = 4; i + 4 <= b.length; i++) {
    if (b[i] == c[0] && b[i + 1] == c[1] && b[i + 2] == c[2] && b[i + 3] == c[3]) return i;
  }
  return -1;
}
