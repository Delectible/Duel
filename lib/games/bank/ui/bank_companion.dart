import 'dart:async';
import 'dart:math';

import 'package:duel_engine/bank/bank.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/sound/sound.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/toon.dart';
import '../../../core/session/play_setup.dart';
import '../../../features/tabletop/tools/shared_tool.dart';
import 'bank_bits.dart';
import '../../../core/web/desktop.dart';

/// Playing Bank! in person: the phone in the middle of the table keeps the
/// bank and the scores. With [dice] it rolls them too (big, for everyone to
/// see); without, you roll real dice and tap in what came up. In a party
/// the host keeps the game and everyone else's phone shows it live: the
/// dice, the bank and the leaderboard.
class BankCompanionSetup extends StatefulWidget {
  const BankCompanionSetup({super.key});

  @override
  State<BankCompanionSetup> createState() => _BankCompanionSetupState();
}

class _BankCompanionSetupState extends State<BankCompanionSetup> {
  var _dice = true;
  var _rounds = 15;
  late final List<TextEditingController> _names = [
    // With your party: everyone in it.
    if (sharedParty(PlaySetupScope.read(context)?.party) case final p?)
      for (final n in memberNames(p)) TextEditingController(text: n)
    else ...[
      TextEditingController(text: AccountScope.maybeRead(context)?.name ?? 'Player 1'),
      TextEditingController(text: 'Player 2'),
    ],
  ];

  /// The party's Bank! game (the host's; everyone else watches it).
  late final SharedTool _t = SharedTool.of(context, 'bank')..addListener(_heard);

  @override
  void initState() {
    super.initState();
    _t;
    _names; // Built now: a watcher may never show them, and dispose can't look up the party.
  }

  void _heard() {
    if (_t.watching && mounted) setState(() {});
  }

  @override
  void dispose() {
    _t.dispose();
    for (final n in _names) {
      n.dispose();
    }
    super.dispose();
  }

