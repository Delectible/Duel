import 'dart:async';

import 'core/session/auto_skip.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/account/account.dart';
import 'core/account/prefs_store.dart';
import 'core/app_info.dart';
import 'core/debug/diagnostics.dart';
import 'core/debug/developer.dart';
import 'core/debug/frames.dart';
import 'core/debug/performance_screen.dart';
import 'features/friends/friends_screen.dart';
import 'features/party/party_screen.dart';
import 'features/preview/game_preview_screen.dart';
import 'features/profile/profile_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/store/store_screen.dart';
import 'features/tabletop/scorer/scorer_screen.dart';
import 'features/tabletop/tabletop_screen.dart';
import 'games/blackjack/ui/bj_lobby.dart';
import 'games/poker/lounge/cash_lobby.dart';
import 'games/poker/lounge/lounge_screen.dart';
import 'core/debug/perf.dart';
import 'core/debug/web_info.dart';
import 'core/online/firebase_backend.dart';
import 'core/online/doing.dart';
import 'core/online/firebase_config.dart';
import 'core/games/gamer_link.dart';
import 'core/games/make_hub.dart';
import 'core/online/identity.dart';
import 'core/online/handoff_link.dart';
import 'core/online/join_link.dart';
import 'core/online/online.dart';
import 'core/online/party.dart';
import 'core/online/push.dart';
import 'core/online/social.dart';
import 'core/session/away.dart';
import 'core/session/play_setup.dart';
import 'core/session/screen_awake.dart';
import 'core/startup/launch_curtain.dart';
import 'core/recap/streak.dart' show LateNight;
import 'core/theme/rotation_fade.dart';
import 'core/theme/desktop.dart';
import 'core/theme/sight.dart';
import 'core/theme/toon.dart';
import 'features/friends/handoff.dart';
import 'features/friends/invites.dart';
import 'features/home/home_screen.dart';
import 'games/catalog.dart';
import 'features/home/update_gate.dart';
import 'features/home/welcome.dart';
import 'features/party/join_link_watcher.dart';
import 'core/theme/system_bars.dart';
import 'core/web/desktop.dart';
import 'core/web/web_page.dart';
import 'features/party/still_here.dart';
import 'features/home/other_tab.dart';
import 'core/sound/sound.dart';

Future<void> main() async {
  Startup.begin();
  WidgetsFlutterBinding.ensureInitialized();
  // The debug menu's log: the app's own lines and errors, on this device.
  Diagnostics.start();
  // Kept over restarts: the earlier runs' lines come first.
  unawaited(
    Diagnostics.restore(
      started:
          '${AppInfo.version} · ${kIsWeb ? 'browser' : defaultTargetPlatform.name} · ${Diagnostics.engine}',
    ),
  );
  Frames.names.addAll(const {
    SettingsScreen: 'settings',
    PerformanceScreen: 'performance',
    StoreScreen: 'store',
    TabletopScreen: 'tabletop',
    ProfileScreen: 'profile',
    GamePreviewScreen: "a game's page",
    LoungeScreen: 'poker lounge',
    FriendsScreen: 'friends',
    PartyScreen: 'party',
    CashLobbyScreen: 'cash lobby',
    BjLobby: 'blackjack lobby',
    ScorerHome: 'scorer',
  });
  // Which screen, in the log (menus aren't worth a line).
  Doing.notifier.addListener(() {
    final d = Doing.now;
    if (d.kind == 'menu') return;
    debugPrint('screen: ${d.kind}${d.game == null ? '' : ' ${d.game}'}${d.id == null ? '' : ' ${d.id}'}');
  });
  unawaited(Developer.load());
  // Opened by a join link (/j/CODE): that party, once you've a name.
  JoinLink.fromLaunch();
  FriendLink.fromLaunch();
  // Or by "Continue in the app" (/l/CODE): the browser's player, here.
  HandoffLink.fromLaunch();
  // The browser: one tab at a time is Duel (the newest).
  WebPage.guardTabs();
  // The browser: right clicks are Duel's (menus on friends, items, seats),
  // not the page's "Save image as…"; and Chrome's "Install Duel" offer.
  if (kIsWeb) {
    unawaited(BrowserContextMenu.disableContextMenu().catchError((Object _) {}));
    WebPage.watchInstall();
  }
  final account = Account(store: await _store());
  Startup.mark('account');
  final setup = PlaySetup();
  // The app shows straight away; online joins in when Firebase has started
  // (never waited for: a slow or stuck start mustn't hold up the app).
  // The whole launch animation the first time each day; its short cut after.
  final cut = account.firstOpenToday(DateTime.now()) ? LaunchCut.full : LaunchCut.short;
  runApp(DuelApp(account: account, setup: setup, curtain: true, cut: cut));
  // Markers in the phone's log (adb logcat) for checking a launch.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    Startup.mark('first frame');
    debugPrint('Duel: first frame');
  });
  // The launch curtain stays up while these settle (at most a few seconds).
  Startup.track(Startup.timed('online', _goOnline(account, setup)));
  // Not waited for (the curtain used to stand there until every sound had
  // loaded): no audio just means no sounds.
  unawaited(Startup.timed('sounds', Sound.start(calm: Startup.lifted)));
  LateNight.on = true;
  // Live online games keep the screen on (tests never start it).
  ScreenAwake.start();
}

