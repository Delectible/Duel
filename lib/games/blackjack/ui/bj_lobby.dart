import 'dart:async';
import 'dart:math';

import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/cards.dart';
import 'package:flutter/material.dart';
import '../../../core/table/entrance.dart';
import '../../tile_art.dart';

import '../../../core/account/account.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/help/home_guide.dart';
import '../../../core/online/bj_service.dart';
import '../../../core/online/doing.dart';
import '../../../core/online/features.dart';
import '../../../core/online/party.dart';
import '../../../core/online/where_switch.dart';
import '../../../core/recap/recap.dart';
import '../../../core/recap/recap_view.dart';
import '../../../core/session/away.dart';
import '../../../core/session/play_setup.dart';
import '../../../core/session/seats.dart';
import '../../../core/sound/sound.dart';
import '../../../core/table/felts.dart';
import '../../../core/cards/card_view.dart' show suitPath;
import '../../../core/theme/sheet.dart';
import '../../../core/theme/toon.dart';
import '../../../features/home/connection_bar.dart';
import '../../../features/party/party_call.dart';
import '../../poker/lounge/lounge_kit.dart';
import '../at_home.dart';
import '../bj_notes.dart';
import 'bj_screen.dart';
import 'bj_tables.dart';
import '../../../core/web/desktop.dart';

/// The casino floor's own colours (like the Poker Lounge has its own).
abstract final class Casino {
  static const floor = Color(0xFF0E2F24);
  static const panel = Color(0xFF16473A);
  static const night = Color(0xFF0A2219);
  static const gold = Color(0xFFF2C14E);
  static const cream = Color(0xFFFFF4DC);
  static const dim = Color(0xFF9DBFAF);
  static const lamp = Color(0xFFFFE8A3);
  static const ruby = Color(0xFFE0525E);

  /// The high table's chip (its felt is too dark to tell from the floor).
  static const blackChip = Color(0xFF2E2A27);

  /// The floor as a room: the Lounge's layout and pieces in casino green.
  static const skin = LoungeSkin(
    bg: floor,
    glow: Color(0xFF1F5E48),
    night: night,
    panel: panel,
    gold: gold,
    lamp: lamp,
    cream: cream,
    dim: dim,
    ruby: ruby,
  );
}

/// The home table's colours: an oak kitchen table, green baize, a checked
/// cloth. Clearly not the casino.
abstract final class Kitchen {
  static const oak = Color(0xFFC08A52);
  static const oakDark = Color(0xFF8A5A2E);
  static const baize = Color(0xFF3C8A47);
  static const cream = Color(0xFFFFF4DC);
  static const check = Color(0xFFD9534F);
}

/// Blackjack Tables: the casino floor, laid out like the Poker Lounge (the
/// party bar, the tables, a corner of things to read; your record,
/// trophies and achievements) in its own casino colours. Every table's open
/// with its limits and who's sitting there (Online: shared with everyone,
/// Local: bots here), and the home table: play chips at the kitchen table,
/// with bots or your party. Bets at the casino come straight off your
/// balance.
class BjLobby extends StatefulWidget {
  const BjLobby({super.key, this.pace = 1, this.seed, this.now, this.resume, this.sitAtHome = false});

  /// Straight to the home table with the usual setup (a new player's first
  /// game): play chips, nothing to choose.
  final bool sitAtHome;

  /// The local table you were at when the app closed (its save): sits you
  /// back down at it.
  final Map<String, Object?>? resume;

  final double pace;
  final int? seed;

  /// The clock (tests).
  final int Function()? now;

  @override
  State<BjLobby> createState() => _BjLobbyState();
}

class _BjLobbyState extends State<BjLobby> {
  late List<List<BjSitter?>> _tables = LocalBjTables.at(_now());

  /// The home table's crowd here (bots), like the casino tables'.
  late List<BjSitter?> _homeCrowd = LocalBjTables.homeAt(_now());

  /// The shared tables (online), when the referee can be reached.
  BjService? _service;
  late bool _online = _service != null;
  Map<String, Doc>? _docs;
  String? _mine;

  /// Your party's home table (null: not set up), and whether the referee
  /// has home tables at all.
  Doc? _home;
  var _homes = false;

  /// The shared tables are open (a moderators' switch). Closed: the
  /// tables here are this device's, and only a party's home table is online.
  late var _shared = Features.of(_service?.party)?.sharedTables != false;

  /// The casino's tables come from the referee (not this device).
  bool get _casino => _online && _shared;

  /// You're seated at a cash table (one seat at a time).
  Doc? _elsewhere;
  String? _problem;
  Timer? _refresh;

  /// The first look is taking a while: the referee is waking up.
  var _waking = false;
  var _looked = false;
  Timer? _wakeNote;

  /// The last home table set up here (this run of the app).
  static HomeSetup? _lastHome;

