import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/account/rate_moment.dart';
import '../../core/legal.dart';
import '../../core/theme/toon.dart';

/// On home, once ever, after a win with friends ([RateMoment]): "Enjoying
/// Duel?" with the store's page to rate it on, or not now. Either answer
/// and it never shows again.
class RateCard extends StatelessWidget {
  const RateCard({super.key});

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    return Fold(
      child: !RateMoment.ask(account)
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ToonBox(
                key: const Key('rate card'),
                color: Toon.card,
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                child: Row(
                  children: [
                    const Icon(Icons.star_rounded, color: Toon.yellow, size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Enjoying Duel?', style: Toon.text(17, weight: FontWeight.w700)),
                          Text(
                            'A rating helps more tables fill.',
                            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ToonButton(
                      key: const Key('rate not now'),
                      color: Toon.card,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      onPressed: () => RateMoment.answered(account),
                      child: Text('Not now', style: Toon.text(15)),
                    ),
                    const SizedBox(width: 8),
                    ToonButton(
                      key: const Key('rate it'),
                      color: Toon.green,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      onPressed: () {
                        final url = Legal.rateUrl;
                        RateMoment.answered(account);
                        if (url != null) unawaited(Legal.open('$url'));
                      },
                      child: Text('Rate it', style: Toon.text(15)),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
