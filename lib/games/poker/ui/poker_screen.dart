import 'package:duel/core/theme/desktop.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import '../../../features/settings/sound_controls.dart';

import '../../../core/help/first_tips.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/help/game_guide.dart';
import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant, Street;
import 'package:duel_engine/difficulty.dart';
import '../../../core/theme/poker_room.dart';
import '../../../core/theme/toon.dart';
import 'action_bar.dart';
import '../../../core/account/account.dart';
import '../../../core/account/achievements.dart';
import '../../../core/account/stake.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/table/away_note.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/online/party.dart';
import '../../../features/party/party_call.dart';
import '../../../core/online/reconnecting.dart';
import '../../../features/party/lobby.dart';
import 'poker_guide.dart';
import 'poker_controller.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/tournament.dart';
import 'final_table.dart';
import 'lounge_games.dart';
import 'rivals.dart';
import '../../../core/cards/card_view.dart';
import '../../../core/table/felts.dart';
import 'table_stats.dart';
import 'table_view.dart';
import 'tourney_live.dart';
import '../../../core/session/screen_awake.dart';

/// A Poker Lounge game against bots: a boss on the ladder, the Final
/// Table, or a tournament. [saved] picks one up again (the app closed
/// mid-game).
class LoungeGame {
  const LoungeGame.boss(Boss this.boss, {this.saved, this.variant = PokerVariant.holdem})
    : tier = null,
      finale = false;
  const LoungeGame.tournament(TournamentTier this.tier, {this.saved, this.variant = PokerVariant.holdem})
    : boss = null,
      finale = false;
  const LoungeGame.finale({this.saved, this.variant = PokerVariant.holdem})
    : boss = null,
      tier = null,
      finale = true;

  /// Hold'em or five-card draw.
  final PokerVariant variant;

  final Boss? boss;
  final TournamentTier? tier;

  /// The Final Table: every boss at once ([FinalTable]).
  final bool finale;

  /// The bots at the table, and their level.
  int get bots => finale ? Boss.ladder.length : (boss != null ? 3 : tournamentSeats - 1);

  /// The game so far ([PokerController.snapshot]), to carry on from.
  final Map<String, Object?>? saved;

  /// For the stats.
  String get gameId => boss != null || finale ? 'bosses' : 'tournament';

  /// Where it's kept while it's going: one of each kind for each poker.
  String get saveKey => slot(gameId, variant);
  static String slot(String kind, PokerVariant variant) => variant == PokerVariant.draw ? '$kind.draw' : kind;

  /// The game in progress, as [Account.saveLoungeGame] keeps it.
  Map<String, Object?> save(Map<String, Object?> game, int stake) => {
    'kind': gameId,
    if (boss != null) 'boss': boss!.name,
    if (finale) 'finale': true,
    if (tier != null) 'tier': tier!.name,
    'stake': stake,
    'game': game,
  };

  /// A saved game ([save]), or null if it can't be read.
  static LoungeGame? fromSave(Map<String, Object?>? j) {
    if (j == null) return null;
    final game = (j['game'] as Map?)?.cast<String, Object?>();
    if (game == null) return null;
    final variant = PokerVariant.values.asNameMap()[game['game']] ?? PokerVariant.holdem;
    if (Boss.byName('${j['boss']}') case final b?) {
      return LoungeGame.boss(b, saved: game, variant: variant);
    }
    if (j['finale'] == true) return LoungeGame.finale(saved: game, variant: variant);
    final tier = TournamentTier.byName(j['tier'] as String?);
    return tier == null ? null : LoungeGame.tournament(tier, saved: game, variant: variant);
  }

  /// The stake a saved game was played for.
  static int savedStake(Map<String, Object?>? j) => j?['stake'] as int? ?? 0;

  /// "Lucky Lou" / "Regular tournament", for the Continue button.
  String get label => finale ? FinalTable.name : boss?.name ?? '${tier!.label} tournament';
}

/// A poker Sit & Go (Hold'em or five-card draw) against [bots] bots.
class PokerScreen extends StatefulWidget {
  const PokerScreen({
    super.key,
    required this.bots,
    required this.difficulty,
    this.pace = 1,
    this.seed,
    this.resultTimeout,
    this.stake,
    this.variant = PokerVariant.holdem,
  }) : party = null,
       lounge = null;

  /// With your party (and its bots), online: the referee deals.
  const PokerScreen.online({super.key, required PartyService this.party, this.pace = 1})
    : bots = 0,
      difficulty = Difficulty.normal,
      seed = null,
      resultTimeout = null,
      stake = null,
      variant = PokerVariant.holdem,
      lounge = null;

