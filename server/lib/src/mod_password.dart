import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// The moderator password, hashed: `algo$iterations$salt$hash` (PBKDF2-
/// HMAC-SHA256, 32 bytes, base64). The password is 125 random bits, so the
/// hash is safe in a public repo. `MOD_PASSWORD_HASH` overrides it.
const modPasswordHash =
    r'pbkdf2-sha256$200000$q3s3vTkUgcbE4tWIGh0Tfg==$5sHxq1ZsAjJ9IWKqTpaWyPr8EFo5EJwxL072U6WHMYk=';

/// A parsed PBKDF2 hash that checks passwords against itself.
class PasswordHash {
  PasswordHash(this.iterations, this.salt, this.hash);

  factory PasswordHash.parse(String text) {
    final parts = text.trim().split(r'$');
    if (parts.length != 4 || parts[0] != 'pbkdf2-sha256') {
      throw FormatException('Not a pbkdf2-sha256 hash', text);
    }
    return PasswordHash(int.parse(parts[1]), base64.decode(parts[2]), base64.decode(parts[3]));
  }

  /// A hash of [password] (tests use a few iterations).
  factory PasswordHash.of(String password, {int iterations = 1000, List<int>? salt}) {
    final s = salt ?? List.generate(16, (_) => Random.secure().nextInt(256));
    return PasswordHash(iterations, s, pbkdf2Sha256(utf8.encode(password), s, iterations, 32));
  }

  final int iterations;
  final List<int> salt;
  final List<int> hash;

  @override
  String toString() => 'pbkdf2-sha256\$$iterations\$${base64.encode(salt)}\$${base64.encode(hash)}';

  /// Whether [password] matches. The work (about a second at 200,000
  /// rounds) runs on its own isolate so the referee keeps answering.
  Future<bool> check(String password) async {
    final bytes = utf8.encode(password);
    final salt = this.salt, rounds = iterations, length = hash.length;
    final got = rounds > 5000
        ? await Isolate.run(() => pbkdf2Sha256(bytes, salt, rounds, length))
        : pbkdf2Sha256(bytes, salt, rounds, length);
    return constantTimeEquals(got, hash);
  }
}

/// PBKDF2 with HMAC-SHA256 (RFC 8018).
List<int> pbkdf2Sha256(List<int> password, List<int> salt, int iterations, int length) {
  final hmac = Hmac(sha256, password);
  final out = BytesBuilder(copy: false);
  for (var block = 1; out.length < length; block++) {
    var u = hmac.convert([
      ...salt,
      block >> 24 & 255,
      block >> 16 & 255,
      block >> 8 & 255,
      block & 255,
    ]).bytes;
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var k = 0; k < t.length; k++) {
        t[k] ^= u[k];
      }
    }
    out.add(t);
  }
  return out.takeBytes().sublist(0, length);
}

/// Compares every byte whatever the first difference, so the time taken
/// says nothing about how close a guess was.
bool constantTimeEquals(List<int> a, List<int> b) {
  var diff = a.length ^ b.length;
  for (var i = 0; i < max(a.length, b.length); i++) {
    diff |= (i < a.length ? a[i] : 0) ^ (i < b.length ? b[i] : 0);
  }
  return diff == 0;
}

/// Password tries, slowed down: each wrong one doubles the wait for that
/// player (1 s, 2 s, 4 s … up to an hour), and past [globalFree] wrong
/// tries in an hour from anyone, everyone waits too (doubling up to 15
/// minutes). One check at a time per player, two at once overall. In
/// memory: per instance, reset when it restarts (the 125-bit password is
/// the real guard; this only stops hammering).
class AttemptLimiter {
  AttemptLimiter({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  static const globalFree = 10;
  static const maxPlayerWait = Duration(hours: 1);
  static const maxGlobalWait = Duration(minutes: 15);

  /// Players with a wrong guess on record: trimmed of day-old ones past
  /// [trimAt], cut to half of [maxPlayers] past that (the global limit
  /// still slows a flood of fresh accounts).
  static const trimAt = 200, maxPlayers = 5000;

  /// How many players have a wrong guess on record (tests).
  int get remembered => _players.length;

  final _players = <String, ({int fails, DateTime last})>{};
  final _globalFails = <DateTime>[];
  final _checking = <String>{};

  /// How long [uid] must wait before trying (null: try now). Reserves the
  /// check: call [done] after.
  Duration? begin(String uid) {
    final now = _clock();
    _globalFails.removeWhere((t) => now.difference(t) > const Duration(hours: 1));
    final p = _players[uid];
    if (p != null) {
      final until = p.last.add(_backoff(p.fails, maxPlayerWait));
      if (now.isBefore(until)) return until.difference(now);
    }
    final extra = _globalFails.length - globalFree;
    if (extra >= 0) {
      final until = _globalFails.last.add(_backoff(extra + 1, maxGlobalWait));
      if (now.isBefore(until)) return until.difference(now);
    }
    if (_checking.contains(uid) || _checking.length >= 2) return const Duration(seconds: 1);
    _checking.add(uid);
    return null;
  }

  /// The check [begin] allowed is over: [ok] if the password was right.
  void done(String uid, {required bool ok}) {
    _checking.remove(uid);
    if (ok) {
      _players.remove(uid);
      return;
    }
    final now = _clock();
    _players[uid] = (fails: (_players[uid]?.fails ?? 0) + 1, last: now);
    _globalFails.add(now);
    // Kept small: who failed over a day ago has waited out any backoff
    // (an hour at most); and never more than [maxPlayers], oldest out first.
    if (_players.length > trimAt) {
      _players.removeWhere((_, p) => now.difference(p.last) > const Duration(days: 1));
    }
    if (_players.length > maxPlayers) {
      final oldest = _players.entries.toList()..sort((a, b) => a.value.last.compareTo(b.value.last));
      for (final e in oldest.take(_players.length - maxPlayers ~/ 2)) {
        _players.remove(e.key);
      }
    }
  }

  static Duration _backoff(int fails, Duration cap) {
    if (fails <= 0) return Duration.zero;
    final seconds = pow(2, min(fails - 1, 20)).toInt();
    return Duration(seconds: min(seconds, cap.inSeconds));
  }
}
