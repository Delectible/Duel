import 'package:flutter/foundation.dart';

import 'party.dart';

/// Someone you've blocked.
typedef Blocked = ({String uid, String name, int at});

/// Players you've blocked: kept by the referee on your own player document
/// (`players/{uid}.blocked`, see the server's `Blocks`), followed from
/// there, changed through `POST /v1/block`. The referee does the refusing
/// (friends, invites, parties); this side only hides them where you still
/// share a table ([masked]).
class Blocks extends ChangeNotifier {
  Blocks._(this.party);

  final PartyService party;

  static final _of = Expando<Blocks>();

  /// One for each [party] service (null: no online).
  static Blocks? of(PartyService? party) => party == null ? null : _of[party] ??= Blocks._(party);

  List<Blocked> _list = const [];

  /// Newest first.
  List<Blocked> get list => _list;

  bool has(String? uid) => uid != null && _list.any((b) => b.uid == uid);

  /// Your player document changed (null: gone).
  void heard(Doc? player) => _take(switch (player?['blocked']) {
    final Map<Object?, Object?> m => [
      for (final e in m.entries)
        {'uid': '${e.key}', 'name': (e.value as Map?)?['name'], 'at': (e.value as Map?)?['at']},
    ],
    _ => const [],
  });

  void _take(Object? listed) {
    final next = <Blocked>[
      if (listed is List)
        for (final b in listed)
          if (b is Map)
            (uid: '${b['uid']}', name: b['name'] as String? ?? 'Player', at: (b['at'] as num?)?.toInt() ?? 0),
    ]..sort((a, b) => b.at.compareTo(a.at));
    if (listEquals(next, _list)) return;
    _list = next;
    notifyListeners();
  }

  /// Blocks ([on]) or unblocks [uid]. Returns an error to show, or null.
  Future<String?> set(String uid, {required bool on}) async {
    try {
      await party.signedIn();
      final r = await party.backend.call('/v1/block', {'uid': uid, 'on': on});
      _take(r['blocked']);
      return null;
    } on OnlineError catch (e) {
      return e.message;
    } on Object {
      return OnlineError.unreachable;
    }
  }

  /// A shared table's document as you should see it: someone you blocked
  /// is "Player" with a plain face, and what they say isn't shown.
  Doc masked(Doc table) {
    if (_list.isEmpty) return table;
    final seats = table['seats'];
    if (seats is! List) return table;
    final hidden = <int>{
      for (var i = 0; i < seats.length; i++)
        if (seats[i] case final Map<Object?, Object?> s when has(s['id'] as String?)) i,
    };
    if (hidden.isEmpty) return table;
    final said = table['said'];
    return {
      ...table,
      'seats': [
        for (var i = 0; i < seats.length; i++)
          if (hidden.contains(i))
            {...(seats[i] as Map).cast<String, Object?>()..remove('avatar'), 'name': 'Player'}
          else
            seats[i],
      ],
      if (said is Map && hidden.contains(said['seat'])) 'said': null,
    };
  }
}
