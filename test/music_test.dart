import 'dart:io';
import 'dart:typed_data';

import 'package:duel/core/sound/sound.dart';
import 'package:duel/core/store/shop.dart';
import 'package:flutter_test/flutter_test.dart';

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

  test('the first five tracks are free, the rest 1,500', () {
    for (final t in Track.values) {
      expect(Shop.trackPrices[t] ?? 0, t.index < Track.lateDeal.index ? 0 : 1500, reason: t.name);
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
