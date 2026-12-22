import 'dart:async';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/online/doing.dart';
import '../../core/online/party.dart';
import '../../core/online/reconnecting.dart';
import '../../core/online/social.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/online/join_link.dart';
import '../../core/online/online.dart';
import '../moderator/report.dart';
import '../friends/add_friend.dart';
import '../friends/link_device.dart' show QrPicture;
import '../tabletop/helpers.dart';
import '../../core/table/tally_line.dart';
import 'arrival.dart';
import 'lobby.dart';
import 'quick_invite.dart';
import '../../core/table/arrival.dart';
import '../../core/table/table_bits.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../core/theme/context_menu.dart';
import '../../core/theme/slow_ticker.dart';

/// Your party: start one (and send the code), or join a friend's with
/// theirs. Once you're together, the host picks games from home and both
/// phones go to the table.
class PartyScreen extends StatefulWidget {
  const PartyScreen({super.key, this.start = false});

  /// Starts a party as it opens, if you're in none ("Friends" on a new
  /// player's first question): the invite's what they came for.
  final bool start;

  @override
  State<PartyScreen> createState() => _PartyScreenState();
}

class _PartyScreenState extends State<PartyScreen> {
  final _code = TextEditingController();

  /// Who walks in while you're looking (their face drops into place).
  final _arrivals = Arrivals();

  /// How the new party will pick its games.
  var _mode = 'host';

