import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../debug/developer.dart';
import '../avatars/faces.dart';
import '../recap/recap.dart';
import '../recap/streak.dart';
import '../session/live_scope.dart';
import 'rate_moment.dart';
import 'achievements.dart';
import 'profile_merge.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/study.dart';
import '../sound/sound.dart';
import '../theme/poker_room.dart';
import '../store/cosmetics.dart';
import '../store/daily.dart';
import '../store/gameplay.dart';
import '../store/shop.dart';
import '../theme/toon.dart';

part 'humanity.dart';

/// How money is shown. One pip is one of anything: it's display only.
enum CurrencyChoice {
  pips('Pips', 'Duel’s own'),
  usd('US dollar', r'$'),
  eur('Euro', '€'),
  gbp('British pound', '£'),
  jpy('Japanese yen', '¥'),
  aud('Australian dollar', r'A$');

  const CurrencyChoice(this.label, this.symbol);

  final String label;
  final String symbol;

  /// What your balance is called in a sentence: "pips", or "money" for a
  /// real currency ("Not enough money to sit here").
  String get noun => this == pips ? 'pips' : 'money';

  /// 1240 -> "1,240 pips", "$1,240"; negatives with a minus.
  String format(int amount) {
    final n = chips(amount.abs());
    final sign = amount < 0 ? '−' : '';
    if (this == pips) return '$sign$n ${amount.abs() == 1 ? 'pip' : 'pips'}';
    return '$sign$symbol$n';
  }
}

enum ThemeChoice {
  system('Match phone'),
  light('Light'),
  dark('Dark');

  const ThemeChoice(this.label);

  final String label;
}

enum Outcome { win, loss, tie }

/// Someone you shared a party with ([Account.crew]).
@immutable
class CrewMate {
  const CrewMate({required this.uid, required this.name, this.avatar = const Avatar()});

  final String uid;
  final String name;
  final Avatar avatar;

  bool same(CrewMate o) =>
      uid == o.uid && name == o.name && jsonEncode(avatar.toJson()) == jsonEncode(o.avatar.toJson());

  Map<String, Object?> toJson() => {'u': uid, 'n': name, 'f': avatar.toJson()};

  static CrewMate? fromJson(Object? j) {
    if (j is! Map || j['u'] is! String) return null;
    final face = j['f'];
    return CrewMate(
      uid: j['u'] as String,
      name: '${j['n'] ?? 'Player'}',
      avatar: face is Map && face.isNotEmpty ? Avatar.fromJson(face.cast<String, dynamic>()) : const Avatar(),
    );
  }
}

/// How one game has gone for you over time.
class GameStats {
  int played = 0;
  int won = 0;
  int lost = 0;
  int tied = 0;

  /// Money won minus money lost, staked games only.
  int net = 0;

  Map<String, int> toJson() => {'p': played, 'w': won, 'l': lost, 't': tied, 'n': net};

  static GameStats fromJson(Map<String, dynamic> j) => GameStats()
    ..played = j['p'] as int? ?? 0
    ..won = j['w'] as int? ?? 0
    ..lost = j['l'] as int? ?? 0
    ..tied = j['t'] as int? ?? 0
    ..net = j['n'] as int? ?? 0;
}

/// Where the account is kept (shared preferences on the phone; memory in
/// tests).
abstract class AccountStore {
  String? load();
  void save(String json);
}

class MemoryStore implements AccountStore {
  String? data;

  @override
  String? load() => data;

  @override
  void save(String json) => data = json;
}

/// You: name, face, wallet, per-game stats and settings.
///
/// Money: playing free wins nothing. A staked game takes the stake when it
/// starts; a win gives it back plus stake x opponents x the difficulty's
/// rate; a tie gives it back; a loss (or leaving early) keeps it. At zero
/// or below you can still stake 1, which goes on your debt (a negative
/// balance); winnings pay it off, no time limit.
class Account extends ChangeNotifier {
  Account({AccountStore? store}) : _store = store ?? MemoryStore() {
    _read();
    _markSaved();
    CardBack.chosen = _back;
    TableFelt.chosen = _felt;
    DiceStyle.chosen = _dice;
    ChipStyle.chosen = _chips;
    PokerRoom.chosen = _poker;
    // The app closed at a cash table: those chips come back now (unless
    // the table's reopened: a bot game picked up again).
    if (_cashChips case final chips? when _botGame?['game'] != 'cash') cashOut(chips);
  }

  static const startingBalance = 100;

  final AccountStore _store;

  String _name = 'You';
  Avatar _avatar = const Avatar();

  /// The server's balance as last heard (never synced: the phone's own).
  int _base = startingBalance;

  /// Pips won or lost here (bot games) since, not yet sent to the server.
  int _unsynced = 0;

  /// The report on its way to the server (sent again until it's heard).
  ({String id, int delta})? _sending;

  /// The server keeps this account's pips (they were carried over).
  bool _synced = false;
  CurrencyChoice _currency = CurrencyChoice.pips;
  ThemeChoice _theme = ThemeChoice.system;
  bool _pokerOdds = true;
  bool _keepPlaying = true;
  bool _turnPush = true;
  bool _sound = true;
  double _volume = 0.8;
  Track? _music = newMusic;
  double _musicVolume = 0.5;

  /// A new player's music: Lounge, but none in the browser (29 MB of
  /// music there only downloads if picked).
  static Track? get newMusic => kIsWeb ? null : Track.lounge;
  final Map<String, GameStats> _stats = {};
  String? _partyId;

  String get name => _name;
  Avatar get avatar => _avatar;
  int get balance => _base + (_sending?.delta ?? 0) + _unsynced + _claims.values.fold(0, (a, b) => a + b);

  /// Pips that come once whichever of your devices asks: the day's first
  /// visit and its challenges, by a name both make up alike. Each goes as
  /// its own report under it, so the referee counts it once.
  final Map<String, int> _claims = {};
  CurrencyChoice get currency => _currency;
  ThemeChoice get theme => _theme;

  /// Hold'em: pot odds and outs under your buttons.
  bool get pokerOdds => _pokerOdds;

  /// A desktop browser keeps playing while Duel's tab is hidden (music,
  /// sounds, bot games); online, a bot holds your seat after a few
  /// seconds. This device only.
  bool get keepPlaying => _keepPlaying;
  set keepPlaying(bool v) => _change(() => _keepPlaying = v);

  /// "Your turn" notifications on this device (1.13; the referee is told
  /// in the hello: `mute`).
  bool get turnPush => _turnPush;
  set turnPush(bool v) => _change(() => _turnPush = v);

  // --- How the app feels (this device only) -----------------------------------

  /// The phone's little taps on buttons and choices (Settings' Vibration).
  bool get haptics => _haptics;
  bool _haptics = true;
  set haptics(bool v) => _change(() => _haptics = v);

  /// Settings' Reduce motion: menus change without gliding or easing in.
  bool get reduceMotion => _reduceMotion;
  bool _reduceMotion = false;
  set reduceMotion(bool v) => _change(() => _reduceMotion = v);

  /// Settings' four-colour deck, and the star on one side's discs ([Sight]).
  bool get fourColours => _fourColours;
  bool _fourColours = false;
  set fourColours(bool v) => _change(() => _fourColours = v);

  /// Auto Skip: the bots' turns go by quickly, in every game.
  bool get autoSkip => _autoSkip;
  bool _autoSkip = false;
  set autoSkip(bool v) => _change(() => _autoSkip = v);
  bool get marks => _marks;
  bool _marks = false;
  set marks(bool v) => _change(() => _marks = v);

  /// Games pinned to the front of home (hold a tile), newest first.
  List<String> get pinned => List.unmodifiable(_pinned);
  final List<String> _pinned = [];

  bool isPinned(String gameId) => _pinned.contains(gameId);

  /// Pins [gameId] to the front of home, or lets it go.
  void togglePin(String gameId) => _change(() {
    if (!_pinned.remove(gameId)) _pinned.insert(0, gameId);
  });

  /// Where you last were in a screen with tabs (the Store's shelf, the
  /// profile's face part), by screen: it opens there next time. Quiet.
  String? lastTab(String screen) => _lastTabs[screen];
  final Map<String, String> _lastTabs = {};

  void rememberTab(String screen, String tab) {
    if (_lastTabs[screen] == tab) return;
    _lastTabs[screen] = tab;
    _save();
  }