/// The phone's saved account; if that can't be read the app still opens
/// (this session just isn't saved) rather than hanging on the splash.
Future<AccountStore> _store() async {
  try {
    return PrefsStore(await SharedPreferences.getInstance().timeout(const Duration(seconds: 5)));
  } catch (e) {
    debugPrint('Duel: saved account unavailable ($e)');
    return MemoryStore();
  }
}

Future<void> _goOnline(Account account, PlaySetup setup) async {
  final wire = FirebaseBackend(FirebaseConfig.referee);
  // The referee (asleep after a quiet spell) starts waking while Firebase
  // starts and signs in: not for someone still on the welcome screen.
  await Online.start(
    early: () {
      if (!account.newPlayer) unawaited(wire.wake().then((_) {}, onError: (Object _) {}));
    },
  );
  debugPrint(Online.ready ? 'Duel: online ready' : 'Duel: online off');
  if (!Online.ready) return;
  // Keeps your player across a reinstall (the restore key in the phone's
  // settings, which Android backs up).
  final backend = IdentityBackend(wire, await _identityStore(), onNewPlayer: account.restartWallet);
  final party = PartyService(backend, account: account);
  // Hello, friends, notifications (before the party shows, so home finds it).
  // (None in the browser: web push needs a service worker; phones only.)
  Social(
    party: party,
    identity: backend,
    push: FcmPush(),
    // Play Games or Game Center (off until they're set up).
    games: makeHub(),
    gamerMemory: await _gamerMemory(),
  ).start();
  setup.party = party;
}

Future<IdentityStore> _identityStore() async {
  try {
    return PrefsIdentityStore(await SharedPreferences.getInstance().timeout(const Duration(seconds: 5)));
  } catch (e) {
    return MemoryIdentityStore();
  }
}

Future<GamerMemory> _gamerMemory() async {
  try {
    return PrefsGamerMemory(await SharedPreferences.getInstance().timeout(const Duration(seconds: 5)));
  } catch (e) {
    return LocalGamerMemory();
  }
}

class DuelApp extends StatefulWidget {
  DuelApp({
    super.key,
    PlaySetup? setup,
    Account? account,
    PartyService? party,
    this.curtain = false,
    this.cut = LaunchCut.full,
    bool? welcome,
  }) : welcome = welcome ?? curtain,
       setup = setup ?? PlaySetup(party: party),
       account = account ?? Account();

  /// Online: your party (null until Firebase has started, or offline).
  PartyService? get party => setup.party;

  /// The connection bar's state, shared by every screen.
  final PlaySetup setup;

  /// You: profile, wallet, stats, settings.
  final Account account;

  /// The launch curtain over the first moments (the real app; not tests).
  final bool curtain;

  /// Which launch animation: the whole one, or its short cut.
  final LaunchCut cut;

  /// The first open asks for a name (the real app; tests that ask for it).
  final bool welcome;

  @override
  State<DuelApp> createState() => _DuelAppState();
}

