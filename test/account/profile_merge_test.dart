import 'dart:convert';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/profile_merge.dart';
import 'package:duel/core/sound/sound.dart';
import 'package:flutter_test/flutter_test.dart';

/// Your account on the server: what's synced, how two devices' copies
/// merge, and how a merged copy comes back into an [Account].
void main() {
  Map<String, Object?> merge(Map<String, Object?> mine, Map<String, Object?> theirs) =>
      ProfileMerge.merge(mine, theirs);

  group('the synced part', () {
    test('everything about you and your settings; the pips and table stay on the device', () {
      final saved = <String, Object?>{
        'name': 'Luca',
        'face': {'skin': 1},
        'owned': ['hat.crown'],
        'balance': 500,
        'unsynced': 20,
        'wallet': true,
        'sending': {'id': 'x', 'd': 3},
        'volume': 0.2,
        'musicVolume': 0.4,
        'music': 'off',
        'track': 'tiki',
        'sound': false,
        'seatedAt': 'cash:1',
        'cashChips': 40,
        'cashIn': 40,
        'lounge': {'boss': 1},
        'mod': true,
        'stakes': [10],
        'left': {},
        'party': 'p1',
        'tips': ['welcome', 'push.asked'],
        'at': {'name': 5},
      };
      final p = ProfileMerge.of(saved);
      expect(p.keys.toSet(), {
        'name',
        'face',
        'owned',
        'track',
        'party',
        'tips',
        'at',
        'volume',
        'musicVolume',
        'music',
        'sound',
        'lounge',
        'mod',
        'stakes',
      });
      expect(p['tips'], ['welcome'], reason: 'asking about notifications is per device');
      expect(p['at'], {'name': 5});
    });

    test('applied: the profile replaces the synced part, the device keeps its own', () {
      final saved = <String, Object?>{
        'name': 'Old',
        'owned': ['a'],
        'balance': 77,
        'volume': 0.1,
        'music': 'lounge',
        'track': 'lounge',
        'tips': ['push.asked', 'old.tip'],
      };
      final out = ProfileMerge.apply(saved, {
        'name': 'Luca',
        'owned': ['b'],
        'track': 'tiki',
        'tips': ['welcome'],
        'at': {'name': 9},
      });
      expect(out['name'], 'Luca');
      expect(out['owned'], ['b']);
      expect(out['balance'], 77);
      expect(out['volume'], 0.1, reason: 'a profile from before settings synced: this device keeps its own');
      expect(out['music'], 'lounge');
      expect(out['tips'], unorderedEquals(['welcome', 'push.asked']));
      expect(out['at'], {'name': 9});
      // Settings follow you: set elsewhere, they're set here.
      final off = ProfileMerge.apply(
        {
          'music': 'tiki',
          'volume': 0.1,
          'sound': false,
          'lounge': {'boss': 1},
        },
        {
          'music': 'off',
          'volume': 0.5,
          'track': 'tiki',
          'at': {'music': 3, 'volume': 3, 'sound': 3, 'lounge': 3},
        },
      );
      expect(off['music'], 'off');
      expect(off['volume'], 0.5);
      expect(off.containsKey('sound'), isFalse, reason: 'sound turned back on elsewhere');
      expect(off.containsKey('lounge'), isFalse, reason: 'that game was finished elsewhere');
      expect(off['track'], 'tiki');
    });
  });

  group('merging', () {
    test('name, face and choices: the newest wins; a tie goes to the server', () {
      final mine = {
        'name': 'Mine',
        'theme': 'dark',
        'face': {'hat': 1},
        'at': {'name': 20, 'theme': 5},
      };
      final theirs = {
        'name': 'Theirs',
        'theme': 'light',
        'face': {'hat': 2},
        'at': {'name': 10, 'theme': 50},
      };
      final m = merge(mine, theirs);
      expect(m['name'], 'Mine');
      expect(m['theme'], 'light');
      expect(m['face'], {'hat': 2}, reason: 'neither stamped: the server');
      expect(m['at'], {'name': 20, 'theme': 50});
      // Left a party here later than the other joined one: no party.
      expect(
        merge(
          {
            'at': {'party': 9},
          },
          {
            'party': 'p1',
            'at': {'party': 3},
          },
        ).containsKey('party'),
        isFalse,
      );
    });

    test('things owned, sets and tips add up', () {
      final m = merge(
        {
          'owned': ['a', 'b'],
          'sets': ['s1'],
          'tips': ['x'],
        },
        {
          'owned': ['b', 'c'],
          'tips': ['y', 'push.asked'],
        },
      );
      expect(m['owned'], ['a', 'b', 'c'], reason: 'sorted: the same on every device');
      expect(m['sets'], ['s1']);
      expect(m['tips'], ['x', 'y']);
    });

    test('stats: the higher of each count; the net goes with more games', () {
      final m = merge(
        {
          'stats': {
            'gofish': {'p': 5, 'w': 3, 'l': 2, 't': 0, 'n': 40},
            'spades': {'p': 1, 'w': 1, 'l': 0, 't': 0, 'n': 10},
          },
        },
        {
          'stats': {
            'gofish': {'p': 7, 'w': 2, 'l': 4, 't': 1, 'n': -5},
            'bs': {'p': 2, 'w': 0, 'l': 2, 't': 0, 'n': -4},
          },
        },
      );
      expect(m['stats'], {
        'gofish': {'p': 7, 'w': 3, 'l': 4, 't': 1, 'n': -5},
        'spades': {'p': 1, 'w': 1, 'l': 0, 't': 0, 'n': 10},
        'bs': {'p': 2, 'w': 0, 'l': 2, 't': 0, 'n': -4},
      });
    });

    test('achievements and feats: all of them, earned at the earlier time', () {
      final m = merge(
        {
          'ach': {'firstWin': 100, 'hardWin': 50},
        },
        {
          'ach': {'firstWin': 80, 'fullTable': 70},
        },
      );
      expect(m['ach'], {'firstWin': 80, 'hardWin': 50, 'fullTable': 70});
    });

    test('rivals, bosses, blackjack, tournaments, the freeroll', () {
      final m = merge(
        {
          'rivals': {
            'Bob': [3, 1],
          },
          'bosses': 2,
          'late': 4,
          'bj': [4, 100],
          'tourneys': {
            'gold': [5, 2, 1, 1],
            'silver': [1, 0, 0, 0],
          },
          'freeroll': '2026-12-14',
        },
        {
          'rivals': {
            'Bob': [2, 4],
            'Ann': [1, 0],
          },
          'bosses': 3,
          'late': 1,
          'bj': [6, 50],
          'tourneys': {
            'gold': [6, 1, 0, 3],
            'silver': [2, 1, 0, 2],
          },
          'freeroll': '2026-12-15',
        },
      );
      expect(m['rivals'], {
        'Bob': [3, 4],
        'Ann': [1, 0],
      });
      expect(m['bosses'], 3);
      expect(m['late'], 4);
      expect(m['bj'], [6, 100]);
      expect(m['tourneys'], {
        'gold': [6, 2, 1, 1],
        'silver': [2, 1, 0, 2],
      });
      expect(m['freeroll'], '2026-12-15');
    });

    test('what a bot remembers: the copy with more hands', () {
      final m = merge(
        {
          'memory': {
            'Bob': [10.0, 3.0],
            'Ann': [5.0],
          },
        },
        {
          'memory': {
            'Bob': [20.0, 1.0],
            'Ann': [2.0],
          },
        },
      );
      expect(m['memory'], {
        'Bob': [20.0, 1.0],
        'Ann': [5.0],
      });
    });

    test('scoreboards: every board by id (the server\'s copy if both), at most twelve', () {
      final m = merge(
        {
          'boards': [
            {'id': 'a', 'v': 1},
            {'id': 'b', 'v': 1},
          ],
        },
        {
          'boards': [
            {'id': 'b', 'v': 2},
            {'id': 'c', 'v': 2},
          ],
        },
      );
      expect(m['boards'], [
        {'id': 'b', 'v': 2},
        {'id': 'c', 'v': 2},
        {'id': 'a', 'v': 1},
      ], reason: "the server's order and copy first, then this device's new ones");
      final many = merge(
        {
          'boards': [
            for (var i = 0; i < 10; i++) {'id': 'm$i'},
          ],
        },
        {
          'boards': [
            for (var i = 0; i < 10; i++) {'id': 't$i'},
          ],
        },
      );
      expect((many['boards']! as List).length, ProfileMerge.boards);
    });

    test("today's challenges: the same day adds up, a later day wins", () {
      final same = merge(
        {
          'daily': {
            'd': '2026-12-15',
            'p': [1, 0, 2],
            'c': [0],
            'g': ['bs'],
          },
        },
        {
          'daily': {
            'd': '2026-12-15',
            'p': [0, 3, 1],
            'c': [2],
            'g': ['bank'],
          },
        },
      );
      expect(same['daily'], {
        'd': '2026-12-15',
        'p': [1, 3, 2],
        'c': [0, 2],
        'g': ['bank', 'bs'],
      });
      final later = merge(
        {
          'daily': {
            'd': '2026-12-14',
            'p': [9, 9, 9],
            'c': [0, 1, 2],
            'g': [],
          },
        },
        {
          'daily': {
            'd': '2026-12-15',
            'p': [0, 0, 0],
            'c': [],
            'g': [],
          },
        },
      );
      expect((later['daily']! as Map)['d'], '2026-12-15');
    });

    test('the notebook: records, people, feats and the daily streak', () {
      final m = merge(
        {
          'book': {
            'r': {
              'bs': {
                'p': 10,
                'w': 4,
                's': 2,
                'b': 3,
                't': {'lies': 5},
              },
            },
            'm': {
              'bs': {
                'Bob': {'g': 3, 'y': 2, 'x': 1, 'at': 100},
                'Ann': {'g': 1, 'y': 0, 'x': 1, 'at': 50},
              },
            },
            'f': {'bs.first': 100},
            'sd': 4,
            'day': '2026-12-15',
          },
        },
        {
          'book': {
            'r': {
              'bs': {
                'p': 8,
                'w': 5,
                'b': 4,
                'h': 1,
                't': {'lies': 2, 'calls': 3},
              },
              'gofish': {'p': 1, 'w': 1},
            },
            'm': {
              'bs': {
                'Bob': {'g': 5, 'y': 3, 'x': 2, 'at': 90},
              },
            },
            'f': {'bs.first': 90, 'bs.ghost': 95},
            'sd': 9,
            'day': '2026-12-12',
          },
        },
      );
      final book = m['book']! as Map;
      expect(book['r'], {
        'bs': {
          'p': 10,
          'w': 5,
          's': 2,
          'b': 4,
          'h': 1,
          't': {'lies': 5, 'calls': 3},
        },
        'gofish': {'p': 1, 'w': 1},
      });
      expect(((book['m']! as Map)['bs']! as Map)['Bob'], {'g': 5, 'y': 3, 'x': 2, 'at': 90});
      expect(((book['m']! as Map)['bs']! as Map)['Ann'], isNotNull);
      expect(book['f'], {'bs.first': 90, 'bs.ghost': 95});
      expect(book['sd'], 4, reason: "the later day's streak");
      expect(book['day'], '2026-12-15');

      final sameDay = merge(
        {
          'book': {'sd': 4, 'day': '2026-12-15'},
        },
        {
          'book': {'sd': 6, 'day': '2026-12-15'},
        },
      );
      expect(sameDay['book'], {'sd': 6, 'day': '2026-12-15'});
    });

    test('people met: at most forty per game, the latest seen kept', () {
      Map<String, Object?> book(int from) => {
        'book': {
          'm': {
            'bs': {
              for (var i = from; i < from + 30; i++) 'P$i': {'g': 1, 'at': i},
            },
          },
        },
      };
      final m = merge(book(0), book(30));
      final met = ((m['book']! as Map)['m']! as Map)['bs']! as Map;
      expect(met.length, ProfileMerge.people);
      expect(met.containsKey('P59'), isTrue);
      expect(met.containsKey('P0'), isFalse);
    });

    test('nothing is the same as empty (so devices never disagree about it)', () {
      final here = ProfileMerge.of({
        'name': 'A',
        'tips': ['push.asked'],
        'owned': [],
        'tools': {},
      });
      final there = ProfileMerge.of({'name': 'A'});
      expect(ProfileMerge.same(here, there), isTrue);
      expect(ProfileMerge.same(merge(here, there), there), isTrue);
    });

    test('merging a copy with itself changes nothing; either way round agrees on counters', () {
      final a = {
        'name': 'A',
        'owned': ['x'],
        'stats': {
          'bs': {'p': 2, 'w': 1, 'l': 1, 't': 0, 'n': 3},
        },
        'at': {'name': 4},
      };
      final b = {
        'name': 'B',
        'owned': ['y'],
        'stats': {
          'bs': {'p': 1, 'w': 1, 'l': 0, 't': 0, 'n': 9},
        },
        'at': {'name': 8},
      };
      expect(ProfileMerge.same(merge(a, a), a), isTrue);
      final ab = merge(a, b), ba = merge(b, a);
      expect(ab['name'], 'B');
      expect(ba['name'], 'B');
      expect(ab['stats'], ba['stats']);
      expect({...ab['owned']! as List}, {...ba['owned']! as List});
    });
  });

  group('in the account', () {
    late DateTime now;
    setUp(() {
      now = DateTime.utc(2026, 12, 15, 12);
      Account.clock = () => now;
    });
    tearDown(() => Account.clock = DateTime.now);

    test('a changed choice is stamped (and the stamp is saved)', () {
      final store = MemoryStore();
      final a = Account(store: store);
      expect(a.profile()['at'], isEmpty, reason: 'nothing changed yet');
      a.name = 'Luca';
      expect((a.profile()['at']! as Map)['name'], now.millisecondsSinceEpoch);
      now = now.add(const Duration(minutes: 1));
      a.volume = 0.2;
      expect(
        (a.profile()['at']! as Map)['name'],
        now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
      );
      final again = Account(store: store);
      expect(again.profile()['at'], a.profile()['at']);
      expect(again.profile()['name'], 'Luca');
    });

    test('a merged profile comes in; settings follow you, the newest change wins', () {
      final a = Account()
        ..name = 'Here'
        ..volume = 0.25
        ..music = null;
      final theirs =
          (Account()
                ..name = 'There'
                ..music = Track.tiki)
              .profile();
      a.applyProfile(ProfileMerge.merge(a.profile(), theirs));
      expect(a.name, 'There', reason: 'stamped later? equal: the server');
      expect(a.volume, 0.25, reason: 'changed here, never there');
      expect(a.music, Track.tiki, reason: 'changed both places at once: the server');
      expect(a.track, Track.tiki);
      a.music = Track.lounge;
      final b = Account()..music = Track.arcade;
      now = now.add(const Duration(seconds: 1));
      b.music = Track.lofi;
      a.applyProfile(ProfileMerge.merge(a.profile(), b.profile()));
      expect(a.music, Track.lofi, reason: 'music on here: the newer track plays');
    });

    test('linked in: the player\'s account and settings, the pips from the server', () {
      final a = Account()
        ..name = 'Guest'
        ..volume = 0.6
        ..rivalResult('Zed', won: true);
      final theirs =
          (Account()
                ..name = 'Luca'
                ..volume = 0.3
                ..rivalResult('Bob', won: true))
              .profile();
      a.linkedIn(jsonDecode(jsonEncode(theirs)) as Map<String, Object?>);
      expect(a.name, 'Luca');
      expect(a.rivalRecord('Bob').wins, 1);
      expect(a.rivalRecord('Zed').wins, 0, reason: "the guest's record is left behind");
      expect(a.volume, 0.3, reason: 'settings follow the player');
      expect(a.walletDue, isFalse, reason: 'the wallet is the server\'s already');
    });
  });
}
