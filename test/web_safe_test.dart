import 'package:duel_engine/hash.dart';
import 'package:flutter_test/flutter_test.dart';

/// Seeds that must agree between phones and the browser (where `*` and
/// `&` lose bits past 32): the web-safe hash gives what phones always did.
void main() {
  test('fnv1a32 matches the 64-bit formula phones used', () {
    for (final s in ['', 'a', 'Rosie', '2026-12-15', 'Bartholomew the Bold', 'Zoë ☃', 'x' * 200]) {
      var h = 0x811c9dc5;
      for (final u in s.codeUnits) {
        h = ((h ^ u) * 0x01000193) & 0xffffffff;
      }
      expect(fnv1a32(s), h, reason: s);
    }
  });

}