  int _now() => widget.now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    final party = PlaySetupScope.read(context)?.party;
    if (party != null) _service = BjService(party);
    super.initState();
    if (_online) unawaited(_load());
    if (widget.sitAtHome) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_sitHome(HomeSetup.usual, _homeCrowd));
      });
    }
    final back = widget.resume;
    final table = BjTable.byId('${back?['table']}');
    final home = HomeSetup.fromJson(back?['home']);
    if (back != null && (table != null || home != null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final crowd = BjSitter.crowdFromJson(back['seated']);
        unawaited(
          home != null
              ? _sitHome(home, crowd, chips: back['chips'] is int ? back['chips']! as int : null)
              : _sit(table!, crowd),
        );
      });
    }
    // Only while you're looking: not from the background, nor from under
    // a table (coming back from one loads afresh).
    _refresh = awakeTimer(const Duration(seconds: 15), (_) {
      if (_online && mounted && (ModalRoute.isCurrentOf(context) ?? true)) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _wakeNote?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final service = _service;
    if (service == null) return;
    // The first look waits longer: signing in, or the referee waking up
    // ("Waking the tables…" after a moment).
    final first = !_looked;
    _looked = true;
    if (first) {
      _wakeNote = Timer(PartyService.wakeSaid, () {
        if (mounted && _docs == null) setState(() => _waking = true);
      });
    }
    try {
      final r = await service.lobby(limit: Duration(seconds: first ? 25 : 8));
      _wakeNote?.cancel();
      if (!mounted) return;
      setState(() {
        _docs = {for (final d in r.tables) d['table']! as String: d};
        _mine = r.mine;
        _elsewhere = r.elsewhere;
        _home = r.home;
        _homes = r.homes;
        _shared = r.shared || (r.mine != null && homeTableParty(r.mine!) == null);
        _problem = null;
        _waking = false;
      });
    } on Object {
      _wakeNote?.cancel();
      _looked = false;
      _waking = false;
      if (mounted) {
        setState(() => _problem = "Can't reach the online tables right now. Try Local, or wait a moment.");
      }
    }
  }

  void _switch(bool online) {
    setState(() => _online = online);
    if (online) unawaited(_load());
  }

  /// Sits at a shared table (or back at yours) and opens it. [setup]: a
  /// party's home table that's empty is set up this way.
  Future<void> _sitOnline(String id, {HomeSetup? setup}) async {
    final service = _service!;
    Sound.play(Sfx.tap, gain: 0.6);
    // One seat at a time: a party game, another table (Blackjack or cash)
    // is left first, after asking. A casino table is without your party:
    // it leaves the party first (after asking); your party's home table
    // only leaves its game.
    if (_mine != id) {
      final here = 'at ${_tableName(id)}';
      final party = _service?.party.partyId;
      final ours = party != null && id == homeTableId(party);
      if (!await (ours ? takeSeat(context, here) : playWithoutParty(context)) || !mounted) return;
      final other = _mine != null
          ? <String, Object?>{'kind': 'bj', 'id': _mine, 'name': _tableName(_mine!)}
          : _elsewhere;
      if (!await leaveOtherTable(context, service.party, other, here) || !mounted) return;
      setState(() {
        _mine = null;
        _elsewhere = null;
      });
    }
    try {
      // Your other device follows the referee: it isn't to open this one too.
      Seats.opening = 'bj:$id';
      final doc = _mine == id && _docs?[id] != null ? _docs![id]! : await service.sit(id, home: setup);
      if (!mounted) {
        Seats.opening = null;
        return;
      }
      final table = BjTable.ofDoc(doc) ?? bjTables.first;
      final recap = await Navigator.of(context).push(
        TableRoute<GameRecap?>(
          game: 'blackjack',
          color: Toon.green,
          art: (_) => const BlackjackArt(),
          builder: (_) => DoingMark(
            doing: DoingNow('bj', game: 'blackjack', id: id),
            child: BjScreen.online(service: service, doc: doc, pace: widget.pace),
          ),
        ),
      );
      if (recap != null && mounted) unawaited(showBjSession(context, recap, table));
    } on OnlineError catch (e) {
      Seats.opening = null;
      if (mounted) {
        toonSnack(context, e.message);
      }
    } on Object {
      Seats.opening = null;
      if (mounted) setState(() => _problem = "Lost the connection. Try again, or play Local.");
    }
    if (mounted) unawaited(_load());
  }

  /// Who sits at a shared table, for its card.
  static List<BjSitter?> _sitters(Doc doc) => [
    for (final s in (doc['seats']! as List).cast<Map<Object?, Object?>?>())
      if (s == null)
        null
      else if (s['bot'] == true)
        BjSitter(Persona.bot(s['name']! as String, Look.values.asNameMap()[s['look']] ?? Look.cap))
      else
        BjSitter(
          Persona(
            name: s['name'] as String? ?? 'Player',
            look: Look.headband,
            avatar: s['avatar'] is Map
                ? Avatar.fromJson((s['avatar']! as Map).cast<String, dynamic>())
                : Avatar.forName(s['name'] as String? ?? 'Player'),
          ),
          bot: false,
        ),
  ];

  void _noOnline() => toonSnack(context, "Online isn't available right now: playing Local.");

  static String _tableName(String id) {
    if (isHomeTable(id)) return 'the home Blackjack table';
    for (final t in bjTables) {
      if (t.id == id) return 'the Blackjack ${t.name.toLowerCase()}';
    }
    return 'your Blackjack table';
  }

  Future<void> _sit(BjTable t, List<BjSitter?> seated) async {
    Sound.play(Sfx.tap, gain: 0.6);
    // A local table is a game without your party: it leaves the party
    // first (after asking).
    if (!await playWithoutParty(context) || !mounted) return;
    final recap = await Navigator.of(context).push(
      TableRoute<GameRecap?>(
        game: 'blackjack',
        color: Toon.green,
        art: (_) => const BlackjackArt(),
        builder: (_) => DoingMark(
          doing: DoingNow('bj', game: 'blackjack', id: t.id),
          child: BjScreen(table: t, seated: seated, pace: widget.pace, seed: widget.seed),
        ),
      ),
    );
    // Back on the floor: the crowd may have moved on.
    if (mounted) setState(() => _tables = LocalBjTables.at(_now()));
    if (recap != null && mounted) unawaited(showBjSession(context, recap, t));
  }

  /// The home table here, against bots: play chips ([chips]: coming back
  /// with what you had).
  Future<void> _sitHome(HomeSetup setup, List<BjSitter?> seated, {int? chips}) async {
    Sound.play(Sfx.tap, gain: 0.6);
    if (!await playWithoutParty(context) || !mounted) return;
    _lastHome = setup;
    final recap = await Navigator.of(context).push(
      TableRoute<GameRecap?>(
        game: 'blackjack',
        color: Toon.green,
        art: (_) => const BlackjackArt(),
        builder: (_) => DoingMark(
          doing: const DoingNow('bj', game: 'blackjack', id: 'home'),
          child: BjScreen.home(
            home: setup,
            chips: chips,
            seated: seated,
            pace: widget.pace,
            seed: widget.seed,
          ),
        ),
      ),
    );
    if (mounted) setState(() => _homeCrowd = LocalBjTables.homeAt(_now()));
    if (recap != null && mounted) unawaited(showBjSession(context, recap, setup.table()));
  }

  /// The home table: set it up (stack, limits, house rules) and sit, or
  /// join your party's as it is.
  Future<void> _openHome(Account account) async {
    final party = _service?.party.partyId;
    final shared = _online && _homes && party != null;
    if (!shared) {
      final setup = await showHomeSetup(context, account, last: _lastHome);
      if (setup != null && mounted) await _sitHome(setup, _homeCrowd);
      return;
    }
    final id = homeTableId(party);
    final doc = _home;
    final people = doc == null ? const <BjSitter>[] : _sitters(doc).nonNulls.toList();
    if (_mine == id || people.isNotEmpty) return _sitOnline(id);
    final setup = await showHomeSetup(
      context,
      account,
      last: _lastHome ?? HomeSetup.fromJson(doc?['home']),
      party: true,
    );
    if (setup == null || !mounted) return;
    _lastHome = setup;
    await _sitOnline(id, setup: setup);
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final party = _service?.party.partyId;
    final left = <Widget>[
      LoungeHeader(
        title: 'Blackjack Tables',
        subtitle: 'Sit anywhere, leave whenever',
        balance: account.money(account.balance),
        skin: Casino.skin,
        backKey: const Key('lobby back'),
        balanceKey: const Key('lobby balance'),
        trailing: _shared
            ? WhereSwitch(online: _online, onChanged: _service == null ? (_) => _noOnline() : _switch)
            : null,
      ),
      const SizedBox(height: 12),
      // Who you're playing with, as on home (it keeps its own colours).
      if (PlaySetupScope.read(context) != null) ...[const ConnectionBar(), const SizedBox(height: 18)],
      const LoungeHeading('Tables', skin: Casino.skin),
      if (!_casino)
        _HouseRules(account: account)
      else
        Text(
          'Shared tables: everyone at a table plays its own house rules, and bets come straight off your '
          'balance.',
          style: Toon.text(14, weight: FontWeight.w500, color: Casino.dim),
        ),
      const SizedBox(height: 12),
      if (_casino && _problem != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            _problem!,
            key: const Key('online problem'),
            style: Toon.text(14, weight: FontWeight.w600, color: Casino.gold),
          ),
        ),
      if (_casino && _docs == null && _problem == null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: Column(
            children: [
              const ToonSpinner(),
              if (_waking) ...[
                const SizedBox(height: 12),
                Text(
                  'Waking the tables…',
                  key: const Key('waking tables'),
                  style: Toon.text(15, color: Casino.gold),
                ),
              ],
            ],
          ),
        ),
      for (final (i, t) in bjTables.indexed)
        if (!_casino)
          _TableCard(
            table: t,
            level: i,
            seated: _tables[i],
            account: account,
            onSit: () => _sit(t, _tables[i]),
          )
        else if (_docs?[t.id] case final doc?)
          _TableCard(
            table: t,
            level: i,
            seated: _sitters(doc),
            account: account,
            rules: t.onlineRules.summary,
            yours: _mine == t.id,
            onSit: () => _sitOnline(t.id),
          ),
      const SizedBox(height: 6),
      const LoungeHeading('Home table', skin: Casino.skin),
      _HomeCard(
        account: account,
        online: _online && _docs != null,
        homes: _homes,
        party: party != null,
        doc: _online ? _home : null,
        seated: _online && _home != null ? _sitters(_home!) : _homeCrowd,
        yours: party != null && _mine == homeTableId(party),
        onSit: () => _openHome(account),
      ),
      const SizedBox(height: 18),
      const LoungeHeading('Blackjack corner', skin: Casino.skin),
      const _Corner(),
    ];
    final feats = featsFor(bjGameId, 'Blackjack Tables', const BjNotes());
    final earned = feats.where((f) => account.notebook.feats.containsKey(f.id)).length;
    final right = <Widget>[
      const LoungeHeading('Your blackjack', skin: Casino.skin),
      _Record(account: account),
      const SizedBox(height: 18),
      const LoungeHeading('Trophies', skin: Casino.skin),
      _Trophies(account: account),
      const SizedBox(height: 18),
      LoungeHeading('Achievements  $earned / ${feats.length}', skin: Casino.skin),
      for (final f in feats)
        LoungeAchievement(
          key: Key('feat ${f.id}'),
          title: f.title,
          text: '${f.text} ${account.money(f.reward)}.',
          earned: account.notebook.feats.containsKey(f.id),
          skin: Casino.skin,
        ),
    ];
    return LoungePage(
      skin: Casino.skin,
      listKey: const Key('bj lobby'),
      behind: const RepaintBoundary(child: CustomPaint(painter: _Carpet())),
      left: left,
      right: right,
    );
  }
}