  /// The day (yyyy-mm-dd, this device's clock) Duel was last opened here.
  String? _opened;

  /// For [Humanity]: the days Duel was opened here, the minutes with a tap
  /// in them, moves in bot games. This device only, never sent.
  int _days = 0, _minutes = 0, _moves = 0;
  int? _lastMinute;

  /// Duel has been opened at [now]: true the first time that day (and the
  /// first time ever), when the whole launch animation plays; after that
  /// its short cut. Quiet: nothing on screen follows it.
  bool firstOpenToday(DateTime now) {
    final day = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    if (_opened == day) return false;
    _opened = day;
    if (_days < 9) _days++;
    _save();
    return true;
  }

  /// The next launch plays the whole animation again (the debug menu).
  void forgetOpened() {
    _opened = null;
    _save();
  }

  Map<String, Object?> get _ui => {
    if (_opened != null) 'opened': _opened,
    if (_days + _minutes + _moves > 0) 'human': [_days, _minutes, _moves],
    if (!_haptics) 'haptics': false,
    if (_reduceMotion) 'calm': true,
    if (_fourColours) 'suits4': true,
    if (_marks) 'marks': true,
    if (_autoSkip) 'skip': true,
    if (_pinned.isNotEmpty) 'pins': _pinned,
    if (_lastTabs.isNotEmpty) 'tabs': _lastTabs,
    if (_notes.isNotEmpty) 'notes': {..._notes},
  };

  /// Things only this device remembers (never synced, never sent): the
  /// first-run answers, "don't ask again"s. Null: not set.
  String? deviceNote(String key) => _notes[key];
  final Map<String, String> _notes = {};

  /// [quiet]: nothing on screen hangs on it (fine while building).
  void setDeviceNote(String key, String? value, {bool quiet = false}) {
    if (_notes[key] == value) return;
    value == null ? _notes.remove(key) : _notes[key] = value;
    _save();
    if (!quiet) notifyListeners();
  }

  void _readUi(Object? j) {
    _haptics = true;
    _reduceMotion = false;
    _fourColours = false;
    _marks = false;
    _autoSkip = false;
    _pinned.clear();
    _lastTabs.clear();
    _notes.clear();
    _opened = null;
    _days = _minutes = _moves = 0;
    if (j is! Map) return;
    if (j['human'] case [final int days, final int minutes, final int moves]) {
      _days = days;
      _minutes = minutes;
      _moves = moves;
    }
    ((j['notes'] as Map?) ?? const {}).forEach((k, v) {
      if (v is String) _notes['$k'] = v;
    });
    _opened = j['opened'] is String ? j['opened'] as String : null;
    _haptics = j['haptics'] != false;
    _reduceMotion = j['calm'] == true;
    _fourColours = j['suits4'] == true;
    _marks = j['marks'] == true;
    _autoSkip = j['skip'] == true;
    _pinned.addAll(((j['pins'] as List?) ?? const []).whereType<String>());
    ((j['tabs'] as Map?) ?? const {}).forEach((k, v) {
      if (v is String) _lastTabs['$k'] = v;
    });
  }

  /// Sound effects on, and how loud (0..1).
  bool get sound => _sound;
  double get volume => _volume;
  set sound(bool v) => _change(() => _sound = v);
  set volume(double v) => _change(() => _volume = v.clamp(0.0, 1.0));

  /// Background music (null: off) and its own volume.
  Track? get music => _music;
  double get musicVolume => _musicVolume;
  set music(Track? t) => _change(() {
    _music = t;
    if (t != null) _track = t;
  });

  /// The track last chosen (kept with your account on every device, as is
  /// music on or off).
  Track get track => _track;
  Track _track = Track.lounge;
  set musicVolume(double v) => _change(() => _musicVolume = v.clamp(0.0, 1.0));

  /// The online party you're in, so reopening the app takes you back.
  String? get partyId => _partyId;

  /// Online games you left (match id -> the stake that went with it), so
  /// coming back ([takeBack]) undoes the loss in your stats (the pips
  /// themselves are the server's: it pays out when the game ends).
  final Map<String, ({String game, int stake})> _leftGames = {};

  /// You left online match [matchId] of [game], losing [stake].
  void leftGame(String matchId, String game, int stake) {
    _leftGames.remove(matchId);
    _leftGames[matchId] = (game: game, stake: stake);
    // Only the latest few matter.
    while (_leftGames.length > 8) {
      _leftGames.remove(_leftGames.keys.first);
    }
    _save();
  }

  /// The stake that went with [matchId] when you left it (null: you didn't).
  int? leftStake(String matchId) => _leftGames[matchId]?.stake;

  /// You're back in [matchId]: the loss you took for leaving is undone
  /// (the game it was; null: there was none). [quiet]: while building.
  String? takeBack(String matchId, {bool quiet = false}) {
    final left = _leftGames.remove(matchId);
    if (left == null) return null;
    final st = stats(left.game);
    if (st.played > 0) st.played--;
    if (st.lost > 0) st.lost--;
    st.net += left.stake;
    _save();
    if (!quiet) notifyListeners();
    return left.game;
  }

  // --- The wallet on the server ----------------------------------------------

  /// Something the server hasn't heard yet: the first carry-over, or bot
  /// games since the last report.
  bool get walletDue => !_synced || _sending != null || _unsynced != 0 || _claims.isNotEmpty;

  /// The next report for the server's wallet: {carry (the phone's balance,
  /// used only the first time), id, delta (bot games since)}. The same one
  /// is sent again until [walletHeard] says it landed.
  Map<String, Object> walletReport() {
    if (_sending == null && _unsynced == 0 && _claims.isNotEmpty) {
      final e = _claims.entries.first;
      _sending = (id: e.key, delta: e.value);
      _claims.remove(e.key);
      _save();
    }
    if (_sending == null) {
      _sending = (
        id: '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}',
        delta: _unsynced,
      );
      _unsynced = 0;
      _save();
    }
    final s = _sending!;
    return {'carry': _base + s.delta, 'id': s.id, 'delta': s.delta};
  }

  /// When the wallet last heard was written (the referee's clock).
  int _walletAt = 0;

  /// Another player's wallet is next (signed in as someone else).
  void walletAnew() => _walletAt = 0;

  /// The server's wallet ({balance, applied}): its balance is yours now.
  void walletHeard(Map<String, Object?> wallet) {
    final balance = wallet['balance'];
    if (balance is! int) return;
    final applied = (wallet['applied'] as List?) ?? const [];
    // A slow answer can come after a newer one: the newest balance stays.
    final at = wallet['updatedAt'];
    final old = at is int && at < _walletAt;
    if (at is int && !old) _walletAt = at;
    _change(() {
      if (_sending != null && applied.contains(_sending!.id)) _sending = null;
      if (old) return;
      _base = balance;
      _synced = true;
    });
  }

  set partyId(String? v) {
    if (v != _partyId) _change(() => _partyId = v);
  }

  /// This device's player is a moderator (the referee keeps the real list
  /// in `mods/`; this only skips the password screen).
  bool _moderator = false;
  bool get moderator => _moderator;
  set moderator(bool v) {
    if (v != _moderator) _change(() => _moderator = v);
  }

  /// This phone is a new player online (its old one couldn't be got back):
  /// the next report carries the phone's balance over again.
  void restartWallet() => _change(() {
    _walletAt = 0;
    if (_sending case final s?) _unsynced += s.delta;
    _sending = null;
    _synced = false;
  });

  // --- Moving here from a 1.7 phone -------------------------------------------

  /// Saved keys that stay with this phone on a move: the pips are the
  /// server's, and the party, table chips and volumes are the phone's.
  static const _phoneOnly = {
    'balance',
    'unsynced',
    'wallet',
    'sending',
    'claims',
    'party',
    'cashChips',
    'cashIn',
    'left',
    'volume',
    'musicVolume',
    'ui',
    'seatedAt',
    'partyScreen',
    'botGame',
    'kept',
    'notes',
  };

  /// One-time tips that belong to the phone (asked about notifications).
  static const _phoneTips = {'push.asked'};

