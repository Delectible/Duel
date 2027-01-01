import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/stake.dart';
import '../../core/online/doing.dart';
import '../../core/online/friends_service.dart';
import '../../core/online/party.dart';
import '../../core/online/push.dart';
import '../../core/online/social.dart';
import '../../core/session/seats.dart';
import '../../core/theme/toon.dart';
import '../party/arrival.dart';
import '../party/lobby.dart';
import '../party/party_screen.dart';
import '../party/rematch_notice.dart';
import '../store/gifts.dart';
import '../tabletop/helper_session.dart';
import '../tabletop/helpers.dart';
import 'friends_screen.dart';
import '../../core/session/places.dart';

/// Wraps home (the bottom screen, so it's there all the time): opens what a
/// tapped notification is about (an invite: straight into the party),
/// shows notifications that arrive while the app is open as a banner, and
/// says so when Duel has moved to another phone.
class SocialWatcher extends StatefulWidget {
  const SocialWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<SocialWatcher> createState() => _SocialWatcherState();
}

class _SocialWatcherState extends State<SocialWatcher> {
  Social? _social;
  final _subs = <StreamSubscription<Object?>>[];
  OverlayEntry? _banner;
  Timer? _bannerTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Online can come up after home is showing.
    final social = Social.of(PartyScope.of(context));
    if (social == _social) return;
    _unwatch();
    _social = social;
    if (social == null) return;
    social.addListener(_changed);
    social.friends.addListener(_opened);
    _subs
      ..add(social.opened.listen((data) => unawaited(_open(data))))
      ..add(social.received.listen(_show));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final first = social.pendingTap;
      social.pendingTap = null;
      if (first != null) unawaited(_open(first));
      _changed();
    });
  }

  /// Presents waiting when last looked. Once they're all open, their
  /// banner has nothing more to say.
  var _wrapped = 0;
  void _opened() {
    final n = _social?.friends.gifts.length ?? 0;
    if (n == 0 && _wrapped > 0 && _bannerKind == 'gift') _hideBanner();
    _wrapped = n;
  }

  String? _bannerKind;

  void _unwatch() {
    _social?.removeListener(_changed);
    _social?.friends.removeListener(_opened);
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
  }

  @override
  void dispose() {
    _unwatch();
    _hideBanner();
    super.dispose();
  }

  /// This device was removed from its player: say so once.
  void _changed() {
    final social = _social;
    final notice = social?.notice;
    if (social == null || notice == null || !mounted) return;
    social.noticeSeen();
    unawaited(
      showToonDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Toon.card,
          title: Text('Starting afresh', style: Toon.text(20, weight: FontWeight.w700)),
          content: Text(notice, style: Toon.text(16, weight: FontWeight.w500)),
          actions: [
            TextButton(
              key: const Key('notice ok'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text('OK', style: Toon.text(16)),
            ),
          ],
        ),
      ),
    );
  }

  /// A notification was tapped.
  Future<void> _open(Map<String, String> data) async {
    final party = _social?.party;
    if (party == null || !mounted) return;
    switch (data['kind']) {
      case 'invite':
        await openInvite(context, party, data);
      case 'friend':
        _jump(Place.friends, const FriendsScreen());
      case 'gift':
        // Right here, over whatever's on (a game stays where it is). Just
        // launched: the present may still be on its way.
        if (_social?.friends.gifts.isEmpty ?? true) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        if (mounted) await openGifts(context);
      case 'start' || 'turn' || 'rematch':
        // In that party: its game opens by itself (home's watcher); the
        // host's rematch notice shows there by itself.
        if (party.partyId != data['party'] && party.account.partyId != data['party']) {
          _jump(Place.party, const PartyScreen());
        }
    }
  }

  /// A notification's screen: a jump, so back from it goes home.
  void _jump(Place place, Widget screen) {
    if (!mounted) return;
    final nav = Navigator.of(context);
    unawaited(jump(nav, place, open: () => nav.push(placeRoute(place, (_) => screen))));
  }

  /// A notification while the app is open: a banner at the top (invites
  /// get Join; games about to start open by themselves; rematch asks have
  /// their own notice).
  void _show(PushNote note) {
    final kind = note.data['kind'];
    if (kind == 'start' || kind == 'turn' || kind == 'rematch' || !mounted) return;
    _hideBanner();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _banner = OverlayEntry(
      builder: (context) => InviteBanner(
        note: note,
        onOpen: () {
          _hideBanner();
          unawaited(_open(note.data));
        },
        onClose: _hideBanner,
      ),
    );
    _bannerKind = kind;
    overlay.insert(_banner!);
    _bannerTimer = Timer(const Duration(seconds: 10), _hideBanner);
  }

  void _hideBanner() {
    _bannerTimer?.cancel();
    _bannerTimer = null;
    final banner = _banner;
    _banner = null;
    banner
      ?..remove()
      ..dispose();
  }

  @override
  Widget build(BuildContext context) => RematchWatcher(child: widget.child);
}

/// A notification shown inside the app.
class InviteBanner extends StatelessWidget {
  const InviteBanner({super.key, required this.note, required this.onOpen, required this.onClose});