/// The casino carpet: a faint diamond lattice with a suit in every few
/// diamonds, under everything.
class _Carpet extends CustomPainter {
  const _Carpet();

  @override
  void paint(Canvas canvas, Size size) {
    const step = 54.0;
    final line = Paint()
      ..color = Casino.gold.withValues(alpha: 0.05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), line);
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), line);
    }
    final suit = Paint()..color = Casino.gold.withValues(alpha: 0.06);
    var i = 0;
    for (var y = step; y < size.height; y += step) {
      for (var x = (y ~/ step).isEven ? step / 2 : step; x < size.width; x += step * 2) {
        if ((i++ % 3) != 0) continue;
        const s = 12.0;
        canvas.drawPath(suitPath(Suit.values[i % 4], s).shift(Offset(x - s / 2, y - s / 2)), suit);
      }
    }
  }

  @override
  bool shouldRepaint(_Carpet old) => false;
}

/// Your blackjack at the casino (the home table's play chips stay out of
/// it), in the Lounge's numbers.
class _Record extends StatelessWidget {
  const _Record({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final st = account.stats('blackjack');
    final rate = st.played == 0 ? '–' : '${(100 * st.won / st.played).round()}%';
    final m = account.money;
    final sessions = account.notebook.record(bjGameId);
    return LoungePanel(
      skin: Casino.skin,
      child: Column(
        key: const Key('bj record'),
        children: [
          Row(
            children: [
              LoungeNumber('${st.played}', 'hands', skin: Casino.skin),
              LoungeNumber(rate, 'won', skin: Casino.skin),
              LoungeNumber(
                st.net == 0 ? '–' : '${st.net > 0 ? '+' : '−'}${chips(st.net.abs())}',
                account.currency == CurrencyChoice.pips ? 'pips won' : 'won',
                color: st.net > 0 ? Toon.green : (st.net < 0 ? Casino.ruby : Casino.cream),
                skin: Casino.skin,
              ),
              LoungeNumber('${account.bjBlackjacks}', 'blackjacks', skin: Casino.skin),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            [
              if (account.bjBest > 0) 'Best round: +${m(account.bjBest)}.',
              if (sessions.played > 0)
                '${sessions.played} ${sessions.played == 1 ? 'sitting' : 'sittings'} written down, '
                    '${sessions.won} left up.'
              else
                'Play five rounds at a table and the sitting is written down.',
            ].join(' '),
            key: const Key('bj record line'),
            textAlign: TextAlign.center,
            style: Toon.text(13, weight: FontWeight.w500, color: Casino.lamp),
          ),
        ],
      ),
    );
  }
}

/// Milestones from every sitting written down: a chip for each, lit once
/// you get there (and how far you are till then).
class _Trophies extends StatelessWidget {
  const _Trophies({required this.account});

  final Account account;

  static const _all = [
    ('blackjacks', 10, 'Ten naturals', Icons.style_rounded),
    ('handsWon', 100, '100 hands won', Icons.thumb_up_alt_rounded),
    ('doubles', 25, '25 doubles', Icons.exposure_plus_2_rounded),
    ('splits', 25, '25 splits', Icons.call_split_rounded),
    ('fiveCard21', 1, 'Five-card 21', Icons.filter_5_rounded),
    ('bookRun', 50, '50 by the book', Icons.menu_book_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final traits = account.notebook.record(bjGameId).traits;
    return LoungePanel(
      skin: Casino.skin,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: Wrap(
        key: const Key('bj trophies'),
        alignment: WrapAlignment.center,
        spacing: 4,
        runSpacing: 10,
        children: [
          for (final (key, goal, label, icon) in _all)
            () {
              final have = traits[key] ?? 0;
              final lit = have >= goal;
              return SizedBox(
                key: Key('bj trophy $key'),
                width: 74,
                child: Column(
                  children: [
                    Opacity(
                      opacity: lit ? 1 : 0.45,
                      child: _CasinoChip(
                        color: lit ? Casino.gold : Casino.panel,
                        size: 44,
                        child: Icon(icon, size: 20, color: lit ? Casino.night : Casino.dim),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      lit ? label : '$label\n${min(have, goal)} / $goal',
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      style: Toon.text(10, weight: FontWeight.w600, color: lit ? Casino.lamp : Casino.dim),
                    ),
                  ],
                ),
              );
            }(),
        ],
      ),
    );
  }
}

/// A casino chip from above: a coloured disc with notches round its rim,
/// ink outlined, something in the middle.
class _CasinoChip extends StatelessWidget {
  const _CasinoChip({required this.color, required this.size, this.child});

  final Color color;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(
      painter: _ChipPainter(color),
      child: Center(child: child),
    ),
  );
}

class _ChipPainter extends CustomPainter {
  _ChipPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.shortestSide / 2 - 1.5;
    canvas.drawCircle(c.translate(0, 2), r, Paint()..color = Colors.black.withValues(alpha: 0.35));
    canvas.drawCircle(c, r, Paint()..color = color);
    final notch = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.22;
    for (var i = 0; i < 6; i++) {
      final a = i * pi / 3;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.86), a - 0.2, 0.4, false, notch);
    }
    canvas.drawCircle(
      c,
      r * 0.62,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = Casino.night
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_ChipPainter old) => old.color != color;
}

/// The home table: an oak kitchen table with green baize, play chips, and
/// who's at it (bots here; online, your party). Sitting asks how to set it
/// up, unless your party's already playing there.
class _HomeCard extends StatelessWidget {
  const _HomeCard({
    required this.account,
    required this.online,
    required this.homes,
    required this.party,
    required this.doc,
    required this.seated,
    required this.yours,
    required this.onSit,
  });

