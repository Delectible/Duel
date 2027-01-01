part of 'referee.dart';

/// Presents between friends (1.17): something from the store, paid for by
/// whoever gives it. It waits on the receiver's own `players/{uid}` as
/// `gifts` {id: {item, uid, name, face, at}}, which their app follows
/// already, so nobody's calls cost more because of it.
///
/// The giver's pips go at once ([sendGift]: the full price, from
/// [shopPrices]). The receiver's app takes it ([takeGift]) and keeps the
/// item with the rest of what they own. Had it already: the pips go back
/// to the giver, never to the receiver, so a present can't move pips from
/// one player to another.
extension Gifts on Referee {
  /// Presents that wait for one player, and that one player gives a day.
  static const maxWaiting = 30, maxADay = 10;

  static Map<String, Object?> _waiting(Doc? player) => switch (player?['gifts']) {
    final Map<Object?, Object?> m => m.map((k, v) => MapEntry('$k', v)),
    _ => {},
  };

  static final _id = RegExp(r'^[A-Za-z0-9-]{8,40}$');

  /// [p] gives friend [to] the [item]. [id] is the app's own for this
  /// present: sent again (no answer came), nothing is paid twice. Answers
  /// {wallet}.
  Future<Doc> sendGift(Player p, {required String to, required String item, required String id}) async {
    final price = shopPrices[item];
    if (price == null) throw const RefereeError(400, 'That can\'t be given');
    if (to.isEmpty || to.contains('/') || !_id.hasMatch(id)) {
      throw const RefereeError(400, 'Send {to, item, id}');
    }
    return store.transaction((tx) async {
      final wallet = await tx.get('wallets/${p.uid}');
      if (wallet == null) {
        throw const RefereeError(409, 'Your pips aren\'t online yet. Try again in a minute.');
      }
      final day = _now ~/ Duration.millisecondsPerDay;
      final given = switch (wallet['gave']) {
        final Map<Object?, Object?> g when g['day'] == day => [...((g['ids'] as List?) ?? const [])],
        _ => <Object?>[],
      };
      if (given.contains(id)) return {'wallet': wallet};
      final me = await tx.get('players/${p.uid}');
      final them = await tx.get('players/$to');
      final theirs = await _list(tx, to);
      if (them == null || !theirs.containsKey(p.uid)) {
        throw const RefereeError(403, 'You can only give presents to friends');
      }
      if (given.length >= maxADay) {
        throw const RefereeError(409, 'That\'s $maxADay presents today. More tomorrow.');
      }
      final waiting = _waiting(them);
      // (Sent again just after midnight: the day's list is a new one.)
      if ((waiting[id] as Map?)?['uid'] == p.uid) return {'wallet': wallet};
      if (waiting.length >= maxWaiting) {
        throw const RefereeError(409, 'They have a pile of presents to open first');
      }
      final balance = wallet['balance']! as int;
      if (balance < price) throw const RefereeError(409, 'Not enough pips');
      final name = '${me?['name'] ?? Referee.cleanName(p.name)}';
      final paid = {
        ...wallet,
        'balance': balance - price,
        'gave': {
          'day': day,
          'ids': [...given, id],
        },
      };
      _setWallet(tx, p.uid, paid);
      waiting[id] = {
        'item': item,
        'uid': p.uid,
        'name': name,
        'face': me?['face'] ?? p.avatar,
        'paid': price,
        'at': _now,
      };
      tx.set('players/$to', {...them, 'gifts': waiting});
      Outbox.queue(
        tx,
        Push(
          uid: to,
          title: 'A present from $name',
          body: 'It\'s wrapped and waiting. Tap to open it.',
          data: {'kind': 'gift', 'uid': p.uid},
          ttl: const Duration(days: 3),
        ),
      );
      return {'wallet': paid};
    });
  }

  /// [p]'s app has unwrapped present [id]. [had]: they own one already, so
  /// what it cost goes back to whoever gave it. Taken before: nothing
  /// happens.
  Future<Doc> takeGift(Player p, String id, {bool had = false}) => store.transaction((tx) async {
    final me = await tx.get('players/${p.uid}');
    final waiting = _waiting(me);
    final gift = waiting[id];
    if (me == null || gift is! Map) return {'taken': false};
    final giver = gift['uid'], paid = gift['paid'];
    final back = had && giver is String && paid is int ? await tx.get('wallets/$giver') : null;
    waiting.remove(id);
    final next = {...me};
    if (waiting.isEmpty) {
      next.remove('gifts');
    } else {
      next['gifts'] = waiting;
    }
    tx.set('players/${p.uid}', next);
    if (back != null) {
      _setWallet(tx, giver as String, {...back, 'balance': (back['balance']! as int) + (paid as int)});
      Outbox.queue(
        tx,
        Push(
          uid: giver,
          title: '${me['name'] ?? 'Your friend'} had that one already',
          body: 'Your pips are back. It was still a kind thought.',
          data: {'kind': 'giftback'},
          ttl: const Duration(days: 3),
        ),
      );
    }
    return {'taken': true};
  });
}
