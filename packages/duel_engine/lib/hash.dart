/// FNV-1a, 32 bits, of [s]'s code units: the same number on every
/// platform (phones and the browser), for seeds that must agree (online
/// bots' faces, the daily challenges).
///
/// Written for the web too: there `*` and `&` work on doubles and 32-bit
/// ints, so `(h * 0x01000193) & 0xffffffff` loses bits. The multiply is
/// split so every step stays exact under 2^53.
int fnv1a32(String s) {
  var h = 0x811c9dc5;
  for (final u in s.codeUnits) {
    h = (h ^ u) % 0x100000000;
    // h * 0x01000193 mod 2^32 = h * 0x193 + (h mod 2^8) * 2^24, mod 2^32.
    h = (h * 0x193 + (h % 0x100) * 0x1000000) % 0x100000000;
  }
  return h;
}
