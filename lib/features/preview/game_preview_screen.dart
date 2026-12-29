import 'dart:math';

import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:flutter/material.dart';
import '../../core/table/entrance.dart';
import '../../core/theme/poker_room.dart';
import 'package:flutter/services.dart';

import '../../core/account/account.dart';
import '../../core/account/stake.dart';
import '../../core/help/home_guide.dart';
import 'package:duel_engine/difficulty.dart';
import '../../core/online/party.dart';
import '../party/lobby.dart';
import '../party/party_call.dart';
import '../tabletop/helpers.dart';
import '../../core/session/play_setup.dart';
import '../../core/recap/recap_view.dart';
import '../../core/avatars/faces.dart';
import '../../core/table/felts.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/desktop.dart';
import '../../core/theme/toon.dart';
import '../../games/bot_game_route.dart';
import '../../games/catalog.dart';
import '../../games/poker/lounge/lounge_kit.dart';
import '../../games/poker/lounge/lounge_modes.dart';
import '../../games/poker/lounge/lounge_room.dart';
import '../../core/web/desktop.dart';

/// What you see when you tap a game: the basics, how long it takes for
/// your table, a sample board, then Play! or Nevermind.
///
/// Only Play! counts. Until then it's a look: in a party it doesn't vote,
/// pick the game or start a coin toss.
class GamePreviewScreen extends StatefulWidget {
  const GamePreviewScreen({super.key, required this.game});

  final GameInfo game;

  @override
  State<GamePreviewScreen> createState() => _GamePreviewScreenState();
}

class _GamePreviewScreenState extends State<GamePreviewScreen> {
  /// 0 = free play.
  var _stake = 0;

  GameInfo get game => widget.game;

  /// The game's preview choice (Spades: points to play to).
  late int? _choice = switch (game.choice) {
    null => null,
    // Picked elsewhere (the Poker Lounge's switch).
    GameChoice(:final saved?) => saved(AccountScope.maybeRead(context) ?? Account()),
    final c => c.values[c.initial],
  };

  /// The choice's own words and picture (five-card draw).
  ChoicePage? get _page => game.choice?.pages[_choice];

