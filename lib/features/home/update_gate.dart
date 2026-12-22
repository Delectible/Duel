import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/app_info.dart';
import '../../core/debug/web_info.dart';
import '../../core/legal.dart';
import '../../core/online/features.dart';
import '../../core/online/party.dart';
import '../../core/online/screen_kind.dart';
import '../../core/theme/ghost_mark.dart';
import '../../core/theme/toon.dart';

/// Duel in the store: the App Store once it has an id, TestFlight until
/// then, Google Play on Android ([Legal.storeUrl]). The browser version is
/// always the newest once reloaded, so there it reloads the page.
Future<void> openStore() async {
  if (kIsWeb) return WebInfo.reload();
  final url = Legal.storeUrl;
  if (url != null) await Legal.open('$url');
}

/// The moderators' `minVersion` and `latestVersion` (1.13; see
/// [Features]): an app older than the first stops at [UpdateScreen] until
/// it's updated; one older than the second gets [UpdateNudge] on home.
/// Neither is set unless a moderator sets it.
abstract final class Updates {
  /// This app's version (tests stand in an older one).
  @visibleForTesting
  static String version = AppInfo.version;

  static bool mustUpdate(Features? f) => switch (f?.minVersion) {
    final String min => Features.older(version, min),
    _ => false,
  };

  static bool couldUpdate(Features? f) => switch (f?.latestVersion) {
    final String latest => Features.older(version, latest),
    _ => false,
  };
}

/// Shows [child] unless this app is older than the moderators' minimum.
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child});

  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  Features? _features;
  var _must = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final f = Features.of(PartyScope.of(context));
    if (identical(f, _features)) return;
    _features?.removeListener(_heard);
    _features = f?..addListener(_heard);
    _must = Updates.mustUpdate(f);
  }

  void _heard() {
    final must = Updates.mustUpdate(_features);
    if (must == _must || !mounted) return;
    // Whatever's open closes: the update screen is all there is.
    if (must) Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _must = must);
  }

  @override
  void dispose() {
    _features?.removeListener(_heard);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _must ? const UpdateScreen() : widget.child;
}

/// "Update Duel": nothing else to do here until it's newer.
class UpdateScreen extends StatelessWidget {
  const UpdateScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = kIsWeb || Legal.storeUrl != null;
    return Scaffold(
      key: const Key('update screen'),
      backgroundColor: Toon.paper,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: GhostMark(size: 72)),
                  const SizedBox(height: 14),
                  Text(
                    'Update Duel',
                    textAlign: TextAlign.center,
                    style: Toon.text(28, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    kIsWeb
                        ? 'This page is an older Duel than the tables now run. Reload it to carry on.'
                        : 'This ${ScreenKind.here.noun} has Duel ${Updates.version}, older than the tables now '
                              'run. Update to carry on: your player, friends and '
                              '${AccountScope.of(context).currency.noun} are waiting.',
                    textAlign: TextAlign.center,
                    style: Toon.text(17, weight: FontWeight.w500),
                  ),
                  const SizedBox(height: 18),
                  if (store)
                    ToonButton(
                      key: const Key('update go'),
                      color: Toon.green,
                      onPressed: () => unawaited(openStore()),
                      child: Text(
                        kIsWeb ? 'Reload' : 'Update',
                        style: Toon.text(20, weight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// On home: "A newer Duel is out", at most once a day, gone at a tap.
class UpdateNudge extends StatelessWidget {
  const UpdateNudge({super.key});

  static const _note = 'update nudge';

  /// Today, for "once a day" (tests set the clock).
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static String _today() {
    final d = clock();
    return '${d.year}-${d.month}-${d.day}';
  }

  @override
  Widget build(BuildContext context) {
    final features = Features.of(PartyScope.of(context));
    if (features == null || kIsWeb) return const SizedBox.shrink();
    final account = AccountScope.of(context);
    return ListenableBuilder(
      listenable: features,
      builder: (context, _) {
        final show = Updates.couldUpdate(features) && account.deviceNote(_note) != _today();
        void done() => account.setDeviceNote(_note, _today());
        return Fold(
          child: !show
              ? null
              : Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ToonBox(
                    key: const Key('update nudge'),
                    color: Toon.card,
                    padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.system_update_rounded),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'A newer Duel is out (${features.latestVersion}).',
                            style: Toon.text(15, weight: FontWeight.w600),
                          ),
                        ),
                        ToonButton(
                          key: const Key('nudge update'),
                          color: Toon.green,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                          onPressed: () {
                            done();
                            unawaited(openStore());
                          },
                          child: Text('Update', style: Toon.text(15)),
                        ),
                        IconButton(
                          key: const Key('nudge later'),
                          tooltip: 'Not now',
                          onPressed: done,
                          icon: Icon(Icons.close_rounded, color: Toon.muted),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}