  /// Replaces this account with [data] from a 1.7 phone moving here; its
  /// pips come from the server's wallet. Null: a fresh start (this phone's
  /// player moved away). This phone's volumes stay.
  void moveIn(Map<String, Object?>? data) {
    final volume = _volume, musicVolume = _musicVolume;
    _clearAll();
    _store.save(
      jsonEncode({
        if (data != null) ...({...data}..removeWhere((k, _) => _phoneOnly.contains(k))),
        // Moved in: the server has this player's pips already.
        if (data != null) 'wallet': true,
        'volume': volume,
        'musicVolume': musicVolume,
        if (_ui.isNotEmpty) 'ui': _ui,
      }),
    );
    _read();
    _tips.removeAll(_phoneTips);
    CardBack.chosen = _back;
    TableFelt.chosen = _felt;
    DiceStyle.chosen = _dice;
    ChipStyle.chosen = _chips;
    PokerRoom.chosen = _poker;
    _markSaved();
    _save();
    notifyListeners();
  }

  /// "Delete my data": everything on this device back to a first open's
  /// (settings, volumes and what this device remembered too).
  void wipe() {
    _clearAll();
    _store.save('{}');
    _read();
    CardBack.chosen = _back;
    TableFelt.chosen = _felt;
    DiceStyle.chosen = _dice;
    ChipStyle.chosen = _chips;
    PokerRoom.chosen = _poker;
    _markSaved();
    _save();
    notifyListeners();
  }

  // --- Your account on the server (linked devices) ----------------------------

  /// The synced part of this account (see [ProfileMerge]), with when each
  /// choice last changed here.
  Map<String, Object?> profile() => ProfileMerge.of(_saved());

  /// Takes [merged] (this account's [profile] merged with the server's) as
  /// this account's synced part (settings too: they follow you).
  void applyProfile(Map<String, Object?> merged) {
    if (ProfileMerge.same(profile(), merged)) return;
    _reload(ProfileMerge.apply(_saved(), merged));
  }

  /// This device was just linked to a player: it becomes that player's
  /// [profile] (null: none on the server yet), with its settings (this
  /// device's where the profile has none yet); the pips are the server's
  /// (it has this player's wallet).
  void linkedIn(Map<String, Object?>? profile) {
    final device = <String, Object?>{
      'volume': _volume,
      'musicVolume': _musicVolume,
      if (!_sound) 'sound': false,
      if (!_keepPlaying) 'keepPlaying': false,
      if (!_turnPush) 'turnPush': false,
      if (_ui.isNotEmpty) 'ui': _ui,
      'music': _music?.name ?? 'off',
      'wallet': true,
      'tips': [..._tips.where(_phoneTips.contains)],
    };
    _reload(profile == null ? device : ProfileMerge.apply(device, profile));
  }

  /// Everything from [json] (a saved account).
  void _reload(Map<String, Object?> json) {
    _clearAll();
    _store.save(jsonEncode(json));
    _read();
    CardBack.chosen = _back;
    TableFelt.chosen = _felt;
    DiceStyle.chosen = _dice;
    ChipStyle.chosen = _chips;
    PokerRoom.chosen = _poker;
    _markSaved();
    _save();
    notifyListeners();
  }

  /// When each newest-wins choice ([ProfileMerge.newest]) last changed
  /// here (ms), and how it was saved then (to see the next change).
  final Map<String, int> _at = {};
  final Map<String, String> _was = {};

  /// The clock for [_at] (tests set it).
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// The choices as they are now count as seen (not changed).
  void _markSaved() {
    final j = _toJson();
    _was
      ..clear()
      ..addAll({for (final k in ProfileMerge.newest) k: jsonEncode(j[k])});
  }

  /// Stamps the choices in [j] that changed since the last save.
  void _stamp(Map<String, Object?> j) {
    for (final k in ProfileMerge.newest) {
      final now = jsonEncode(j[k]);
      if (_was[k] != now) {
        if (_was.containsKey(k)) _at[k] = clock().millisecondsSinceEpoch;
        _was[k] = now;
      }
    }
  }

  /// Everything back to a new account's (for [moveIn]; keep it in step
  /// with [_read]).
  void _clearAll() {
    _name = 'You';
    _avatar = const Avatar();
    _base = startingBalance;
    _unsynced = 0;
    _sending = null;
    _claims.clear();
    _synced = false;
    _currency = CurrencyChoice.pips;
    _theme = ThemeChoice.system;
    _pokerOdds = true;
    _keepPlaying = true;
    _turnPush = true;
    _readUi(null);
    _sound = true;
    _music = newMusic;
    _track = newMusic ?? Track.lounge;
    _at.clear();
    _stats.clear();
    _partyId = null;
    _leftGames.clear();
    _earned.clear();
    notebook
      ..records.clear()
      ..people.clear()
      ..feats.clear()
      ..streakDays = 0
      ..run = 0
      ..lastDay = null;
    _rivals.clear();
    _memory.clear();
    _study.clear();
    _boards.clear();
    _tools.clear();
    _invited.clear();
    _crew.clear();
    _crewParty = null;
    _loungeGames.clear();
    _tableNotes.clear();
    _botGame = null;
    _kept.clear();
    _tips.clear();
    _bosses = _late = 0;
    _tourneys.clear();
    _freeroll = null;
    _owned.clear();
    _back = CardBack.classic;
    _felt = TableFelt.classic;
    _dice = DiceStyle.classic;
    _chips = ChipStyle.classic;
    _looks.clear();
    _deal = null;
    _poker = PokerVariant.holdem;
    _setsDone.clear();
    _day = null;
    _dailyProgress = [0, 0, 0];
    _dailyClaimed.clear();
    _dailyPlayed.clear();
    _cashChips = null;
    _cashIn = 0;
    _bjRules = const BjRules();
    _bjBlackjacks = 0;
    _bjBest = 0;
    _recentStakes.clear();
    _moderator = false;
    _seatedAt = null;
    _partyScreen = false;
  }

  /// The shared table you're sitting at (`cash:<stake>`, `bj:<table>`), so
  /// reopening the app takes you back to it.
  String? get seatedAt => _seatedAt;
  String? _seatedAt;
  set seatedAt(String? v) {
    // Saved quietly: nothing on screen shows it (and tables set it as they
    // open, mid-build).
    if (v == _seatedAt) return;
    _seatedAt = v;
    _save();
  }

  /// On the party screen when the app last closed: it opens again there.
  bool get partyScreen => _partyScreen;
  var _partyScreen = false;
  set partyScreen(bool v) {
    if (v == _partyScreen) return;
    _partyScreen = v;
    _save();
  }

  bool get inDebt => balance < 0;

  // --- Achievements and rivals (Hold'em against bots) -------------------------

  final Map<Achievement, int> _earned = {};

  /// When each achievement was earned (ms since epoch).
  Map<Achievement, int> get earned => Map.unmodifiable(_earned);

  /// Earns [a] (paying its reward); true the first time (show it off),
  /// false after.
  bool earn(Achievement a) {
    if (_earned.containsKey(a)) return false;
    _change(() => _earned[a] = DateTime.now().millisecondsSinceEpoch);
    bonus('holdem', a.reward);
    return true;
  }

  // --- The notebook: every game's record, who you've met, feats, streak ----

  final notebook = Notebook();

  /// Writes a finished game down (your record, rank and mastery, the
  /// players' notes) and pays for a mastery layer it cleared.
  List<GameFeat> recordGame(GameRecap game) {
    if (game.earned case final done?) return done;
    late List<GameFeat> earned;
    _change(() {
      earned = notebook.write(game, also: game.allFeats);
      if (game.study case final s?) _study[game.gameId] = s;
    });
    game.earned = earned;
    if (game.you != null) {
      game.note =
          runNote(game.title, streak: notebook.record(game.gameId).streak, run: notebook.run) ??
          LateNight.note(DateTime.now());
    }
    // (A win with friends may be the moment to ask for a rating.)
    RateMoment.finished(this, game);
    // (Feats are only kept for Play Games and Game Center now; what a game
    // is worth beyond its stake is its mastery.)
    bonus(game.gameId, game.mastery?.reward ?? 0);
    return earned;
  }

  /// A hand at a poker cash table, for your rank ([Notebook.cashHand]).
  void cashHand(double won, double table, String? id) =>
      _change(() => notebook.cashHand('holdem', won, table, id: id));

  /// Leaving a lounge game for good, still in it: everyone finished ahead.
  void leftLounge({required int bots, required Difficulty d}) =>
      _change(() => notebook.walkedOut('holdem', bots: bots, d: d));