  final Account account;

  /// The Online side, with the tables loaded.
  final bool online;

  /// The referee has home tables.
  final bool homes;

  /// You're in a party.
  final bool party;

  /// Your party's home table, set up (online).
  final Doc? doc;
  final List<BjSitter?> seated;
  final bool yours;
  final VoidCallback onSit;

  @override
  Widget build(BuildContext context) {
    final shared = online && homes && party;
    final setup = shared ? HomeSetup.fromJson(doc?['home']) : null;
    final people = seated.nonNulls.where((s) => !s.bot).toList();
    final busy = shared && people.isNotEmpty;
    final String about, action;
    if (!online) {
      about = 'You, a few bots and a box of play chips. Pick the stack, the limits and your house rules.';
      action = 'Set up';
    } else if (!homes) {
      about = "Online home tables aren't here yet: this one's yours and the bots'.";
      action = 'Set up';
    } else if (!party) {
      about = 'Start a party to share one with friends. Until then: you, the bots and play chips.';
      action = 'Set up';
    } else if (yours) {
      about = "Your party's table. You're sitting here.";
      action = 'Your seat';
    } else if (busy) {
      about =
          "Your party's table: ${people.map((p) => p.persona.name).join(', ')} ${people.length == 1 ? 'is' : 'are'} playing.";
      action = 'Join';
    } else {
      about = "Your party's own table: set it up and the others can join you. No bots.";
      action = 'Set up';
    }
    return GestureDetector(
      key: const Key('home table'),
      onTap: onSit,
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: Kitchen.oak,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Casino.night, width: 2.5),
          boxShadow: const [BoxShadow(color: Casino.night, offset: Offset(0, 4))],
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: Kitchen.baize,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: Kitchen.oakDark, width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const _CasinoChip(
                    color: Kitchen.check,
                    size: 38,
                    child: Icon(Icons.home_rounded, size: 18, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Home table',
                          style: Toon.text(19, weight: FontWeight.w700, color: Kitchen.cream),
                        ),
                        Text(
                          'Play chips · your balance sits this out',
                          key: const Key('home chips note'),
                          style: Toon.text(12, weight: FontWeight.w600, color: Toon.yellow),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    key: const Key('home sit'),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: Toon.box(Toon.yellow, radius: 10, shadow: 2),
                    child: Text(
                      action,
                      style: Toon.text(14, weight: FontWeight.w700, color: Toon.inkLight),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 92,
                child: _MiniTable(cloth: _kitchenCloth, seated: seated),
              ),
              const SizedBox(height: 6),
              Text(
                about,
                key: const Key('home about'),
                style: Toon.text(13, weight: FontWeight.w600, color: Kitchen.cream),
              ),
              if (setup != null) ...[
                const SizedBox(height: 2),
                Text(
                  'Stacks of ${chips(setup.stack)} · bets ${chips(setup.min)}–${chips(setup.max)} · '
                  '${setup.rules.summary}',
                  key: const Key('home setup line'),
                  style: Toon.text(12, weight: FontWeight.w500, color: Kitchen.cream.withValues(alpha: 0.8)),
                ),
              ],
            ],
          ),
        ),
      ),
    ).tileLift;
  }
}

