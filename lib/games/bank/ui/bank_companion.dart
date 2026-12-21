import 'dart:async';
import 'dart:math';

import 'package:duel_engine/bank/bank.dart';
import 'package:duel_engine/bank/bank_table.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/online/party.dart';
import '../../../core/online/screen_kind.dart';
import '../../../core/session/play_setup.dart';
import '../../../core/sound/sound.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/desktop.dart' show Zoom, gutter;
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import '../../../features/settings/sound_controls.dart';
import '../../../features/tabletop/helper_session.dart';
import '../../../features/tabletop/tools/shared_tool.dart';
import 'bank_bits.dart';
import 'bank_table_controller.dart';

/// Playing Bank! in person (the Tabletop's Bank! helper): the phone in the
/// middle of the table keeps the bank and the scores. With dice it rolls
/// them too (big, for everyone to see); without, you roll real dice and tap
/// in what came up.
///
/// In a party it's the party's (the host opens it): the host sets it up and
/// rolls; everyone's phone follows into the game, and each player banks
/// their own entry from their own phone ("that's me" claims an entry typed
/// in for someone without a phone). The host can do anything.
class BankCompanionSetup extends StatefulWidget {
  const BankCompanionSetup({super.key});

  @override
  State<BankCompanionSetup> createState() => _BankCompanionSetupState();
}

class _BankCompanionSetupState extends State<BankCompanionSetup> {
  var _dice = true;
  var _rounds = 15;
  final List<TextEditingController> _names = [];

  /// The party member each name is (null: typed in).
  final List<String?> _uids = [];

  late final PartyService? _party = sharedParty(PlaySetupScope.read(context)?.party);
  late final BankTableController c = _party == null
      ? BankTableController.local()
      : BankTableController.shared(_party!);

  /// Alone or the host: the game is on (after Start).
  var _playing = false;

  @override
  void initState() {
    super.initState();
    final p = _party;
    // With your party: everyone in it (each can be taken off).
    if (p != null) {
      for (final m in p.members) {
        _names.add(TextEditingController(text: m.you ? p.account.name : m.persona.name));
        _uids.add(m.uid);
      }
    } else {
      _names
        ..add(TextEditingController(text: AccountScope.maybeRead(context)?.name ?? 'Player 1'))
        ..add(TextEditingController(text: 'Player 2'));
      _uids.addAll([null, null]);
    }
    c.addListener(_changed);
  }