  /// Opening the app on a new day: the daily streak's reward (paid), or
  /// null if already had today.
  int? dailyCheckIn([DateTime? now]) {
    int? reward;
    _change(() => reward = notebook.checkIn(now ?? DateTime.now()));
    if (reward case final r? when r > 0) {
      _change(() {
        _claims['visit-${notebook.lastDay}'] = r;
        stats('daily').net += r;
      });
    }
    return reward;
  }

  final Map<String, StudyNotes> _study = {};

  /// What the Extra Hard bots have noticed about how you play [gameId]
  /// (BS, Liar's Dice and Goofspiel; empty at first).
  StudyNotes study(String gameId) => _study[gameId] ?? StudyNotes();

  final Map<String, ({int wins, int losses})> _rivals = {};

  /// Your record against each rival bot (by name): games you finished
  /// ahead of them / behind them.
  ({int wins, int losses}) rivalRecord(String name) => _rivals[name] ?? (wins: 0, losses: 0);

  Map<String, ({int wins, int losses})> get rivals => Map.unmodifiable(_rivals);

  void rivalResult(String name, {required bool won}) {
    final r = rivalRecord(name);
    _change(
      () => _rivals[name] = won ? (wins: r.wins + 1, losses: r.losses) : (wins: r.wins, losses: r.losses + 1),
    );
  }

  // --- What rivals and bosses remember of you ---------------------------------

  final Map<String, ReadMemory> _memory = {};

  /// How [name] (a rival or boss) remembers you playing.
  ReadMemory memoryOf(String name) => _memory[name] ?? ReadMemory();

  /// After a game with [name]: what it saw you do this game joins what it
  /// remembers (older games fading).
  void remember(String name, PlayerReads game) {
    if (game.hands == 0) return;
    _change(() => _memory[name] = memoryOf(name).remember(game));
  }

  // --- Tabletop: scoreboards kept on this phone --------------------------------

  /// Scoreboards on this phone (the Score counter), newest first.
  final List<Map<String, Object?>> _boards = [];

  List<Map<String, Object?>> get scoreBoards => List.unmodifiable(_boards);

  /// Saves a board under [id] (moved to the front); null removes it.
  void saveScoreBoard(String id, Map<String, Object?>? board) {
    _boards.removeWhere((b) => b['id'] == id);
    if (board != null) _boards.insert(0, {...board, 'id': id});
    while (_boards.length > 12) {
      _boards.removeLast();
    }
    _save();
  }

  /// Tabletop tools' saved state (team names, the chip bank), by tool.
  final Map<String, Map<String, Object?>> _tools = {};

  Map<String, Object?>? toolState(String tool) => _tools[tool];

  void saveToolState(String tool, Map<String, Object?>? state) {
    if (state == null) {
      _tools.remove(tool);
    } else {
      _tools[tool] = state;
    }
    _save();
  }

  // --- Whom you invite -----------------------------------------------------------

  /// How often you've invited each friend, and when last (uid -> [count,
  /// ms]): quick invites put the usual ones first. This phone's only (not
  /// synced).
  final Map<String, List<int>> _invited = {};

  int invitedCount(String uid) => _invited[uid]?.first ?? 0;
  int invitedAt(String uid) => _invited[uid]?.last ?? 0;

  /// You invited [uid] (saved; no rebuild, so the invites don't jump
  /// round under your finger).
  void invitedFriend(String uid, {DateTime? now}) {
    _invited[uid] = [invitedCount(uid) + 1, (now ?? DateTime.now()).millisecondsSinceEpoch];
    _save();
  }

  // --- The crew: who you last shared a party with --------------------------

  /// The people in the last party you were in with someone (this device
  /// only, like the invite counts): home offers them again in one tap.
  List<CrewMate> get crew => List.unmodifiable(_crew);
  final List<CrewMate> _crew = [];
  String? _crewParty;

  /// You're in [partyId] with [others]: they're the crew (added to, while
  /// it's the same party: someone leaving early stays in it). Saved only
  /// when it changes.
  void rememberCrew(String partyId, List<CrewMate> others) {
    final next = [
      if (_crewParty == partyId)
        for (final m in _crew)
          if (!others.any((o) => o.uid == m.uid)) m,
      ...others,
    ];
    final same =
        _crewParty == partyId &&
        next.length == _crew.length &&
        [for (final (i, m) in next.indexed) m.same(_crew[i])].every((x) => x);
    if (same) return;
    _crewParty = partyId;
    _crew
      ..clear()
      ..addAll(next.take(5));
    _save();
    notifyListeners();
  }

  /// Not them again (the row's ✕).
  void forgetCrew() {
    if (_crew.isEmpty) return;
    _crew.clear();
    _crewParty = null;
    _save();
    notifyListeners();
  }

  // --- The lounge: Boss Tables and tournaments --------------------------------

  /// The boss table and the tournament in progress (`bosses`,
  /// `tournament`, and the same `.draw` for five-card draw's; saved after
  /// every hand), so closing the app doesn't lose them. One of each: a boss
  /// waiting doesn't keep you out of a tournament.
  final _loungeGames = <String, Map<String, Object?>>{};

  /// The game of [kind] left mid-way; without one, whichever there is.
  Map<String, Object?>? loungeGame([String? kind]) =>
      kind == null ? _loungeGames.values.firstOrNull : _loungeGames[kind];

  /// Saves (or with null clears) the [kind] of lounge game in progress.
  void saveLoungeGame(String kind, Map<String, Object?>? game) {
    game == null ? _loungeGames.remove(kind) : _loungeGames[kind] = game;
    _save();
  }

  /// As saved: one game by itself (as it always was), a tournament beside a
  /// boss table inside it. (Five-card draw's: `loungeDraw`.)
  Map<String, Object?>? get _loungeJson {
    final boss = _loungeGames['bosses'], tourney = _loungeGames['tournament'];
    return boss == null || tourney == null ? boss ?? tourney : {...boss, 'tourney': tourney};
  }

  static const _drawGames = ['bosses.draw', 'tournament.draw'];

  void _readLounge(Map<String, Object?> j) {
    final tourney = (j['tourney'] as Map?)?.cast<String, Object?>();
    for (final game in [
      {...j}..remove('tourney'),
      ?tourney,
    ]) {
      // (A five-card tournament from 1.16, when they shared a place.)
      final draw = ((game['game'] as Map?)?['game']) == PokerVariant.draw.name;
      _loungeGames['${game['tier'] == null ? 'bosses' : 'tournament'}${draw ? '.draw' : ''}'] = game;
    }
  }

  /// What poker tables have noted (everyone's reads, the last hands), by
  /// the game's or table's key: with a game picked up again. Stays on this
  /// device; the last few tables only.
  final _tableNotes = <String, Map<String, Object?>>{};
  static const _tablesNoted = 6;

  Map<String, Object?>? tableNotes(String key) => _tableNotes[key];

  void noteTable(String key, Map<String, Object?>? notes) {
    _tableNotes.remove(key);
    if (notes != null) _tableNotes[key] = notes;
    while (_tableNotes.length > _tablesNoted) {
      _tableNotes.remove(_tableNotes.keys.first);
    }
    _save();
  }

  // --- A bot game in progress -------------------------------------------------

  /// The bot game being played (saved after every move: `BotGameSlot`),
  /// so reopening the app picks it up where it was. This device only: its
  /// stake came off this device's balance. Cleared when it's settled.
  Map<String, Object?>? _botGame;

  Map<String, Object?>? get botGame => _botGame;

  /// Saves (or with null clears) the bot game in progress.
  void saveBotGame(Map<String, Object?>? game) {
    if (game == null && _botGame == null) return;
    _botGame = game;
    _save();
  }

  /// Games against bots you left for later, by game (newest last), each as
  /// [botGame] had it, its stake still riding. Home's "Jump back in" and
  /// the game's own page offer them. This device only, as [botGame].
  Map<String, Map<String, Object?>> get kept => Map.unmodifiable(_kept);
  final _kept = <String, Map<String, Object?>>{};

  /// The game in progress goes on the shelf for later ([kept]). False:
  /// there's none of [gameId] to keep.
  bool keepBotGame(String gameId) {
    final save = _botGame;
    if (save == null || save['game'] != gameId) return false;
    _change(() {
      _kept
        ..remove(gameId)
        ..[gameId] = save;
      _botGame = null;
    });
    return true;
  }

  /// Takes the kept [gameId] back off the shelf, as the game in progress.
  bool takeUpKept(String gameId) {
    final save = _kept[gameId];
    if (save == null) return false;
    _change(() {
      _kept.remove(gameId);
      _botGame = save;
    });
    return true;
  }