  List<String> get _players => [
    for (final (i, n) in _names.indexed) n.text.trim().isEmpty ? 'Player ${i + 1}' : n.text.trim(),
  ];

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
    final s = _t.state;
    if (_t.watching && s != null && s['names'] is List) {
      // The host's game, live (a new one when the host starts again).
      return BankCompanion(
        key: ValueKey('bank ${s['game']}'),
        names: [for (final n in s['names']! as List) '$n'],
        rounds: s['rounds'] as int? ?? 15,
        dice: s['dice'] != false,
        shared: _t,
      );
    }
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                ToonButton(
                  color: Toon.card,
                  padding: const EdgeInsets.all(8),
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('Bank! at the table', style: Toon.text(24, weight: FontWeight.w700)),
                ),
                const PartyButton(),
              ],
            ),
            const SizedBox(height: 6),
            if (_t.watching) ...[
              const SizedBox(height: 40),
              const Center(child: WatchingNote('Waiting for the host to start')),
              const SizedBox(height: 12),
              Text(
                'The host keeps the bank and the scores. Your phone shows the game and the leaderboard as it goes.',
                textAlign: TextAlign.center,
                style: Toon.text(15, color: Toon.muted),
              ),
            ] else ...[
              Text(
                _t.shared
                    ? 'You keep the bank and the scores: your party sees the game and the leaderboard on their phones.'
                    : 'Put the phone in the middle. It keeps the bank and everyone\'s score; anyone can tap a name to bank.',
                style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
              ),
              const SizedBox(height: 16),
              Text('Dice', style: Toon.text(18, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              Row(
                children: [
                  _option(
                    'Roll on the phone',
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
                    ? 'Big dice on screen, rolled with a tap, with all the drama.'
                    : 'Scoring only: roll your own dice and tap in the total (and whether it was doubles).',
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
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      if (_names.length > 2)
                        IconButton(
                          tooltip: 'Remove',
                          onPressed: () => setState(() => _names.removeAt(i).dispose()),
                          icon: const Icon(Icons.close_rounded),
                        ),
                    ],
                  ),
                ),
              if (_names.length < 12)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('add player'),
                    onPressed: () => setState(() => _names.add(TextEditingController())),
                    icon: const Icon(Icons.person_add_rounded),
                    label: Text('Add a player', style: Toon.text(15)),
                  ),
                ),
              const SizedBox(height: 16),
              ToonButton(
                key: const Key('start companion'),
                color: Toon.green,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BankCompanion(
                      names: _players,
                      rounds: _rounds,
                      dice: _dice,
                      shared: _t.shared ? _t : null,
                    ),
                  ),
                ),
                child: Text('Start', style: Toon.text(20, weight: FontWeight.w700)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One thing that happened, so it can be undone (the game is rebuilt from
/// the list).
sealed class _Step {}

class _Roll extends _Step {
  _Roll(this.a, this.b);
  final int a, b;
}

class _Banked extends _Step {
  _Banked(this.p);
  final int p;
}

class _NextRound extends _Step {}

/// Someone else rolls now (hold their name).
class _SetRoller extends _Step {
  _SetRoller(this.p);
  final int p;
}

class _Adjust extends _Step {
  _Adjust(this.p, this.score);
  final int p, score;
}

class BankCompanion extends StatefulWidget {
  const BankCompanion({
    super.key,
    required this.names,
    required this.rounds,
    required this.dice,
    this.seed,
    this.shared,
  });

  final List<String> names;
  final int rounds;
  final bool dice;
  final int? seed;

  /// In a party: the host's game, on everyone's phone (the others watch).
  final SharedTool? shared;

  @override
  State<BankCompanion> createState() => _BankCompanionState();
}

class _BankCompanionState extends State<BankCompanion> {
  late final Random _rng = Random(widget.seed);
  final List<_Step> _steps = [];
  late BankGame _g = _rebuild();
  var _rollId = 0;

  /// The dice are in the air (the bank waits for them).
  var _rolling = false;
  Timer? _land;

  /// The stage before this roll (shown until the dice land).
  var _stageBefore = 0;

  SharedTool? get _t => widget.shared;
  bool get _watching => _t?.watching ?? false;

  /// This game (a watcher starts over when the host starts a new one).
  final int _game = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _t?.addListener(_heard);
    if (_watching) {
      // Arriving late: the game so far.
      _steps.addAll(_decode(_t!.state?['steps']));
      _g = _rebuild();
    } else {
      _share();
    }
  }

  @override
  void dispose() {
    _t?.removeListener(_heard);
    _land?.cancel();
    super.dispose();
  }

  static List<Object> _encode(_Step s) => switch (s) {
    _Roll(:final a, :final b) => ['r', a, b],
    _Banked(:final p) => ['b', p],
    _NextRound() => ['n'],
    _SetRoller(:final p) => ['s', p],
    _Adjust(:final p, :final score) => ['a', p, score],
  };

  static List<_Step> _decode(Object? raw) => [
    for (final e in (raw as List?) ?? const [])
      if (e is List && e.isNotEmpty)
        switch (e[0]) {
          'r' => _Roll(e[1] as int, e[2] as int),
          'b' => _Banked(e[1] as int),
          'n' => _NextRound(),
          's' => _SetRoller(e[1] as int),
          _ => _Adjust(e[1] as int, e[2] as int),
        },
  ];

  /// Tell the party (the host's phone): the whole game, step by step.
  void _share() => _t?.send({
    'game': _game,
    'names': widget.names,
    'rounds': widget.rounds,
    'dice': widget.dice,
    'steps': [for (final s in _steps) _encode(s)],
  });

  /// The host did something: a roll or a bank plays out as it did there;
  /// anything else (undo, next round, a fixed score) just shows.
  void _heard() {
    if (!_watching || !mounted) return;
    final steps = _decode(_t!.state?['steps']);
    final same =
        steps.length == _steps.length + 1 &&
        [for (final s in _steps) _encode(s).join()].join('|') ==
            [for (final s in steps.take(_steps.length)) _encode(s).join()].join('|');
    final last = steps.isEmpty ? null : steps.last;
    if (same && last is _Roll) return _roll(last.a, last.b);
    if (same && last is _Banked) return _bank(last.p);
    if ([for (final s in steps) _encode(s).join()].join('|') ==
        [for (final s in _steps) _encode(s).join()].join('|')) {
      return;
    }
    setState(() {
      _steps
        ..clear()
        ..addAll(steps);
      _g = _rebuild();
      _rollId++;
    });
  }

  BankGame _rebuild() {
    final g = BankGame(players: widget.names.length, rounds: widget.rounds);
    for (final s in _steps) {
      switch (s) {
        case _Roll(:final a, :final b):
          g.roll(a, b);
        case _Banked(:final p):
          g.bankFor(p);
        case _NextRound():
          // The dice go on to whoever's next after the last roll.
          final last = g.lastRoller;
          g.nextRound(roller: last == null ? null : last + 1);
        case _SetRoller(:final p):
          g.roller = p;
        case _Adjust(:final p, :final score):
          g.scores[p] = score;
      }
    }
    return g;
  }

  void _do(_Step s) {
    setState(() {
      _steps.add(s);
      _g = _rebuild();
    });
    _share();
  }

  void _undo() {
    if (_steps.isEmpty || _watching) return;
    setState(() {
      _steps.removeLast();
      _g = _rebuild();
      _rollId++;
    });
    _share();
  }

  void _roll([int? a, int? b]) {
    if (_g.roundOver) return;
    a ??= 1 + _rng.nextInt(6);
    b ??= 1 + _rng.nextInt(6);
    _rollId++;
    _stageBefore = bankStage(_g);
    Sound.play(widget.dice ? Sfx.shuffle : Sfx.chips);
    if (widget.dice) {
      _rolling = true;
      _land?.cancel();
      _land = Timer(const Duration(milliseconds: diceRollMs), () {
        if (mounted) setState(() => _rolling = false);
      });
    }
    _do(_Roll(a, b));
    final r = _g.last!;
    final at = widget.dice ? diceRollMs : 0;
    if (widget.dice) Sound.later(Sfx.drop, at);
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
    final stage = bankStage(_g);
    if (stage >= 3 && stage > _stageBefore) Sound.later(Sfx.tension, at + 450);
    if (_g.isOver) Sound.later(Sfx.winBig, at + 900);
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

  void _bank(int p) {
    if (!_g.canBank(p)) return;
    final amount = _g.bank;
    Sound.play(Sfx.pot);
    Sound.later(amount >= 1000 ? Sfx.winBig : (amount >= 300 ? Sfx.winMedium : Sfx.winSmall), 200);
    _do(_Banked(p));
    if (_g.isOver) Sound.later(Sfx.winBig, 600);
  }

  /// Hold a name: they roll now.
  void _setRoller(int p) {
    final g = _g;
    if (g.roundOver || g.banked[p] || g.roller == p || _rolling) return;
    HapticFeedback.selectionClick();
    Sound.play(Sfx.tap);
    _do(_SetRoller(p));
  }

  /// Leaders now (nobody before anyone scores).
  Set<int> get _leaders {
    final top = _g.scores.reduce(max);
    if (top <= 0) return const {};
    return {
      for (var p = 0; p < _g.players; p++)
        if (_g.scores[p] == top) p,
    };
  }

  /// The trophy: everyone by points, and what they'd have if they banked now.
  Future<void> _board() async {
    final g = _g;
    final ranked = [for (var p = 0; p < g.players; p++) p]
      ..sort((a, b) => g.scores[b].compareTo(g.scores[a]));
    final leaders = _leaders;
    final pick = await showDialog<int>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: ToonBox(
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
                  ],
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    g.stillIn.any(g.canBank)
                        ? 'Green: their score if they bank the ${g.bank} now.'
                        : 'Tap a name to fix a score.',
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
                            onTap: () => Navigator.pop(context, p),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 30,
                                    child: Text('${g.placeOf(p) + 1}.', style: Toon.text(17)),
                                  ),
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            widget.names[p],
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Toon.text(17, weight: FontWeight.w700),
                                          ),
                                        ),
                                        if (leaders.contains(p)) ...[
                                          const SizedBox(width: 4),
                                          const Icon(
                                            Icons.emoji_events_rounded,
                                            color: Toon.yellow,
                                            size: 18,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  Text('${g.scores[p]}', style: Toon.text(18, weight: FontWeight.w700)),
                                  SizedBox(
                                    width: 84,
                                    child: g.canBank(p)
                                        ? Row(
                                            key: Key('if banked $p'),
                                            mainAxisAlignment: MainAxisAlignment.end,
                                            children: [
                                              const Icon(
                                                Icons.arrow_forward_rounded,
                                                size: 16,
                                                color: Toon.green,
                                              ),
                                              const SizedBox(width: 2),
                                              Text(
                                                '${g.scores[p] + g.bank}',
                                                style: Toon.text(
                                                  16,
                                                  weight: FontWeight.w700,
                                                  color: Toon.green,
                                                ),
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
                  color: Toon.card,
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (pick != null && mounted && !_watching) await _edit(pick);
  }

  Future<void> _edit(int p) async {
    final ctl = TextEditingController(text: '${_g.scores[p]}');
    final v = await showDialog<int>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ToonBox(
          color: Toon.paper,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${widget.names[p]}\'s score', style: Toon.text(22, weight: FontWeight.w700)),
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
    );
    if (v != null) _do(_Adjust(p, v));
  }

  Future<void> _leave() async {
    final ok =
        _steps.isEmpty ||
        _watching ||
        await askToon(
          context,
          title: 'End this game?',
          body: 'The scores won\'t be kept.',
          no: 'Keep playing',
          yes: 'End',
        );
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final g = _g;
    final r = g.last;
    final reaction = r == null ? null : rollReaction(r);
    final stage = _rolling ? _stageBefore : bankStage(g);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Toon.purple,
        body: DramaBackdrop(
          stage: stage,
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
                            ms: widget.dice ? diceRollMs : 0,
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

  Widget _topBar() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
    child: Row(
      children: [
        ToonButton(
          color: Toon.card,
          padding: const EdgeInsets.all(8),
          tooltip: 'Leave game',
          onPressed: _leave,
          child: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Round ${_g.round} of ${_g.rounds}',
                style: Toon.text(20, weight: FontWeight.w700, color: Colors.white),
              ),
              if (_t?.shared ?? false)
                Text(
                  _watching ? 'The host keeps score · you watch' : 'Your party sees it all',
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
        if (!_watching) ...[
          const SizedBox(width: 8),
          ToonButton(
            key: const Key('undo'),
            color: Toon.card,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            onPressed: _steps.isEmpty ? null : _undo,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [Icon(Icons.undo_rounded, size: 20), SizedBox(width: 4), Text('Undo')],
            ),
          ),
        ],
        const PartyButton(),
      ],
    ),
  );

  /// The dice (or the number pad), the bank, whose roll it is.
  Widget _center(BuildContext context, BoxConstraints box, bool wide) {
    final g = _g;
    final r = g.last;
    final dice = min(box.maxWidth * (wide ? 0.16 : 0.3), box.maxHeight * 0.18).clamp(60.0, 150.0);
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              safetyChip(g),
              SizedBox(height: widget.dice ? dice * 0.4 : 10),
              if (widget.dice)
                SwipeToRoll(
                  key: const Key('roll'),
                  enabled: !g.roundOver && !_rolling && !_watching,
                  onRoll: _roll,
                  hint: _watching ? 'The host rolls' : 'Swipe up or tap to roll',
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 30),
                    child: RollingDice(a: r?.a ?? 6, b: r?.b ?? 6, roll: _rollId, size: dice),
                  ),
                )
              else if (_watching)
                const WatchingNote('The host taps in the rolls')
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
                g.roundOver ? '' : '${widget.names[g.roller]}\'s roll · roll ${g.rolls + 1}',
                style: Toon.text(16, weight: FontWeight.w600, color: Colors.white),
              ),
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

  /// Everyone: tap to bank, hold to fix a score.
  Widget _players(bool wide) {
    final g = _g;
    final order = [for (var p = 0; p < g.players; p++) p];
    final leaders = _leaders;
    final tiles = [
      for (final p in order)
        GestureDetector(
          key: Key('player $p'),
          onTap: g.canBank(p) && !_watching ? () => _bank(p) : null,
          onLongPress: _watching ? null : () => _setRoller(p),
          onSecondaryTap: _watching ? null : () => _setRoller(p),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: wide ? double.infinity : 150,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: Toon.box(
              g.banked[p] ? Toon.green : (g.roller == p && !g.roundOver ? Toon.yellow : Toon.cardFace),
              radius: 14,
              shadow: 3,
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
                              widget.names[p],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Toon.text(15, weight: FontWeight.w700, color: Toon.inkLight),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        g.banked[p]
                            ? 'Banked ${g.bankedAt[p]}'
                            : (g.canBank(p) ? (_watching ? 'Can bank' : 'Tap to BANK') : ' '),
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
    final lost = [for (final p in g.stillIn) widget.names[p]];
    final ranked = [for (var p = 0; p < g.players; p++) p]
      ..sort((a, b) => g.scores[b].compareTo(g.scores[a]));
    final done = g.isOver;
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
                                    ? 'A tie: ${g.winners.map((i) => widget.names[i]).join(' & ')}!'
                                    : '${widget.names[g.winners.first]} wins!')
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
                                    widget.names[p],
                                    style: Toon.text(16, weight: i == 0 ? FontWeight.w700 : FontWeight.w500),
                                  ),
                                ),
                                Text('${g.scores[p]}', style: Toon.text(16, weight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        const SizedBox(height: 14),
                        if (_watching)
                          WatchingNote(
                            done ? 'The host starts the next game' : 'The host starts the next round',
                          )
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
                                  onPressed: done
                                      ? () {
                                          setState(() {
                                            _steps.clear();
                                            _g = _rebuild();
                                            _rollId++;
                                          });
                                          _share();
                                        }
                                      : () => _do(_NextRound()),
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