class _DuelAppState extends State<DuelApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.account.addListener(_applyTheme);
    widget.account.addListener(_applySound);
    widget.account.addListener(_keepChanged);
    widget.account.addListener(_levelHeld);
    _applySound();
    // "Are you still here?": any tap or key counts.
    IdleWatch.start();
    IdleWatch.onInput = () => widget.account.touched(DateTime.now());
    widget.setup.addListener(_partyChanged);
    WebPage.elsewhere.addListener(_setAway);
    _party = widget.party;
    Toon.dark = _wantDark();
  }

  /// The party the app was last built with.
  PartyService? _party;

  /// Online came up after the app opened: offer it everywhere.
  void _partyChanged() {
    if (widget.party == _party) return;
    setState(() => _party = widget.party);
  }

  @override
  void dispose() {
    WebPage.elsewhere.removeListener(_setAway);
    widget.setup.removeListener(_partyChanged);
    widget.account.removeListener(_applyTheme);
    widget.account.removeListener(_applySound);
    widget.account.removeListener(_keepChanged);
    widget.account.removeListener(_levelHeld);
    IdleWatch.stop();
    _relayout?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Another player on this device now, without Extra Hard: the bar isn't
  /// left on it.
  void _levelHeld() {
    if (widget.setup.difficulty == Difficulty.extraHard && !widget.account.hasExtraHard) {
      widget.setup.difficulty = Difficulty.hard;
    }
  }

  Timer? _relayout;

  /// The browser: text laid out while the window's scale changes (moved to
  /// another screen, resized, Ctrl + wheel) or while the tab is coming back
  /// can come out measured wrong (a title cut to "T", name plates the width
  /// of the window, "books" broken into letters), and text that doesn't
  /// change keeps it. Once the window settles, everything is laid out
  /// again, once.
  @override
  void didChangeMetrics() {
    if (!kIsWeb) return;
    _relayout?.cancel();
    _relayout = Timer(const Duration(milliseconds: 700), () {
      _relayout = null;
      if (!mounted) return;
      debugPrint('app: window changed, laying text out again');
      unawaited(WidgetsBinding.instance.reassembleApplication());
    });
  }

  void _applySound() {
    Sound.on = widget.account.sound;
    Haptics.on = widget.account.haptics;
    Motion.userReduce = widget.account.reduceMotion;
    Sight.fourColours = widget.account.fourColours;
    Sight.marks = widget.account.marks;
    AutoSkip.on = widget.account.autoSkip;
    Sound.volume = widget.account.volume;
    Music.set(widget.account.music, widget.account.musicVolume);
  }

  /// In the background nothing plays: no music, no sounds, and games
  /// hold their timers (online tables see the phone as away). A desktop
  /// browser that keeps playing ([Account.keepPlaying]) carries on while
  /// hidden; online, a bot holds your seat after a few seconds ([Absent]).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (away != _lifecycleAway) debugPrint('app: ${away ? 'in the background' : 'back'} (${state.name})');
    _lifecycleAway = away;
    _setAway();
    // What happened up to here is saved before the system may close us.
    if (away) Diagnostics.flush();
    // The browser: coming back to the tab is another moment text can come
    // out measured wrong (see didChangeMetrics).
    if (!away && kIsWeb && state == AppLifecycleState.resumed) didChangeMetrics();
  }

  var _lifecycleAway = false;

  /// In the background, or (the browser) Duel moved to another tab.
  void _setAway() {
    final elsewhere = WebPage.elsewhere.value;
    final keep = Desktop.browser && widget.account.keepPlaying && !elsewhere;
    Absent.background(_lifecycleAway || elsewhere, keep: keep);
    Music.away(Away.now);
  }

  /// The switch turned while hidden: as if it had been all along.
  void _keepChanged() {
    if (widget.account.keepPlaying == _keep) return;
    _keep = widget.account.keepPlaying;
    _setAway();
  }

  late var _keep = widget.account.keepPlaying;

  bool _wantDark() => switch (widget.account.theme) {
    ThemeChoice.light => false,
    ThemeChoice.dark => true,
    ThemeChoice.system => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
  };

  /// Light / dark changed (setting or phone): repaint every screen.
  void _applyTheme() {
    final dark = _wantDark();
    if (dark == Toon.dark) return;
    Toon.dark = dark;
    setState(() {});
    rebuildAll();
  }

  @override
  void didChangePlatformBrightness() => _applyTheme();

  final _navigator = GlobalKey<NavigatorState>();

  /// Escape goes back, like the back button (a keyboard: the browser, a
  /// tablet's). Asked of the screens first: a menu closes itself; screens
  /// that ask before leaving still ask.
  KeyEventResult _escape(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    final nav = _navigator.currentState;
    if (nav == null || !nav.canPop()) return KeyEventResult.ignored;
    unawaited(nav.maybePop());
    return KeyEventResult.handled;
  }

  /// A join, friend or handoff link opened the app while it was running (App
  /// Links, Universal Links): [JoinLinkWatcher] takes it from there. Anything else: not ours.
  @override
  Future<bool> didPushRouteInformation(RouteInformation info) async =>
      JoinLink.arrived(info.uri.toString()) ||
      FriendLink.arrived(info.uri.toString()) ||
      HandoffLink.arrived(info.uri.toString());

  /// Home, whatever the app was opened with (a join link's `/j/CODE` is
  /// [JoinLink]'s, a friend link's `/f/CODE` [FriendLink]'s, not screens).
  late final Widget _home = SocialWatcher(
    // (Older than the moderators' minimum: "Update Duel" and nothing else.)
    child: UpdateGate(
      // A handoff link (/l/CODE) comes before the welcome screen: the
      // device becomes a player who already has a name.
      child: HandoffWatcher(
        child: FirstRun(
          on: widget.welcome,
          child: JoinLinkWatcher(child: HomeScreen(dailyStreak: widget.curtain)),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AccountScope(
      account: widget.account,
      child: PartyScope(
        party: _party,
        child: PlaySetupScope(
          setup: widget.setup,
          // The debug menu's graphs and layer checkerboard (Settings,
          // Developer).
          child: ListenableBuilder(
            listenable: Perf.instance,
            builder: (context, _) => MaterialApp(
              title: AppInfo.name,
              navigatorKey: _navigator,
              debugShowCheckedModeBanner: false,
              theme: Toon.theme(),
              showPerformanceOverlay: Perf.instance.graphs,
              checkerboardOffscreenLayers: Perf.instance.layers,
              builder: (context, child) {
                final app = PerfOverlay(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: Frames.scrolled,
                    child: SystemBars(
                      child: RotationFade(
                        child: Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onKeyEvent: _escape,
                          // Big browser windows: drawn larger, SnackBars
                          // not a strip across them.
                          child: Zoom.app(child: SnackWidth(child: child!)),
                        ),
                      ),
                    ),
                  ),
                );
                // The browser tab's title follows the screen ("Spades · Duel").
                // "Are you still here?" over everything, online games only.
                final titled = _TabTitle(child: StillHere(child: app));
                final page = ValueListenableBuilder<bool>(
                  valueListenable: WebPage.elsewhere,
                  builder: (context, elsewhere, app) => elsewhere ? const OtherTab() : app!,
                  child: titled,
                );
                return widget.curtain ? LaunchCurtain(cut: widget.cut, child: page) : page;
              },
              // What you're doing (for friends): follows the screens.
              navigatorObservers: [Doing.observer],
              // Tapped notifications, invites and join links open from here.
              routes: {Navigator.defaultRouteName: (_) => _home},
              onGenerateInitialRoutes: (_) => [
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: Navigator.defaultRouteName),
                  builder: (_) => _home,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The browser tab's title, following [Doing] (which changes while screens
/// build: the title catches up after the frame).
class _TabTitle extends StatefulWidget {
  const _TabTitle({required this.child});

  final Widget child;

  @override
  State<_TabTitle> createState() => _TabTitleState();
}

class _TabTitleState extends State<_TabTitle> {
  var _open = false;

  @override
  void initState() {
    super.initState();
    Doing.notifier.addListener(_changed);
    // The strips round the page stay yellow until the opening is over.
    if (kIsWeb) unawaited(Startup.lifted.then((_) => mounted ? setState(() => _open = true) : null));
  }

  @override
  void dispose() {
    Doing.notifier.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    // Phones: the name never changes there, and each build of [Title] is a
    // call to the system, in the middle of a screen's opening.
    if (!kIsWeb) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    if (_open) WebInfo.pageColour(Toon.paper.toARGB32() & 0xFFFFFF);
    return Title(title: tabTitle(Doing.now), color: Toon.yellow, child: widget.child);
  }
}

/// The browser tab's title for what you're doing: the game's name at a
/// game, else just Duel.
String tabTitle(DoingNow doing) {
  final name = switch (doing.kind) {
    'party' => 'Party',
    'cash' => 'Cash Games',
    'bj' => 'Blackjack',
    _ => gameById(doing.game)?.name,
  };
  return name == null ? AppInfo.name : '$name · ${AppInfo.name}';
}