  /// Ends the kept [gameId] without finishing it: a loss, like leaving.
  void dropKept(String gameId) {
    final save = _kept[gameId];
    if (save == null) return;
    _change(() {
      _kept.remove(gameId);
      _walkedOut(save);
    });
    settle(
      gameId: gameId,
      stake: save['stake'] as int? ?? 0,
      outcome: Outcome.loss,
      opponents: save['opponents'] as int? ?? 1,
      difficulty: Difficulty.values.asNameMap()[save['difficulty']] ?? Difficulty.normal,
    );
  }

  /// A game settled: it's no longer one to pick up again.
  void _settledBotGame(String gameId) {
    if (_botGame?['game'] == gameId) _botGame = null;
  }

  /// One-time explainers already shown (`bs.ghost`, `bs.feed`, …).
  final Set<String> _tips = {};

  /// Whether the explainer [id] has been shown on this phone.
  bool sawTip(String id) => _tips.contains(id);

  /// A first open still on the welcome screen: no name yet, nothing played
  /// (the welcome screen shows; the referee hears nothing until it's done,
  /// so Play's test robots and unfinished installs stay off the books).
  bool get newPlayer => !sawTip('welcome') && name == 'You' && notebook.isEmpty;

  /// The explainer [id] has been shown: never again.
  void tipShown(String id) {
    if (_tips.add(id)) _save();
  }

  /// Bosses beaten on the ladder so far (the next one is unlocked).
  int _bosses = 0;
  int get bossesBeaten => _bosses;

  /// You beat boss [rung] (0 = the first): the next one unlocks.
  void bossBeaten(int rung) {
    if (rung + 1 > _bosses) _change(() => _bosses = rung + 1);
  }

  /// The same for the second ladder ([afterHours]).
  int _late = 0;
  int get lateBossesBeaten => _late;
  void lateBossBeaten(int rung) {
    if (rung + 1 > _late) _change(() => _late = rung + 1);
  }

  final Map<String, ({int played, int cashes, int wins, int best})> _tourneys = {};

  /// Your record in the tournament [tier]: entries, top-three finishes,
  /// wins and best place (0: none yet).
  ({int played, int cashes, int wins, int best}) tourneyRecord(String tier) =>
      _tourneys[tier] ?? (played: 0, cashes: 0, wins: 0, best: 0);

  void tourneyResult(String tier, int place) {
    final r = tourneyRecord(tier);
    _change(
      () => _tourneys[tier] = (
        played: r.played + 1,
        cashes: r.cashes + (place <= 3 ? 1 : 0),
        wins: r.wins + (place == 1 ? 1 : 0),
        best: r.best == 0 ? place : min(r.best, place),
      ),
    );
  }

  /// The day (yyyy-mm-dd) you last entered the Daily Freeroll.
  String? _freeroll;