/// Setting up a home table: the stack everyone starts with, the bet
/// limits, and the house rules (yours). Returns the setup, or null.
Future<HomeSetup?> showHomeSetup(
  BuildContext context,
  Account account, {
  HomeSetup? last,
  bool party = false,
}) => showModalBottomSheet<HomeSetup>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: Kitchen.baize,
  builder: (context) => _HomeSetupSheet(account: account, start: last ?? HomeSetup.usual, party: party),
);

class _HomeSetupSheet extends StatefulWidget {
  const _HomeSetupSheet({required this.account, required this.start, required this.party});

  final Account account;
  final HomeSetup start;
  final bool party;

  @override
  State<_HomeSetupSheet> createState() => _HomeSetupSheetState();
}

class _HomeSetupSheetState extends State<_HomeSetupSheet> {
  late var _setup = widget.start.copyWith(rules: widget.account.bjRules);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.account,
    builder: (context, _) {
      _setup = _setup.copyWith(rules: widget.account.bjRules);
      final limits = HomeSetup.limitsFor(_setup.stack);
      Widget pick<T>(
        String id,
        List<T> options,
        T picked,
        String Function(T) label,
        ValueChanged<T> onPick,
      ) => Row(
        children: [
          for (final (i, o) in options.indexed)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: ToonButton(
                  key: Key('home $id $i'),
                  color: o == picked ? Toon.yellow : Kitchen.oak,
                  radius: 10,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  onPressed: () => setState(() => onPick(o)),
                  child: FittedBox(
                    child: Text(
                      label(o),
                      style: Toon.text(15, weight: FontWeight.w700, color: Toon.inkLight),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
      Text title(String t) => Text(
        t,
        style: Toon.text(16, weight: FontWeight.w700, color: Kitchen.cream),
      );
      Text help(String t) => Text(
        t,
        style: Toon.text(13, weight: FontWeight.w500, color: Kitchen.cream.withValues(alpha: 0.8)),
      );
      return SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              key: const Key('home setup'),
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Home table',
                    style: Toon.text(22, weight: FontWeight.w700, color: Toon.yellow),
                  ),
                  help(
                    widget.party
                        ? 'Your party plays here with play chips: everyone starts with the same stack and can top '
                              'up to it between hands. Nobody\'s balance is touched.'
                        : 'Play chips against the bots: start with a stack, top up whenever you like. Your '
                              'balance isn\'t touched.',
                  ),
                  const SizedBox(height: 14),
                  title('Everyone starts with'),
                  const SizedBox(height: 6),
                  pick('stack', homeStacks, _setup.stack, chips, (s) => _setup = _setup.copyWith(stack: s)),
                  const SizedBox(height: 14),
                  title('Bets'),
                  const SizedBox(height: 6),
                  pick(
                    'bets',
                    limits,
                    (_setup.min, _setup.max),
                    (l) => '${chips(l.$1)}–${chips(l.$2)}',
                    (l) => _setup = _setup.copyWith(min: l.$1, max: l.$2),
                  ),
                  const SizedBox(height: 14),
                  title('House rules'),
                  const SizedBox(height: 6),
                  GestureDetector(
                    key: const Key('home rules'),
                    onTap: () => showHouseRules(context, widget.account),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                      decoration: BoxDecoration(
                        color: Kitchen.oak.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Kitchen.oakDark, width: 2),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _setup.rules.summary,
                              style: Toon.text(14, weight: FontWeight.w600, color: Kitchen.cream),
                            ),
                          ),
                          Text(
                            'Change',
                            style: Toon.text(14, weight: FontWeight.w700, color: Toon.yellow),
                          ),
                        ],
                      ),
                    ),
                  ).clickable,
                  const SizedBox(height: 18),
                  ToonButton(
                    key: const Key('home go'),
                    color: Toon.yellow,
                    onPressed: () => Navigator.of(context).pop(_setup),
                    child: FittedBox(
                      child: Text(
                        'Sit down with ${chips(_setup.stack)} chips',
                        maxLines: 1,
                        style: Toon.text(17, weight: FontWeight.w700, color: Toon.inkLight),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Things to read between hands: how to play, the leaderboard, playing at
/// home, and a tip that changes every day.
class _Corner extends StatelessWidget {
  const _Corner();

  static const tips = [
    'Always split Aces and 8s. Never split 10s or 5s.',
    'Double 11 against anything the dealer shows; 10 against 2 to 9.',
    'Stand on 12 against a 4, 5 or 6: let the dealer bust.',
    'Hit 12 to 16 against a 7 or higher. Standing there loses more.',
    'Skip insurance unless you count cards: it loses in the long run.',
    'Look for 3 to 2 blackjacks. 6 to 5 quietly costs you more than you\'d think.',
    'A soft 17 (Ace and 6) is never a stand: hit it, or double against a weak dealer.',
    'Counting: low cards out of the shoe (2 to 6) are good news for you.',
    'Fewer decks favour you: the count moves faster, and naturals come more often.',
    'Set a stop before you sit down, and leave when you reach it, up or down.',
    'The dealer has no choices. You do: that\'s your whole edge.',
    'Surrender hard 16 against a 9, 10 or Ace when the house allows it.',
    'The home table is the place to try a new habit: play chips, same cards.',
  ];

  @override
  Widget build(BuildContext context) {
    Widget button(String key, IconData icon, String label, VoidCallback onTap) => Expanded(
      child: LoungeCornerButton(key: Key(key), icon: icon, label: label, onTap: onTap, skin: Casino.skin),
    );
    return Column(
      children: [
        const LoungeTip(tips: tips, skin: Casino.skin, tipKey: Key('bj tip')),
        const SizedBox(height: 10),
        Row(
          children: [
            button(
              'how to play',
              Icons.help_outline_rounded,
              'How to play',
              () => showGameGuide(context, title: 'Blackjack', stages: blackjackGuide),
            ),
            const SizedBox(width: 10),
            button(
              'bj leaderboard',
              Icons.leaderboard_rounded,
              'Leaderboard',
              () => showLeaderboard(context, bjGameId, 'Blackjack Tables', notes: const BjNotes()),
            ),
            const SizedBox(width: 10),
            button(
              'play at home',
              Icons.home_rounded,
              'Play at home',
              () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const HomeGuideScreen(name: 'Blackjack', color: Toon.green, guide: blackjackAtHome),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The house rules you play by at the casino tables here, and Change.
class _HouseRules extends StatelessWidget {
  const _HouseRules({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const Key('house rules'),
    onTap: () => showHouseRules(context, account),
    child: Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: Casino.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Casino.night, width: 2),
      ),
      child: Row(
        children: [
          const Icon(Icons.gavel_rounded, color: Casino.gold, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'House rules',
                  style: Toon.text(15, weight: FontWeight.w700, color: Casino.cream),
                ),
                Text(
                  account.bjRules.summary,
                  key: const Key('rules summary'),
                  style: Toon.text(13, weight: FontWeight.w500, color: Casino.dim),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: Casino.gold, borderRadius: BorderRadius.circular(10)),
            child: Text(
              'Change',
              style: Toon.text(13, weight: FontWeight.w700, color: Casino.night),
            ),
          ),
        ],
      ),
    ),
  ).clickable;
}

/// The house rules sheet: each rule, the usual choice marked.
Future<void> showHouseRules(BuildContext context, Account account) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: Casino.floor,
  builder: (context) => ListenableBuilder(
    listenable: account,
    builder: (context, _) {
      final r = account.bjRules;
      void set(BjRules next) => account.bjRules = next;
      return SafeArea(
        child: SingleChildScrollView(
          key: const Key('rules sheet'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'House rules',
                style: Toon.text(22, weight: FontWeight.w700, color: Casino.gold),
              ),
              Text(
                'Local tables and the home table, from when you next sit down. ★ is the usual rule.',
                style: Toon.text(14, weight: FontWeight.w500, color: Casino.dim),
              ),
              const SizedBox(height: 12),
              _RuleRow(
                id: 'h17',
                title: 'Dealer on soft 17',
                help: 'Standing is better for you.',
                options: const ['Stands ★', 'Hits'],
                picked: r.hitSoft17 ? 1 : 0,
                onPick: (i) => set(r.copyWith(hitSoft17: i == 1)),
              ),
              _RuleRow(
                id: 'pays',
                title: 'Blackjack pays',
                help: '6 to 5 pays less: on a 10 bet, 12 instead of 15.',
                options: const ['3 to 2 ★', '6 to 5'],
                picked: r.sixToFive ? 1 : 0,
                onPick: (i) => set(r.copyWith(sixToFive: i == 1)),
              ),
              _RuleRow(
                id: 'decks',
                title: 'Decks in the shoe',
                help: 'Fewer decks are easier to count.',
                options: [for (final d in BjRules.deckChoices) d == shoeDecks ? '$d ★' : '$d'],
                picked: BjRules.deckChoices.indexOf(r.decks),
                onPick: (i) => set(r.copyWith(decks: BjRules.deckChoices[i])),
              ),
              _RuleRow(
                id: 'das',
                title: 'Double after a split',
                help: 'Double down on a hand you split.',
                options: const ['On ★', 'Off'],
                picked: r.doubleAfterSplit ? 0 : 1,
                onPick: (i) => set(r.copyWith(doubleAfterSplit: i == 0)),
              ),
              _RuleRow(
                id: 'ins',
                title: 'Insurance',
                help: 'Offered when the dealer shows an Ace.',
                options: const ['On ★', 'Off'],
                picked: r.insurance ? 0 : 1,
                onPick: (i) => set(r.copyWith(insurance: i == 0)),
              ),
              _RuleRow(
                id: 'sur',
                title: 'Surrender',
                help: 'Give up a bad start for half your bet back.',
                options: const ['Off ★', 'On'],
                picked: r.surrender ? 1 : 0,
                onPick: (i) => set(r.copyWith(surrender: i == 1)),
              ),
              const SizedBox(height: 4),
              TextButton(
                key: const Key('rules reset'),
                onPressed: r == const BjRules() ? null : () => set(const BjRules()),
                child: Text(
                  'Back to the usual',
                  style: Toon.text(
                    15,
                    weight: FontWeight.w700,
                    color: r == const BjRules() ? Casino.dim : Casino.gold,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  ),
);

class _RuleRow extends StatelessWidget {
  const _RuleRow({
    required this.id,
    required this.title,
    required this.help,
    required this.options,
    required this.picked,
    required this.onPick,
  });

  final String id;
  final String title;
  final String help;
  final List<String> options;
  final int picked;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Toon.text(16, weight: FontWeight.w700, color: Casino.cream),
        ),
        Text(
          help,
          style: Toon.text(13, weight: FontWeight.w500, color: Casino.dim),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final (i, o) in options.indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ToonButton(
                    key: Key('rule $id $i'),
                    color: i == picked ? Casino.gold : Casino.panel,
                    radius: 10,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    onPressed: () => onPick(i),
                    child: FittedBox(
                      child: Text(
                        o,
                        style: Toon.text(
                          15,
                          weight: FontWeight.w700,
                          color: i == picked ? Casino.night : Casino.cream,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

/// One table: its felt, limits, who's sitting (faces round a half moon,
/// open seats outlined), and Sit.
class _TableCard extends StatelessWidget {
  const _TableCard({
    required this.table,
    required this.level,
    required this.seated,
    required this.account,
    required this.onSit,
    this.rules,
    this.yours = false,
  });

  final BjTable table;
  final int level;
  final List<BjSitter?> seated;
  final Account account;
  final VoidCallback onSit;

  /// Online: the table's own house rules.
  final String? rules;

  /// Online: you're sitting here (the app was closed at it).
  final bool yours;

  @override
  Widget build(BuildContext context) {
    final m = account.money;
    final felt = Felt.forLevel(level, bjTables.length);
    final cloth = (felt: felt.felt, rail: felt.rail, line: felt.line, home: false);
    final open = table.openFor(account.balance);
    final bots = seated.nonNulls.where((s) => s.bot).length;
    final people = seated.nonNulls.where((s) => !s.bot).toList();
    return Opacity(
      opacity: open ? 1 : 0.55,
      child: GestureDetector(
        key: Key('table ${table.min}'),
        onTap: open ? onSit : null,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Casino.panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: open ? Casino.gold : Casino.dim.withValues(alpha: 0.4), width: 2),
            boxShadow: const [BoxShadow(color: Casino.night, offset: Offset(0, 4))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // The table's chip: its colour, its smallest bet.
                  _CasinoChip(
                    color: felt == Felt.black ? Casino.blackChip : felt.lit,
                    size: 42,
                    child: FittedBox(
                      child: Padding(
                        padding: const EdgeInsets.all(9),
                        child: Text(
                          chips(table.min),
                          style: Toon.text(14, weight: FontWeight.w800, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          table.name,
                          style: Toon.text(19, weight: FontWeight.w700, color: Casino.cream),
                        ),
                        Text(
                          'Bets ${m(table.min)}–${m(table.max)} · ${table.difficulty.label} bots',
                          style: Toon.text(13, weight: FontWeight.w500, color: Casino.dim),
                        ),
                        if (rules != null)
                          Text(
                            rules!,
                            key: Key('rules ${table.id}'),
                            style: Toon.text(12, weight: FontWeight.w600, color: Casino.gold),
                          ),
                      ],
                    ),
                  ),
                  if (open)
                    Container(
                      key: Key('sit ${table.min}'),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: Casino.gold, borderRadius: BorderRadius.circular(10)),
                      child: Text(
                        yours ? 'Your seat' : 'Sit down',
                        style: Toon.text(14, weight: FontWeight.w700, color: Casino.night),
                      ),
                    )
                  else
                    Row(
                      key: Key('locked ${table.min}'),
                      children: [
                        const Icon(Icons.lock_rounded, size: 16, color: Casino.gold),
                        const SizedBox(width: 4),
                        Text(
                          'Opens at ${m(table.unlock)}',
                          style: Toon.text(13, weight: FontWeight.w700, color: Casino.gold),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 92,
                child: _MiniTable(cloth: cloth, seated: seated),
              ),
              const SizedBox(height: 6),
              Text(
                people.isEmpty
                    ? '$bots at the table · all bots'
                    : '${people.length} ${people.length == 1 ? 'person' : 'people'} here: '
                          '${people.map((p) => p.persona.name).join(', ')}',
                key: Key('table ${table.min} people'),
                style: Toon.text(
                  13,
                  weight: FontWeight.w600,
                  color: people.isEmpty ? Casino.dim : Casino.gold,
                ),
              ),
            ],
          ),
        ),
      ).tileLift,
    );
  }
}

/// A table's colours from above: its felt, rail and printed lines (the
/// home table: baize on oak).
typedef _MiniCloth = ({Color felt, Color rail, Color line, bool home});

const _MiniCloth _kitchenCloth = (felt: Kitchen.baize, rail: Kitchen.oak, line: Kitchen.cream, home: true);

/// A half-moon table from above: the dealer's side flat at the top, five
/// seats round the curve, faces where someone sits.
class _MiniTable extends StatelessWidget {
  const _MiniTable({required this.cloth, required this.seated});

  final _MiniCloth cloth;
  final List<BjSitter?> seated;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = min(box.maxWidth, 340.0), h = box.maxHeight;
      const face = 30.0;
      // Round the curve, left to right.
      Offset spot(int i) {
        final a = pi - (i + 0.5) * pi / seated.length;
        return Offset(w / 2 + cos(a) * w * 0.40, 8 + sin(a) * (h - face / 2 - 12));
      }

      return Center(
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: w * 0.06,
                right: w * 0.06,
                top: 0,
                height: h - 10,
                child: CustomPaint(painter: _HalfMoon(cloth)),
              ),
              for (var i = 0; i < seated.length; i++)
                Positioned(
                  left: spot(i).dx - face / 2,
                  top: spot(i).dy - face / 2,
                  child: seated[i] == null
                      ? Container(
                          width: face,
                          height: face,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.black.withValues(alpha: 0.15),
                            border: Border.all(color: cloth.line.withValues(alpha: 0.6), width: 2),
                          ),
                        )
                      : Container(
                          decoration: seated[i]!.bot
                              ? null
                              : BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Casino.gold, width: 2.5),
                                ),
                          child: Face(seated[i]!.persona, size: face),
                        ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _HalfMoon extends CustomPainter {
  _HalfMoon(this.felt);

  final _MiniCloth felt;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    Path moon(double inset) => Path()
      ..moveTo(inset, 0)
      ..lineTo(w - inset, 0)
      ..arcToPoint(Offset(inset, 0), radius: Radius.elliptical(w / 2 - inset, h - inset), clockwise: true)
      ..close();
    final path = moon(0);
    canvas.drawPath(path, Paint()..color = felt.rail);
    canvas.drawPath(moon(6), Paint()..color = felt.felt);
    // The printed arc.
    canvas.drawPath(
      moon(w * 0.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = felt.line.withValues(alpha: 0.6),
    );
    // At home: a little stitching round the cloth.
    if (felt.home) {
      final stitch = Paint()
        ..color = felt.line.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      for (final m in moon(10).computeMetrics()) {
        for (var d = 0.0; d < m.length; d += 9) {
          canvas.drawPath(m.extractPath(d, d + 5), stitch);
        }
      }
    }
    // The dealer's chip tray.
    final tray = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(w / 2, 6), width: 54, height: 9),
      const Radius.circular(3),
    );
    canvas.drawRRect(tray, Paint()..color = Colors.black.withValues(alpha: 0.35));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Casino.night,
    );
  }

  @override
  bool shouldRepaint(_HalfMoon old) => old.felt != felt;
}

/// Back on the floor after a sitting: how it went (everyone's chips and
/// play, feats, Improve your game), written down once it shows. On its
/// side: the title and Back on the left, the recap on the right.
Future<void> showBjSession(BuildContext context, GameRecap r, BjTable t) => showToonSheet<void>(
  context,
  height: MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height ? 0.85 : 0.7,
  builder: (context) {
    final s = MediaQuery.sizeOf(context);
    final head = [
      Text(r.youWon ? 'You left up!' : 'Your session', style: Toon.text(24, weight: FontWeight.w800)),
      const SizedBox(height: 2),
      Text(
        '${t.name} · ${r.you?.traits['rounds'] ?? 0} rounds · ${r.you?.line ?? ''}',
        style: Toon.text(14, weight: FontWeight.w600, color: Toon.muted),
      ),
      const SizedBox(height: 12),
    ];
    final done = ToonButton(
      key: const Key('bj session done'),
      color: Toon.green,
      onPressed: () => Navigator.of(context).pop(),
      child: const FittedBox(child: Text('Back to the floor', maxLines: 1)),
    );
    if (s.width > s.height) {
      return Padding(
        key: const Key('bj session'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [...head, ImproveTeaser(r), const SizedBox(height: 12)],
                      ),
                    ),
                  ),
                  done,
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(flex: 3, child: SingleChildScrollView(child: RecapBoard(r, teaser: false))),
          ],
        ),
      );
    }
    // The way back stays in reach under the recap.
    return Column(
      key: const Key('bj session'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [...head, RecapBoard(r)],
          ),
        ),
        Container(height: 2, color: Toon.line),
        Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), child: done),
      ],
    );
  },
);
