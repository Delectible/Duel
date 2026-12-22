import 'dart:math';

import 'package:duel_engine/deck_table/deck_table.dart';
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/online/screen_kind.dart';
import '../../../core/session/play_setup.dart';
import '../../../core/sound/sound.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/context_menu.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import '../scorer/presets.dart';
import '../scorer/scorer_tools.dart';
import 'cards/card_bits.dart';
import 'cards/dealer_controller.dart';
import 'cards/deck_moves.dart';
import 'cards/deck_setup.dart';
import 'shared_tool.dart';
import 'tool_page.dart';

export 'cards/dealer_controller.dart';

/// A deck of cards when you haven't got one, for any card game: pick the
/// game and the dealer deals it (how many each, the flop, the house's
/// card), then everyone plays their own cards: draw, play into the middle,
/// discard, lay down, give, pass, show, fold, take a trick; undo, new hand.
///
/// One phone (out of a party): it lies in the middle as the table; each
/// hand is hidden until its player taps their name and holds to peek (or
/// opens it to play). With your party: everyone's hand is on their own
/// phone, the table on all; the host deals ([DealerController.shared]).
class CardDealer extends StatefulWidget {
  const CardDealer({super.key, this.controller});

  /// Tests: a ready-made table.
  final DealerController? controller;

  @override
  State<CardDealer> createState() => _CardDealerState();
}

class _CardDealerState extends State<CardDealer> {
  DealerController? _c;
  DealerController get c => _c!;

  /// Cards picked in the hand (tokens).
  final _picked = <String>{};

  /// One phone: the hand is open (until hidden or the phone moves on), or
  /// held to peek.
  var _open = false, _peek = false;

  /// The setup page over a table already dealt.
  var _setup = false;
  var _byRank = false;

