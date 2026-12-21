import 'package:flutter/material.dart';

import '../online/doing.dart';

/// Where a screen sits in the app, so a jump ([jump]) can find it: its
/// route carries it (`RouteSettings.arguments`; not a name, which would
/// show in the browser's address bar).
///
/// The hierarchy: home at the root; the party, Friends and Tabletop under
/// it; a Tabletop helper under Tabletop (one opened from a banner or a
/// link: under home, or under Tabletop if that's open right there). A menu
/// you tap into sits under the screen you tapped it on, and back retraces
/// those taps.
@immutable
class Place {
  const Place._(this.id);

  static const party = Place._('party');
  static const friends = Place._('friends');
  static const tabletop = Place._('tabletop');

  /// A Tabletop helper's page ([kind]: 'chips', 'dice'…). One per kind
  /// (places are told apart by identity).
  factory Place.helper(String kind) => _helpers.putIfAbsent(kind, () => Place._('helper $kind'));
  static final _helpers = <String, Place>{};

  final String id;

  /// [route]'s place (null: a screen jumps don't look for).
  static Place? of(Route<Object?>? route) {
    final at = route?.settings.arguments;
    return at is Place ? at : null;
  }

  @override
  String toString() => 'Place($id)';
}

/// [builder]'s screen as a route at [place].
Route<void> placeRoute(Place place, WidgetBuilder builder) => MaterialPageRoute<void>(
  settings: RouteSettings(arguments: place),
  builder: builder,
);

/// Screens a jump never closes.
abstract final class Jump {
  static final _kept = Expando<bool>('kept by jumps');

  /// A jump never closes [route] (a party game, the party's open helper):
  /// what it opens goes over it. Games and tables against bots or at the
  /// shared tables are kept already (their [DoingMark]).
  static void keep(Route<Object?> route) => _kept[route] = true;

  static bool kept(Route<Object?> route) =>
      _kept[route] == true || const {'bot', 'cash', 'bj', 'match'}.contains(Doing.markOf(route)?.kind);
}

/// A jump to [to]: a banner, a notification, an invite, a join link,
/// "Back to it". Not a tap down into a menu (that's a plain push, and back
/// retraces it). The stack is rebuilt so back goes up from [to], not back
/// through whatever you were in: everything over home goes, then [open]
/// pushes [to]. [to] already open stays (it's on top now, nothing opens);
/// one of [over] (its parents) open stays under it. A game, a table or
/// the party's open helper never goes ([Jump.keep]): [to] opens over it.
/// The phone's back, the browser's and Escape all pop this one stack, so
/// they go up too.
Future<void> jump(
  NavigatorState nav,
  Place to, {
  required Future<void> Function() open,
  Set<Place> over = const {},
}) {
  Route<Object?>? stop;
  nav.popUntil((r) {
    final place = Place.of(r);
    final here = r.isFirst || Jump.kept(r) || place == to || over.contains(place);
    if (here) stop = r;
    return here;
  });
  if (Place.of(stop) == to) return Future.value();
  return open();
}