  final PushNote note;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final invite = note.data['kind'] == 'invite';
    // The party was ended: nothing to open.
    final ended = const {'ended', 'test', 'giftback'}.contains(note.data['kind']);
    final gift = note.data['kind'] == 'gift';
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Material(
                type: MaterialType.transparency,
                child: ToonBox(
                  key: const Key('push banner'),
                  color: Toon.yellow,
                  padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                  child: Row(
                    children: [
                      Icon(
                        invite
                            ? Icons.celebration_rounded
                            : gift || note.data['kind'] == 'giftback'
                            ? Icons.card_giftcard_rounded
                            : ended
                            ? Icons.waving_hand_rounded
                            : Icons.person_add_alt_1_rounded,
                        color: Toon.inkLight,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              note.title ?? 'Duel',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Toon.text(16, weight: FontWeight.w700, color: Toon.inkLight),
                            ),
                            if (note.body != null)
                              Text(
                                note.body!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Toon.text(13, weight: FontWeight.w500, color: Toon.inkLight),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!ended)
                        ToonButton(
                          key: const Key('banner open'),
                          color: invite || gift ? Toon.green : Toon.card,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          onPressed: onOpen,
                          child: Text(
                            invite
                                ? 'Join'
                                : gift
                                ? 'Open'
                                : 'See',
                            style: Toon.text(16, weight: FontWeight.w700),
                          ),
                        ),
                      IconButton(
                        key: const Key('banner close'),
                        tooltip: 'Close',
                        onPressed: onClose,
                        icon: const Icon(Icons.close_rounded, color: Toon.inkLight),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Into the party an invite is for ([data]: code, party, from; a join link
/// has only the code): straight in, or (in another party) after asking
/// whether to leave that one. Then the party screen.
Future<void> openInvite(BuildContext context, PartyService party, Map<String, String> data) async {
  final code = data['code'], id = data['party'];
  final from = data['from'] ?? 'your friend';
  if (code == null) return;
  bool there() => id != null ? party.partyId == id || party.account.partyId == id : party.code == code;
  void say(String message) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  // Just opened: the party you were in may still be on its way.
  if (!party.inParty && party.account.partyId != null && party.account.partyId != id) {
    await _until(party, () => party.inParty, const Duration(seconds: 4));
    if (!context.mounted) return;
  }
  if (!there()) {
    final at = int.tryParse(data['at'] ?? '');
    if (at != null &&
        FriendsService.serverNow.difference(DateTime.fromMillisecondsSinceEpoch(at)) > PendingInvite.life) {
      return say('That invite has run out. Ask $from to invite you again.');
    }
    // One seat at a time: up from a table or a game against bots first
    // (never in a party and at a table of your own at once).
    final seat = Seats.current;
    if (party.inParty) {
      final yours = party.isHost ? 'your party' : "${party.hostName}'s party";
      final leave = await showToonDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Toon.card,
          title: Text('Join $from?', style: Toon.text(20, weight: FontWeight.w700)),
          content: Text(
            'Leave $yours to join $from’s?${party.inGame ? ' You’ll leave the game you’re in.' : ''}'
            '${seat != null ? ' You leave ${seat.name} too.' : ''}',
            style: Toon.text(16, weight: FontWeight.w500),
          ),
          actions: [
            TextButton(
              key: const Key('stay in party'),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('Stay', style: Toon.text(16)),
            ),
            TextButton(
              key: const Key('leave and join'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('Leave and join', style: Toon.text(16, color: Toon.purple)),
            ),
          ],
        ),
      );
      if (leave != true || !context.mounted) return;
      // (The join itself takes you out of this one: turned away there, you
      // still have it.)
    } else if (seat != null) {
      final cost = seat.cost?.call();
      final ok = await askToon(
        context,
        title: 'Join $from?',
        body: 'You leave ${seat.name} to join $from’s party.${cost == null ? '' : ' $cost'}',
        no: 'Stay',
        yes: 'Join',
      );
      if (!ok || !context.mounted) return;
    }
    if (seat != null) await Seats.leaveAll();
    if (!context.mounted) return;
    if (await party.join(code) case final error?) return say(error);
    // Just in: the party screen says so (whose party, what happens next).
    Arrival.came(party.partyId);
    // A game is on there: its table, once the match has arrived.
    if (party.nowPlaying != null) {
      await _until(party, () => party.playing || party.nowPlaying == null, const Duration(seconds: 3));
    }
  }
  if (!context.mounted) return;
  // The party has a Tabletop helper open (Bank! at the table, the chip
  // bank): straight into it.
  final nav = Navigator.of(context);
  if (party.helper != null && !party.inGame && !party.isHost) {
    if (HelperSessions.showing(party, party.helper!.id)) return;
    return openPartyHelper(nav, party);
  }
  if (Doing.now.kind == 'party') return;
  // Out of any menus, then the party (a game you're in opens by itself,
  // and one open stays: the party opens over it; one you're not in shows
  // there: you're in the next one).
  unawaited(
    jump(nav, Place.party, open: () => nav.push(placeRoute(Place.party, (_) => const PartyScreen()))),
  ); // Came in while the party's game is on: straight to its table to watch
  // (the party is one step back); the next game deals you in.
  if (party.watching && context.mounted) openGame(context, party);
}

/// Waits (at most [most]) until [ok] says so, checking as [party] changes.
Future<void> _until(PartyService party, bool Function() ok, Duration most) {
  if (ok()) return Future.value();
  final done = Completer<void>();
  void check() {
    if (ok() && !done.isCompleted) done.complete();
  }

  party.addListener(check);
  return done.future.timeout(most, onTimeout: () {}).whenComplete(() => party.removeListener(check));
}
