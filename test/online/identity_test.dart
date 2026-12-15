import 'dart:convert';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/identity.dart';
import 'package:flutter_test/flutter_test.dart';

import 'social_fakes.dart';

/// Keeping who you are online: a reinstall restores the saved player,
/// linked devices share one player and one account (kept on the server),
/// a removed device starts afresh, 1.7's move codes still work, friends
/// add each other and invite.
void main() {
  test('a reinstall with the saved key gets the old player back', () async {
    final srv = socialServer();
    final first = Phone(srv, account: Account()..name = 'Luca');
    first.social.start();
    final uid = await first.party.signedIn();
    await first.social.hello(force: true);
    expect(first.ids.keySent, isTrue, reason: 'the referee has the key');
    final devices = (await srv.store.get('players/$uid'))!['devices']! as Map;
    expect((devices[first.ids.installId]! as Map)['restoreHash'], isNotNull);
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

  test('a sign-in lost in the background (a browser on an iPhone) comes back as the same player', () async {
    final srv = socialServer();
    final phone = Phone(srv, account: Account()..name = 'Luca');
    phone.social.start();
    final uid = await phone.party.signedIn();
    await phone.social.hello(force: true);
    await phone.social.friends.refresh();
    final code = phone.social.friends.code;
    expect(code, isNotNull);

    phone.auth.currentUid = null; // Firebase forgot who this was
    expect(await phone.social.friends.refresh(), isNull, reason: 'no "not signed in"');
    expect(phone.auth.currentUid, uid);
    expect(phone.social.friends.code, code);
    phone.dispose();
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

  /// Lets zero-length timers, calls and live documents run.
  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// [phone] started and said hello.
  Future<String> online(Phone phone) async {
    phone.social.start();
    final uid = await phone.party.signedIn();
    await phone.social.hello(force: true);
    await settle();
    return uid;
  }

  test("an existing player's account becomes the profile on the first sync", () async {
    final srv = socialServer();
    final phone = Phone(srv, account: Account()..name = 'Luca');
    phone.account.rivalResult('Bob', won: true);
    final uid = await online(phone);
    final doc = await srv.store.get('profiles/$uid');
    expect(doc!['version'], 1);
    final data = jsonDecode(doc['data']! as String) as Map;
    expect(data['name'], 'Luca');
    expect(data['rivals'], {
      'Bob': [1, 0],
    });
    expect(data.containsKey('balance'), isFalse, reason: 'the pips are the wallet');
    expect(data.containsKey('volume'), isTrue, reason: 'settings follow you');
    phone.dispose();
  });

  test('linking a device: one player, one account, kept the same both ways', () async {
    final srv = socialServer();
    final a = Phone(srv, account: Account()..name = 'Luca');
    a.account
      ..rivalResult('Bob', won: true)
      ..volume = 0.3;
    final uid = await online(a);
    final (:code, :until) = await a.social.linkOut();
    expect(code, hasLength(8));
    expect(until.isAfter(srv.now), isTrue);

    final b = Phone(srv, account: Account()..name = 'Guest', label: 'Browser');
    b.account.volume = 0.9;
    await online(b);
    expect(await b.social.linkIn('nope'), isNotNull, reason: 'codes are 8 long');
    expect(await b.social.linkIn(code.toLowerCase()), isNull);
    await settle();
    expect(b.auth.currentUid, uid);
    expect(b.ids.uid, uid);
    expect(b.account.name, 'Luca', reason: "the player's account, not the guest's");
    expect(b.account.rivalRecord('Bob').wins, 1);
    expect(b.account.volume, 0.3, reason: 'settings follow the player');
    expect(await b.social.linkIn(code), isNotNull, reason: 'a code works once');

    // Both are this player's devices.
    final list = await a.social.devices();
    expect(list.map((d) => (d.label, d.you)), unorderedEquals([('Android phone', true), ('Browser', false)]));
    await a.social.hello(force: true);
    await settle();
    expect(a.auth.currentUid, uid, reason: 'the first device stays linked');

    // A change on either reaches the other.
    b.account.name = 'Luca B';
    b.account.rivalResult('Ann', won: false);
    await settle();
    expect(a.account.name, 'Luca B');
    expect(a.account.rivalRecord('Ann').losses, 1);
    a.account.rivalResult('Bob', won: true);
    await settle();
    expect(b.account.rivalRecord('Bob').wins, 2);
    expect(a.account.volume, 0.3);
    // Settled: nobody saves again and again.
    final version = (await srv.store.get('profiles/$uid'))!['version'];
    await settle();
    await a.social.profile.save();
    await b.social.profile.save();
    await settle();
    expect((await srv.store.get('profiles/$uid'))!['version'], version);
    a.dispose();
    b.dispose();
  });

  test('one player on two devices: both in the party and its game; either moves; no bot sits in', () async {
    final srv = socialServer();
    Future<void> sync() async {
      for (var i = 0; i < 6; i++) {
        await srv.publish();
        await settle();
      }
    }

    final a = Phone(srv, account: Account()..name = 'Luca');
    await online(a);
    final (:code, until: _) = await a.social.linkOut();
    final b = Phone(srv, account: Account()..name = 'Guest', label: 'Browser');
    await online(b);
    expect(await b.social.linkIn(code), isNull);
    await sync();
    final sam = Phone(srv, account: Account()..name = 'Sam');
    await online(sam);

    expect(await a.party.create(), isNull);
    expect(await sam.party.join(a.party.code!), isNull);
    // The browser hears of it on its next hello (launch, or the heartbeat).
    await b.social.hello(force: true);
    await sync();
    expect(b.party.partyId, a.party.partyId);

    expect(await a.party.start('connect4'), isNull);
    await sync();
    expect(b.party.inGame, isTrue);
    expect(b.party.seat, a.party.seat);
    // Luca's turn: the browser makes the move, the phone sees it.
    if (sam.party.match!['turn'] == sam.party.seat) {
      expect(await sam.party.move({'column': 0}), isNull);
      await sync();
    }
    expect(await b.party.move({'column': 3}), isNull);
    await sync();
    expect(a.party.match!['version'], b.party.match!['version']);

    // The phone's on the game; the browser says Not now (busy elsewhere):
    // the seat stays Luca's, no bot sits in.
    a.party.screenGame = 'connect4';
    a.party.onScreen = true;
    await a.social.hello(force: true);
    expect(await b.party.standAside(), isNull);
    await sync();
    expect((a.party.match!['standIns'] as Map?)?['${a.party.seat}'], isNull);
    for (final p in [a, b, sam]) {
      p.dispose();
    }
  });

  test('two devices saving at once: the later one merges and saves again', () async {
    final srv = socialServer();
    final a = Phone(srv, account: Account()..name = 'Luca');
    await online(a);
    final (:code, until: _) = await a.social.linkOut();
    final b = Phone(srv);
    await online(b);
    expect(await b.social.linkIn(code), isNull);
    await settle();

    // Both play while the network is down.
    srv.offline = true;
    a.account.rivalResult('Bob', won: true);
    b.account.rivalResult('Ann', won: true);
    b.account.rivalResult('Bob', won: false);
    await settle();
    srv.offline = false;
    await Future.wait([a.social.profile.save(), b.social.profile.save()]);
    await settle();
    for (final p in [a, b]) {
      expect(p.account.rivalRecord('Bob'), (wins: 1, losses: 1));
      expect(p.account.rivalRecord('Ann'), (wins: 1, losses: 0));
    }
    final doc = await srv.store.get('profiles/${a.auth.currentUid}');
    expect(doc!['version'], greaterThanOrEqualTo(3));
    a.dispose();
    b.dispose();
  });

  test('a removed device hears it and starts afresh', () async {
    final srv = socialServer();
    final a = Phone(srv, account: Account()..name = 'Luca');
    final uid = await online(a);
    final (:code, until: _) = await a.social.linkOut();
    final b = Phone(srv);
    await online(b);
    expect(await b.social.linkIn(code), isNull);
    await settle();

    final left = await a.social.removeDevice(b.ids.installId);
    expect(left.map((d) => d.you), [true]);
    await b.social.hello(force: true);
    await settle();
    expect(b.auth.currentUid, isNot(uid));
    expect(b.account.name, 'You');
    expect(b.social.notice, contains('removed'));
    expect(a.auth.currentUid, uid);
    a.dispose();
    b.dispose();
  });

  test("a 1.7 phone's move code works in the link box; the old phone starts afresh", () async {
    final srv = socialServer();
    final old = Phone(srv, account: Account()..name = 'Luca');
    final uid = await online(old);
    // What 1.7's "Move to a new phone" sends.
    final r = await old.party.backend.call('/v1/transfer/start', {
      'data': jsonEncode({
        'name': 'Luca',
        'rivals': {
          'Bob': [3, 1],
        },
      }),
    });

    final now = Phone(srv);
    await online(now);
    expect(await now.social.linkIn('${r['code']}'), isNull);
    await settle();
    expect(now.auth.currentUid, uid);
    expect(now.account.name, 'Luca');
    expect(now.account.rivalRecord('Bob').wins, 3);

    await old.social.hello(force: true);
    await settle();
    expect(old.auth.currentUid, isNot(uid));
    expect(old.account.name, 'You');
    expect(old.social.notice, isNotNull);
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
