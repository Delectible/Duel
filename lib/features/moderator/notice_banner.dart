import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';

/// The moderators' maintenance notice (`config/notice`), at the top of
/// home while there is one. Nothing offline or without a notice.
class NoticeBanner extends StatefulWidget {
  const NoticeBanner({super.key});

  @override
  State<NoticeBanner> createState() => _NoticeBannerState();
}

class _NoticeBannerState extends State<NoticeBanner> {
  StreamSubscription<Doc?>? _sub;
  Doc? _notice;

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
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = _notice;
    final message = '${n?['message'] ?? ''}'.trim();
    final paused = n?['paused'] == true;
    if (n == null || (message.isEmpty && !paused)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ToonBox(
        key: const Key('notice banner'),
        color: Toon.orange,
        child: Row(
          children: [
            const Icon(Icons.campaign_rounded, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                [
                  if (message.isNotEmpty) message,
                  if (paused) 'New online games are paused for now.',
                ].join(' '),
                style: Toon.text(15),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