  // What's been seen, to deal in only new cards and sound new deals.
  String? _handSeat;
  var _handCards = <String>{};
  int _deals = -1, _shuffles = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    final party = sharedParty(context.dependOnInheritedWidgetOfExactType<PlaySetupScope>()?.notifier?.party);
    final account = AccountScope.maybeRead(context);
    _c =
        widget.controller ??
        (party != null
            ? DealerController.shared(party)
            : DealerController.local(
                account: account,
                names: startingNames(context, me: account?.name),
              ));
    _deals = c.view.deals;
    _shuffles = c.view.shuffles;
    c.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    final e = c.error;
    if (e != null) {
      toonSnack(context, e, duration: const Duration(seconds: 2));
      c.error = null;
    }
    final v = c.view;
    if (_deals >= 0 && v.deals > _deals) {
      final dealt = v.seats.fold(0, (n, s) => n + s.count) + v.board.length;
      Sound.deal(min(16, max(1, dealt)), gapMs: 50);
      _picked.clear();
      _open = false;
    } else if (_shuffles >= 0 && v.shuffles > _shuffles) {
      Sound.play(Sfx.shuffle);
    }
    _deals = v.deals;
    _shuffles = v.shuffles;
    setState(() {});
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    if (widget.controller == null) c.dispose();
    super.dispose();
  }

  DeckView get v => c.view;
  DeckGame? get _game => v.game;
  SeatView? get _mine => v.seat(c.me);

  /// One phone, and the hand isn't open: it's face down.
  bool get _covered => !c.shared && !_open;

  /// This phone's hand, as shown.
  List<TableCard> get _hand {
    final h = c.hand(c.me);
    return _game?.id == 'war' ? h : sortCards(h, byRank: _byRank);
  }

  /// Picked cards, in hand order (ones gone since are dropped).
  List<String> get _pickedCards => [
    for (final card in _hand)
      if (_picked.contains(card.token)) card.token,
  ];

  // --- Moves ------------------------------------------------------------------------

  bool _can(String id) {
    final mine = _mine;
    if (mine == null || !mine.playing) return false;
    final hand = c.hand(c.me);
    final picked = _pickedCards.length;
    return switch (id) {
      'draw' || 'hit' => v.deckLeft > 0 || v.discard.length > 1,
      'take' => v.discard.isNotEmpty,
      'top' || 'topDown' || 'showHand' || 'fold' => hand.isNotEmpty,
      'takeTrick' || 'takeCards' => v.board.isNotEmpty,
      'pass' => picked > 0 && !mine.passed,
      'swap' => picked > 0 && picked <= v.deckLeft + max(0, v.discard.length - 1),
      _ => picked > 0 && !_covered,
    };
  }

  Future<void> _run(String id) async {
    final cards = _pickedCards;
    final g = _game;
    Map<String, Object?> op;
    var sfx = Sfx.place;
    switch (id) {
      case 'draw':
        op = {'op': 'draw'};
        sfx = Sfx.deal;
      case 'hit':
        op = {'op': 'draw', 'up': true};
        sfx = Sfx.deal;
      case 'take':
        op = {'op': 'take'};
        sfx = Sfx.deal;
      case 'top' || 'topDown':
        op = {'op': 'top', 'down': id == 'topDown'};
      case 'showHand':
        op = {'op': 'show'};
      case 'fold':
        op = {'op': 'muck'};
      case 'takeTrick' || 'takeCards':
        // On one phone the trick goes to whoever won it.
        final who = c.shared
            ? c.me
            : await _pickSeat(id == 'takeTrick' ? 'Who takes the trick?' : 'Who takes them?', self: true);
        if (who == null) return;
        op = {'op': 'takeBoard', 'as': who, if (id == 'takeCards') 'into': 'hand'};
        sfx = Sfx.collect;
      case 'give' || 'pass':
        final to = await _pickSeat(id == 'give' ? 'Give them to' : 'Pass them to', directions: id == 'pass');
        if (to == null) return;
        op = {'op': id, 'cards': cards, 'to': to};
        sfx = Sfx.deal;
      default:
        op = {'op': id, 'cards': cards};
    }
    setState(_picked.clear);
    if (await c.apply(op)) {
      Sound.play(sfx);
      // War on one phone: nothing's secret, so the phone moves on by itself.
      if (!c.shared && g?.id == 'war' && id.startsWith('top')) _next();
    }
  }

  /// Someone else at the table (with [self], anyone): with [directions],
  /// left / right / across as in Hearts.
  Future<String?> _pickSeat(String title, {bool directions = false, bool self = false}) {
    final me = c.me;
    final seats = [
      for (final s in v.playing)
        if (self || s.id != me) s,
    ];
    String? where(SeatView s) {
      if (!directions || me == null) return null;
      final n = v.playing.length;
      if (v.after(me, 1)?.id == s.id) return 'left';
      if (v.after(me, n - 1)?.id == s.id) return 'right';
      if (n >= 4 && n.isEven && v.after(me, n ~/ 2)?.id == s.id) return 'across';
      return null;
    }

    return showToonSheet<String>(
      context,
      title: title,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final s in seats)
            ToonButton(
              key: Key('to ${s.id}'),
              color: s.id == me ? Toon.yellow : Toon.card,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              onPressed: () => Navigator.of(context).pop(s.id),
              child: Text(where(s) == null ? s.name : '${s.name} (${where(s)})'),
            ),
        ],
      ),
    );
  }

  Future<void> _more() async {
    final g = _game;
    final id = await showToonSheet<String>(
      context,
      title: 'Every move',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (head, pick) in [
            ('With the cards you picked', true),
            ('With nothing picked', false),
          ]) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(head, style: Toon.text(14, color: Toon.muted)),
            ),
            for (final m in deckMoves.where((m) => m.pick == pick))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ToonButton(
                  key: Key('more ${m.id}'),
                  color: Toon.card,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  onPressed: _can(m.id) ? () => Navigator.of(context).pop(m.id) : null,
                  child: Row(
                    children: [
                      Icon(m.icon, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          g?.labels[m.id] == null ? m.long : '${g!.labels[m.id]}: ${m.long.toLowerCase()}',
                          textAlign: TextAlign.start,
                          style: Toon.text(15, weight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
    if (id != null && mounted) await _run(id);
  }

  // --- The dealer's moves -----------------------------------------------------------

  Future<void> _deal(Map<String, Object?> op, List<String>? names) async {
    if (names != null && '${[for (final s in v.seats) s.name]}' != '$names') {
      if (!await c.apply({'op': 'players', 'names': names})) return;
    }
    if (await c.apply(op) && mounted) setState(() => _setup = false);
  }

  Future<void> _step() async {
    final step = v.nextStep;
    if (step != null && await c.apply({'op': 'step'})) Sound.deal(max(1, step.ops.length), gapMs: 90);
  }

  Future<void> _dealer(String what) async {
    switch (what) {
      case 'setup':
        setState(() => _setup = true);
      case 'new':
        await c.apply({'op': 'deal'});
      case 'collect':
        await c.apply({'op': 'collect'});
      case 'shuffle':
        await c.apply({'op': 'shuffle'});
      case 'reshuffle':
        await c.apply({'op': 'reshuffle'});
      case 'burn':
        if (await c.apply({'op': 'burn'})) Sound.play(Sfx.place);
      case 'turn':
        if (await c.apply({'op': 'turn'})) Sound.play(Sfx.place);
      case 'showAll':
        if (await c.apply({'op': 'showAll'})) Sound.play(Sfx.place);
      case 'log':
        await _log();
      case 'guide':
        await _guide();
    }
  }

  Future<void> _log() => showToonSheet<void>(
    context,
    title: 'What happened',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (v.log.isEmpty) Text('Nothing yet.', style: Toon.text(15, color: Toon.muted)),
        for (final line in v.log.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(line, style: Toon.text(15, weight: FontWeight.w500)),
          ),
      ],
    ),
  );

  Future<void> _guide() => showGameGuide(
    context,
    title: 'Card dealer',
    stages: dealerGuide(_game),
    current: v.dealt ? 'game' : 'setup',
  );

  /// One phone: hand it to [id] (their cards covered).
  void _passTo(String id) {
    c.pass(id);
    setState(() {
      _open = false;
      _peek = false;
      _picked.clear();
    });
  }

  void _next() {
    final me = c.me;
    final next = me == null ? null : v.after(me, 1);
    if (next != null) _passTo(next.id);
  }

  // --- Building ------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final g = _game;
    final setup = c.loaded && c.host && (_setup || !v.dealt);
    return ToolPage(
      title: 'Card dealer',
      subtitle: v.dealt && g != null
          ? '${g.name} · ${v.playing.length} players${c.shared ? '' : ' · one ${ScreenKind.here.noun}'}'
          : (c.shared
                ? 'Your party\'s deck: each hand on its own screen'
                : '${ScreenKind.here.oneForAll}, taking turns'),
      actions: [
        if (!setup && v.dealt)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: ToonButton(
              key: const Key('dealer undo'),
              color: Toon.card,
              padding: const EdgeInsets.all(8),
              tooltip: c.canUndo ? 'Undo: ${v.lastWhat}' : 'Undo',
              onPressed: c.canUndo && !c.busy
                  ? () async {
                      if (await c.apply({'op': 'undo', 'last': v.moves})) Sound.play(Sfx.tap);
                    }
                  : null,
              child: const Icon(Icons.undo_rounded),
            ),
          ),
        MoreButton(
          key: const Key('dealer menu'),
          items: () => [
            if (c.host && v.dealt) ...[
              ContextItem(
                'New hand: gather, shuffle, deal',
                icon: Icons.style_rounded,
                onTap: () => _dealer('new'),
              ),
              ContextItem(
                'Change game, players or deck',
                icon: Icons.tune_rounded,
                onTap: () => _dealer('setup'),
              ),
              ContextItem(
                'Gather everything and shuffle',
                icon: Icons.layers_rounded,
                onTap: () => _dealer('collect'),
              ),
              ContextItem(
                'Shuffle the pile back into the deck',
                icon: Icons.recycling_rounded,
                onTap: () => _dealer('reshuffle'),
              ),
              ContextItem('Shuffle the deck', icon: Icons.shuffle_rounded, onTap: () => _dealer('shuffle')),
              ContextItem(
                'Burn a card (face down)',
                icon: Icons.local_fire_department_rounded,
                onTap: () => _dealer('burn'),
              ),
              ContextItem(
                'Turn a card into the middle',
                icon: Icons.flip_rounded,
                onTap: () => _dealer('turn'),
              ),
              if (!c.shared)
                ContextItem(
                  'Everyone shows their hand',
                  icon: Icons.visibility_rounded,
                  onTap: () => _dealer('showAll'),
                ),
            ],
            ContextItem('What happened', icon: Icons.history_rounded, onTap: () => _dealer('log')),
            ContextItem('How it works', icon: Icons.help_rounded, onTap: () => _dealer('guide')),
          ],
        ),
      ],
      child: !c.loaded
          ? Center(
              child: Text('Fetching your party\'s cards…', style: Toon.text(16, color: Toon.muted)),
            )
          : setup
          ? DeckSetup(
              key: const Key('deck setup'),
              shared: c.shared,
              seats: [for (final s in v.seats.where((s) => !s.gone)) (s.id, s.name)],
              out: {
                for (final s in v.seats)
                  if (s.out) s.id,
              },
              game: v.gameId,
              spec: v.dealt ? v.spec : null,
              custom: v.gameId == 'custom' ? {'n': 7, ..._customOf(v)} : const {},
              onDeal: _deal,
              onCancel: v.dealt ? () => setState(() => _setup = false) : null,
            )
          : _table(),
    );
  }

  Map<String, Object?> _customOf(DeckView v) {
    final g = v.game;
    if (g == null || g.id != 'custom') return const {};
    return {'n': g.fixed ?? 7, 'up': g.dealUp, 'pile': g.startPile};
  }

  Widget _table() => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth > box.maxHeight * 1.15;
      if (!wide) {
        // Cards all face up on the table (Blackjack): a small hand area.
        final empty = v.dealt && _hand.isEmpty;
        final handH = empty ? 96.0 : (box.maxHeight * 0.25).clamp(130.0, 230.0);
        return Column(
          children: [
            _seats(),
            Expanded(child: _felt()),
            _guideStrip(),
            SizedBox(
              height: handH,
              child: _handArea(from: const Offset(0, -240)),
            ),
            _actions(),
          ],
        );
      }
      // On its side (and a desktop): the table on the left, your cards
      // beside it.
      final panel = (box.maxWidth * 0.48).clamp(320.0, 470.0);
      return Row(
        children: [
          Expanded(child: _felt()),
          SizedBox(
            width: panel,
            child: Column(
              children: [
                _seats(),
                _guideStrip(),
                Expanded(child: _handArea(from: const Offset(-260, -40))),
                _actions(),
              ],
            ),
          ),
        ],
      );
    },
  );

  // --- Who's at the table ----------------------------------------------------------

  Widget _seats() {
    final g = _game;
    return SizedBox(
      height: 52,
      child: MouseDragScroll(
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
          children: [
            for (final (i, s) in v.seats.indexed)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: _SeatChip(
                  key: Key('seat ${s.id}'),
                  seat: s,
                  color: scoreColor(i),
                  me: s.id == c.me,
                  dealer: v.dealt && s.id == v.dealer,
                  extra: _seatExtra(s, g),
                  onTap: c.shared || !s.playing ? null : () => _passTo(s.id),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// A seat's score so far: tricks, Hearts' points, a pass made.
  String? _seatExtra(SeatView s, DeckGame? g) {
    if (s.gone) return 'left';
    if (s.out) return 'out';
    if (v.passPhase && s.passed) return 'passed';
    if (g?.id == 'hearts' && s.tricks > 0) return '${heartsPoints(s.won)} pts';
    if (s.tricks > 0) return '${s.tricks} trick${s.tricks == 1 ? '' : 's'}';
    return null;
  }

  // --- The felt -------------------------------------------------------------------------

  Widget _felt() => Container(
    margin: const EdgeInsets.fromLTRB(10, 2, 10, 6),
    decoration: BoxDecoration(
      color: Toon.felt,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: Toon.ink, width: Toon.outline),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: LayoutBuilder(
        builder: (context, box) {
          final side = box.maxWidth > box.maxHeight * 1.25;
          // The pile only when the game uses one (or something's on it).
          final g = _game;
          final pile =
              v.discard.isNotEmpty ||
              g == null ||
              g.id == 'custom' ||
              g.startPile > 0 ||
              g.picks.contains('discard') ||
              g.actions.contains('take');
          // Smaller piles when the middle's busy (Blackjack's hands).
          final busy = v.seats.where((s) => s.shown.isNotEmpty).length > 1;
          final pileW = side
              ? min((box.maxHeight - 84) / (pile ? 2.9 : 1.6), box.maxWidth * 0.17).clamp(40.0, 104.0)
              : min(box.maxWidth * 0.21, box.maxHeight * (busy ? 0.15 : 0.22)).clamp(40.0, 104.0);
          final room = side ? box.maxWidth - pileW - 36 : box.maxWidth - 16;
          final boardW = min(room / 6.2, box.maxHeight * (side ? 0.2 : 0.15)).clamp(30.0, 84.0);
          final piles = [
            _deck(pileW),
            if (pile) ...[SizedBox(width: pileW * 0.35, height: pileW * 0.2), _pile(pileW)],
          ];
          final middle = Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                  child: Column(children: [_board(boardW), _shown(min(boardW * 0.74, 56.0))]),
                ),
              ),
              _logLine(),
              if (c.host && v.dealt) _dealerBar() else const SizedBox(height: 8),
            ],
          );
          return Stack(
            children: [
              if (side)
                Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: piles),
                    ),
                    Expanded(child: middle),
                  ],
                )
              else
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: piles,
                      ),
                    ),
                    Expanded(child: middle),
                  ],
                ),
            ],
          );
        },
      ),
    ),
  );

  Widget _label(String s) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Text(
      s,
      maxLines: 1,
      style: Toon.text(13, weight: FontWeight.w700, color: Colors.white),
    ),
  );

  Widget _deck(double w) {
    final can = _can('draw');
    return GestureDetector(
      key: const Key('deck'),
      onTap: can ? () => _run('draw') : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RiffleDeck(count: v.deckLeft, shuffles: v.shuffles, width: w),
          _label(v.deckLeft == 0 ? 'Deck · empty' : 'Deck · ${v.deckLeft}'),
          if (v.muck > 0) Padding(padding: const EdgeInsets.only(top: 4), child: _muck()),
        ],
      ),
    ).clickable;
  }

  Widget _pile(double w) {
    final pile = v.discard;
    return GestureDetector(
      key: const Key('pile'),
      onTap: _can('take') ? () => _run('take') : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: w + 6,
            height: w * 1.4 + 6,
            child: pile.isEmpty
                ? EmptySlot(width: w)
                : Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (pile.length > 1)
                        Transform.rotate(
                          angle: -0.1,
                          child: TableCardView(card: pile[pile.length - 2], width: w),
                        ),
                      Pop(
                        key: ValueKey('top ${pile.length} ${pile.last}'),
                        child: Transform.rotate(
                          angle: 0.04,
                          child: TableCardView(card: pile.last, width: w),
                        ),
                      ),
                    ],
                  ),
          ),
          _label(pile.isEmpty ? 'Pile · empty' : 'Pile · ${pile.length}'),
        ],
      ),
    ).clickable;
  }

  Widget _muck() => Tooltip(
    message: 'Put away face down: burned, folded, swapped or left over',
    child: Container(
      key: const Key('muck'),
      padding: const EdgeInsets.fromLTRB(5, 3, 7, 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const TableCardView(card: null, width: 12, faceUp: false),
          const SizedBox(width: 4),
          Text(
            'Away · ${v.muck}',
            style: Toon.text(12, weight: FontWeight.w700, color: Colors.white70),
          ),
        ],
      ),
    ),
  );

  /// The middle of the table: a board, a trick, the house's cards.
  Widget _board(double w) {
    final g = _game;
    final board = v.board;
    if (board.isEmpty) {
      final uses = g != null && (g.steps.isNotEmpty || g.picks.contains('play') || g.actions.contains('top'));
      if (!v.dealt) {
        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Text(
            c.host ? 'Pick a game to deal' : 'Waiting for ${c.hostName} to deal',
            textAlign: TextAlign.center,
            style: Toon.text(16, weight: FontWeight.w600, color: Colors.white70),
          ),
        );
      }
      return uses
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: EmptySlot(width: w, label: 'The middle'),
            )
          : const SizedBox.shrink();
    }
    final house = g?.house ?? false;
    final names = board.any((b) => b.by != null);
    // Turned by the dealer: a flip; played by someone: slides in.
    var turned = 0;
    return Column(
      children: [
        if (house)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _tag(
              'House · ${blackjackTotal([for (final b in board) b.card])}${board.any((b) => !b.up) ? ' +' : ''}',
            ),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (i, b) in board.indexed)
              KeyedSubtree(
                key: ValueKey('board ${v.deals} $i ${b.card}'),
                child: _boardCard(i, b, w, names, delay: b.by == null ? (turned++) * 90 : 0),
              ),
          ],
        ),
      ],
    );
  }

  Widget _boardCard(int i, BoardCard b, double w, bool names, {int delay = 0}) {
    // A face-down card turns up for the host, or whoever put it there.
    final canFlip = !b.up && (c.host || (b.by != null && b.by == c.me));
    final card = GestureDetector(
      key: Key('board $i'),
      onTap: canFlip
          ? () async {
              if (await c.apply({'op': 'flip', 'i': i})) Sound.play(Sfx.place);
            }
          : null,
      child: TableCardView(card: b.card, width: w, faceUp: b.up && b.card != null),
    ).clickable;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (b.by == null)
          FlipIn(delay: delay, child: card)
        else
          DealIn(from: const Offset(0, 60), child: card),
        if (names)
          SizedBox(
            width: w + 8,
            child: Text(
              b.by == null ? '' : (v.seat(b.by)?.name ?? ''),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Toon.text(11.5, weight: FontWeight.w700, color: Colors.white),
            ),
          ),
      ],
    );
  }

  Widget _tag(String s) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.22),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      s,
      style: Toon.text(12.5, weight: FontWeight.w700, color: Colors.white),
    ),
  );

  /// What each player has laid face up in front of them.
  Widget _shown(double w) {
    final g = _game;
    final rows = [
      for (final s in v.seats)
        if (s.shown.isNotEmpty) s,
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 14,
        runSpacing: 8,
        children: [
          for (final s in rows)
            Column(
              key: Key('shown ${s.id}'),
              mainAxisSize: MainAxisSize.min,
              children: [
                _tag(
                  g?.id == 'blackjack' ? '${s.name} · ${blackjackTotal(s.shown.expand((x) => x))}' : s.name,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final group in s.shown)
                      Pop(
                        child: CardRow(cards: group, width: w),
                      ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _logLine() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
    child: Text(
      v.log.isEmpty ? '' : v.log.last,
      key: const Key('dealer log'),
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Toon.text(13.5, weight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85)),
    ),
  );

  /// The host's next move: the game's next dealer step, a new hand.
  Widget _dealerBar() {
    final step = v.nextStep;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          if (step != null)
            ToonButton(
              key: const Key('dealer step'),
              color: Toon.yellow,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              onPressed: c.busy ? null : _step,
              child: Text(
                step.label,
                style: Toon.text(16, weight: FontWeight.w700, color: Toon.inkLight),
              ),
            ),
          ToonButton(
            key: const Key('new hand'),
            color: step == null ? Toon.green : Toon.card,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            onPressed: c.busy ? null : () => _dealer('new'),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.refresh_rounded, size: 19),
                const SizedBox(width: 4),
                Text('New hand', style: Toon.text(15, weight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- What to do now ---------------------------------------------------------------------

  Widget _guideStrip() {
    final mine = _mine;
    final yours =
        v.dealt &&
        (v.passPhase && mine != null && !mine.passed ||
            (c.host && v.nextStep != null && _picked.isEmpty) ||
            _picked.isNotEmpty);
    final text = deckHint(
      v,
      me: c.me,
      host: c.host,
      shared: c.shared,
      hostName: c.hostName,
      picked: _pickedCards.length,
      covered: _covered && c.hand(c.me).isNotEmpty,
    );
    final bg = yours ? Toon.yellow : Toon.card;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
      child: ToonBox(
        color: bg,
        shadow: 3,
        padding: const EdgeInsets.fromLTRB(10, 5, 4, 5),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 38,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Desktop.words(text),
                    key: const Key('dealer hint'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(14, color: Toon.on(bg)),
                  ),
                ),
              ),
            ),
            IconButton(
              key: const Key('dealer guide'),
              tooltip: 'How it works',
              visualDensity: VisualDensity.compact,
              onPressed: _guide,
              icon: Icon(Icons.help_outline_rounded, color: Toon.on(bg)),
            ),
          ],
        ),
      ),
    );
  }

  // --- Your hand ---------------------------------------------------------------------------

  /// Cards that weren't there last time (dealt in, a little apart).
  Map<String, int> _fresh(String? seat, List<TableCard> cards) {
    final now = {for (final c in cards) c.token};
    if (seat != _handSeat) {
      _handSeat = seat;
      _handCards = now;
      return const {};
    }
    final added = [
      for (final c in cards)
        if (!_handCards.contains(c.token)) c.token,
    ];
    _handCards = now;
    return {for (final (i, t) in added.indexed) t: min(i, 16) * 70};
  }

  Widget _handArea({required Offset from}) {
    final mine = _mine;
    final g = _game;
    final hand = _hand;
    final fresh = _fresh(c.me, hand);
    _picked.removeWhere((t) => !hand.any((c) => c.token == t));
    final name = c.shared ? 'Your cards' : '${mine?.name ?? 'Nobody'}\'s cards';
    final passing = c.passing(c.me);
    final faceUp = !_covered || _peek;
    final war = g?.id == 'war';

    Widget body;
    if (mine == null || !mine.playing) {
      body = _note(mine?.out == true ? 'Sitting this one out' : 'No seat yet');
    } else if (hand.isEmpty) {
      body = _note(
        !v.dealt
            ? 'No cards yet'
            : mine.shown.isNotEmpty
            ? '${c.shared ? 'Your' : '${mine.name}\'s'} cards are face up on the table'
            : 'No cards in ${c.shared ? 'your' : 'this'} hand',
      );
    } else if (war) {
      // War: a pile you never look at, only turn.
      body = Center(
        child: LayoutBuilder(
          builder: (context, box) {
            final w = min(box.maxHeight / 1.55, 90.0);
            return BackStack(count: hand.length, width: w);
          },
        ),
      );
    } else {
      body = FannedHand(
        cards: hand,
        maxCard: 112,
        faceUp: faceUp,
        picked: _covered ? const {} : _picked,
        fresh: fresh,
        from: from,
        onTap: _covered
            ? null
            : (card) => setState(() {
                Sound.play(Sfx.tap, gain: 0.5);
                if (!_picked.remove(card.token)) _picked.add(card.token);
              }),
      );
      if (_covered) {
        // Hold to peek: the cards turn up while a finger is down.
        body = Listener(
          key: const Key('peek'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => setState(() => _peek = true),
          onPointerUp: (_) => setState(() => _peek = false),
          onPointerCancel: (_) => setState(() => _peek = false),
          child: Stack(
            alignment: Alignment.center,
            children: [
              body,
              if (!_peek)
                IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: Toon.box(Toon.paper, radius: 12, shadow: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.touch_app_rounded, size: 18),
                        const SizedBox(width: 6),
                        Text('Hold to peek', style: Toon.text(14, weight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
      child: Column(
        children: [
          SizedBox(
            height: 34,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$name · ${hand.length}${passing.isNotEmpty ? ' (passing ${passing.length})' : ''}',
                    key: const Key('hand title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(15, weight: FontWeight.w700),
                  ),
                ),
                if (!war && hand.length > 1 && faceUp)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ToonButton(
                      key: const Key('sort'),
                      color: Toon.card,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      radius: 10,
                      tooltip: Desktop.words(
                        _byRank
                            ? 'Sorted by rank: tap to sort by suit'
                            : 'Sorted by suit: tap to sort by rank',
                      ),
                      onPressed: () => setState(() => _byRank = !_byRank),
                      child: Icon(
                        _byRank ? Icons.format_list_numbered_rounded : Icons.sort_rounded,
                        size: 18,
                      ),
                    ),
                  ),
                if (!c.shared && !war && hand.isNotEmpty)
                  _small(
                    'open hand',
                    _open ? 'Hide' : 'Open',
                    _open ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                    () => setState(() {
                      _open = !_open;
                      _picked.clear();
                    }),
                    color: _open ? Toon.card : Toon.blue,
                  ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _note(String s) => Center(
    child: Text(
      s,
      textAlign: TextAlign.center,
      style: Toon.text(16, color: Toon.muted),
    ),
  );

  Widget _small(String key, String label, IconData icon, VoidCallback onTap, {Color? color}) {
    final bg = color ?? Toon.card;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ToonButton(
        key: Key(key),
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        radius: 10,
        onPressed: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: Toon.on(bg)),
            const SizedBox(width: 3),
            Text(
              label,
              maxLines: 1,
              style: Toon.text(13.5, weight: FontWeight.w700, color: Toon.on(bg)),
            ),
          ],
        ),
      ),
    );
  }

  /// One phone: hide this hand and pass the phone to the next player.
  Widget _nextButton() {
    final next = v.after(c.me ?? '', 1);
    return ToonButton(
      key: const Key('next seat'),
      color: Toon.blue,
      padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
      tooltip: 'Hide these cards and hand over to ${next?.name ?? 'the next player'}',
      onPressed: next == null ? null : _next,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Next',
                style: Toon.text(
                  14,
                  weight: FontWeight.w700,
                  color: Toon.on(Toon.blue),
                ).copyWith(height: 1.1),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 84),
                child: Text(
                  next?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Toon.text(
                    11.5,
                    weight: FontWeight.w600,
                    color: Toon.on(Toon.blue),
                  ).copyWith(height: 1.1),
                ),
              ),
            ],
          ),
          const SizedBox(width: 2),
          Icon(Icons.arrow_forward_rounded, size: 20, color: Toon.on(Toon.blue)),
        ],
      ),
    );
  }

  // --- The moves under your hand ------------------------------------------------------------

  Widget _actions() {
    final g = _game;
    final picked = _pickedCards.isNotEmpty;
    // Hearts: pass first (play waits), then play.
    final toPass = v.passPhase && (g?.pass ?? 0) > 0 && !(_mine?.passed ?? true);
    final ids = [
      for (final id in frontMoves(g, picked: picked))
        if (id == 'pass' ? toPass : !(id == 'play' && toPass)) id,
    ];
    final buttons = [
      for (final (i, id) in ids.indexed) _moveButton(id, primary: i == 0 && (picked || id != 'fold')),
    ];
    // Every move, and (one phone) the next player: always in reach.
    final more = ToonButton(
      key: const Key('move more'),
      color: Toon.card,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      tooltip: 'Every move',
      onPressed: _mine?.playing ?? false ? _more : null,
      child: const Icon(Icons.more_horiz_rounded),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
      child: SizedBox(
        height: 50,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              // Centred when they fit, sideways scrolling when they don't.
              child: MouseDragScroll(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final b in buttons)
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: b),
                    ],
                  ),
                ),
              ),
            ),
            Padding(padding: const EdgeInsets.only(left: 3), child: more),
            if (!c.shared && v.dealt && v.playing.length > 1)
              Padding(padding: const EdgeInsets.only(left: 6), child: _nextButton()),
          ],
        ),
      ),
    );
  }

  Widget _moveButton(String id, {bool primary = false}) {
    final m = deckMove(id);
    final can = _can(id) && !c.busy;
    final color = primary ? Toon.yellow : Toon.card;
    final n = _pickedCards.length;
    return ToonButton(
      key: Key('move $id'),
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      onPressed: can ? () => _run(id) : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(m.icon, size: 18),
          const SizedBox(width: 4),
          Text(
            m.pick && n > 1 && id != 'give' && id != 'pass' ? '${m.labelIn(_game)} $n' : m.labelIn(_game),
            style: Toon.text(15, weight: FontWeight.w700, color: can ? Toon.on(color) : Toon.muted),
          ),
        ],
      ),
    );
  }
}