  static String _today() {
    final d = DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// You've had today's Daily Freeroll.
  bool get freerollPlayed => _freeroll == _today();

  void enterFreeroll() => _change(() => _freeroll = _today());

  /// Settles a game whose payout is a prize (tournaments, bosses): [prize]
  /// (all of it, the stake included) goes to your balance. Returns the
  /// change compared to before the stake.
  int settlePrize({required String gameId, required int stake, required int prize}) {
    final st = stats(gameId);
    _change(() {
      st.played++;
      if (prize > stake || (stake == 0 && prize > 0)) {
        st.won++;
      } else if (prize < stake) {
        st.lost++;
      } else {
        st.tied++;
      }
      st.net += prize - stake;
      _unsynced += prize;
      _dailyGame(gameId, won: prize > stake, stake: stake);
    });
    return prize - stake;
  }

  // --- The store -------------------------------------------------------------

  /// Items bought (or worn before the store opened). Free ones are owned
  /// by everyone.
  final Set<String> _owned = {};
  CardBack _back = CardBack.classic;
  TableFelt _felt = TableFelt.classic;
  DiceStyle _dice = DiceStyle.classic;
  ChipStyle _chips = ChipStyle.classic;
  final Set<String> _setsDone = {};

  bool owns(ShopItem item) => item.free || _owned.contains(item.id);
  bool ownsId(String id) {
    final item = Shop.byId[id];
    return item != null && owns(item);
  }

  /// Enough pips (no buying on credit).
  bool canAfford(ShopItem item) => balance >= priceOf(item);

  /// Today's deal, picked the first time it's looked at and kept all day.
  String? _deal;

  /// Something you don't have, cheaper until midnight (null: you have
  /// everything). Still there once bought.
  ShopItem? get deal {
    if (!Shop.deals) return null;
    _rollDay();
    return Shop.byId[_deal ??= Shop.dealFor(_day!, owns)?.id];
  }

  /// What [item] costs you today.
  int priceOf(ShopItem item) => item.free || item != deal ? item.price : Shop.dealPrice(item);

  /// What [items] cost you together.
  int priceOfAll(Iterable<ShopItem> items) => items.fold(0, (sum, i) => sum + priceOf(i));

  CardBack get cardBack => _back;
  TableFelt get felt => _felt;

  set cardBack(CardBack b) => _change(() => CardBack.chosen = _back = b);
  set felt(TableFelt f) => _change(() => TableFelt.chosen = _felt = f);

  DiceStyle get dice => _dice;
  ChipStyle get chipStyle => _chips;
  set dice(DiceStyle d) => _change(() => DiceStyle.chosen = _dice = d);
  set chipStyle(ChipStyle c) => _change(() => ChipStyle.chosen = _chips = c);

  /// Faces put away to wear again: [lookSlots] places, null where empty.
  static const lookSlots = 3;
  final Map<int, Avatar> _looks = {};
  Avatar? look(int slot) => _looks[slot];
  void saveLook(int slot, Avatar? face) =>
      _change(() => face == null ? _looks.remove(slot) : _looks[slot] = face);

  /// The poker the lounge plays (all four ways in): Hold'em or five-card
  /// draw, as you left it.
  PokerVariant _poker = PokerVariant.holdem;
  PokerVariant get poker => _poker;
  set poker(PokerVariant v) {
    if (v != _poker) _change(() => PokerRoom.chosen = _poker = v);
  }

  /// Sets you've finished (their badges).
  List<Collection> get collectionsDone => [
    for (final c in Shop.collections)
      if (_setsDone.contains(c.id)) c,
  ];

  /// How many of [c]'s items you own.
  int ownedIn(Collection c) => c.items.where(ownsId).length;

  /// Buys [item] (and puts it on, unless not [wear]). Returns the sets it
  /// finished (their prizes paid), or null if it can't be bought.
  List<Collection>? buy(ShopItem item, {bool wear = true}) {
    if (owns(item) || !canAfford(item)) return null;
    final price = priceOf(item);
    final done = _own(item, price);
    if (wear) this.wear(item);
    return done;
  }

  /// [item] is yours, for [price]; the sets it finishes pay out.
  List<Collection> _own(ShopItem item, int price) {
    final done = <Collection>[];
    _change(() {
      _unsynced -= price;
      _owned.add(item.id);
      for (final c in Shop.collections) {
        if (!_setsDone.contains(c.id) && c.items.every(ownsId)) {
          _setsDone.add(c.id);
          _unsynced += c.prize;
          done.add(c);
        }
      }
    });
    return done;
  }

  /// A present a friend sent ([gift]: its id), kept at once; not put on.
  /// Answers whether you had it already (then the giver's pips go back):
  /// the same answer however often it's asked, so a present whose thanks
  /// got lost on the way is neither kept twice nor paid back wrongly.
  bool receive(ShopItem item, String gift) {
    if (sawTip('gift.$gift')) return false;
    if (sawTip('gifthad.$gift')) return true;
    final had = owns(item);
    tipShown(had ? 'gifthad.$gift' : 'gift.$gift');
    if (!had) _own(item, 0);
    return had;
  }

  /// The Gameplay shelf: bought once, kept with everything else you own.
  bool ownsGameplay(GameplayItem item) => _owned.contains(item.key);

  /// Buys [item]; false if it's yours already or you're short.
  bool buyGameplay(GameplayItem item) {
    if (ownsGameplay(item) || balance < item.price || !meets(item)) return false;
    _change(() {
      _unsynced -= item.price;
      _owned.add(item.key);
    });
    return true;
  }

  /// The Extra Hard bots are yours.
  bool get hasExtraHard => ownsGameplay(extraHard);

  /// The second round of bosses ([afterHours]), and ranks on show
  /// ([rankings]: kept from the first game, seen once it's bought).
  bool get hasAfterHours => ownsGameplay(afterHours);
  bool get hasRanks => ownsGameplay(rankings);

  /// Whether [item] can be bought, pips aside.
  bool meets(GameplayItem item) => Developer.grantAll.value || item.needs(this).every((n) => n.done);

  /// Debug: [item] goes back on the shelf.
  void giveBack(GameplayItem item) => _change(() => _owned.remove(item.key));

  /// Your face as others get it: your ranks come along, once they're yours
  /// to show.
  Map<String, Object?> get shownFace => {
    ..._avatar.toJson(),
    if (hasRanks)
      'ranks': {
        for (final MapEntry(:key, :value) in notebook.records.entries)
          if (value.rating.placed) key: value.rating.shown,
      },
  };

  /// You left a bot game before its end ([game]: its save, if it had got
  /// going): a loss for the rank too.
  void _walkedOut(Map<String, Object?>? game) {
    if (game == null) return;
    notebook.walkedOut(
      '${game['game']}',
      bots: game['opponents'] as int? ?? 1,
      d: Difficulty.values.asNameMap()[game['difficulty']] ?? Difficulty.normal,
    );
  }

  /// Leaving the game in progress (before its stake is settled).
  void walkOut(String gameId) {
    if (_botGame?['game'] == gameId) _walkedOut(_botGame);
  }

  bool buyExtraHard() => buyGameplay(extraHard);

  /// Puts on an item you own.
  void wear(ShopItem item) {
    if (!owns(item)) return;
    switch (item.kind) {
      case ItemKind.face:
        avatar = _avatar.withPart(item.part!, item.value!);
      case ItemKind.back:
        cardBack = item.back!;
      case ItemKind.felt:
        felt = item.felt!;
      case ItemKind.dice:
        dice = item.dice!;
      case ItemKind.chips:
        chipStyle = item.chips!;
      case ItemKind.music:
        music = item.track;
    }
  }

  /// Wearing [item] now.
  bool wearing(ShopItem item) => switch (item.kind) {
    ItemKind.face => _avatar.partValue(item.part!) == item.value,
    ItemKind.back => _back == item.back,
    ItemKind.felt => _felt == item.felt,
    ItemKind.dice => _dice == item.dice,
    ItemKind.chips => _chips == item.chips,
    ItemKind.music => _music == item.track,
  };

  // --- Daily challenges --------------------------------------------------------

  String? _day;
  List<int> _dailyProgress = [0, 0, 0];
  final Set<int> _dailyClaimed = {};
  final Set<String> _dailyPlayed = {};

  void _rollDay() {
    final today = _today();
    if (_day == today) return;
    _day = today;
    _deal = null;
    _dailyProgress = [0, 0, 0];
    _dailyClaimed.clear();
    _dailyPlayed.clear();
  }

  /// Today's three challenges.
  List<Challenge> get daily => Challenge.forDay(_today());

  /// How far along challenge [i] is (capped at its goal).
  int dailyProgress(int i) {
    _rollDay();
    return min(_dailyProgress[i], daily[i].goal);
  }

  bool dailyDone(int i) => dailyProgress(i) >= daily[i].goal;
  bool dailyClaimed(int i) {
    _rollDay();
    return _dailyClaimed.contains(i);
  }

  /// Challenges finished and waiting to be collected.
  int get dailyReady => [0, 1, 2].where((i) => dailyDone(i) && !dailyClaimed(i)).length;

  /// Collects a finished challenge's reward.
  bool claimDaily(int i) {
    if (!dailyDone(i) || dailyClaimed(i)) return false;
    _change(() {
      _dailyClaimed.add(i);
      _claims['daily-${_today()}-$i'] = daily[i].reward;
    });
    return true;
  }

  void _dailyGame(String gameId, {required bool won, required int stake, Difficulty? difficulty}) {
    _rollDay();
    if (gameId != 'blackjack') _dailyPlayed.add(gameId);
    final today = daily;
    for (var i = 0; i < 3; i++) {
      final c = today[i];
      if (c.kind == ChallengeKind.variety) {
        _dailyProgress[i] = _dailyPlayed.length;
      } else {
        _dailyProgress[i] += c.progress(gameId: gameId, won: won, stake: stake, difficulty: difficulty);
      }
    }
  }

  // --- Cash tables (local) ----------------------------------------------------

  /// At a local cash table: the chips in front of you and what you've put
  /// in so far. Kept on every change, so closing the app mid-session
  /// still cashes you out next time.
  int? _cashChips;
  int _cashIn = 0;

  /// At a local cash table now.
  bool get atCashTable => _cashChips != null;

  /// Your chips at the local cash table (null: not at one).
  int? get cashTableChips => _cashChips;

  /// Sits down or tops up with [pips] from your balance.
  void cashIn(int pips) {
    if (pips <= 0) return;
    _change(() {
      _unsynced -= pips;
      _cashIn += pips;
      _cashChips = (_cashChips ?? 0) + pips;
    });
  }

  /// Your chips at the table after a hand.
  void cashChips(int stack) {
    if (_cashChips == null || _cashChips == stack) return;
    _cashChips = stack;
    _save();
  }

  /// Stands up with [stack]: it goes back to your balance. Returns what
  /// the session won (or lost).
  int cashOut(int stack) {
    if (_cashChips == null) return 0;
    final net = stack - _cashIn;
    _change(() {
      _unsynced += stack;
      stats('cash').net += net;
      stats('cash').played++;
      if (net > 0) stats('cash').won++;
      _cashChips = null;
      _cashIn = 0;
      if (_botGame?['game'] == 'cash') _botGame = null;
    });
    return net;
  }

  // --- Table games bet straight from the balance (Blackjack) ---------------

  BjRules _bjRules = const BjRules();
  int _bjBlackjacks = 0, _bjBest = 0;

  /// Your house rules at the blackjack tables.
  BjRules get bjRules => _bjRules;
  set bjRules(BjRules r) => _change(() => _bjRules = r);

  /// Blackjacks dealt to you, and your biggest win in a round.
  int get bjBlackjacks => _bjBlackjacks;
  int get bjBest => _bjBest;

  /// A blackjack round's over for you (the payout's already in).
  void bjRound({required bool blackjack, required int net}) {
    if (!blackjack && net <= _bjBest) return;
    _change(() {
      if (blackjack) _bjBlackjacks++;
      _bjBest = max(_bjBest, net);
    });
  }

  /// Puts [pips] on the table from your balance (a bet, a double, a split).
  void wager(int pips) {
    if (pips <= 0) return;
    _change(() => _unsynced -= pips);
  }

  /// A round's over: [back] of the [staked] pips come back (0 = lost,
  /// staked = push, more = won). Counts in [gameId]'s stats.
  void payout(String gameId, {required int staked, required int back}) {
    _change(() {
      _unsynced += back;
      final st = stats(gameId);
      st.played++;
      if (back > staked) {
        st.won++;
      } else if (back < staked) {
        st.lost++;
      } else {
        st.tied++;
      }
      st.net += back - staked;
      _dailyGame(gameId, won: back > staked, stake: staked);
    });
  }

  /// An online blackjack round: the referee moved the pips (they arrive
  /// with the wallet); this keeps the stats and today's challenges.
  void payoutStats(String gameId, {required int staked, required int back}) {
    _change(() {
      final st = stats(gameId);
      st.played++;
      if (back > staked) {
        st.won++;
      } else if (back < staked) {
        st.lost++;
      } else {
        st.tied++;
      }
      st.net += back - staked;
      _dailyGame(gameId, won: back > staked, stake: staked);
    });
  }

  /// Debug menu: your balance becomes [amount] (sent to the server like a
  /// bot game's result, so it sticks online too).
  void setBalance(int amount) => _change(() => _unsynced += amount - balance);

  /// Extra pips won in a game (a bounty), on top of the stake's result.
  void bonus(String gameId, int pips) {
    if (pips <= 0) return;
    _change(() {
      _unsynced += pips;
      stats(gameId).net += pips;
    });
  }

  /// Games finished, all of them together.
  int get gamesPlayed => _stats.values.fold(0, (n, s) => n + s.played);

  GameStats stats(String gameId) => _stats.putIfAbsent(gameId, GameStats.new);

  /// Your face at the tables.
  Persona get persona => Persona.you(name: _name, avatar: _avatar);

  set name(String v) => _change(() => _name = v.trim().isEmpty ? 'You' : v.trim());
  set avatar(Avatar v) => _change(() => _avatar = v);
  set currency(CurrencyChoice v) => _change(() => _currency = v);
  set theme(ThemeChoice v) => _change(() => _theme = v);
  set pokerOdds(bool v) => _change(() => _pokerOdds = v);

  String money(int amount) => _currency.format(amount);

  /// Most you can stake now: your balance, or 1 on credit when you're out.
  int get maxStake => balance > 0 ? balance : 1;

  /// Win for [stake] against [opponents] at [difficulty] (the profit; the
  /// stake comes back on top).
  static int winnings(int stake, int opponents, Difficulty difficulty) {
    if (stake <= 0) return 0;
    final rate = switch (difficulty) {
      // A bit over even money on Normal: an average player comes out
      // ahead (the time spent playing is the cost); Hard pays for skill.
      Difficulty.easy => 0.6,
      Difficulty.normal => 1.25,
      Difficulty.hard => 1.75,
      Difficulty.extraHard => 2.5,
    };
    // 2^40 as a literal: `1 << 40` is 0 on the web.
    return (stake * opponents * rate).floor().clamp(1, 1099511627776);
  }

  /// Takes the stake as a game starts. Returns the stake actually taken
  /// (capped at [maxStake]).
  int placeStake(int stake) {
    final s = stake.clamp(0, maxStake);
    if (s > 0) {
      _change(() {
        _unsynced -= s;
        _recentStakes
          ..add(s)
          ..removeRange(0, max(0, _recentStakes.length - 3));
      });
    }
    return s;
  }

  /// Your last few stakes (newest last), for the preview's quick amounts.
  final List<int> _recentStakes = [];

  /// Two quick stakes for the preview, from your last three: a round
  /// number a little under their average, and double it (10 and 20 to
  /// start with).
  (int, int) get stakeSuggestions {
    if (_recentStakes.isEmpty) return (10, 20);
    final avg = _recentStakes.reduce((a, b) => a + b) / _recentStakes.length;
    final low = roundStake(avg * 0.8);
    return (low, low * 2);
  }

  /// The nearest round amount to [x]: 1, 2, 5, 10, 20, 25, 50, 100, 200,
  /// 250, 500, 1,000…
  static int roundStake(double x) {
    if (x <= 1) return 1;
    var best = 1;
    for (var p = 1; p <= 100000000; p *= 10) {
      for (final m in const [1, 2, 2.5, 5]) {
        final v = (p * m).round();
        if (v < 1 || (m == 2.5 && p < 10)) continue;
        if ((v - x).abs() < (best - x).abs()) best = v;
      }
    }
    return best;
  }

  /// Settles a finished game. Returns what changed your balance compared
  /// to before the stake: +winnings, 0 (tie / free), or -stake. Online,
  /// [paid] is that change as the server made it (it moves the pips; this
  /// only keeps the stats).
  int settle({
    required String gameId,
    required int stake,
    required Outcome outcome,
    required int opponents,
    required Difficulty difficulty,
    int? paid,
  }) {
    final st = stats(gameId);
    if (paid == null) _settledBotGame(gameId);
    st.played++;
    var delta = 0;
    switch (outcome) {
      case Outcome.win:
        st.won++;
        delta = paid ?? winnings(stake, opponents, difficulty);
        if (paid == null) _unsynced += stake + delta;
      case Outcome.tie:
        st.tied++;
        delta = paid ?? 0;
        if (paid == null) _unsynced += stake;
      case Outcome.loss:
        st.lost++;
        delta = paid ?? -stake;
    }
    st.net += delta;
    _dailyGame(gameId, won: outcome == Outcome.win, stake: stake, difficulty: difficulty);
    _save();
    notifyListeners();
    return delta;
  }

  void _change(VoidCallback f) {
    f();
    _save();
    notifyListeners();
  }

  void _read() {
    final raw = _store.load();
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _name = j['name'] as String? ?? _name;
      final face = j['face'];
      if (face is Map<String, dynamic>) _avatar = Avatar.fromJson(face);
      // Whatever you wore before the store opened is yours.
      final owned = j['owned'];
      if (owned is List) {
        _owned.addAll(owned.whereType<String>());
      } else {
        _owned.addAll(Shop.idsOf(_avatar));
      }
      _back = CardBack.values.asNameMap()[j['back']] ?? CardBack.classic;
      _felt = TableFelt.values.asNameMap()[j['felt']] ?? TableFelt.classic;
      _dice = DiceStyle.values.asNameMap()[j['dice']] ?? DiceStyle.classic;
      _chips = ChipStyle.values.asNameMap()[j['chips']] ?? ChipStyle.classic;
      if (j['looks'] case final Map<String, Object?> looks) {
        for (final MapEntry(:key, :value) in looks.entries) {
          final slot = int.tryParse(key);
          if (slot != null && value is Map<String, dynamic>) _looks[slot] = Avatar.fromJson(value);
        }
      }
      _poker = PokerVariant.values.asNameMap()[j['poker']] ?? PokerVariant.holdem;
      final sets = j['sets'];
      if (sets is List) _setsDone.addAll(sets.whereType<String>());
      final day = j['daily'];
      if (day is Map && day['d'] is String) {
        _day = day['d'] as String;
        _deal = day['s'] as String?;
        final p = day['p'];
        if (p is List && p.length == 3 && p.every((x) => x is int)) _dailyProgress = p.cast<int>().toList();
        _dailyClaimed.addAll((day['c'] as List? ?? const []).whereType<int>());
        _dailyPlayed.addAll((day['g'] as List? ?? const []).whereType<String>());
      }
      _base = j['balance'] as int? ?? startingBalance;
      _unsynced = j['unsynced'] as int? ?? 0;
      _synced = j['wallet'] as bool? ?? false;
      if (j['claims'] case final Map<Object?, Object?> c) {
        for (final e in c.entries) {
          if (e.value case final int pips) _claims['${e.key}'] = pips;
        }
      }
      final sending = j['sending'];
      if (sending is Map && sending['id'] is String && sending['d'] is int) {
        _sending = (id: sending['id'] as String, delta: sending['d'] as int);
      }
      _currency = CurrencyChoice.values.asNameMap()[j['currency']] ?? CurrencyChoice.pips;
      _theme = ThemeChoice.values.asNameMap()[j['theme']] ?? ThemeChoice.system;
      _partyId = j['party'] as String?;
      _moderator = j['mod'] == true;
      _seatedAt = j['seatedAt'] as String?;
      _partyScreen = j['partyScreen'] == true;
      _pokerOdds = j['odds'] as bool? ?? true;
      _keepPlaying = j['keepPlaying'] as bool? ?? true;
      _turnPush = j['turnPush'] as bool? ?? true;
      _readUi(j['ui']);
      _sound = j['sound'] as bool? ?? true;
      _volume = (j['volume'] as num?)?.toDouble() ?? 0.8;
      _music = j['music'] == 'off' ? null : Track.values.asNameMap()[j['music']] ?? newMusic;
      _musicVolume = (j['musicVolume'] as num?)?.toDouble() ?? 0.5;
      _track = Track.values.asNameMap()[j['track']] ?? _music ?? Track.lounge;
      ((j['at'] as Map?) ?? const {}).forEach((k, v) {
        if (v is int) _at['$k'] = v;
      });
      final left = j['left'] as Map<String, dynamic>? ?? {};
      left.forEach((k, v) {
        if (v is Map && v['g'] is String && v['s'] is int) {
          _leftGames[k] = (game: v['g'] as String, stake: v['s'] as int);
        }
      });
      final earned = j['ach'] as Map<String, dynamic>? ?? {};
      final byName = Achievement.values.asNameMap();
      earned.forEach((k, v) {
        if (byName[k] case final a? when v is int) _earned[a] = v;
      });
      final rivals = j['rivals'] as Map<String, dynamic>? ?? {};
      rivals.forEach((k, v) {
        if (v is List && v.length == 2 && v[0] is int && v[1] is int) {
          _rivals[k] = (wins: v[0] as int, losses: v[1] as int);
        }
      });
      final memory = j['memory'] as Map<String, dynamic>? ?? {};
      memory.forEach((k, v) => _memory[k] = ReadMemory.fromJson(v));
      ((j['study'] as Map?) ?? const {}).forEach((k, v) {
        if (StudyNotes.fromJson(v) case final s?) _study['$k'] = s;
      });
      final lounge = j['lounge'];
      if (lounge is Map<String, dynamic>) _readLounge(lounge);
      final draws = j['loungeDraw'];
      if (draws is Map) {
        for (final k in _drawGames) {
          if (draws[k] case final Map<String, dynamic> g) _loungeGames[k] = g;
        }
      }
      ((j['notes'] as Map?) ?? const {}).forEach(
        (k, v) => _tableNotes['$k'] = (v as Map).cast<String, Object?>(),
      );
      final bot = j['botGame'];
      if (bot is Map<String, dynamic>) _botGame = bot;
      ((j['kept'] as Map?) ?? const {}).forEach((k, v) {
        if (v is Map<String, dynamic>) _kept['$k'] = v;
      });
      ((j['tools'] as Map?) ?? const {}).forEach((k, v) {
        if (v is Map<String, dynamic>) _tools['$k'] = v;
      });
      ((j['invited'] as Map?) ?? const {}).forEach((k, v) {
        if (v is List && v.length == 2 && v.every((n) => n is int)) _invited['$k'] = [...v.cast<int>()];
      });
      if (j['crew'] case {'party': final String id, 'who': final List<Object?> who}) {
        _crewParty = id;
        _crew.addAll([for (final m in who) ?CrewMate.fromJson(m)]);
      }
      for (final b in (j['boards'] as List?) ?? const []) {
        if (b is Map<String, dynamic>) _boards.add(b);
      }
      _bosses = j['bosses'] as int? ?? 0;
      _late = j['late'] as int? ?? 0;
      _tips.addAll(((j['tips'] as List?) ?? const []).whereType<String>());
      final tourneys = j['tourneys'] as Map<String, dynamic>? ?? {};
      tourneys.forEach((k, v) {
        if (v is List && v.length == 4 && v.every((x) => x is int)) {
          _tourneys[k] = (played: v[0] as int, cashes: v[1] as int, wins: v[2] as int, best: v[3] as int);
        }
      });
      _freeroll = j['freeroll'] as String?;
      _recentStakes.addAll(((j['stakes'] as List?) ?? const []).whereType<int>());
      _bjRules = BjRules.fromJson(j['bjRules']);
      final bj = j['bj'];
      if (bj is List && bj.length == 2 && bj.every((x) => x is int)) {
        _bjBlackjacks = bj[0] as int;
        _bjBest = bj[1] as int;
      }
      _cashChips = j['cashChips'] as int?;
      notebook.load(j['book']);
      _cashIn = j['cashIn'] as int? ?? 0;
      final stats = j['stats'] as Map<String, dynamic>? ?? {};
      stats.forEach((k, v) => _stats[k] = GameStats.fromJson(v as Map<String, dynamic>));
    } on Object {
      // A damaged save starts fresh rather than crashing.
    }
  }

