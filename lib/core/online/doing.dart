import 'package:flutter/widgets.dart';

/// What you're doing in the app, for your friends (and the moderators):
/// `home`, `party`, `match` (an online game), `cash` (a cash table), `bj`
/// (a Blackjack table), `bot` (a game against bots) or `menu` (anything
/// else: profile, store, settings…). Sent with the hello.
@immutable
class DoingNow {
  const DoingNow(this.kind, {this.game, this.id});

  static const home = DoingNow('home');
  static const menu = DoingNow('menu');

  final String kind;

  /// The game's id (`crazy8`), if it's a game.
  final String? game;

  /// The party, match or table.
  final String? id;

  Map<String, Object?> toJson() => {'kind': kind, 'game': ?game, 'id': ?id};

  @override
  bool operator ==(Object other) =>
      other is DoingNow && other.kind == kind && other.game == game && other.id == id;

  @override
  int get hashCode => Object.hash(kind, game, id);

  @override
  String toString() => 'DoingNow($kind, $game, $id)';
}

/// What you're doing now: the top screen's [DoingMark], else home (the
/// first screen) or menu. [observer] (on the app's navigator) follows the
/// screens.
abstract final class Doing {
  static final notifier = ValueNotifier<DoingNow>(DoingNow.home);

  static DoingNow get now => notifier.value;

  /// What [route]'s screen is doing, if it says ([DoingMark]).
  static DoingNow? markOf(Route<Object?> route) => _marks[route];

  static final observer = DoingObserver();

  static final _marks = <Route<Object?>, DoingNow>{};

  static void _update() {
    final top = observer._pages.lastOrNull;
    notifier.value =
        _marks[top] ?? (top == null || observer._pages.length <= 1 ? DoingNow.home : DoingNow.menu);
  }
}

/// Marks the screen it's on as doing [doing] (while it's the top screen).
class DoingMark extends StatefulWidget {
  const DoingMark({super.key, required this.doing, required this.child});

  final DoingNow doing;
  final Widget child;

  @override
  State<DoingMark> createState() => _DoingMarkState();
}

class _DoingMarkState extends State<DoingMark> {
  Route<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _route) return;
    if (_route != null) Doing._marks.remove(_route);
    _route = route;
    if (route != null) Doing._marks[route] = widget.doing;
    Doing._update();
  }

  @override
  void didUpdateWidget(DoingMark old) {
    super.didUpdateWidget(old);
    if (old.doing == widget.doing || _route == null) return;
    Doing._marks[_route!] = widget.doing;
    Doing._update();
  }

  @override
  void dispose() {
    if (_route != null && Doing._marks[_route] == widget.doing) Doing._marks.remove(_route);
    Doing._update();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Follows the app's full screens (dialogs and sheets don't count).
class DoingObserver extends NavigatorObserver {
  final _pages = <Route<Object?>>[];

  /// Told when another screen comes to the top (the smoothness report).
  void Function(Route<Object?>? top)? onTop;

  void _set(VoidCallback change) {
    final before = _pages.lastOrNull;
    change();
    Doing._update();
    if (_pages.lastOrNull != before) onTop?.call(_pages.lastOrNull);
  }

  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) {
    if (route is! PageRoute) return;
    _set(() {
      // A new app (tests build one after another): start the list again.
      if (previousRoute == null) _pages.clear();
      _pages.add(route);
    });
  }

  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) => _set(() => _pages.remove(route));

  @override
  void didRemove(Route<Object?> route, Route<Object?>? previousRoute) => _set(() => _pages.remove(route));

  @override
  void didReplace({Route<Object?>? newRoute, Route<Object?>? oldRoute}) => _set(() {
    final i = oldRoute == null ? -1 : _pages.indexOf(oldRoute);
    if (newRoute is PageRoute) {
      if (i >= 0) {
        _pages[i] = newRoute;
      } else {
        _pages.add(newRoute);
      }
    } else if (i >= 0) {
      _pages.removeAt(i);
    }
  });
}