  @override
  Widget build(BuildContext context) {
    final setup = PlaySetupScope.of(context);
    final account = AccountScope.of(context);
    _stake = _stake.clamp(0, account.maxStake);
    final blocked = game.blocked(setup);
    // With your party: Play! starts it online for everyone (host only).
    final party = PartyScope.of(context);
    final online = setup.mode == PlayMode.friends && party != null;
    // This game is being played by the party right now: Play! becomes the
    // way back in (or says it's on).
    final here = online && party.playing && party.match!['game'] == game.id;
    // Time for this table if it fits, else for the nearest that does.
    var players = setup.players.clamp(game.minPlayers, game.maxPlayers);
    final counts = game.playerCounts;
    if (counts != null && !counts.contains(players)) {
      players = counts.reduce((a, b) => (a - players).abs() <= (b - players).abs() ? a : b);
    }
    final lounge = game.id == 'holdem';
    final said = lounge ? Lounge.dim : Toon.muted;
    final color = _page?.color ?? game.color;
    final header = PageHeader(_page?.name ?? game.name, subtitle: _page?.blurb ?? game.blurb, size: 28);
    final chips = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _Chip(icon: Icons.groups_rounded, text: game.playersLabel),
        _Chip(
          icon: Icons.timer_outlined,
          text: 'About ${game.minutesFor(players, _choice)} min · $players players',
        ),
        if (game.note != null) _Chip(icon: Icons.style_rounded, text: game.note!(players)),
        // Your record and everyone you've played.
        ToonButton(
          key: const Key('preview leaderboard'),
          color: Toon.card,
          radius: 12,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          onPressed: () => showLeaderboard(context, game.id, game.name, notes: game.notes, color: game.color),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.leaderboard_rounded, size: 18),
              const SizedBox(width: 6),
              Text('Leaderboard', style: Toon.text(14)),
            ],
          ),
        ),
        // Follow along with your own cards.
        ToonButton(
          key: const Key('play at home'),
          color: Toon.yellow,
          radius: 12,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          onPressed: () => _atHome(color),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.home_rounded, size: 18),
              const SizedBox(width: 6),
              Text('Play at home', style: Toon.text(14, color: Toon.inkLight)),
            ],
          ),
        ),
      ],
    );
    // Upright the board is 210 high; on its side it scales into the room.
    Widget board(double? height) => ToonBox(
      color: color,
      padding: const EdgeInsets.all(10),
      child: height != null
          ? SizedBox(height: height, child: (_page?.board ?? game.board)(context))
          : FittedBox(child: SizedBox(width: 360, height: 210, child: (_page?.board ?? game.board)(context))),
    );
    final rules = <Widget>[
      Text('How to play', style: Toon.text(20, weight: FontWeight.w700)),
      const SizedBox(height: 6),
      for (final rule in _page?.rules ?? game.rules)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 10,
                height: 10,
                margin: const EdgeInsets.only(top: 6, right: 10),
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Toon.ink, width: 2),
                ),
              ),
              Expanded(
                child: Text(Desktop.words(rule), style: Toon.text(16, weight: FontWeight.w500)),
              ),
            ],
          ),
        ),
    ];
    // What to go for next, under the rules.
    if (game.notes?.mastery.isNotEmpty ?? false) {
      rules.addAll([
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: Toon.box(Toon.card, radius: 14, shadow: 2),
          child: MasteryTasks(gameId: game.id, notes: game.notes, color: color),
        ),
      ]);
    }
    final foot = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Left for later: straight back to it.
        if (!online && account.kept[game.id] != null) ...[
          SizedBox(
            width: double.infinity,
            child: ToonButton(
              key: const Key('continue kept'),
              color: Toon.yellow,
              onPressed: () {
                final nav = Navigator.of(context);
                // This page goes; the game opens over what's under it.
                final under = nav.context;
                nav.pop();
                openKept(under, game.id);
              },
              child: FittedBox(
                child: Text(
                  'Continue your game · ${keptLine(account, account.kept[game.id]!)}',
                  maxLines: 1,
                  style: Toon.text(16, weight: FontWeight.w700, color: Toon.inkLight),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        // A direct game's choice is for its party game (Blackjack's Showdown).
        if (game.choice != null && game.choice!.saved == null && (online || !game.direct)) ...[
          _ChoicePicker(choice: game.choice!, value: _choice!, onChanged: (v) => setState(() => _choice = v)),
          const SizedBox(height: 8),
        ],
        if (blocked == null && (game.staked || online)) ...[
          _StakePicker(
            stake: _stake,
            account: account,
            opponents: game.opponents(setup.players),
            lounge: lounge,
            difficulty: online ? Difficulty.normal : setup.difficulty,
            onChanged: (v) => setState(() => _stake = v),
          ),
          const SizedBox(height: 10),
        ],
        // A party that votes: who's voted so far.
        if (online && blocked == null && party.mode == 'vote') ...[
          Text(
            party.myVote == game.id
                ? 'You voted for this. ${party.votes.length} of ${party.members.length} voted.'
                : '${party.votes.length} of ${party.members.length} voted. When everyone has, the most votes wins.',
            key: const Key('votes'),
            textAlign: TextAlign.center,
            style: Toon.text(15, weight: FontWeight.w500, color: said),
          ),
          const SizedBox(height: 8),
        ],
        if (blocked != null) ...[
          Text(
            Desktop.words(blocked.$2),
            textAlign: TextAlign.center,
            style: Toon.text(15, weight: FontWeight.w500, color: said),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: ToonButton(
                key: const Key('nevermind'),
                color: Toon.card,
                onPressed: () => Navigator.of(context).pop(),
                child: const FittedBox(child: Text('Never mind', maxLines: 1)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: here
                  ? ToonButton(
                      key: Key(party.leftGame ? 'rejoin' : 'in progress'),
                      color: Toon.green,
                      onPressed: party.busy
                          ? null
                          : party.leftGame
                          ? () async {
                              // Home opens the game once you're back.
                              if (await rejoin(context, party) && context.mounted) {
                                closePreview(context);
                              }
                            }
                          : party.inGame || party.watching
                          ? () => openGame(context, party)
                          : null,
                      child: FittedBox(
                        child: Text(
                          party.inGame
                              ? 'Back to the game'
                              : party.leftGame
                              ? 'Rejoin'
                              : party.watching
                              ? 'Watch'
                              : 'Game in progress',
                          maxLines: 1,
                          style: Toon.text(18, weight: FontWeight.w700),
                        ),
                      ),
                    )
                  : ToonButton(
                      key: const Key('play'),
                      color: Toon.green,
                      // Play! is the only thing that counts: it starts the game
                      // here, and will be your vote / pick in a party.
                      onPressed: blocked != null || (online && party.busy)
                          ? null
                          : online
                          ? () async {
                              // Starts on every phone; each takes the stake.
                              // A party that votes: this is your vote.
                              final options = game.choice?.optionsFor(_choice!) ?? const <String, Object?>{};
                              // A helper open for the party closes as the game starts.
                              final open = helperById(party.helper?.kind);
                              if (open != null &&
                                  open.gameLike &&
                                  party.mode != 'vote' &&
                                  !await askToon(
                                    context,
                                    title: 'Close ${open.called} for everyone?',
                                    body: 'Your party moves on to ${game.name}.',
                                    no: 'Not yet',
                                    yes: 'Play ${game.name}',
                                  )) {
                                return;
                              }
                              if (!context.mounted) return;
                              final error = party.mode == 'vote'
                                  ? await party.vote(game.id, stake: _stake, options: options)
                                  : await party.start(game.id, stake: _stake, options: options);
                              if (!context.mounted) return;
                              if (error != null) {
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(SnackBar(content: Text(error)));
                              } else {
                                closePreview(context);
                              }
                            }
                          : () async {
                              // Against bots in a party: it asks, then
                              // leaves the party (and its game) first.
                              if (!await playWithoutParty(context) || !context.mounted) return;
                              // One of these is still open: it ends first.
                              if (account.kept[game.id] case final kept?) {
                                final riding = kept['stake'] as int? ?? 0;
                                if (!await askToon(
                                      context,
                                      title: 'Start a new one?',
                                      body: riding > 0
                                          ? 'Your open ${game.name} game ends, and its ${account.money(riding)} stake goes.'
                                          : 'Your open ${game.name} game ends.',
                                      no: 'Not yet',
                                      yes: 'New game',
                                    ) ||
                                    !context.mounted) {
                                  return;
                                }
                                account.dropKept(game.id);
                              }
                              // The stake is taken now; the game settles it.
                              final ticket = StakeTicket(
                                account: account,
                                gameId: game.id,
                                stake: account.placeStake(game.staked ? _stake : 0),
                                opponents: game.opponents(setup.players),
                                difficulty: setup.difficulty,
                              );
                              Navigator.of(context).pushReplacement(
                                TableRoute<void>(
                                  game: game.id,
                                  color: game.id == 'holdem'
                                      ? PokerRoom.mix(Toon.green, Toon.red)
                                      : game.color,
                                  art: game.art,
                                  builder: (_) => botGameScreen(game, setup, ticket, _choice),
                                ),
                              );
                            },
                      child: Text(
                        online && party.mode == 'vote'
                            ? (party.myVote == game.id ? 'Voted' : 'Vote')
                            : 'Play!',
                        style: Toon.text(20, weight: FontWeight.w700),
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
    // Poker's Sit & Go is one of the lounge's rooms, and looks it.
    if (lounge) {
      return _sitGo(account, party: online ? party : null, players: players, foot: foot);
    }
    final bar = Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: Toon.paper,
        border: Border(top: BorderSide(color: Toon.ink.withValues(alpha: 0.15), width: 2)),
      ),
      child: foot,
    );
    return Scaffold(
      backgroundColor: Toon.paper,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // On its side: the name and sample board on the left, the rules
            // and Play! on the right.
            final wide = box.maxWidth > box.maxHeight * 1.15 && box.maxWidth >= 600;
            // Big windows: centred, not a mile wide.
            final side = gutter(box.maxWidth, wide ? SplitPage.maxTwo : SplitPage.maxOne, min: 0);
            if (wide) {
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
                        // (Its height is all there is: big text stops here.)
                        child: TextCap(
                          max: 1.5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              header,
                              const SizedBox(height: 10),
                              chips,
                              const SizedBox(height: 12),
                              Expanded(child: board(null)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(
                            child: FadeBottom(
                              child: ListView(
                                padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
                                children: rules,
                              ),
                            ),
                          ),
                          bar,
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: Column(
                children: [
                  Expanded(
                    child: FadeBottom(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        children: [
                          header,
                          const SizedBox(height: 12),
                          chips,
                          const SizedBox(height: 14),
                          board(210),
                          const SizedBox(height: 14),
                          ...rules,
                        ],
                      ),
                    ),
                  ),
                  bar,
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Follow along with your own cards.
  Future<void> _atHome(Color color) async {
    // A game with a helper for playing in person: rules or helper.
    final helper = game.companion;
    final pick = helper == null
        ? 'rules'
        : await showToonSheet<String>(
            context,
            fit: true,
            builder: (context) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Play ${game.name} at home', style: Toon.text(22, weight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    ToonButton(
                      key: const Key('home helper'),
                      color: Toon.green,
                      onPressed: () => Navigator.pop(context, 'helper'),
                      child: const Text('Start a game: dice and scores'),
                    ),
                    const SizedBox(height: 10),
                    ToonButton(
                      key: const Key('home rules'),
                      color: Toon.card,
                      onPressed: () => Navigator.pop(context, 'rules'),
                      child: const Text('Read the rules'),
                    ),
                  ],
                ),
              ),
            ),
          );
    if (pick == null || !mounted) return;
    if (pick == 'helper') return openHelper(context, helper!);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => HomeGuideScreen(
          name: _page?.name ?? game.name,
          color: color,
          guide: _page?.atHome ?? game.atHome,
        ),
      ),
    );
  }

  /// The Sit & Go's page: a room of the Poker Lounge like the other three.
  /// With a party the table shows who's in it.
  Widget _sitGo(Account account, {required PartyService? party, required int players, required Widget foot}) {
    final draw = account.poker == PokerVariant.draw;
    final people = [
      for (final m in party?.members ?? const <PartyMember>[])
        if (!m.you) m.persona,
    ];
    final faces = <(Persona, Color?)?>[
      (account.persona, Lounge.gold),
      if (party != null)
        for (final p in people.take(5)) (p, Toon.green)
      else
        for (final p in Persona.bots(players - 1, Random(4))) (p, null),
    ];
    // You at the bottom, the others spread round the table.
    final seats = List<(Persona, Color?)?>.filled(6, null);
    const spread = [
      [0],
      [0, 3],
      [0, 2, 4],
      [0, 2, 3, 5],
      [0, 1, 2, 4, 5],
      [0, 1, 2, 3, 4, 5],
    ];
    for (final (i, at) in spread[faces.length - 1].indexed) {
      seats[at] = faces[i];
    }
    return LoungeRoom(
      key: const Key('mode sitgo'),
      title: LoungeMode.sitAndGo.name,
      line: LoungeMode.sitAndGo.line,
      steps: LoungeMode.sitAndGo.steps,
      onHow: () => openHow(context, LoungeMode.sitAndGo, how: _page?.rules ?? game.rules),
      bar: foot,
      offers: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LoungeOffer(
              picture: LoungeTable(
                felt: draw ? Felt.draw : Felt.green,
                draw: draw,
                board: 1,
                pot: 640,
                seats: seats,
              ),
              name: party != null ? 'Your party\'s table' : 'Your table',
              line: party != null
                  ? 'You and ${people.length} ${people.length == 1 ? 'friend' : 'friends'}, winner takes all.'
                  : 'You and ${players - 1} ${players == 2 ? 'bot' : 'bots'}, winner takes all.',
              facts: [
                (Icons.groups_rounded, game.playersLabel),
                (Icons.timer_outlined, 'About ${game.minutesFor(players, _choice)} min'),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: LoungeCornerButton(
                    key: const Key('preview leaderboard'),
                    icon: Icons.leaderboard_rounded,
                    label: 'Leaderboard',
                    onTap: () =>
                        showLeaderboard(context, game.id, game.name, notes: game.notes, color: game.color),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: LoungeCornerButton(
                    key: const Key('play at home'),
                    icon: Icons.home_rounded,
                    label: 'Play at home',
                    onTap: () => _atHome(_page?.color ?? game.color),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// Closes the preview [context] is in, and only it: the party's game may
/// already be open on top (its live update can beat the start call's
/// answer), and a plain pop would close the game instead, leaving the
/// host on the preview.
void closePreview(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final nav = Navigator.of(context);
  if (route.isCurrent) {
    nav.pop();
  } else {
    nav.removeRoute(route);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: Toon.box(Toon.card, radius: 12, shadow: 2),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: Toon.fg),
        const SizedBox(width: 6),
        Flexible(child: Text(text, style: Toon.text(14))),
      ],
    ),
  );
}

/// Free, or a stake: quick amounts and − / +, with what a win pays.
/// "Play to: Quick 150 / Normal 250 / Long 500".
class _ChoicePicker extends StatelessWidget {
  const _ChoicePicker({required this.choice, required this.value, required this.onChanged});

  final GameChoice choice;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(choice.showValues ? Icons.flag_rounded : Icons.tune_rounded, size: 20, color: Toon.fg),
      const SizedBox(width: 6),
      TextCap(
        max: 1.4,
        child: Text(choice.label, style: Toon.text(16, weight: FontWeight.w700)),
      ),
      if (choice.info != null)
        IconButton(
          key: const Key('choice info'),
          tooltip: 'What is ${choice.label}?',
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.info_outline_rounded, size: 20, color: Toon.fg),
          onPressed: () => showToonSheet<void>(
            context,
            fit: true,
            builder: (context) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(choice.label, style: Toon.text(24, weight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Text(choice.info!, style: Toon.text(16, weight: FontWeight.w500)),
                  ],
                ),
              ),
            ),
          ),
        ),
      const SizedBox(width: 10),
      // The pick glides between them.
      Expanded(
        child: ToonSegmented<int>(
          values: choice.values,
          value: value,
          size: 14,
          keyOf: (v) => Key('choice $v'),
          label: (v) {
            final name = choice.names[choice.values.indexOf(v)];
            return choice.showValues ? '$name $v' : name;
          },
          onChanged: onChanged,
        ),
      ),
    ],
  );
}

class _StakePicker extends StatefulWidget {
  const _StakePicker({
    required this.stake,
    required this.account,
    required this.opponents,
    required this.difficulty,
    required this.onChanged,
    this.lounge = false,
  });

  /// On the Poker Lounge's dark.
  final bool lounge;

  final int stake;
  final Account account;
  final int opponents;
  final Difficulty difficulty;
  final ValueChanged<int> onChanged;

  @override
  State<_StakePicker> createState() => _StakePickerState();
}

class _StakePickerState extends State<_StakePicker> {
  late final _typed = TextEditingController(text: '${widget.stake}');
  final _focus = FocusNode();

  @override
  void didUpdateWidget(_StakePicker old) {
    super.didUpdateWidget(old);
    // Picked with a button: the box shows it (unless you're typing).
    if (!_focus.hasFocus && _typed.text != '${widget.stake}') _typed.text = '${widget.stake}';
  }

  @override
  void dispose() {
    _typed.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stake = widget.stake, account = widget.account, onChanged = widget.onChanged;
    final opponents = widget.opponents, difficulty = widget.difficulty;
    final fg = widget.lounge ? Lounge.cream : Toon.fg, dim = widget.lounge ? Lounge.dim : Toon.muted;
    final max = account.maxStake;
    final broke = account.balance <= 0;
    final (low, high) = account.stakeSuggestions;
    final win = Account.winnings(stake, opponents, difficulty);
    Widget quick(String label, int value, Key key) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ToonButton(
        key: key,
        color: stake == value ? Toon.yellow : Toon.card,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        radius: 10,
        onPressed: value <= max ? () => onChanged(value) : null,
        child: Text(label, style: Toon.text(14, color: Toon.on(stake == value ? Toon.yellow : Toon.card))),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // What this row is: your stake, what you have, and the rules.
        Row(
          children: [
            Icon(Icons.toll_rounded, size: 20, color: fg),
            const SizedBox(width: 6),
            Text(
              'Your stake',
              style: Toon.text(16, weight: FontWeight.w700, color: fg),
            ),
            const SizedBox(width: 2),
            IconButton(
              key: const Key('stake info'),
              tooltip: 'How staking works',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              onPressed: () => showStakeRules(context),
              icon: Icon(Icons.info_outline_rounded, size: 20, color: dim),
            ),
            const Spacer(),
            Text(
              account.inDebt
                  ? 'Debt ${account.money(-account.balance)}'
                  : 'You have ${account.money(account.balance)}',
              style: Toon.text(
                13,
                weight: FontWeight.w600,
                color: account.inDebt ? (widget.lounge ? Lounge.loss : Toon.red) : dim,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            quick('Free', 0, const Key('stake free')),
            if (!broke) ...[
              // Two amounts that suit how you usually play.
              for (final v in [low, high])
                if (v < max) quick(chips(v), v, Key('stake $v')),
              quick('Max', max, const Key('stake max')),
            ] else
              quick('1 on credit', 1, const Key('stake 1')),
            const Spacer(),
            if (!broke) ...[
              // Or type any amount.
              SizedBox(
                width: 62,
                child: TextField(
                  key: const Key('stake typed'),
                  controller: _typed,
                  focusNode: _focus,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: Toon.text(15, weight: FontWeight.w700),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(9),
                  ],
                  textInputAction: TextInputAction.done,
                  cursorColor: Toon.fg,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: Toon.card,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Toon.ink, width: 2),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Toon.blue, width: Toon.outline),
                    ),
                  ),
                  onChanged: (v) => onChanged((int.tryParse(v) ?? 0).clamp(0, max)),
                  onSubmitted: (_) {
                    _typed.text = '${widget.stake}';
                    _focus.unfocus();
                  },
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Text(
          stake == 0
              ? (broke
                    ? "You're out of ${account.currency.noun}: play free, or stake 1 on credit (it adds to your debt)."
                    : 'Free game: nothing to lose, nothing to win.')
              : 'Stake ${account.money(stake)}: win +${account.money(win)}, lose −${account.money(stake)}'
                    '${difficulty == Difficulty.normal ? '' : ' (${difficulty.label} bots pay ${difficulty == Difficulty.easy ? 'less' : 'more'})'}',
          key: const Key('stake line'),
          textAlign: TextAlign.center,
          style: Toon.text(14, weight: FontWeight.w600, color: stake == 0 ? dim : fg),
        ),
      ],
    );
  }
}