  void _save() => _store.save(jsonEncode(_saved()));

  /// A copy kept nowhere, for watching a party game: the game's stats,
  /// results and feats land on it, never on you. Your name, face and looks
  /// come along (making it sets the chosen card back and felt: the same).
  Account sandbox() {
    final j = _toJson()
      ..remove('cashChips')
      ..remove('cashIn')
      ..remove('botGame')
      ..remove('kept')
      ..remove('notes');
    return Account(store: MemoryStore()..data = jsonEncode(j));
  }

  /// The account as saved, its choices' change times stamped.
  Map<String, Object?> _saved() {
    final j = _toJson();
    _stamp(j);
    return {
      ...j,
      if (_at.isNotEmpty) ProfileMerge.stamps: {..._at},
    };
  }

  Map<String, Object?> _toJson() => {
    'name': _name,
    'face': _avatar.toJson(),
    'owned': [..._owned],
    if (_back != CardBack.classic) 'back': _back.name,
    if (_felt != TableFelt.classic) 'felt': _felt.name,
    if (_dice != DiceStyle.classic) 'dice': _dice.name,
    if (_chips != ChipStyle.classic) 'chips': _chips.name,
    if (_looks.isNotEmpty) 'looks': {for (final e in _looks.entries) '${e.key}': e.value.toJson()},
    if (_poker != PokerVariant.holdem) 'poker': _poker.name,
    if (_setsDone.isNotEmpty) 'sets': [..._setsDone],
    if (_day != null)
      'daily': {
        'd': _day,
        'p': _dailyProgress,
        'c': [..._dailyClaimed],
        'g': [..._dailyPlayed],
        's': ?_deal,
      },
    'balance': _base,
    if (_unsynced != 0) 'unsynced': _unsynced,
    if (_synced) 'wallet': true,
    if (_sending case final s?) 'sending': {'id': s.id, 'd': s.delta},
    if (_claims.isNotEmpty) 'claims': _claims,
    'currency': _currency.name,
    'theme': _theme.name,
    'stats': {for (final e in _stats.entries) e.key: e.value.toJson()},
    'party': ?_partyId,
    if (_moderator) 'mod': true,
    'seatedAt': ?_seatedAt,
    if (_partyScreen) 'partyScreen': true,
    if (!_pokerOdds) 'odds': false,
    if (!_keepPlaying) 'keepPlaying': false,
    if (!_turnPush) 'turnPush': false,
    if (_ui.isNotEmpty) 'ui': _ui,
    if (!_sound) 'sound': false,
    'volume': _volume,
    'music': _music?.name ?? 'off',
    'track': _track.name,
    'musicVolume': _musicVolume,
    if (_earned.isNotEmpty) 'ach': {for (final e in _earned.entries) e.key.name: e.value},
    if (_rivals.isNotEmpty)
      'rivals': {
        for (final e in _rivals.entries) e.key: [e.value.wins, e.value.losses],
      },
    if (_memory.isNotEmpty) 'memory': {for (final e in _memory.entries) e.key: e.value.toJson()},
    if (_study.isNotEmpty) 'study': {for (final e in _study.entries) e.key: e.value.toJson()},
    'lounge': ?_loungeJson,
    if (_drawGames.any(_loungeGames.containsKey))
      'loungeDraw': {for (final k in _drawGames) k: ?_loungeGames[k]},
    if (_tableNotes.isNotEmpty) 'notes': _tableNotes,
    'botGame': ?_botGame,
    if (_kept.isNotEmpty) 'kept': _kept,
    if (_boards.isNotEmpty) 'boards': _boards,
    if (_tools.isNotEmpty) 'tools': _tools,
    if (_invited.isNotEmpty) 'invited': _invited,
    if (_crew.isNotEmpty)
      'crew': {
        'party': _crewParty,
        'who': [for (final m in _crew) m.toJson()],
      },
    if (_bosses > 0) 'bosses': _bosses,
    if (_late > 0) 'late': _late,
    if (_tips.isNotEmpty) 'tips': [..._tips],
    if (_tourneys.isNotEmpty)
      'tourneys': {
        for (final e in _tourneys.entries)
          e.key: [e.value.played, e.value.cashes, e.value.wins, e.value.best],
      },
    'freeroll': ?_freeroll,
    if (_recentStakes.isNotEmpty) 'stakes': _recentStakes,
    if (_bjRules != const BjRules()) 'bjRules': _bjRules.toJson(),
    if (!notebook.isEmpty) 'book': notebook.toJson(),
    if (_bjBlackjacks > 0 || _bjBest > 0) 'bj': [_bjBlackjacks, _bjBest],
    'cashChips': ?_cashChips,
    if (_cashChips != null) 'cashIn': _cashIn,
    'left': {
      for (final e in _leftGames.entries) e.key: {'g': e.value.game, 's': e.value.stake},
    },
  };
}

class AccountScope extends LiveScope<Account> {
  const AccountScope({super.key, required Account account, super.live, required super.child})
    : super(notifier: account);

  /// The account, rebuilding [context] when it changes.
  static Account of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountScope>()!.notifier!;

  /// The account without listening (for callbacks and game start / end).
  static Account read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AccountScope>()!.notifier!;

  /// Like [of], or null outside the app (screens tested on their own).
  static Account? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountScope>()?.notifier;

  /// Like [read], or null outside the app (screens tested on their own).
  static Account? maybeRead(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AccountScope>()?.notifier;
}
