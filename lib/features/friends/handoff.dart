import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/account/stake.dart';
import '../../core/online/doing.dart';
import '../../core/online/handoff_link.dart';
import '../../core/online/party.dart';
import '../../core/online/screen_kind.dart';
import '../../core/online/social.dart';
import '../../core/session/places.dart';
import '../home/first_step.dart';
import '../party/party_screen.dart';

/// Opens a handoff link (`/l/CODE`: "Continue in the app" in the browser,
/// or its QR): this device becomes the player the code names, then goes
/// where that player is (their party; its game opens by itself). Sits
/// above the welcome screen: a new install has nothing to lose and nothing
/// to type, so it's linked at once. A device that already has a player on
/// it asks first (what's on it is left behind).
class HandoffWatcher extends StatefulWidget {
  const HandoffWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<HandoffWatcher> createState() => _HandoffWatcherState();
}

class _HandoffWatcherState extends State<HandoffWatcher> {
  Social? _social;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    HandoffLink.pending.addListener(_check);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Online can come up after the first screen shows: the link waits.
    _social = Social.of(PartyScope.of(context));
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    HandoffLink.pending.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final social = _social;
    if (!mounted || _busy || social == null || HandoffLink.pending.value == null) return;
    final code = HandoffLink.take();
    if (code != null) unawaited(_carryOn(social, code));
  }

  void _say(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _carryOn(Social social, String code) async {
    final account = AccountScope.read(context);
    _busy = true;
    try {
      // Someone already plays here: their say first.
      if (!account.newPlayer) {
        final ok = await askToon(
          context,
          title: 'Carry on here?',
          body:
              'This ${ScreenKind.here.noun} becomes the player from your other device: '
              'same name, friends and balance. What’s on it now is left behind.',
          no: 'Not now',
          yes: 'Carry on',
        );
        if (!ok || !mounted) return;
      }
      final error = await social.linkIn(code);
      if (!mounted) return;
      if (error != null) return _say(error);
      _say('Welcome back${account.name == 'You' ? '' : ', ${account.name}'}.');
      // Where that player is: their party (heard with the first hello).
      final party = social.party;
      await _until(party, () => party.inParty, const Duration(seconds: 4));
      // Not over the 18-or-over step: the party waits for the answer.
      await _until(account, () => !mounted || !FirstStep.needed(account));
      if (!mounted || !party.inParty || Doing.now.kind == 'party') return;
      final nav = Navigator.of(context);
      unawaited(
        jump(nav, Place.party, open: () => nav.push(placeRoute(Place.party, (_) => const PartyScreen()))),
      );
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Waits (at most [most]) until [ok] says so, checking as [on] changes.
Future<void> _until(Listenable on, bool Function() ok, [Duration? most]) {
  if (ok()) return Future.value();
  final done = Completer<void>();
  void check() {
    if (ok() && !done.isCompleted) done.complete();
  }

  on.addListener(check);
  final wait = most == null ? done.future : done.future.timeout(most, onTimeout: () {});
  return wait.whenComplete(() => on.removeListener(check));
}
