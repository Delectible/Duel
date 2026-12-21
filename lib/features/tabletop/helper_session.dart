import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/stake.dart';
import '../../core/online/party.dart';
import '../../core/online/screen_kind.dart';
import '../../core/session/play_setup.dart';
import 'tools/shared_tool.dart';

/// What the app needs to know about a helper to run it as a party session:
/// how to name it, and whether it's game-like (Bank!, the chip bank, the
/// card dealer: a game in progress, so the host is asked before closing it
/// for everyone). The full list, with pages and tiles, is `helpers.dart`.
class HelperKind {
  const HelperKind({required this.id, required this.title, required this.called, this.gameLike = false});

  /// The party's `helper.kind` ('bank', 'chips', 'scorer'…).
  final String id;

  /// "Chip bank".
  final String title;

  /// In a sentence: "the chip bank", "Bank!".
  final String called;

  final bool gameLike;
}

/// Which party sessions are on screen (and which were opened already, so
/// a member's app opens each new one by itself only once).
abstract final class HelperSessions {
  static final _showing = <String, int>{};

  /// Sessions this app has opened (or the member backed out of).
  static final opened = <String>{};

  /// Pushed, about to show.
  static final _coming = <String>{};

  /// On screen (or on its way).
  static bool showing(String? id) => id != null && ((_showing[id] ?? 0) > 0 || _coming.contains(id));

  /// [route] shows session [id] (until it's gone).
  static Future<void> push(NavigatorState nav, String id, Route<void> route) {
    opened.add(id);
    _coming.add(id);
    return nav.push(route).whenComplete(() => _coming.remove(id));
  }

  /// Tests: start over.
  static void reset() {
    _showing.clear();
    _coming.clear();
    opened.clear();
  }
}

/// Wraps a helper's page. Alone, it does nothing. As the party's session:
///
/// * a member's page closes by itself when the host closes it, leaves the
///   party or starts a game (with a word, except for the game);
/// * the host closing the page closes it for everyone (asked first for a
///   game-like helper);
/// * the page starts over when the party changes under it (it was alone,
///   now it's the party's, or back).
class HelperFrame extends StatefulWidget {
  const HelperFrame({super.key, required this.kind, required this.child});

  final HelperKind kind;
  final Widget child;

  /// The helper's back button: the host of a party's game-like helper is
  /// asked first; closing it ends it for everyone.
  static Future<void> leave(BuildContext context) async {
    final frame = context.findAncestorStateOfType<_HelperFrameState>();
    if (frame == null) {
      await Navigator.of(context).maybePop();
      return;
    }
    await frame._leave();
  }

  /// The party session [context]'s helper is part of (null: alone).
  static String? sessionOf(BuildContext context) =>
      context.findAncestorStateOfType<_HelperFrameState>()?._session;

  /// The phone's back (a gesture, the browser's) goes to [back] first: a
  /// helper's inner panel (Bank!'s game back to its setup). It returns
  /// true if it went back; false lets the helper close. Null: none. False
  /// if there's no frame.
  static bool onBack(BuildContext context, Future<bool> Function()? back) {
    final frame = context.findAncestorStateOfType<_HelperFrameState>();
    if (frame == null) return false;
    if (frame._back != back) {
      frame._back = back;
      // The back gesture's say changes with it.
      WidgetsBinding.instance.addPostFrameCallback((_) => frame._refresh());
    }
    return true;
  }

  @override
  State<HelperFrame> createState() => _HelperFrameState();
}

class _HelperFrameState extends State<HelperFrame> {
  PartyService? _party;
  String? _session;

  /// This page is on its way out (don't close it twice).
  var _closing = false;

  /// An inner panel's back (see [HelperFrame.onBack]).
  Future<bool> Function()? _back;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final party = PlaySetupScope.maybeOf(context)?.party;
    if (party == _party) return;
    _party?.removeListener(_check);
    _party = party?..addListener(_check);
    final h = sharedParty(party) == null ? null : party!.helper;
    if (_session == null && h != null && h.kind == widget.kind.id) _begin(h.id);
  }

  void _begin(String id) {
    _session = id;
    HelperSessions._coming.remove(id);
    HelperSessions._showing[id] = (HelperSessions._showing[id] ?? 0) + 1;
    HelperSessions.opened.add(id);
  }

  void _end() {
    final id = _session;
    if (id == null) return;
    final n = (HelperSessions._showing[id] ?? 1) - 1;
    if (n <= 0) {
      HelperSessions._showing.remove(id);
    } else {
      HelperSessions._showing[id] = n;
    }
  }

  bool get _host => _party?.isHost ?? false;

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Shared, and still the party's.
  bool get _live => _session != null && _party?.helper?.id == _session;

  void _check() {
    final p = _party;
    if (p == null || !mounted || _closing) return;
    // Left the party (or it ended): the page goes on, alone.
    if (p.party == null) return;
    final id = _session;
    if (id == null || p.helper?.id == id) return;
    // Closed for everyone: this page goes too.
    _closing = true;
    final ended = p.helperEnded;
    final why = ended != null && ended['id'] == id ? '${ended['why']}' : 'closed';
    final by = ended?['by'] is String ? ended!['by']! as String : 'The host';
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final called = widget.kind.called;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route == null || !route.isActive) return;
      if (route.isCurrent || why != 'game') {
        // Anything open over it (a sheet, a dialog) goes with it.
        nav.popUntil((r) => r == route);
        nav.pop();
      } else {
        // A game opened over it: it just goes from underneath.
        nav.removeRoute(route);
      }
      if (_host || why == 'game') return;
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              why == 'left' ? '$by left the party: $called is over.' : '$by closed $called.',
            ),
          ),
        );
    });
  }

  /// The host closes it for everyone (once).
  void _closeForAll() {
    final p = _party;
    final id = _session;
    if (p == null || id == null || !_host || !_live) return;
    _closing = true;
    unawaited(p.helperCall(id: id));
  }

  Future<void> _leave() async {
    final p = _party;
    if (_host && _live && widget.kind.gameLike) {
      final kind = ScreenKind.here;
      final ok = await askToon(
        context,
        title: 'Close ${widget.kind.called} for everyone?',
        body: 'It closes on everyone\'s ${kind == ScreenKind.phone ? 'phones' : 'screens'} too.',
        no: 'Keep playing',
        yes: 'Close it',
      );
      if (!ok || !mounted) return;
    }
    _closeForAll();
    if (!mounted) return;
    if (p != null && !_host && _live) HelperSessions.opened.add(_session!);
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _party?.removeListener(_check);
    _end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = sharedParty(PlaySetupScope.maybeOf(context)?.party);
    final ask = _host && _live && widget.kind.gameLike;
    return PopScope(
      canPop: !ask && _back == null,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) {
          final back = _back;
          if (back != null && await back()) return;
          if (mounted) unawaited(_leave());
        } else if (!_closing) {
          // Gone some other way (out to home, say): closed for everyone.
          _closeForAll();
        }
      },
      // Out of the party (or into one): the page starts over.
      child: KeyedSubtree(key: ValueKey(p == null ? 'solo' : (_session ?? 'party ${p.partyId}')), child: widget.child),
    );
  }
}