/// Someone at the table: name, cards held, the dealer's D, a score line.
class _SeatChip extends StatelessWidget {
  const _SeatChip({
    super.key,
    required this.seat,
    required this.color,
    required this.me,
    required this.dealer,
    this.extra,
    this.onTap,
  });

  final SeatView seat;
  final Color color;
  final bool me, dealer;
  final String? extra;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = me ? color : Toon.card;
    final fg = Toon.on(bg);
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: seat.playing ? 1 : 0.5,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
          decoration: Toon.box(bg, radius: 12, shadow: me ? 0 : 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dealer)
                Container(
                  width: 20,
                  height: 20,
                  margin: const EdgeInsets.only(right: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Toon.cardFace,
                    shape: BoxShape.circle,
                    border: Border.all(color: Toon.inkLight, width: 1.5),
                  ),
                  child: Text(
                    'D',
                    style: Toon.text(11, weight: FontWeight.w700, color: Toon.inkLight),
                  ),
                ),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: Text(
                      seat.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Toon.text(14, weight: FontWeight.w700, color: fg),
                    ),
                  ),
                  if (extra != null)
                    Text(
                      extra!,
                      style: Toon.text(11, weight: FontWeight.w600, color: fg.withValues(alpha: 0.8)),
                    ),
                ],
              ),
              const SizedBox(width: 6),
              Icon(Icons.style_rounded, size: 16, color: fg),
              const SizedBox(width: 2),
              Text(
                '${seat.count}',
                style: Toon.text(14, weight: FontWeight.w700, color: fg),
              ),
            ],
          ),
        ),
      ),
    ).clickable;
  }
}
