import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/online/screen_kind.dart';
import '../../core/theme/toon.dart';

/// What the moderators have to say, at the top of home: the maintenance
/// notice for everyone (`config/notice`, until it's cleared or its time is
/// up), and anything held against this player (`players/{uid}.held`: a
/// suspension, a name reset), each with when it ends. Nothing offline or
/// with nothing to say.
class NoticeBanner extends StatefulWidget {
  const NoticeBanner({super.key});

  /// How long is left until [until] (ms), in words: "for 3 more hours",
  /// or "for now" when it's until a moderator lifts it.
  static String forHowLong(int until, DateTime now) {
    if (until <= 0) return 'for now';
    final left = Duration(milliseconds: until - now.millisecondsSinceEpoch);
    if (left.inMinutes < 1) return 'for a moment more';
    if (left.inMinutes < 60) {
      return 'for ${left.inMinutes} more ${left.inMinutes == 1 ? 'minute' : 'minutes'}';
    }
    if (left.inHours < 24) return 'for ${left.inHours} more ${left.inHours == 1 ? 'hour' : 'hours'}';
    final days = (left.inHours / 24).ceil();
    return 'for $days more ${days == 1 ? 'day' : 'days'}';
  }

  @override
  State<NoticeBanner> createState() => _NoticeBannerState();
}

class _NoticeBannerState extends State<NoticeBanner> {
  StreamSubscription<Doc?>? _sub;
  StreamSubscription<Doc?>? _mine;
  Doc? _notice;
  Doc? _held;

  /// Fires when the next thing shown runs out, to take it down.
  Timer? _over;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sub != null) return;
    final party = PartyScope.read(context);
    if (party == null) return;
    // One read when home opens, then one per change (rare).
    _sub = party.backend
        .watch('config/notice')
        .listen((n) => mounted ? setState(() => _notice = n) : null, onError: (Object _) {});
    // The player's own document (the app follows it already for their
    // other devices: no second read).
    unawaited(
      party.signedIn().then((uid) {
        if (!mounted) return;
        _mine = party.backend.watch('players/$uid').listen((p) {
          final held = p?['held'];
          final next = held is Map ? held.cast<String, Object?>() : null;
          if (mounted && '$next' != '$_held') setState(() => _held = next);
        }, onError: (Object _) {});
      }, onError: (Object _) {}),
    );
  }

  @override
  void dispose() {
    _over?.cancel();
    unawaited(_sub?.cancel());
    unawaited(_mine?.cancel());
    super.dispose();
  }

  static int? _int(Object? v) => v is num ? v.toInt() : null;

  /// Still on at [now]: no end (null or 0: until lifted), or not there yet.
  static bool _on(int? until, int now) => until == null || until <= 0 || until > now;

  Widget _box(Key key, Color color, IconData icon, String title, String? line) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: ToonBox(
      key: key,
      color: color,
      child: Row(
        children: [
          Icon(icon, size: 28, color: Toon.on(color)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Toon.text(15, color: Toon.on(color))),
                if (line != null)
                  Text(
                    line,
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.on(color)),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final ms = now.millisecondsSinceEpoch;
    final n = _notice, h = _held;
    final message = '${n?['message'] ?? ''}'.trim();
    final paused = n?['paused'] == true;
    final noticeUntil = _int(n?['until']);
    final play = h == null || !h.containsKey('play') ? null : _int(h['play']) ?? 0;
    final name = h?['name'];
    final nameUntil = _int(h?['nameUntil']) ?? 0;

    final showNotice = n != null && (message.isNotEmpty || paused) && _on(noticeUntil, ms);
    final showPlay = play != null && _on(play, ms);
    final showName = name is String && _on(nameUntil, ms);

    // Take each down when its time is up (and count the hours down).
    final ends = [
      if (showNotice && noticeUntil != null && noticeUntil > 0) noticeUntil,
      if (showPlay && play > 0) play,
      if (showName && nameUntil > 0) nameUntil,
    ];
    _over?.cancel();
    _over = null;
    if (ends.isNotEmpty) {
      final next = ends.reduce((a, b) => a < b ? a : b) - ms;
      // No sooner than a minute (the words change by the minute at most).
      _over = Timer(Duration(milliseconds: next.clamp(1000, 60000)), () {
        if (mounted) setState(() {});
      });
    }

    if (!showNotice && !showPlay && !showName) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showNotice)
          _box(
            const Key('notice banner'),
            Toon.orange,
            Icons.campaign_rounded,
            [if (message.isNotEmpty) message, if (paused) 'New online games are paused for now.'].join(' '),
            null,
          ),
        if (showPlay)
          _box(
            const Key('held banner'),
            Toon.card,
            Icons.pause_circle_rounded,
            'Games with other people are paused ${NoticeBanner.forHowLong(play, now)}',
            'A moderator paused them. You can still play the bots, and your balance is safe.',
          ),
        if (showName)
          _box(
            const Key('name banner'),
            Toon.card,
            Icons.badge_rounded,
            'Other players see you as $name ${NoticeBanner.forHowLong(nameUntil, now)}',
            'A moderator reset your name. You still see your own on this ${ScreenKind.here.noun}.',
          ),
      ],
    );
  }
}