  @override
  void initState() {
    super.initState();
    // Coming to look at the party: catch it up on your name, face and
    // version if it's behind (and hand the crown on if the host's gone).
    unawaited(PartyScope.read(context)?.hello());
    // Closed (or the page refreshed) while here: it opens here again.
    AccountScope.read(context).partyScreen = true;
    if (widget.start) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final party = mounted ? PartyScope.read(context) : null;
        if (party != null && !party.inParty && !party.busy) {
          unawaited(_send('create', () => party.create(mode: _mode)));
        }
      });
    }
  }

  /// The join QR, asked for while others are already here.
  var _qr = false;

  @override
  void dispose() {
    Arrival.seen();
    _code.dispose();
    super.dispose();
  }

  /// The share sheet with the join link (a browser: its own share, else
  /// the link is copied).
  Future<void> _share(BuildContext button, String code) async {
    final box = button.findRenderObject() as RenderBox?;
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: JoinLink.message(code),
          // A browser without a share sheet: copy, never an email.
          mailToFallbackEnabled: false,
          sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } on Object {
      // No share sheet here (tests, some browsers): copy it instead.
      await Clipboard.setData(ClipboardData(text: JoinLink.message(code)));
      _say('Copied. Paste it to your friend.');
    }
  }

  /// The button whose call is on its way ('create', 'join', 'leave'): it
  /// shows the hopping dots ([Pending]) until the referee answers.
  String? _sent;

  /// Sends what button [what] asked for; says what came of it.
  Future<void> _send(String what, Future<String?> Function() call) async {
    setState(() => _sent = what);
    final said = await call();
    if (mounted) setState(() => _sent = null);
    _say(said);
  }

  void _say(String? message) {
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) AccountScope.read(context).partyScreen = false;
    },
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final party = PartyScope.of(context);
    final header = Row(
      children: [
        ToonButton(
          color: Toon.card,
          padding: const EdgeInsets.all(8),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).pop(),
          child: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: 12),
        Text('Your party', style: Toon.text(26, weight: FontWeight.w700)),
        // The same chip as in a game while calls aren't getting through.
        LineStatus(party: party),
      ],
    );
    if (party == null) {
      return Scaffold(
        body: SplitPage(
          left: [
            header,
            const SizedBox(height: 16),
            // Not a bare note: a picture of what's missing.
            Center(
              child: Container(
                width: 96,
                height: 96,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: Toon.box(Toon.blue, radius: 48, shadow: 4),
                child: const Icon(Icons.wifi_off_rounded, size: 48, color: Toon.inkLight),
              ),
            ),
            ToonBox(
              child: Text(
                !Online.configured
                    ? 'Playing with friends in the browser is coming soon: for now, get the app. '
                          'Bots work any time.'
                    : kIsWeb
                    ? 'Playing with friends needs the internet. Connect, then reload the page. Bots work any time.'
                    : "Playing with friends needs the internet. Connect, then close and reopen Duel. "
                          'Bots work any time.',
                style: Toon.text(16, weight: FontWeight.w500),
              ),
            ),
          ],
          right: const [],
        ),
      );
    }
    return DoingMark(
      doing: const DoingNow('party'),
      child: Scaffold(
        body: SplitPage(
          left: [
            header,
            const SizedBox(height: 16),
            ...party.inParty ? _inParty(party) : _start(party),
            ..._friends(party),
          ],
          right: party.inParty ? _members(party) : _join(party),
        ),
      ),
    );
  }

  /// Invite a friend with one tap (a notification brings them straight
  /// in): the usual ones first, then Others / Friends for the rest.
  List<Widget> _friends(PartyService party) {
    final social = Social.of(party);
    if (social == null) return const [];
    return [
      Text('Quick invite', style: Toon.text(18, weight: FontWeight.w700)),
      const SizedBox(height: 8),
      QuickInvite(key: const Key('quick invite'), social: social, mode: _mode),
      const SizedBox(height: 16),
    ];
  }

  /// How games get picked: the choices.
  static const _modes = [
    ('host', 'The host', 'You pick; it starts for everyone.', Icons.star_rounded),
    ('vote', 'A vote', 'Everyone picks; most votes wins (a coin toss on a tie).', Icons.how_to_vote_rounded),
    ('first', 'First come', 'Whoever hits Play first picks.', Icons.bolt_rounded),
  ];

  /// In the party: how games are picked. The host changes it between
  /// games; everyone sees it.
  List<Widget> _pickMode(PartyService party) {
    final now = _modes.firstWhere((m) => m.$1 == party.mode, orElse: () => _modes.first);
    return [
      const SizedBox(height: 6),
      Text('Who picks the games?', style: Toon.text(18, weight: FontWeight.w700)),
      const SizedBox(height: 8),
      if (!party.isHost)
        Text(
          key: const Key('party mode'),
          '${now.$2}. ${party.hostName} can change it.',
          style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
        )
      else ...[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (mode, title, _, icon) in _modes)
              ToonButton(
                key: Key('party mode $mode'),
                color: party.mode == mode ? Toon.yellow : Toon.card,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                onPressed: party.busy || party.playing || party.mode == mode
                    ? null
                    : () async => _say(await party.setMode(mode)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 20, color: Toon.on(party.mode == mode ? Toon.yellow : Toon.card)),
                    const SizedBox(width: 6),
                    Text(
                      title,
                      style: Toon.text(15, color: Toon.on(party.mode == mode ? Toon.yellow : Toon.card)),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          party.playing ? 'You can change it once this game is over.' : now.$3,
          style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
        ),
      ],
      const SizedBox(height: 10),
    ];
  }

  // --- Not in a party yet ----------------------------------------------------

  List<Widget> _start(PartyService party) => [
    Text(
      'A party stays together from game to game. Start one and send the code, '
      'or type in the one you were sent.',
      style: Toon.text(16, weight: FontWeight.w500),
    ),
    const SizedBox(height: 16),
    Text('Who picks the games?', style: Toon.text(18, weight: FontWeight.w700)),
    const SizedBox(height: 8),
    for (final (mode, title, about, icon) in _modes)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ToonButton(
          key: Key('mode $mode'),
          color: _mode == mode ? Toon.yellow : Toon.card,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          onPressed: () => setState(() => _mode = mode),
          child: Row(
            children: [
              Icon(icon, color: Toon.on(_mode == mode ? Toon.yellow : Toon.card)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Toon.text(16, color: Toon.on(_mode == mode ? Toon.yellow : Toon.card)),
                    ),
                    Text(
                      about,
                      textAlign: TextAlign.start,
                      style: Toon.text(
                        13,
                        weight: FontWeight.w500,
                        color: Toon.on(_mode == mode ? Toon.yellow : Toon.card),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    const SizedBox(height: 8),
    ToonButton(
      key: const Key('create party'),
      color: Toon.purple,
      padding: const EdgeInsets.all(16),
      onPressed: party.busy ? null : () => _send('create', () => party.create(mode: _mode)),
      child: Pending(
        on: _sent == 'create',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.celebration_rounded),
            const SizedBox(width: 8),
            Text('Start a party', style: Toon.text(20, weight: FontWeight.w700)),
          ],
        ),
      ),
    ),
    const SizedBox(height: 16),
  ];

  List<Widget> _join(PartyService party) => [
    Text('Join a party', style: Toon.text(18, weight: FontWeight.w700)),
    const SizedBox(height: 8),
    ToonBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Got a code?', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: Toon.box(Toon.paper, radius: 12, shadow: 0),
                  child: TextField(
                    key: const Key('code field'),
                    controller: _code,
                    maxLength: 6,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: Toon.text(24, weight: FontWeight.w700).copyWith(letterSpacing: 4),
                    cursorColor: Toon.fg,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                      hintText: 'ABC123',
                    ),
                    onSubmitted: (_) => _joinNow(party),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ToonButton(
                key: const Key('join'),
                color: Toon.green,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                onPressed: party.busy ? null : () => _joinNow(party),
                child: Pending(
                  on: _sent == 'join',
                  child: Text('Join', style: Toon.text(18, weight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
  ];

  Future<void> _joinNow(PartyService party) async {
    FocusScope.of(context).unfocus();
    await _send('join', () => party.join(_code.text));
  }

  // --- In a party --------------------------------------------------------------

  List<Widget> _inParty(PartyService party) {
    final code = party.code ?? '';
    final alone = party.size < 2;
    final arrived = ArrivalCard.shows(party);
    return [
      // Just in by an invite: whose party, and what happens next.
      ArrivalCard(party: party),
      NowPlaying(party: party),
      // How the night stands, across games.
      TallyLine(party: party, boxed: true, padding: const EdgeInsets.only(bottom: 12)),
      // The Tabletop helper the party has open, when it isn't on screen.
      const HelperBanner(),
      ToonBox(
        color: Toon.yellow,
        child: Column(
          children: [
            Text('Party code', style: Toon.text(15, color: Toon.inkLight)),
            FittedBox(
              child: Text(
                code,
                key: const Key('party code'),
                style: Toon.text(
                  44,
                  weight: FontWeight.w700,
                  color: Toon.inkLight,
                ).copyWith(letterSpacing: 8),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                ToonButton(
                  key: const Key('copy code'),
                  color: Toon.card,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: JoinLink.message(code)));
                    _say('Copied. Paste it to your friend.');
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.copy_rounded, size: 20),
                      const SizedBox(width: 6),
                      Text('Copy invite', style: Toon.text(16)),
                    ],
                  ),
                ),
                Builder(
                  builder: (context) => ToonButton(
                    key: const Key('share link'),
                    color: Toon.card,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    onPressed: () => _share(context, code),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.ios_share_rounded, size: 20),
                        const SizedBox(width: 6),
                        Text('Share', style: Toon.text(16)),
                      ],
                    ),
                  ),
                ),
                // With company the QR folds away; one tap brings it back
                // for the next person in the room.
                if (!alone && code.isNotEmpty)
                  ToonButton(
                    key: const Key('show qr'),
                    color: Toon.card,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    onPressed: () => setState(() => _qr = !_qr),
                    child: Tooltip(
                      message: _qr ? 'Hide the QR' : 'Show a QR to scan',
                      child: Icon(_qr ? Icons.close_rounded : Icons.qr_code_2_rounded, size: 20),
                    ),
                  ),
              ],
            ),
            // Waiting for someone: the link as a QR, for a friend beside you.
            if ((alone || _qr) && code.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                child: QrPicture(key: const Key('party qr'), text: JoinLink.url(code), size: 120),
              ),
              const SizedBox(height: 4),
              Text('Scan to join', style: Toon.text(13, color: Toon.inkLight)),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      // (The arrival card has just said it.)
      if (!arrived)
        Text(
          alone
              ? 'Send your friend the link (or the code). When they open it, or type the code in, '
                    'they pop up here.'
              : switch (party.mode) {
                  'vote' =>
                    'Everyone is here. Each of you votes for a game on the home screen; '
                        'when everyone has voted, the winner starts (a coin toss on a tie).'
                        '${party.votes.isEmpty ? '' : ' ${party.votes.length} of ${party.members.length} voted.'}',
                  'first' => 'Everyone is here. Whoever picks a game first on the home screen starts it.',
                  _ =>
                    party.isHost
                        ? 'Everyone is here. Pick a game on the home screen and it starts for everyone.'
                        : '${party.hostName} picks the game. It starts here by itself.',
                },
          style: Toon.text(16, weight: FontWeight.w500),
        ),
      const SizedBox(height: 12),
      if (!alone && party.isHost)
        ToonButton(
          key: const Key('pick game'),
          color: Toon.green,
          padding: const EdgeInsets.all(14),
          onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
          child: Text('Pick a game', style: Toon.text(20, weight: FontWeight.w700)),
        ),
      const SizedBox(height: 12),
    ];
  }

  List<Widget> _members(PartyService party) => [
    Text('Who’s here', style: Toon.text(18, weight: FontWeight.w700)),
    const SizedBox(height: 8),
    for (final m in party.members)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Pop(
          key: ValueKey(m.uid),
          // A right click (a mouse): add them as a friend, or report them.
          // A tap: their card, with the same.
          child: ContextMenuRegion(
            items: () => [
              if (!m.you) ?AddFriendButton.menuItem(context, m.uid),
              if (!m.you && party.partyId != null)
                reportMenuItem(
                  context,
                  uid: m.uid,
                  persona: m.persona,
                  met: (kind: 'party', id: party.partyId!),
                ),
            ],
            child: GestureDetector(
              onTap: m.you || party.partyId == null
                  ? null
                  : () => showPlayerCard(
                      context,
                      uid: m.uid,
                      persona: m.persona,
                      met: (kind: 'party', id: party.partyId!),
                    ),
              child: ToonBox(
                key: Key('member ${m.you ? 'you' : m.persona.name}'),
                padding: const EdgeInsets.all(10),
                child: Opacity(
                  // Not seen for a while (phone off, app closed): dimmed, and
                  // left out of games until they're back.
                  opacity: m.away ? 0.5 : 1,
                  child: Row(
                    children: [
                      Arrives(
                        _arrivals..saw(party.partyId, party.members.map((m) => m.uid)),
                        m.uid,
                        child: _HostFace(member: m),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(m.persona.name, style: Toon.text(18))),
                      if (m.away)
                        Text(
                          'Away',
                          key: Key('away ${m.persona.name}'),
                          style: Toon.text(14, color: Toon.muted),
                        )
                      else if (m.host)
                        Text('Host', style: Toon.text(14, color: Toon.muted)),
                      if (!m.you) AddFriendButton(uid: m.uid),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    if (party.members.length < 2) const _Waiting(),
    ..._bots(party),
    ..._pickMode(party),
    const SizedBox(height: 8),
    Align(
      alignment: Alignment.centerLeft,
      child: ToonButton(
        key: const Key('leave party'),
        color: Toon.card,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        onPressed: party.busy ? null : () => _send('leave', party.leave),
        child: Pending(
          on: _sent == 'leave',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.logout_rounded, size: 20),
              const SizedBox(width: 6),
              Text('Leave party', style: Toon.text(16)),
            ],
          ),
        ),
      ),
    ),
    const SizedBox(height: 16),
  ];

  /// Bots fill seats (each with its own difficulty). Only the host changes
  /// them; everyone sees who's sitting in.
  List<Widget> _bots(PartyService party) {
    final bots = party.bots;
    if (bots.isEmpty && !party.isHost) return const [];
    void save(List<PartyBot> next) async => _say(await party.setBots(next));
    return [
      const SizedBox(height: 6),
      Text('Bots', style: Toon.text(18, weight: FontWeight.w700)),
      const SizedBox(height: 8),
      for (final (i, b) in bots.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Pop(
            key: ValueKey('bot ${b.name}'),
            // A right click (the host, a mouse): harder / easier, remove.
            child: ContextMenuRegion(
              items: () => [
                if (party.isHost) ...[
                  for (final d in Difficulty.values)
                    if (d != b.difficulty)
                      ContextItem(
                        'Make it ${d.label}',
                        key: Key('menu bot ${d.name}'),
                        icon: Icons.tune_rounded,
                        onTap: party.busy
                            ? null
                            : () => save([
                                for (final (k, x) in bots.indexed) k == i ? x.copyWith(difficulty: d) : x,
                              ]),
                      ),
                  ContextItem(
                    'Remove ${b.name}',
                    key: const Key('menu bot remove'),
                    icon: Icons.close_rounded,
                    danger: true,
                    onTap: party.busy ? null : () => save([...bots]..removeAt(i)),
                  ),
                ],
              ],
              child: ToonBox(
                key: Key('bot $i'),
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    Padding(padding: const EdgeInsets.only(left: 4), child: Face(b.persona, size: 44)),
                    const SizedBox(width: 12),
                    Expanded(child: Text(b.name, style: Toon.text(18))),
                    _DifficultyChip(
                      key: Key('bot $i difficulty'),
                      difficulty: b.difficulty,
                      onTap: party.isHost && !party.busy
                          ? () => save([
                              for (final (k, x) in bots.indexed)
                                k == i
                                    ? x.copyWith(
                                        difficulty: Difficulty
                                            .values[(x.difficulty.index + 1) % Difficulty.values.length],
                                      )
                                    : x,
                            ])
                          : null,
                    ),
                    if (party.isHost) ...[
                      const SizedBox(width: 6),
                      ToonButton(
                        key: Key('bot $i remove'),
                        color: Toon.card,
                        padding: const EdgeInsets.all(6),
                        radius: 10,
                        tooltip: 'Remove ${b.name}',
                        onPressed: party.busy ? null : () => save([...bots]..removeAt(i)),
                        child: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      if (party.isHost)
        Align(
          alignment: Alignment.centerLeft,
          child: ToonButton(
            key: const Key('add bot'),
            color: Toon.teal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            onPressed: party.busy || party.size >= PartyService.maxTable
                ? null
                : () {
                    final used = {for (final b in bots) b.name};
                    final pick = Persona.bots(4, Random()).firstWhere(
                      (p) => !used.contains(p.name),
                      orElse: () => Persona.bots(1, Random()).single,
                    );
                    save([
                      ...bots,
                      PartyBot(name: pick.name, look: pick.look, difficulty: Difficulty.normal),
                    ]);
                  },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.smart_toy_rounded, size: 20),
                const SizedBox(width: 6),
                Text(
                  party.size >= PartyService.maxTable ? 'Table full (6)' : 'Add a bot',
                  style: Toon.text(16),
                ),
              ],
            ),
          ),
        ),
      const SizedBox(height: 12),
    ];
  }
}

/// Easy / Normal / Hard, tap to change (host).
class _DifficultyChip extends StatelessWidget {
  const _DifficultyChip({super.key, required this.difficulty, required this.onTap});

  final Difficulty difficulty;
  final VoidCallback? onTap;

  static const _colors = {
    Difficulty.easy: Toon.green,
    Difficulty.normal: Toon.yellow,
    Difficulty.hard: Toon.red,
  };

  @override
  Widget build(BuildContext context) => ToonButton(
    color: _colors[difficulty]!,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    radius: 10,
    tooltip: onTap == null ? null : 'Bot difficulty',
    onPressed: onTap ?? () {},
    child: Text(difficulty.label, style: Toon.text(14, color: Toon.inkLight)),
  );
}

/// A face, with a little crown on the host's.
class _HostFace extends StatelessWidget {
  const _HostFace({required this.member});

  final PartyMember member;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 56,
    height: 56,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(left: 4, top: 6, child: Face(member.persona, size: 48)),
        if (member.host)
          Positioned(
            right: -6,
            top: -8,
            child: Transform.rotate(
              angle: 0.35,
              child: const Face.part(key: Key('crown'), Avatar(hat: Hat.crown), FacePart.hat, size: 30),
            ),
          ),
      ],
    ),
  );
}

/// An empty seat, gently pulsing, while you wait for a friend.
class _Waiting extends StatefulWidget {
  const _Waiting();

  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting> with SlowTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: FadeTransition(
      opacity: Tween(begin: 0.45, end: 1.0).animate(_pulse),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Toon.muted, width: 2),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              margin: const EdgeInsets.only(left: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Toon.muted, width: 2),
              ),
              child: Icon(Icons.question_mark_rounded, color: Toon.muted),
            ),
            const SizedBox(width: 12),
            Text('Waiting for a friend…', style: Toon.text(17, color: Toon.muted)),
          ],
        ),
      ),
    ),
  );
}