  /// A boss or a tournament from the Poker Lounge ([stake]: the buy-in or
  /// the boss's stake, already taken).
  PokerScreen.lounge({super.key, required LoungeGame this.lounge, this.stake, this.pace = 1, this.seed})
    : party = null,
      bots = lounge.bots,
      difficulty = lounge.finale ? Difficulty.hard : lounge.boss?.tableDifficulty ?? lounge.tier!.difficulty,
      variant = lounge.variant,
      resultTimeout = null;

  /// Which poker (bots; online and in the lounge the match says).
  final PokerVariant variant;

  final PartyService? party;

  /// The lounge game (bosses, tournaments).
  final LoungeGame? lounge;

  final int bots;
  final Difficulty difficulty;

  /// Multiplies every delay (tests).
  final double pace;

  /// Fixed shuffles and bot choices (tests).
  final int? seed;

  /// Showdown results wait this long for Next hand; null waits for you
  /// (bot games). Online games will pass 10 seconds.
  final Duration? resultTimeout;

  /// The stake taken when you hit Play! (null: a free game).
  final StakeTicket? stake;

  @override
  State<PokerScreen> createState() => _PokerScreenState();
}

class _PokerScreenState extends State<PokerScreen> {
  late PokerController _c;
  late StakeTicket _ticket;
  late Account _account;

  /// A bot game: saved after every hand (and maybe picked up again).
  BotGameSlot? _slot;

  /// Online: the match this table (and its stake) is for.
  String? _matchId;

  @override
  void initState() {
    super.initState();
    _account = AccountScope.maybeRead(context) ?? Account();
    if (widget.party == null && widget.lounge == null) _slot = BotGameSlot.of(context);
    final party = widget.party;
    if (party != null) {
      party.showing(this, 'holdem');
      party.addListener(_follow);
    }
    _saved = widget.lounge?.saved;
    _ticket =
        widget.stake ??
        StakeTicket(
          account: _account,
          gameId: widget.lounge?.gameId ?? 'holdem',
          // A game picked up again: its stake was taken when it began.
          stake: widget.lounge == null
              ? 0
              : LoungeGame.savedStake(_account.loungeGame(widget.lounge!.saveKey)),
          opponents: widget.bots,
          difficulty: widget.difficulty,
        );
    _c = _newTable();
  }

  /// Who's sitting where online (people who left, bots sitting in): the
  /// table is rebuilt when it changes, so names and bots stay right.
  String? _seating;

  String _seatingOf(Doc m) => '${m['left']}|${((m['standIns'] as Map?) ?? const {}).keys.toList()}';

  /// Online: a rematch has started, the seating changed, or the game ended
  /// early (people left / the host ended it).
  void _follow() {
    final m = widget.party?.match;
    final id = m?['id'];
    if (m == null || !mounted) return;
    if (id != _matchId) {
      _rebuild();
      return;
    }
    final seating = _seatingOf(m);
    if (_seating != null && seating != _seating && m['status'] == 'live') {
      _seating = seating;
      _rebuild();
      return;
    }
    _seating = seating;
    _settleEarly();
  }

  /// The game stopped before its end: why (null if it didn't).
  String? get _endedEarly {
    final m = widget.party?.match;
    if (m == null || m['id'] != _matchId || m['status'] != 'over') return null;
    final r = (m['result'] as Map?) ?? const {};
    final reason = r['reason'];
    return reason == 'won' || reason == 'draw' ? null : reason as String?;
  }

  /// This table's seat was left while it's on screen.
  bool get _youLeft {
    final party = widget.party;
    return party != null && party.match?['id'] == _matchId && party.leftGame;
  }

  /// Settles the stake when the game stops early: stakes back when it was
  /// ended; a win when you're the one left in a one-on-one.
  void _settleEarly() {
    final why = _endedEarly;
    if (why == null || _ticket.settled || _c.phase == TablePhase.finished) return;
    final party = widget.party!;
    final winner = (party.match!['result'] as Map)['winner'];
    _ticket.settle(why == 'ended' ? Outcome.tie : (winner == party.seat ? Outcome.win : Outcome.loss));
    setState(() {});
  }

  void _rebuild() {
    setState(() {
      _c.dispose();
      _c = _newTable();
    });
  }

