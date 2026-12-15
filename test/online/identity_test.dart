import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/identity.dart';
import 'package:flutter_test/flutter_test.dart';

import 'social_fakes.dart';

/// Keeping who you are online: a reinstall restores the saved player, a
/// move hands it to a new phone and starts the old one afresh, friends add
/// each other and invite.
void main() {
  test('a reinstall with the saved key gets the old player back', () async {
    final srv = socialServer();
    final first = Phone(srv, account: Account()..name = 'Luca');
    first.social.start();
    final uid = await first.party.signedIn();
    await first.social.hello(force: true);
    expect(first.ids.keySent, isTrue, reason: 'the referee has the key');
    expect((await srv.store.get('players/$uid'))!['restoreHash'], isNotNull);
    first.dispose();

    // Reinstalled: Firebase hands out a new anonymous player, the backup
    // brought the saved uid and key back.
    final again = Phone(
      srv,
      ids: MemoryIdentityStore(uid: uid, key: first.ids.key, keySent: true, installId: first.ids.installId),
    );
    expect(await again.party.signedIn(), uid);
    expect(again.identity.restored, isTrue);
    expect(again.auth.currentUid, uid);
    again.dispose();
  });

  test('a wrong key leaves you a new player, with a new key', () async {
    final srv = socialServer();
    final first = Phone(srv);
    first.social.start();
    final uid = await first.party.signedIn();
    await first.social.hello(force: true);
    first.dispose();

    var fresh = 0;
    final ids = MemoryIdentityStore(uid: uid, key: 'not-the-key', keySent: true);
    final again = Phone(srv, ids: ids);
    again.identity.onNewPlayer = () => fresh++;
    final now = await again.party.signedIn();
    expect(now, isNot(uid));
    expect(again.identity.restored, isFalse);
    expect(fresh, 1);
    expect(ids.uid, now);
    expect(ids.key, isNot('not-the-key'));
    expect(ids.keySent, isFalse, reason: 'sent with the next hello');
    again.dispose();
  });

  test('moving to a new phone: the account goes along, the old phone starts afresh', () async {
    final srv = socialServer();
    final old = Phone(srv, account: Account()..name = 'Luca');
    old.social.start();
    final uid = await old.party.signedIn();
    await old.social.hello(force: true);
    final (:code, :until) = await old.social.moveOut();
    expect(code, hasLength(8));
    expect(until.isAfter(srv.now), isTrue);

    final now = Phone(srv);
    now.social.start();
    await now.party.signedIn();
    expect(await now.social.moveIn('nope'), isNotNull, reason: 'codes are 8 long');
    expect(await now.social.moveIn(code.toLowerCase()), isNull);
    expect(now.auth.currentUid, uid);
    expect(now.account.name, 'Luca');
    expect(now.ids.uid, uid);
    expect(now.ids.keySent, isTrue);
    expect(await now.social.moveIn(code), isNotNull, reason: 'a code works once');

    // The old phone says hello and hears it's no longer this player.
    await old.social.hello(force: true);
    await pumpEventQueue();
    expect(old.auth.currentUid, isNot(uid));
    expect(old.ids.uid, old.auth.currentUid);
    expect(old.account.name, 'You');
    expect(old.social.notice, contains('moved'));

    // The new phone's restore key works for a reinstall there.
    final hash = (await srv.store.get('players/$uid'))!['restoreHash'];
    expect(hash, isNotNull);
    old.dispose();
    now.dispose();
  });

  test('friends add each other by code and invite into a party', () async {
    final srv = socialServer();
    final luca = Phone(srv, account: Account()..name = 'Luca');
    final sam = Phone(srv, account: Account()..name = 'Sam');
    for (final p in [luca, sam]) {
      p.social.start();
      await p.party.signedIn();
      await p.social.hello(force: true);
    }
    final code = luca.social.friendCode!;
    expect(code, hasLength(7));
    expect(await sam.social.friends.addByCode('xxxxxxx'), isNotNull);
    expect(await sam.social.friends.addByCode(code.toLowerCase()), isNull);
    expect(sam.social.friends.list.map((f) => f.name), ['Luca']);
    expect(sam.social.friends.list.single.online, isTrue);
    await luca.social.friends.refresh();
    expect(luca.social.friends.isFriend(sam.auth.currentUid!), isTrue, reason: 'mutual at once');

    // Sam invites Luca: Sam gets a party, Luca's phone is told.
    expect(await sam.social.friends.invite(luca.auth.currentUid!), isNull);
    expect(sam.party.partyId, isNotNull);
    final party = await srv.store.get('parties/${sam.party.partyId}');
    expect(party!['members'], [sam.auth.currentUid]);

    expect(await luca.social.friends.remove(sam.auth.currentUid!), isNull);
    await sam.social.friends.refresh();
    expect(sam.social.friends.list, isEmpty);
    luca.dispose();
    sam.dispose();
  });
}