  void _changed() {
    final e = c.error;
    if (e != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e), duration: const Duration(seconds: 2)));
      c.error = null;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    c
      ..removeListener(_changed)
      ..dispose();
    for (final n in _names) {
      n.dispose();
    }
    super.dispose();
  }

  List<String> get _players => [
    for (final (i, n) in _names.indexed) n.text.trim().isEmpty ? 'Player ${i + 1}' : n.text.trim(),
  ];

  /// The party's game is the one on screen: the host moved everyone to it.
  bool get _partyGame {
    final h = _party?.helper;
    return h != null && h.panel == 'game' && c.table.session == h.id && c.table.players > 0;
  }

  /// Alone or the host: the game is on when they say; everyone else
  /// follows the host.
  bool get _inGame => _party == null || _party!.isHost ? _playing : _partyGame;

  Future<void> _start() async {
    final names = _players;
    final p = _party;
    if (p != null && p.helper?.kind != 'bank') {
      // Not the party's session yet (opened before the party had one): it
      // is now, so everyone's phone can follow.
      final error = await p.helperCall(kind: 'bank', panel: 'setup');
      if (!mounted) return;
      if (error != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(error)));
        return;
      }
    }
    // At once here (the referee hears it on the way).
    final game = c.table.game;
    final sent = c.apply({
      'op': 'new',
      'names': names,
      'uids': _uids,
      'rounds': _rounds,
      'dice': _dice,
      'session': _party?.helper?.id,
    });
    unawaited(sent);
    if (c.table.game == game) return; // refused (it says why)
    if (!mounted) return;
    setState(() => _playing = true);
    if (_party != null) {
      // Everyone's phone follows into the game.
      final error = await _party!.helperCall(kind: 'bank', panel: 'game');
      if (error != null && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(error)));
      }
    }
  }

  /// From the game back to the setup (the host: everyone's with them).
  Future<bool> _toSetup() async {
    if (_party != null && !_party!.isHost) return false;
    if (c.table.steps.isNotEmpty &&
        !c.table.play().isOver &&
        !await askToon(
          context,
          title: 'End this game?',
          body: 'The scores won\'t be kept.',
          no: 'Keep playing',
          yes: 'End',
        )) {
      return true;
    }
    if (!mounted) return true;
    setState(() => _playing = false);
    if (_party != null) unawaited(_party!.helperCall(kind: 'bank', panel: 'setup'));
    return true;
  }

  Widget _option(String label, bool on, VoidCallback tap, {Key? key}) => Expanded(
    child: ToonButton(
      key: key,
      color: on ? Toon.yellow : Toon.card,
      padding: const EdgeInsets.symmetric(vertical: 10),
      onPressed: tap,
      child: FittedBox(child: Text(label, maxLines: 1)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final inGame = _inGame;
    // The phone's back: the game goes back to the setup (the host's, or
    // alone); otherwise the helper closes.
    HelperFrame.onBack(context, inGame && c.host ? _toSetup : null);
    if (inGame) {
      return BankCompanion(
        key: ValueKey('bank ${c.table.game}'),
        controller: c,
        onBack: c.host ? _toSetup : null,
      );
    }
    final p = _party;
    final watching = p != null && !p.isHost;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => ListView(
            padding: EdgeInsets.fromLTRB(gutter(box.maxWidth, 560), 16, gutter(box.maxWidth, 560), 16),
            children: [
              Row(
                children: [
                  ToonButton(
                    color: Toon.card,
                    padding: const EdgeInsets.all(8),
                    tooltip: 'Back',
                    onPressed: () => HelperFrame.leave(context),
                    child: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('Bank! at the table', style: Toon.text(24, weight: FontWeight.w700)),
                  ),
                  const SoundButton(),
                  const PartyButton(),
                ],
              ),
              const SizedBox(height: 6),
              if (watching) ...[
                const SizedBox(height: 40),
                Center(child: WatchingNote('Waiting for ${p.hostName} to start')),
                const SizedBox(height: 12),
                Text(
                  Desktop.words(
                    '${p.hostName} sets it up and rolls. Your screen follows the game: tap your name to bank.',
                  ),
                  textAlign: TextAlign.center,
                  style: Toon.text(15, color: Toon.muted),
                ),
              ] else ...[
                Text(
                  p != null
                      ? 'You roll and keep the bank. Everyone in your party follows on their own screen and banks '
                            'from it; you can bank for anyone.'
                      : Desktop.words(
                          'Put the ${ScreenKind.here.noun} in the middle. It keeps the bank and everyone\'s score; '
                          'anyone can tap a name to bank.',
                        ),
                  style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
                ),
                const SizedBox(height: 16),
                Text('Dice', style: Toon.text(18, weight: FontWeight.w700)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _option(
                      'Roll on the ${ScreenKind.here.noun}',
                      _dice,
                      () => setState(() => _dice = true),
                      key: const Key('mode dice'),
                    ),
                    const SizedBox(width: 8),
                    _option(
                      'Our own dice',
                      !_dice,
                      () => setState(() => _dice = false),
                      key: const Key('mode scores'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  _dice
                      ? Desktop.words('Big dice on screen, rolled with a tap, with all the drama.')
                      : Desktop.words(
                          'Scoring only: roll your own dice and tap in the total (and whether it was doubles).',
                        ),
                  style: Toon.text(13, color: Toon.muted),
                ),
                const SizedBox(height: 16),
                Text('Rounds', style: Toon.text(18, weight: FontWeight.w700)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (final (i, r) in [10, 15, 20].indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _option('$r', _rounds == r, () => setState(() => _rounds = r), key: Key('rounds $r')),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Text('Players', style: Toon.text(18, weight: FontWeight.w700)),
                if (p != null)
                  Text(
                    'Everyone in your party has their own entry. Add anyone who isn\'t on the app.',
                    style: Toon.text(13, color: Toon.muted),
                  ),
                const SizedBox(height: 6),
                for (final (i, n) in _names.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: Key('name $i'),
                            controller: n,
                            textCapitalization: TextCapitalization.words,
                            style: Toon.text(16),
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: Toon.card,
                              hintText: 'Player ${i + 1}',
                              // Whose screen it's on.
                              suffixIcon: _uids[i] == null
                                  ? null
                                  : ScreenIcon(
                                      p?.members.where((m) => m.uid == _uids[i]).firstOrNull?.screen ??
                                          ScreenKind.phone,
                                      size: 18,
                                      color: Toon.muted,
                                    ),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        if (_names.length > 1)
                          IconButton(
                            key: Key('remove $i'),
                            tooltip: 'Take off',
                            color: Toon.fg,
                            onPressed: () => setState(() {
                              _names.removeAt(i).dispose();
                              _uids.removeAt(i);
                            }),
                            icon: const Icon(Icons.close_rounded),
                          ),
                      ],
                    ),
                  ),
                if (_names.length < BankTable.maxPlayers)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('add player'),
                      onPressed: () => setState(() {
                        _names.add(TextEditingController());
                        _uids.add(null);
                      }),
                      icon: Icon(Icons.person_add_rounded, color: Toon.fg),
                      label: Text('Add a player', style: Toon.text(15)),
                    ),
                  ),
                const SizedBox(height: 16),
                ToonButton(
                  key: const Key('start companion'),
                  color: Toon.green,
                  onPressed: _start,
                  child: Text('Start', style: Toon.text(20, weight: FontWeight.w700)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class BankCompanion extends StatefulWidget {
  const BankCompanion({
    super.key,
    this.names = const [],
    this.rounds = 15,
    this.dice = true,
    this.seed,
    this.controller,
    this.onBack,
  });

  /// A game on this phone (when there's no [controller]).
  final List<String> names;
  final int rounds;
  final bool dice;
  final int? seed;

  /// The game (the party's, or this phone's from the setup).
  final BankTableController? controller;

  /// Back to the setup (null: the helper closes).
  final Future<bool> Function()? onBack;

  @override
  State<BankCompanion> createState() => _BankCompanionState();
}

class _BankCompanionState extends State<BankCompanion> {
  late final Random _rng = Random(widget.seed);
  late final BankTableController c = widget.controller ?? _local();
  late BankGame _g = c.table.play();

  /// The steps on screen (a new one plays out: the dice roll, a bank).
  late List<List<Object?>> _shown = [...c.table.steps];
  late int _game = c.table.game;
  var _rollId = 0;

  /// The dice are in the air (the bank waits for them).
  var _rolling = false;
  Timer? _land;

  /// The stage before this roll (shown until the dice land).
  var _stageBefore = 0;

  BankTableController _local() =>
      BankTableController.local()
        ..apply({'op': 'new', 'names': widget.names, 'rounds': widget.rounds, 'dice': widget.dice});

  /// May do anything: alone, or the host.
  bool get _boss => c.host;
  bool get _dice => c.table.dice;
  List<String> get _names => c.table.names;
  PartyService? get _party => c.party;

  @override
  void initState() {
    super.initState();
    c.addListener(_heard);
  }

  @override
  void dispose() {
    c.removeListener(_heard);
    if (widget.controller == null) c.dispose();
    _land?.cancel();
    super.dispose();
  }

  static String _key(List<Object?> s) => s.join(',');

  /// The game changed (here, or on the host's phone): a roll or a bank
  /// plays out as it happened; anything else (undo, next round, a fixed
  /// score) just shows.
  void _heard() {
    if (!mounted) return;
    final t = c.table;
    final steps = [...t.steps];
    final before = _shown;
    final same = t.game == _game && steps.length == before.length + 1;
    final grown =
        same && [for (var i = 0; i < before.length; i++) _key(steps[i]) == _key(before[i])].every((x) => x);
    final changed =
        t.game != _game ||
        steps.length != before.length ||
        [for (var i = 0; i < steps.length; i++) _key(steps[i]) != _key(before[i])].any((x) => x);
    _shown = steps;
    _game = t.game;
    final last = steps.isEmpty ? null : steps.last;
    setState(() {
      _g = t.play();
      if (changed && !grown) _rollId++;
    });
    if (!grown || last == null) return;
    if (last[0] == 'r') _rolled();
    if (last[0] == 'b') _banked(last[1]! as int);
  }

  /// The dice land: sounds, the drama (the game has the roll already).
  void _rolled() {
    final g = _g;
    final r = g.last;
    if (r == null) return;
    _rollId++;
    // The stage before the roll, shown until the dice land.
    _stageBefore = bankStageFor(r.before, safe: r.number - 1 < bankSafeRolls);
    Sound.play(_dice ? Sfx.shuffle : Sfx.chips);
    if (_dice) {
      _rolling = true;
      _land?.cancel();
      _land = Timer(const Duration(milliseconds: diceRollMs), () {
        if (mounted) setState(() => _rolling = false);
      });
    }
    final at = _dice ? diceRollMs : 0;
    if (_dice) Sound.later(Sfx.drop, at);
    // Like the poker table: chips in, a pot growing, a crash when it goes.
    switch (r.kind) {
      case BankRollKind.bust:
        Sound.later(Sfx.clash, at + 60);
        if (r.before >= 150) {
          Sound.later(
            r.before >= 1000 ? Sfx.loseBig : (r.before >= 300 ? Sfx.loseMedium : Sfx.loseSmall),
            at + 260,
          );
        }
      case BankRollKind.doubled:
        Sound.later(Sfx.collect, at + 60);
        if (r.after >= 600) Sound.later(r.after >= 2000 ? Sfx.winBig : Sfx.winMedium, at + 220);
      case BankRollKind.safeSeven:
        Sound.later(Sfx.collect, at + 60);
        Sound.later(Sfx.winSmall, at + 200);
      case BankRollKind.add:
        Sound.later(Sfx.chips, at + 60, gain: r.after >= 1000 ? 1 : 0.75);
    }
    final stage = bankStage(g);
    if (stage >= 3 && stage > _stageBefore) Sound.later(Sfx.tension, at + 450);
    if (g.isOver) Sound.later(Sfx.winBig, at + 900);
  }

  void _banked(int p) {
    final amount = _g.bankedAt[p] ?? 0;
    Sound.play(Sfx.pot);
    Sound.later(amount >= 1000 ? Sfx.winBig : (amount >= 300 ? Sfx.winMedium : Sfx.winSmall), 200);
    if (_g.isOver) Sound.later(Sfx.winBig, 600);
  }

  void _undo() {
    if (!_boss || c.table.steps.isEmpty) return;
    unawaited(c.apply({'op': 'undo'}));
  }

  void _roll([int? a, int? b]) {
    if (_g.roundOver || !_boss || _rolling) return;
    a ??= 1 + _rng.nextInt(6);
    b ??= 1 + _rng.nextInt(6);
    unawaited(c.apply({'op': 'roll', 'a': a, 'b': b}));
  }

  /// Tap a number in scoring-only mode (any two dice making it).
  void _entered(int sum) {
    final a = max(1, sum - 6);
    // In the safe rolls 2 and 12 come up (as doubles, which add like any
    // roll there); afterwards they're doubles and go through that button.
    _roll(a, sum - a == a && !_g.safe ? a + 1 : sum - a);
  }

  /// Doubles after the safe rolls: the bank doubles, whatever the faces.
  void _enteredDoubles() => _roll(2, 2);

  /// [p] banks: the host for anyone, a player for their own entry (while
  /// the bank they saw stands).
  void _bank(int p) {
    if (!_g.canBank(p) || !_mayBank(p)) return;
    unawaited(c.apply({'op': 'bank', 'p': p, 'round': _g.round, 'at': _g.rolls}));
  }

  bool _mayBank(int p) => _boss || c.me == p;

  /// Hold a name: they roll now.
  void _setRoller(int p) {
    final g = _g;
    if (!_boss || g.roundOver || g.banked[p] || g.roller == p || _rolling) return;
    HapticFeedback.selectionClick();
    Sound.play(Sfx.tap);
    unawaited(c.apply({'op': 'roller', 'p': p}));
  }

  /// A party member: this entry is me (typed in for someone without a
  /// phone).
  Future<void> _adopt(int p) async {
    Sound.play(Sfx.tap);
    await c.apply({'op': 'adopt', 'p': p});
  }

  /// A party member sits this game out (before the first roll).
  Future<void> _sitOut() async {
    final me = c.me;
    if (me == null) return;
    await c.apply({'op': 'leave', 'p': me});
  }

  Future<void> _back() async {
    final back = widget.onBack;
    if (back != null && await back()) return;
    if (mounted) await HelperFrame.leave(context);
  }

  /// Leaders now (nobody before anyone scores).
  Set<int> get _leaders {
    if (_g.scores.isEmpty) return const {};
    final top = _g.scores.reduce(max);
    if (top <= 0) return const {};
    return {
      for (var p = 0; p < _g.players; p++)
        if (_g.scores[p] == top) p,
    };
  }

  /// The trophy: everyone by points, and what they'd have if they banked
  /// now. Live: it follows the game while it's open.
  Future<void> _board() async {
    final pick = await showDialog<int>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: ListenableBuilder(listenable: c, builder: (context, _) => _boardBox(context)),
        ),
      ),
    );
    if (pick != null && mounted && _boss) await _edit(pick);
  }

  Widget _boardBox(BuildContext context) {
    final g = c.table.play();
    final names = _names;
    final ranked = [for (var p = 0; p < g.players && p < names.length; p++) p]
      ..sort((a, b) => g.scores[b].compareTo(g.scores[a]));
    final top = g.scores.isEmpty ? 0 : g.scores.reduce(max);
    return ToonBox(
      color: Toon.paper,
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events_rounded, color: Toon.yellow, size: 28),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Leaderboard', style: Toon.text(22, weight: FontWeight.w700)),
              ),
              Text(
                'Round ${g.round} of ${g.rounds}',
                style: Toon.text(14, weight: FontWeight.w600, color: Toon.muted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              g.stillIn.any(g.canBank)
                  ? 'Green: their score if they bank the ${g.bank} now.'
                  : (_boss ? Desktop.words('Tap a name to fix a score.') : 'Everyone\'s score, live.'),
              style: Toon.text(13, color: Toon.muted),
            ),
          ),
          const SizedBox(height: 10),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final p in ranked)
                    InkWell(
                      key: Key('board $p'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: _boss ? () => Navigator.pop(context, p) : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                        child: Row(
                          children: [
                            SizedBox(width: 30, child: Text('${g.placeOf(p) + 1}.', style: Toon.text(17))),
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      c.me == p ? '${names[p]} (you)' : names[p],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Toon.text(17, weight: FontWeight.w700),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  ScreenIcon(c.screenOf(p), color: Toon.muted),
                                  if (top > 0 && g.scores[p] == top) ...[
                                    const SizedBox(width: 4),
                                    const Icon(Icons.emoji_events_rounded, color: Toon.yellow, size: 18),
                                  ],
                                ],
                              ),
                            ),
                            Text(
                              '${g.scores[p]}',
                              key: Key('board score $p'),
                              style: Toon.text(18, weight: FontWeight.w700),
                            ),
                            SizedBox(
                              width: 84,
                              child: g.canBank(p)
                                  ? Row(
                                      key: Key('if banked $p'),
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        const Icon(Icons.arrow_forward_rounded, size: 16, color: Toon.green),
                                        const SizedBox(width: 2),
                                        Text(
                                          '${g.scores[p] + g.bank}',
                                          style: Toon.text(16, weight: FontWeight.w700, color: Toon.green),
                                        ),
                                      ],
                                    )
                                  : Text(
                                      g.banked[p] ? 'banked' : '',
                                      textAlign: TextAlign.right,
                                      style: Toon.text(13, color: Toon.muted),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          ToonButton(
            key: const Key('board close'),
            color: Toon.card,
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _edit(int p) async {
    final ctl = TextEditingController(text: '${_g.scores[p]}');
    final v = await showDialog<int>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: ToonBox(
            color: Toon.paper,
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${_names[p]}\'s score', style: Toon.text(22, weight: FontWeight.w700)),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('edit score'),
                  controller: ctl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: Toon.text(24, weight: FontWeight.w700),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Toon.card,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: ToonButton(
                        color: Toon.card,
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ToonButton(
                        key: const Key('save score'),
                        color: Toon.green,
                        onPressed: () => Navigator.pop(context, int.tryParse(ctl.text.trim())),
                        child: const Text('Save'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // (Not disposed here: the dialog still shows it on its way out.)
    if (v != null) unawaited(c.apply({'op': 'adjust', 'p': p, 'score': v}));
  }

  @override
  Widget build(BuildContext context) {
    final g = _g;
    final r = g.last;
    final reaction = r == null ? null : rollReaction(r);
    final stage = _rolling ? _stageBefore : bankStage(g);
    return Scaffold(
      backgroundColor: Toon.purple,
      body: DramaBackdrop(
        stage: stage,
        child: Zoom.game(
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth > box.maxHeight;
                final center = _center(context, box, wide);
                final players = _players(wide);
                return Stack(
                  children: [
                    Column(
                      children: [
                        _topBar(),
                        Expanded(
                          child: wide
                              ? Row(
                                  children: [
                                    Expanded(flex: 3, child: center),
                                    SizedBox(width: min(320, box.maxWidth * 0.4), child: players),
                                  ],
                                )
                              : Column(
                                  children: [
                                    Expanded(child: center),
                                    players,
                                  ],
                                ),
                        ),
                      ],
                    ),
                    if (reaction != null && r!.kind == BankRollKind.bust && reaction.$3)
                      Positioned.fill(
                        child: Flash(key: ValueKey('flash$_rollId'), color: Toon.red),
                      ),
                    if (reaction != null)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: _Delayed(
                            key: ValueKey('pop$_rollId'),
                            ms: _dice ? diceRollMs : 0,
                            child: RollPop(
                              text: reaction.$1,
                              color: reaction.$2,
                              big: reaction.$3,
                              shake: r!.kind == BankRollKind.bust,
                            ),
                          ),
                        ),
                      ),
                    if (g.roundOver && !_rolling) Positioned.fill(child: _roundOver()),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    final p = _party;
    final me = c.me;
    final line = p == null
        ? null
        : (_boss
              ? 'Your party follows on their screens'
              : me == null
              ? '${p.hostName} rolls · you watch'
              : Desktop.words('${p.hostName} rolls · tap your name to bank'));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          ToonButton(
            key: const Key('bank back'),
            color: Toon.card,
            padding: const EdgeInsets.all(8),
            tooltip: _boss && widget.onBack != null ? 'Back to the setup' : 'Leave',
            onPressed: _back,
            child: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Round ${_g.round} of ${_g.rounds}',
                    maxLines: 1,
                    style: Toon.text(20, weight: FontWeight.w700, color: Colors.white),
                  ),
                ),
                if (line != null)
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(12, weight: FontWeight.w600, color: Colors.white70),
                  ),
              ],
            ),
          ),
          ToonButton(
            key: const Key('leaderboard'),
            color: Toon.yellow,
            padding: const EdgeInsets.all(8),
            tooltip: 'Leaderboard',
            onPressed: _board,
            child: const Icon(Icons.emoji_events_rounded),
          ),
          if (_boss) ...[
            const SizedBox(width: 8),
            ToonButton(
              key: const Key('undo'),
              color: Toon.card,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              tooltip: 'Undo',
              onPressed: c.table.steps.isEmpty ? null : _undo,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [Icon(Icons.undo_rounded, size: 20), SizedBox(width: 4), Text('Undo')],
              ),
            ),
          ],
          const SizedBox(width: 8),
          const SoundButton(),
          const PartyButton(),
        ],
      ),
    );
  }

  /// The dice (or the number pad), the bank, whose roll it is.
  Widget _center(BuildContext context, BoxConstraints box, bool wide) {
    final g = _g;
    final r = g.last;
    final dice = min(box.maxWidth * (wide ? 0.16 : 0.3), box.maxHeight * 0.18).clamp(60.0, 150.0);
    final host = _party?.hostName ?? 'The host';
    final me = c.me;
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              safetyChip(g),
              SizedBox(height: _dice ? dice * 0.4 : 10),
              if (_dice)
                SwipeToRoll(
                  key: const Key('roll'),
                  enabled: !g.roundOver && !_rolling && _boss,
                  onRoll: _roll,
                  hint: _boss ? 'Swipe up or tap to roll' : '$host rolls',
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 30),
                    child: RollingDice(a: r?.a ?? 6, b: r?.b ?? 6, roll: _rollId, size: dice),
                  ),
                )
              else if (!_boss)
                WatchingNote('$host taps in the rolls')
              else
                _pad(),
              const SizedBox(height: 14),
              Text(
                'BANK',
                style: Toon.text(18, weight: FontWeight.w700, color: Colors.white70),
              ),
              _Throb(
                stage: _rolling ? _stageBefore : bankStage(g),
                child: BankTotal(
                  value: _rolling ? (r?.before ?? 0) : g.bank,
                  size: (wide ? 64 : 84) * (1 + max(0, (_rolling ? _stageBefore : bankStage(g)) - 2) * 0.06),
                  color: bankStageInk(_rolling ? _stageBefore : bankStage(g)),
                  glow: (_rolling ? _stageBefore : bankStage(g)) >= 4,
                ),
              ),
              bankStageTag(_rolling ? _stageBefore : bankStage(g)),
              Text(
                g.roundOver || g.roller >= _names.length
                    ? ''
                    : '${_names[g.roller]}\'s roll · roll ${g.rolls + 1}',
                style: Toon.text(16, weight: FontWeight.w600, color: Colors.white),
              ),
              // Before the first roll, a player can sit this game out.
              if (c.shared && !_boss && me != null && c.table.steps.isEmpty && c.table.players > 1) ...[
                const SizedBox(height: 10),
                ToonButton(
                  key: const Key('sit out'),
                  color: Toon.card,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  onPressed: _sitOut,
                  child: Text('Sit this one out', style: Toon.text(14)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Scoring only: tap the total you rolled (after the safe rolls,
  /// doubles of any kind are one button).
  Widget _pad() {
    final safe = _g.safe;
    final sums = safe ? [for (var i = 2; i <= 12; i++) i] : [3, 4, 5, 6, 7, 8, 9, 10, 11];
    return SizedBox(
      width: 320,
      child: Column(
        children: [
          Text(
            'What did you roll?',
            style: Toon.text(16, weight: FontWeight.w600, color: Colors.white),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in sums)
                SizedBox(
                  width: 62,
                  child: ToonButton(
                    key: Key('sum $s'),
                    // A 7 is good news in the safe rolls (+70), the end after.
                    color: s == 7 ? (safe ? Toon.blue : Toon.red) : Toon.cardFace,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    onPressed: _g.roundOver ? null : () => _entered(s),
                    child: Text(
                      '$s',
                      style: Toon.text(20, weight: FontWeight.w700, color: Toon.inkLight),
                    ),
                  ),
                ),
              if (!safe)
                SizedBox(
                  width: 132,
                  child: ToonButton(
                    key: const Key('doubles'),
                    color: Toon.yellow,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    onPressed: _g.roundOver ? null : _enteredDoubles,
                    child: Text(
                      'Doubles',
                      style: Toon.text(20, weight: FontWeight.w700, color: Toon.inkLight),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Everyone: tap to bank (your own, from your own screen; the host any),
  /// hold to hand them the dice.
  Widget _players(bool wide) {
    final g = _g;
    final names = _names;
    final leaders = _leaders;
    final me = c.me;
    // A party member with no entry of their own can claim one typed in.
    final claim = c.shared && !_boss && me == null;
    final tiles = [
      for (var p = 0; p < g.players && p < names.length; p++)
        GestureDetector(
          key: Key('player $p'),
          onTap: g.canBank(p) && _mayBank(p) ? () => _bank(p) : null,
          onLongPress: _boss ? () => _setRoller(p) : null,
          onSecondaryTap: _boss ? () => _setRoller(p) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: wide ? double.infinity : 150,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: Toon.box(
              g.banked[p] ? Toon.green : (g.roller == p && !g.roundOver ? Toon.yellow : Toon.cardFace),
              radius: 14,
              shadow: me == p ? 5 : 3,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (leaders.contains(p)) ...[
                            Icon(
                              Icons.emoji_events_rounded,
                              key: Key('leader $p'),
                              size: 16,
                              color: const Color(0xFF9A6400),
                            ),
                            const SizedBox(width: 3),
                          ],
                          Flexible(
                            child: Text(
                              names[p],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Toon.text(15, weight: FontWeight.w700, color: Toon.inkLight),
                            ),
                          ),
                          const SizedBox(width: 3),
                          ScreenIcon(c.screenOf(p), size: 13, color: Toon.inkLight.withValues(alpha: 0.6)),
                        ],
                      ),
                      if (claim && c.table.uids[p] == null && !g.banked[p])
                        GestureDetector(
                          key: Key('adopt $p'),
                          onTap: () => _adopt(p),
                          child: Text(
                            'That\'s me',
                            style: Toon.text(12, weight: FontWeight.w700, color: Toon.blue),
                          ),
                        ).clickable
                      else
                        Text(
                          g.banked[p]
                              ? 'Banked ${g.bankedAt[p]}'
                              : g.canBank(p)
                              ? (_mayBank(p)
                                    ? (me == p && !_boss
                                          ? Desktop.words('You: tap to BANK')
                                          : Desktop.words('Tap to BANK'))
                                    : 'Can bank')
                              : (me == p ? 'You' : ' '),
                          style: Toon.text(12, color: Toon.inkLight),
                        ),
                    ],
                  ),
                ),
                Text(
                  '${g.scores[p]}',
                  style: Toon.text(20, weight: FontWeight.w700, color: Toon.inkLight),
                ),
              ],
            ),
          ),
        ).clickable,
    ];
    return Padding(
      padding: const EdgeInsets.all(10),
      child: wide
          ? ListView(
              children: [for (final t in tiles) Padding(padding: const EdgeInsets.only(bottom: 8), child: t)],
            )
          : Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: tiles),
    );
  }

  Widget _roundOver() {
    final g = _g;
    final r = g.last;
    final names = _names;
    final lost = [for (final p in g.stillIn) names[p]];
    final ranked = [for (var p = 0; p < g.players && p < names.length; p++) p]
      ..sort((a, b) => g.scores[b].compareTo(g.scores[a]));
    final done = g.isOver;
    final host = _party?.hostName ?? 'The host';
    return ColoredBox(
      color: Toon.ink.withValues(alpha: 0.5),
      child: Stack(
        children: [
          if (done) const Positioned.fill(child: IgnorePointer(child: SuitConfetti())),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: _Delayed(
                ms: r?.kind == BankRollKind.bust ? 900 : 300,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: ToonBox(
                    color: Toon.paper,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          done
                              ? (g.winners.length > 1
                                    ? 'A tie: ${g.winners.map((i) => names[i]).join(' & ')}!'
                                    : '${names[g.winners.first]} wins!')
                              : 'Round ${g.round} done',
                          textAlign: TextAlign.center,
                          style: Toon.text(26, weight: FontWeight.w700),
                        ),
                        if (!done && r?.kind == BankRollKind.bust && lost.isNotEmpty)
                          Text(
                            'Seven! Nothing for ${lost.join(', ')}.',
                            textAlign: TextAlign.center,
                            style: Toon.text(15, color: Toon.muted),
                          ),
                        const SizedBox(height: 10),
                        for (final (i, p) in ranked.indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 28,
                                  child: Text('${g.placeOf(p) + 1}.', style: Toon.text(16)),
                                ),
                                Expanded(
                                  child: Text(
                                    names[p],
                                    style: Toon.text(16, weight: i == 0 ? FontWeight.w700 : FontWeight.w500),
                                  ),
                                ),
                                Text('${g.scores[p]}', style: Toon.text(16, weight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        const SizedBox(height: 14),
                        if (!_boss)
                          WatchingNote(done ? '$host starts the next game' : '$host starts the next round')
                        else
                          Row(
                            children: [
                              Expanded(
                                child: ToonButton(
                                  color: Toon.card,
                                  onPressed: _undo,
                                  child: const FittedBox(child: Text('Undo', maxLines: 1)),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: ToonButton(
                                  key: const Key('next round'),
                                  color: Toon.green,
                                  onPressed: () => unawaited(c.apply({'op': done ? 'again' : 'next'})),
                                  child: FittedBox(
                                    child: Text(done ? 'Play again' : 'Next round', maxLines: 1),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The bank beating at the high stages.
class _Throb extends StatefulWidget {
  const _Throb({required this.stage, required this.child});

  final int stage;
  final Widget child;

  @override
  State<_Throb> createState() => _ThrobState();
}

class _ThrobState extends State<_Throb> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Throb old) {
    super.didUpdateWidget(old);
    if (old.stage != widget.stage) _sync();
  }

  void _sync() {
    if (widget.stage < 4) {
      _c.stop();
      _c.value = 0;
      return;
    }
    _c.duration = Duration(milliseconds: widget.stage >= 6 ? 750 : (widget.stage == 5 ? 1000 : 1300));
    _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, child) {
      final amp = switch (widget.stage) {
        4 => 0.03,
        5 => 0.05,
        >= 6 => 0.08,
        _ => 0.0,
      };
      return Transform.scale(scale: 1 + amp * sin(_c.value * pi), child: child);
    },
    child: widget.child,
  );
}

/// Shows [child] after [ms] (once the dice have landed).
class _Delayed extends StatefulWidget {
  const _Delayed({super.key, required this.ms, required this.child});

  final int ms;
  final Widget child;

  @override
  State<_Delayed> createState() => _DelayedState();
}

class _DelayedState extends State<_Delayed> {
  late bool _shown = widget.ms == 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!_shown) {
      _timer = Timer(Duration(milliseconds: widget.ms), () {
        if (mounted) setState(() => _shown = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _shown ? widget.child : const SizedBox.shrink();
}