  /// A fresh table. Stored in [_c] before it starts: [_settle] reads it.
  PokerController _newTable() {
    final party = widget.party;
    if (party != null) {
      final online = OnlinePokerController.forMatch(
        party,
        you: _account.persona,
        pace: widget.pace,
        onReset: () => WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _rebuild();
        }),
      );
      if (online != null) {
        final m = party.match!;
        if (m['id'] != _matchId) {
          // A new match: its stake (the referee takes it and pays out).
          _matchId = m['id'] as String?;
          _ticket = party.ticket(_account, m);
        }
        _c = online;
        online
          ..addListener(_settle)
          ..start();
        return online;
      }
    }
    if (widget.lounge case final lounge?) return _loungeTable(lounge);
    // A rival sits in (the one you've played least) and one bot carries a
    // bounty.
    final extras = widget.seed == null ? Random() : Random(widget.seed! + 7);
    // A game picked up again: the same rival and bounty, the stacks as
    // they were after the last hand.
    final saved = _slot?.take();
    final rival =
        Rival.all.where((r) => r.name == saved?['rival']).firstOrNull ??
        Rival.pick(extras, (name) {
          final r = _account.rivalRecord(name);
          return r.wins + r.losses;
        });
    final record = _account.rivalRecord(rival.name);
    _bountyPaid = _rivalDone = false;
    final bounty = saved?['bounty'] as int? ?? (widget.bots == 1 ? 1 : 2 + extras.nextInt(widget.bots - 1));
    final c = _c = PokerController(
      bots: widget.bots,
      difficulty: widget.difficulty,
      pace: widget.pace,
      resultTimeout: widget.resultTimeout,
      rng: widget.seed == null ? null : Random(widget.seed),
      you: _account.persona,
      rival: rival,
      rivalRecord: (theirs: record.losses, yours: record.wins),
      rivalMemory: _account.memoryOf(rival.name),
      bountySeat: bounty,
      variant: widget.variant,
      saved: (saved?['table'] as Map?)?.cast<String, Object?>(),
    );
    // Saved after every hand, to pick up again if the app closes.
    _takeNotes(c, saved?['id']);
    c
      ..afterHand = () {
        final id = _noteId!;
        // (Without a slot, a table by itself: nothing to come back to.)
        if (_slot case final slot? when !_ticket.settled) {
          _account.noteTable(id, c.notes());
          slot.keep(_ticket, {'id': id, 'rival': rival.name, 'bounty': bounty, 'table': c.snapshot()});
        }
      }
      ..addListener(_settle)
      // (Saves it too, before the first hand.)
      ..start();
    return c;
  }

  /// The key this game's notes are kept under ([Account.tableNotes]).
  String? _noteId;

  /// Everything the table had noted when the game was left ([id]: its
  /// notes; null: a new game, or one saved before they were kept).
  void _takeNotes(PokerController c, Object? id) {
    _noteId = id is String ? id : 'bots ${DateTime.now().microsecondsSinceEpoch}';
    if (id is String) c.takeNotes(_account.tableNotes(id));
  }

  /// Your tournament's over: win only for first place. Along the way:
  /// achievements, the bounty, the rival's record.
  void _settle() {
    if (widget.lounge != null) {
      _settleLounge();
    } else if (_c.phase == TablePhase.finished && !_ticket.settled) {
      _ticket.settle(_c.yourPlace == 1 ? Outcome.win : Outcome.loss);
    }
    if (widget.party != null) return;
    if (_c.bountyBy == 0 && !_bountyPaid) {
      _bountyPaid = true;
      final pay = _ticket.stake == 0 ? 0 : max(1, _ticket.stake ~/ 2);
      _account.bonus('holdem', pay);
      _toast('BOUNTY!', pay > 0 ? '+${_account.money(pay)}' : 'You knocked out the bounty bot');
    }
    final rival = _c.rival;
    if (rival != null && !_rivalDone && _c.phase == TablePhase.finished) {
      _rivalDone = true;
      _account.rivalResult(rival.name, won: _c.beatRival);
      _account.remember(rival.name, _c.reads.players[0]);
      if (_c.beatRival && _c.boss == null) _c.found.add(Achievement.rival);
    }
    while (_c.found.isNotEmpty) {
      final a = _c.found.removeAt(0);
      if (_account.earn(a)) _toast('Achievement!', '${a.title} · +${_account.money(a.reward)}');
    }
  }

  var _bountyPaid = false, _rivalDone = false;

  /// Pop-ups waiting their turn, and the one showing.
  final _toasts = <({String title, String text})>[];
  ({String title, String text})? _showing;
  Timer? _toastTimer;

  void _toast(String title, String text) {
    _toasts.add((title: title, text: text));
    if (_showing == null) _nextToast();
  }

  void _nextToast() {
    _toastTimer?.cancel();
    if (!mounted) return;
    setState(() => _showing = _toasts.isEmpty ? null : _toasts.removeAt(0));
    if (_showing != null) {
      _toastTimer = Timer(Duration(milliseconds: (3000 * max(widget.pace, 0.3)).round()), _nextToast);
    }
  }

  void _playAgain() {
    setState(() {
      _c.dispose();
      _ticket = _ticket.again();
      _c = _newTable();
    });
  }

  /// A lounge game picked up again (used once, by the first table).
  Map<String, Object?>? _saved;

  /// The boss's table (the boss across from you, three bots) or your table in a
  /// tournament; saved after every hand.
  PokerController _loungeTable(LoungeGame lounge) {
    final saved = _saved;
    _saved = null;
    final rng = widget.seed == null ? null : Random(widget.seed);
    final PokerController c;
    if (lounge.finale) {
      final record = _account.rivalRecord(FinalTable.record);
      c = _c = PokerController(
        bots: widget.bots,
        difficulty: widget.difficulty,
        pace: widget.pace,
        rng: rng,
        you: _account.persona,
        finale: true,
        finaleRecord: (theirs: record.losses, yours: record.wins),
        memoryOf: _account.memoryOf,
        saved: saved,
        variant: lounge.variant,
      );
    } else if (lounge.boss case final b?) {
      final record = _account.rivalRecord(b.name);
      _rivalDone = false;
      c = _c = PokerController(
        bots: widget.bots,
        difficulty: widget.difficulty,
        pace: widget.pace,
        rng: rng,
        you: _account.persona,
        rival: b.rival,
        rivalRecord: (theirs: record.losses, yours: record.wins),
        boss: b,
        rivalMemory: _account.memoryOf(b.name),
        saved: saved,
        variant: lounge.variant,
      );
    } else {
      final r = rng ?? Random();
      final t = saved != null
          ? Tournament.fromJson(saved)
          : Tournament.fresh(
              you: _account.persona.name,
              yourLook: _account.persona.look.name,
              bots: _tournamentBots(r),
              rng: r,
              variant: lounge.variant,
            );
      c = _c = TournamentController.seat(
        t: t,
        tier: lounge.tier!,
        you: _account.persona,
        memoryOf: _account.memoryOf,
        pace: widget.pace,
        rng: r,
      );
    }
    _takeNotes(c, saved == null ? null : _account.loungeGame(lounge.saveKey)?['id']);
    void save() {
      _account
        ..noteTable(_noteId!, c.notes())
        ..saveLoungeGame(lounge.saveKey, {...lounge.save(c.snapshot(), _ticket.stake), 'id': _noteId});
    }

    c
      ..afterHand = save
      ..addListener(_settle);
    // A new tournament: the seat draw first, then shuffle up and deal.
    _draw = c is TournamentController && saved == null ? c : null;
    // (Starting saves it, before the first hand.)
    _draw == null ? c.start() : save();
    return c;
  }

  /// The seat draw showing (the tournament starts once it's done).
  TournamentController? _draw;

  void _drawn() {
    final c = _draw;
    if (c == null || !mounted) return;
    setState(() => _draw = null);
    if (identical(c, _c)) c.start();
  }

  /// The tournament's 17 bots: the three rivals and fourteen others, each
  /// with a way of playing.
  static List<({String name, String look, String style})> _tournamentBots(Random rng) {
    final rivals = [for (final r in Rival.all) (name: r.name, look: r.look.name, style: r.style.name)];
    final others = Persona.bots(
      tournamentPlayers - 1,
      rng,
    ).where((p) => !rivals.any((r) => r.name == p.name));
    final styles = [...BotStyle.values]..shuffle(rng);
    return [
      ...rivals,
      for (final (k, p) in others.take(tournamentPlayers - 1 - rivals.length).indexed)
        (name: p.name, look: p.look.name, style: styles[k % styles.length].name),
    ];
  }

  /// The lounge game's done with: nothing to come back to.
  void _dropLounge() => _account
    ..noteTable(_noteId!, null)
    ..saveLoungeGame(widget.lounge!.saveKey, null);

  /// A lounge game's over: the prize, the ladder or the tournament record,
  /// achievements, and what the boss (or rivals) remember of you.
  void _settleLounge() {
    if (_c.phase != TablePhase.finished || _ticket.settled) return;
    final lounge = widget.lounge!;
    _dropLounge();
    if (lounge.finale) {
      // Last one standing, or nothing. Every boss saw how you played.
      final won = _c.wonFinale;
      _ticket.settlePrize(won ? FinalTable.prize : 0);
      _account.rivalResult(FinalTable.record, won: won);
      for (final b in Boss.ladder) {
        _account.remember(b.name, _c.reads.players[0]);
      }
      if (won) _c.found.add(Achievement.finalTable);
      return;
    }
    if (lounge.boss case final b?) {
      final won = _c.beatRival;
      _ticket.settlePrize(won ? b.prize + (_c.yourPlace == 1 ? b.tableBonus : 0) : 0);
      if (won) {
        _account.bossBeaten(b.rung);
        _c.found.add(b.achievement);
        if (_account.bossesBeaten >= Boss.ladder.length) _c.found.add(Achievement.ladder);
      }
      return;
    }
    final c = _c as TournamentController;
    final tier = lounge.tier!;
    final place = c.yourPlace ?? c.tournament.left + 1;
    _ticket.settlePrize(c.tournament.prizeFor(tier.pool, place));
    _account.tourneyResult(tier.name, place);
    for (final r in c.rivalsMet) {
      _account.remember(r.name, r.reads);
    }
    if (place <= c.tournament.shares.length) _c.found.add(Achievement.tourneyCash);
    if (place == 1) _c.found.add(Achievement.tourneyWin);
    if (place == 1 && tier == TournamentTier.main) _c.found.add(Achievement.mainEvent);
  }

  /// Play again: the same boss, or another tournament of the same kind
  /// (not the Daily Freeroll: once a day).
  VoidCallback? get _again {
    final lounge = widget.lounge;
    if (lounge == null) return _playAgain;
    if (lounge.tier == TournamentTier.freeroll) return null;
    return () {
      setState(() {
        _c.dispose();
        _ticket = _ticket.again();
        _c = _newTable();
      });
    };
  }

  @override
  void dispose() {
    widget.party?.removeListener(_follow);
    widget.party?.hidden(this);
    _toastTimer?.cancel();
    _c.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    final party = widget.party;
    if (party != null) {
      // Still in: what happens depends on who's left (see leaveNote). The
      // stake goes, and comes back if you rejoin.
      if (party.inGame && _c.phase != TablePhase.finished) {
        if (!await confirmLeave(context, _ticket, online: leaveNote(party))) return;
        await party.forfeit(stake: _ticket.stake);
      }
      if (mounted) await toParty(context);
      return;
    }
    // (A boss table or tournament saves itself between hands.)
    final lounge = widget.lounge;
    final canKeep = lounge != null && AccountScope.read(context).loungeGame(lounge.saveKey) != null;
    if (_c.phase == TablePhase.finished || await confirmLeave(context, _ticket, canKeep: canKeep)) {
      // Ending a lounge game for good: you're out.
      if (lounge != null && _c.phase != TablePhase.finished && !_ticket.kept) _dropLounge();
      if (mounted) Navigator.of(context).pop();
    }
  }

  /// Someone's first Hold'em ever: what the moment asks of them.
  List<FirstTip> _tips() {
    final h = _c.hand, me = _c.handPlayer(0);
    final yours = _c.yourTurn && h != null && me != null;
    final toCall = yours ? h.currentBet - me.bet : 0;
    // Past the first round (five-card draw: after the swap).
    final later = yours && h.street != Street.preflop && !h.drawing;
    return [
      FirstTip(
        'cards',
        _c.isDraw
            ? 'Five cards, yours alone. The best hand wins: a pair is a fair start.'
            : 'Your two cards and the five on the table: the best five win.',
        when: yours && h.board.isEmpty && !h.drawing,
      ),
      if (_c.isDraw)
        FirstTip(
          'swap',
          'Tap the cards you don\'t want, then Swap: once a hand. With a pair, swap the other three.',
          when: yours && h.drawing,
        ),
      FirstTip(
        'check',
        'Nobody has bet: Check is free. A bet asks everyone to pay to stay.',
        when: yours && later && toCall == 0,
      ),
      FirstTip(
        'fold',
        'Weak cards? Fold, and lose nothing more. Call pays to stay in.',
        when: yours && later && toCall > 0,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final party = widget.party;
    if (party == null) return _screen(context);
    // Online and still playing this match: the screen stays on.
    return ListenableBuilder(
      listenable: party,
      builder: (context, child) =>
          KeepAwake(on: party.inGame && party.match?['id'] == _matchId, child: child!),
      child: _screen(context),
    );
  }

  Widget _screen(BuildContext context) {
    return PokerRoomFor(
      _c.variant,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leave();
        },
        child: Scaffold(
          backgroundColor: PokerRoom.paper,
          body: Zoom.game(
            child: SafeArea(
              child: ListenableBuilder(
                listenable: _c,
                builder: (context, _) => Stack(
                  children: [
                    GameLayout(
                      top: _Hud(c: _c, ticket: _ticket, onLeave: _leave),
                      commentary: FirstTips(
                        game: _c.isDraw ? 'draw poker' : 'holdem',
                        on: !_c.spectating,
                        least: 48,
                        tips: _tips(),
                        child: TableInfo(c: _c),
                      ),
                      table: widget.lounge?.finale ?? false
                          // The Final Table: its own dark felt, gold-trimmed cards.
                          ? GoldCards(
                              child: TableView(c: _c, felt: Felt.finale),
                            )
                          : TableView(c: _c, felt: _c.isDraw ? Felt.draw : Felt.green),
                      controls: ActionBar(c: _c),
                      // A tournament on its side: the news desk.
                      panelExtra: _c is TourneyView ? TourneyNews(feed: (_c as TourneyView).feed) : null,
                    ),
                    if (widget.party case final party?) ReconnectingBar(on: party.trouble),
                    // Back from away: the hands folded for you meanwhile.
                    if (_c case final OnlinePokerController online)
                      AwayNote(
                        listenable: online,
                        count: () => online.autoFolds,
                        checks: () => online.autoChecks,
                        overTable: true,
                      ),
                    // Your seat was left (on another of your devices, say).
                    if (_youLeft)
                      Positioned.fill(
                        child: LeftCard(party: widget.party!, onLeave: () => toParty(context)),
                      )
                    // Someone left: the host decides (bot or end).
                    else if (widget.party?.paused != null && _endedEarly == null)
                      Positioned.fill(child: PausedCard(party: widget.party!)),
                    if (_endedEarly != null && _c.phase != TablePhase.finished)
                      Positioned.fill(child: _endedCard()),
                    if (_c case final TournamentController t when t.finalHand == t.handNumber)
                      Positioned.fill(
                        child: FinalTableBanner(
                          key: ValueKey('final ${t.handNumber}'),
                          feed: t.feed,
                          pace: widget.pace,
                        ),
                      ),
                    if (_draw case final d?)
                      Positioned.fill(
                        child: SeatDraw(feed: d.feed, pace: widget.pace, onDone: _drawn),
                      ),
                    if (_c.phase == TablePhase.finished)
                      Positioned.fill(
                        child: _GameOver(
                          c: _c,
                          ticket: _ticket,
                          onAgain: widget.party == null ? _again : _rematch(),
                          againLabel: _againLabel(),
                          leaveLabel: widget.lounge != null
                              ? 'Lounge'
                              : widget.party == null
                              ? 'Games'
                              : 'Back to party',
                          onLeave: widget.party == null ? () => Navigator.of(context).pop() : _leave,
                        ),
                      ),
                    if (_showing case final t?)
                      Positioned(
                        top: 8,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: Pop(
                              key: ValueKey(t),
                              child: Container(
                                key: const Key('toast'),
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                decoration: Toon.box(Toon.yellow, radius: 14, shadow: 3),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      t.title,
                                      style: Toon.text(13, weight: FontWeight.w800, color: Toon.inkLight),
                                    ),
                                    Text(
                                      t.text,
                                      style: Toon.text(17, weight: FontWeight.w700, color: Toon.inkLight),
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
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension on _PokerScreenState {
  /// The game stopped early: why, and what happened to the stake.
  Widget _endedCard() {
    final party = widget.party!;
    final r = (party.match!['result'] as Map?) ?? const {};
    final left = ((r['left'] as List?) ?? const []).cast<int>();
    final names = [for (final s in left) party.nameAt(s)];
    final who = names.isEmpty ? 'The host' : names.join(' and ');
    final won = r['winner'] == party.seat;
    final why = _endedEarly;
    return GameOverCard(
      face: _account.persona,
      title: why == 'ended' ? 'Game ended' : (won ? 'You win!' : 'Game over'),
      subtitle: why == 'ended'
          ? '${names.isEmpty ? 'The host ended it.' : '$who left.'}'
                '${_ticket.stake > 0 ? ' Your stake is back.' : ''}'
          : won
          ? '$who left the game.'
          : why == 'forfeit'
          ? 'You left the game.'
          : 'You ran out of time.',
      ticket: _ticket,
      won: won,
      onAgain: _rematch(),
      againLabel: _againLabel(),
      leaveLabel: 'Back to party',
      onLeave: _leave,
    );
  }

  /// Online: Rematch once the whole table is done (everyone asks); a game
  /// stopped early asks the host ([PartyService.rematchButton]).
  VoidCallback? _rematch() {
    final party = widget.party!;
    return party
        .rematchButton(
          party.match,
          onError: (e) {
            if (!mounted) return;
            toonSnack(context, e);
          },
        )
        .press;
  }

  String _againLabel() {
    final party = widget.party;
    if (widget.lounge?.tier == TournamentTier.freeroll) return 'Tomorrow';
    if (widget.lounge?.boss != null || (widget.lounge?.finale ?? false)) return 'Rematch';
    if (party == null) return 'Play again';
    return party.rematchButton(party.match).label;
  }
}

class _Hud extends StatelessWidget {
  const _Hud({required this.c, required this.ticket, required this.onLeave});

  final PokerController c;
  final StakeTicket ticket;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final (sb, bb) = c.game.blinds;
    final left = c.game.handsToNextLevel;
    // In the landscape side panel, or on a small phone, the hand number
    // joins the subtitle.
    final narrow = SidePanel.of(context) || MediaQuery.sizeOf(context).width < 400;
    final hand = c.handNumber + (c.phase == TablePhase.shuffle ? 1 : 0);
    final side = SidePanel.of(context);
    final Widget words = switch (c) {
      // A tournament: who's left and the blinds clock, ticking.
      final TourneyView v => ListenableBuilder(
        listenable: v.feed,
        builder: (context, _) {
          return Text(
            // (Under the row on its side there's room for it all on one line.)
            clockLine(v.feed.t, v.feed.now, side: false),
            key: const Key('tourney clock'),
            maxLines: side ? 1 : 2,
            overflow: side ? null : TextOverflow.ellipsis,
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          );
        },
      ),
      _ => Text(
        '${narrow ? 'Hand $hand · ' : ''}'
        'Blinds ${chips(sb)} / ${chips(bb)}'
        '${left == null ? '' : ' · up in $left hand${left == 1 ? '' : 's'}'}',
        maxLines: side ? 1 : 2,
        overflow: side ? null : TextOverflow.ellipsis,
        style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
      ),
    };
    // The stake badge wraps under the name when space is tight (on its
    // side), rather than squeezing it.
    final name = Wrap(
      spacing: 6,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // Smaller rather than cut short, beside the music and Help.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(c.title, maxLines: 1, style: Toon.text(18, weight: FontWeight.w700)),
        ),
        // One line, smaller if need be (on a small phone on its side it
        // wrapped inside itself and pushed the panel past the screen).
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: StakeBadge(ticket)),
      ],
    );
    final row = Row(
      children: [
        ToonButton(
          color: Toon.card,
          padding: const EdgeInsets.all(8),
          tooltip: 'Leave table',
          onPressed: onLeave,
          child: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: 10),
        Expanded(
          // In the side panel the words go under the row, the panel's
          // whole width (as in every game's top bar): beside the buttons
          // they were cut short on a small phone.
          child: side ? name : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, words]),
        ),
        if (!narrow) ...[
          ToonBox(
            color: Toon.card,
            shadow: 3,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            // While you shuffle, the coming hand's number (online, your
            // turn's clock runs over the buttons).
            child: Text('Hand $hand', style: Toon.text(14)),
          ),
        ],
        const SizedBox(width: 8),
        // Music by Help, as in every game (on its side too).
        const SoundButton(),
        const SizedBox(width: 6),
        GuideButton(
          title: c.finale ? FinalTable.name : c.variant.label,
          stages: c.finale ? finaleGuide(draw: c.isDraw) : (c.isDraw ? drawGuide : pokerGuide),
          current: () => pokerStage(c),
        ),
      ],
    );
    return Padding(
      // On its side the panel's height is tight.
      padding: side ? const EdgeInsets.fromLTRB(12, 4, 12, 2) : const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: side
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row,
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
                  // One line, smaller if it must be: the panel's height is tight.
                  child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: words),
                ),
              ],
            )
          : row,
    );
  }
}

class _GameOver extends StatelessWidget {
  const _GameOver({
    required this.c,
    required this.ticket,
    required this.onAgain,
    required this.onLeave,
    this.againLabel = 'Play again',
    this.leaveLabel = 'Games',
  });

  final PokerController c;
  final StakeTicket ticket;
  final VoidCallback? onAgain;
  final VoidCallback onLeave;
  final String againLabel;
  final String leaveLabel;

  @override
  Widget build(BuildContext context) {
    final place = c.yourPlace ?? 1;
    final won = place == 1;
    final players = c.fieldSize;
    final boss = c.boss;
    final tour = c is TournamentController ? c as TournamentController : null;
    final title = c.finale
        ? (won ? 'You beat them all!' : 'The bosses win')
        : boss != null
        ? (c.beatRival ? 'You beat ${boss.name}!' : '${boss.name} wins')
        : tour != null && won
        ? 'Champion!'
        : won
        ? 'You won!'
        : 'Out in ${_ordinal(place)}';
    final subtitle = c.finale
        ? (won
              ? 'Last one standing at ${FinalTable.name}. Nobody has ever done that.'
              : 'You went out ${_ordinal(place)} of $players. They\'ll be waiting for you.')
        : boss != null
        ? 'You finished ${_ordinal(place)} of $players.'
              '${c.beatRival && boss.last ? ' The whole ladder is yours!' : ''}'
        : tour != null
        ? (won
              ? 'You beat all $players players.'
              : place <= tour.tournament.shares.length
              ? 'In the money: ${_ordinal(place)} of $players.'
              : 'Of $players players. The top ${tour.tournament.shares.length} are paid.')
        : won
        ? 'You took every chip at a table of $players.'
        : 'Of $players players.';
    // The boss has the last word (at the Final Table: the winner, or
    // Madame Nine if it's you).
    final hands = c.game.handsPlayed;
    final (int, String)? last = c.finale
        ? (won
              ? (FinalTable.madame, 'The student surpasses all of us. Remarkable.')
              : () {
                  // The winner, or (they play on without you) the chip leader.
                  final left = c.game.players.where((p) => p.seat != 0 && (p.place ?? 1) == 1);
                  final top = left.isEmpty ? null : left.reduce((a, b) => b.stack > a.stack ? b : a);
                  final seat = top?.seat ?? FinalTable.madame;
                  return (seat, FinalTable.gotYou[seat]!);
                }())
        : boss == null
        ? null
        : (
            c.rivalSeat,
            c.beatRival
                ? boss.rival.lostToYou[hands % boss.rival.lostToYou.length]
                : boss.rival.beatYou[hands % boss.rival.beatYou.length],
          );
    return ColoredBox(
      color: Toon.ink.withValues(alpha: 0.5),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // The champion's moment.
          if (tour != null && won) const IgnorePointer(child: RepaintBoundary(child: SuitConfetti())),
          _card(context, title: title, subtitle: subtitle, tour: tour, won: won, last: last),
        ],
      ),
    );
  }

  Widget _card(
    BuildContext context, {
    required String title,
    required String subtitle,
    required TournamentController? tour,
    required bool won,
    required (int, String)? last,
  }) {
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.7, end: 1),
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutBack,
        builder: (context, s, child) => Transform.scale(scale: s, child: child),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: ToonBox(
              color: Toon.paper,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Face(c.personas[0], size: 72),
                  const SizedBox(height: 10),
                  Text(
                    title,
                    key: const Key('over title'),
                    textAlign: TextAlign.center,
                    style: Toon.text(30, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: Toon.text(16, weight: FontWeight.w500),
                  ),
                  Text(
                    '${c.game.handsPlayed} hand${c.game.handsPlayed == 1 ? '' : 's'}',
                    style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                  ),
                  if (last case (final seat, final words)) ...[
                    const SizedBox(height: 8),
                    Row(
                      key: const Key('last word'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Face(c.personas[seat], size: 44),
                        const SizedBox(width: 8),
                        // (Not a popping SpeechBubble: the card itself pops.)
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: Toon.box(Toon.cardFace, radius: 12, shadow: 2),
                            child: Text(
                              words,
                              textAlign: TextAlign.center,
                              style: Toon.text(14, color: Toon.on(Toon.cardFace)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  GameSummary(
                    c: c,
                    footer: c is OnlinePokerController
                        ? _Lineup(c: c as OnlinePokerController)
                        : tour != null
                        ? _Podium(c: tour)
                        : null,
                  ),
                  const SizedBox(height: 10),
                  StakeResult(ticket),
                  // Out with others still playing: watch the rest, as on TV.
                  if (tour != null && !won)
                    ListenableBuilder(
                      listenable: tour.feed,
                      builder: (context, _) => tour.tournament.over
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: SizedBox(
                                width: double.infinity,
                                child: ToonButton(
                                  key: const Key('watch rest'),
                                  color: Toon.red,
                                  onPressed: () => openTourneyBoard(context, tour.feed, pace: tour.pace),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.live_tv_rounded, color: Colors.white),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Watch the rest',
                                        style: Toon.text(17, weight: FontWeight.w700, color: Colors.white),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: ToonButton(
                          key: const Key('over leave'),
                          color: Toon.card,
                          onPressed: onLeave,
                          child: FittedBox(child: Text(leaveLabel, maxLines: 1)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ToonButton(
                          key: const Key('again'),
                          color: Toon.green,
                          onPressed: onAgain,
                          child: FittedBox(child: Text(againLabel, maxLines: 1)),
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
    );
  }
}

String _ordinal(int n) => switch (n % 100) {
  11 || 12 || 13 => '${n}th',
  _ => switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  },
};

/// Online: a note under the finishing order.
class _Lineup extends StatelessWidget {
  const _Lineup({required this.c});

  final OnlinePokerController c;

  @override
  Widget build(BuildContext context) {
    final note = c.matchOver && c.simulated
        ? 'No people left at the table, so the bots were placed by their chances (bigger stacks, better odds).'
        : !c.matchOver
        ? 'The others are still playing…'
        : null;
    if (note == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        note,
        textAlign: TextAlign.center,
        style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
      ),
    );
  }
}

/// A tournament's prize places (and yours, if you were out before), as
/// they're decided.
class _Podium extends StatelessWidget {
  const _Podium({required this.c});

  final TournamentController c;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeRead(context) ?? Account();
    return ListenableBuilder(
      listenable: c.feed,
      builder: (context, _) {
        final t = c.tournament;
        final order = t.standings;
        final me = order.indexWhere((e) => e.you);
        final paid = t.shares.length;
        return Container(
          key: const Key('podium'),
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(8),
          decoration: Toon.box(Toon.card, radius: 12, shadow: 2),
          child: Column(
            children: [
              Text(
                t.over ? 'Prize places' : 'Still playing: ${t.left} left',
                style: Toon.text(14, weight: FontWeight.w700),
              ),
              for (var k = 0; k < paid && k < order.length; k++)
                Text(
                  '${_ordinal(k + 1)}  ${order[k].you ? 'You' : order[k].name}'
                  '${t.over && c.tier.pool > 0 ? '  ${account.money(t.prizeFor(c.tier.pool, k + 1))}' : ''}',
                  style: Toon.text(13, weight: order[k].you ? FontWeight.w800 : FontWeight.w500),
                ),
              if (me >= paid) Text('${_ordinal(me + 1)}  You', style: Toon.text(13)),
            ],
          ),
        );
      },
    );
  }
}
