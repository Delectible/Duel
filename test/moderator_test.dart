import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/moderator/mod_controller.dart';
import 'package:duel/features/moderator/moderator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// The referee's answers, made up (shaped as server/lib/src/mod_desk.dart
/// answers them), and every call made.
class FakeModApi implements ModApi {
  FakeModApi({this.password = 'open sesame'});

  final String password;
  final calls = <(String, Doc)>[];
  var revoked = false;

  static final now = DateTime.now().millisecondsSinceEpoch;
  static const min = 60000;

  static Doc metric(
    String id,
    String group,
    String label,
    num? used,
    num limit, {
    String period = 'day',
    String unit = 'count',
    num? projected,
    bool exact = true,
  }) => {
    'id': id,
    'group': group,
    'label': label,
    'period': period,
    'used': used,
    'limit': limit,
    'unit': unit,
    'exact': exact,
    'projected': projected,
    'busiest': period == 'day' ? 30500 : null,
    'busiestDay': '2026-12-10',
    'average': 9000,
    'ratio': used == null ? null : (projected ?? used) / limit,
    'crossOn': id == 'reads' ? now + 20 * 86400000 : null,
  };

  static Doc player(
    String uid,
    String name, {
    int seenAgo = 30000,
    Doc? doing,
    String platform = 'android',
  }) => {
    'uid': uid,
    'name': name,
    'face': {'hat': 'crown'},
    'platform': platform,
    'version': '1.6.0',
    'seen': now - seenAgo,
    'away': false,
    'doing': doing,
    'created': now - 9 * 86400000,
    'friendCode': 'DUEL-${name.toUpperCase()}',
    'friends': 3,
  };

  final answers = <String, Doc>{
    'usage': {
      'at': now,
      'reads': 12,
      'exact': false,
      'note':
          "Couldn't read Cloud Monitoring. These are this server's own counts from the last 3 h: estimates.",
      'metrics': [
        metric('reads', 'Firestore', 'Document reads', 14200, 50000, projected: 30500),
        metric('writes', 'Firestore', 'Document writes', 3100, 20000, projected: 6200),
        metric('deletes', 'Firestore', 'Document deletes', 40, 20000, projected: 80),
        metric('stored', 'Firestore', 'Data stored', 3 << 20, 1 << 30, period: 'now', unit: 'bytes'),
        metric('firestoreEgress', 'Firestore', 'Data sent', null, 10 << 30, period: 'now', unit: 'bytes'),
        metric('requests', 'Cloud Run', 'Requests', 210000, 2000000, period: 'month', projected: 450000),
        metric(
          'vcpu',
          'Cloud Run',
          'vCPU time',
          41000,
          180000,
          period: 'month',
          unit: 'seconds',
          projected: 88000,
        ),
        metric(
          'memory',
          'Cloud Run',
          'Memory time',
          20500,
          360000,
          period: 'month',
          unit: 'gibSeconds',
          projected: 44000,
        ),
        metric(
          'runEgress',
          'Cloud Run',
          'Data sent',
          90 << 20,
          1 << 30,
          period: 'month',
          unit: 'bytes',
          projected: 190 << 20,
        ),
      ],
      'daily': [
        for (var i = 0; i < 14; i++)
          {
            'day': '2026-12-${(i + 2).toString().padLeft(2, '0')}',
            'reads': 2000 + i * 1800 + (i == 8 ? 12000 : 0),
            'writes': 600 + i * 300,
            'deletes': 10,
            'requests': 5000 + i * 900,
          },
      ],
      'outlook': {
        'level': 'medium',
        'reason': 'Reads at 61% of the daily limit on the busiest day (Dec 10) (estimate)',
      },
    },
    'server': {
      'at': now,
      'instance': {
        'startedAt': now - 3 * 3600000,
        'uptimeMs': 3 * 3600000 + 12 * min,
        'revision': 'duel-referee-00042-xyz',
        'service': 'duel-referee',
        'region': 'us-east4',
        'requests': 18234,
        'clientErrors': 41,
        'serverErrors': 2,
        'p50': 38,
        'p95': 210,
      },
      'fleet': {
        'instances': 1,
        'coldStarts': 4,
        'p50': 41,
        'p95': 260,
        'requests': 52000,
        'errors': 3,
        'errorRate': 3 / 52000,
      },
      'errors': [
        {
          'at': now - 5 * min,
          'route': '/v1/matches/:id/move',
          'status': 500,
          'message': 'StateError: Bad state: no element',
        },
        {'at': now - 50 * min, 'route': '/v1/cash/kitchen/tick', 'status': 500, 'message': 'HTTP 500'},
      ],
    },
    'numbers': {
      'at': now,
      'reads': 1,
      'today': '2026-12-22',
      'since': '2026-12-04',
      'window': 14,
      'days': [
        for (var i = 0; i < 14; i++)
          {
            'day': '2026-12-${(i + 9).toString().padLeft(2, '0')}',
            'active': 12 + i * 3,
            'new': 1 + i % 5 * 2,
          },
      ],
      'new': 58,
      'party': 41,
      'game': 33,
      'invited': 24,
      'invitedGame': 17,
      'links': 31,
      'linksDead': 3,
      'day': {'of': 46, 'back': 19, 'from': '2026-12-06', 'to': '2026-12-19'},
      'week': {'on': '2026-12-24'},
      'games': [
        {'game': 'holdem', 'started': 64, 'finished': 41},
        {'game': 'blackjack', 'started': 22, 'finished': 20},
        {'game': 'cash', 'started': 18, 'finished': 0},
        {'game': 'connect4', 'started': 9, 'finished': 9},
      ],
    },
    'overview': {
      'at': now,
      'reads': 14,
      'attention': [
        {'text': '2 open reports', 'level': 'orange', 'tab': 'reports'},
        {'text': '1 stuck game', 'level': 'red', 'tab': 'parties'},
        {'text': '2 server errors in the last hour', 'level': 'orange', 'tab': 'usage'},
      ],
      'reportsOpen': 2,
      'suspended': 1,
      'namesReset': 1,
      'notice': null,
      'online': 3,
      'playing': 2,
      'parties': 14,
      'liveGames': 2,
      'stuckGames': 1,
      'playedToday': 23,
      'total': 41,
      'seenToday': 8,
      'seenDay': 9,
      'free': [
        {
          'id': 'reads',
          'label': 'Document reads',
          'period': 'day',
          'share': 0.04,
          'heading': 0.09,
          'exact': false,
        },
        {
          'id': 'writes',
          'label': 'Document writes',
          'period': 'day',
          'share': 0.002,
          'heading': 0.004,
          'exact': false,
        },
        {'id': 'stored', 'label': 'Data stored', 'period': 'now', 'share': 0.003, 'heading': 0.003},
        {'id': 'requests', 'label': 'Requests', 'period': 'month', 'share': 0.1, 'heading': 0.45},
      ],
      'freeExact': false,
      'sweep': {
        'at': now - 23 * min,
        'result': {'games': 1, 'parties': 2, 'kept': 0, 'tools': 0, 'hands': 0},
      },
      'nextSweep': now + 37 * min,
      'players': [
        player('u1', 'Luca', doing: {'kind': 'match', 'game': 'spades', 'id': 'm1'}),
        player('u2', 'Sam', doing: {'kind': 'cash', 'id': 'kitchen'}, platform: 'ios'),
        player('u3', 'Kit', doing: {'kind': 'home'}),
      ],
      'byKind': {'match': 1, 'cash': 1, 'home': 1},
      'byGame': {'spades': 1},
      'versions': {'1.6.0': 7, '1.5.2': 2},
      'platforms': {'android': 6, 'ios': 3},
    },
    'parties': {
      'at': now,
      'reads': 21,
      'hours': 6,
      'parties': [
        {
          'id': 'p1',
          'code': 'KX7Q2M',
          'host': 'u1',
          'hostName': 'Luca',
          'members': [
            {
              'uid': 'u1',
              'name': 'Luca',
              'face': {'hat': 'cap'},
              'version': '1.8.1',
              'host': true,
              'away': false,
              'seen': now - min,
              'online': true,
              'doing': {'kind': 'match', 'game': 'spades', 'id': 'm1'},
              'platform': 'android',
            },
            {
              'uid': 'u2',
              'name': 'Sam',
              'version': '1.8.0',
              'host': false,
              'away': true,
              'seen': now - 12 * min,
            },
          ],
          'bots': 2,
          'botNames': ['Ace', 'Bo'],
          'last': now - 3 * min,
          'live': 'spades',
          'game': {
            'id': 'm1',
            'game': 'spades',
            'party': 'p1',
            'names': ['Luca', 'Sam', 'Ace', 'Bo'],
            'bots': 2,
            'turn': 'Sam',
            'stake': 50,
            'last': now - min,
            'stuck': false,
          },
          'lingering': false,
        },
        {
          'id': 'p2',
          'code': 'AB34CD',
          'host': 'u4',
          'hostName': 'Jo',
          'members': [
            {'uid': 'u4', 'name': 'Jo', 'host': true, 'away': false},
          ],
          'bots': 0,
          'botNames': <String>[],
          'last': now - 30 * 3600000,
          'lingering': true,
        },
      ],
      'partyCount': 14,
      'lingeringParties': 9,
      'liveCount': 2,
      'matchCount': 30,
      'matches': [
        {'id': 'm1', 'game': 'spades', 'party': 'p1', 'stuck': false},
        {'id': 'm2', 'game': 'connect4', 'party': 'p3', 'stuck': true},
      ],
      'others': [
        {
          'id': 'm2',
          'game': 'connect4',
          'party': 'p3',
          'names': ['Kit', 'Jo'],
          'people': 2,
          'bots': 0,
          'left': 1,
          'turn': 'Jo',
          'stake': 0,
          'paused': true,
          'last': now - 70 * min,
          'stuck': true,
        },
      ],
    },
    'live': {
      'at': now,
      'reads': 9,
      'online': [
        player('u1', 'Luca', doing: {'kind': 'match', 'game': 'spades', 'id': 'm1'}),
        player('u2', 'Sam', doing: {'kind': 'cash', 'id': 'kitchen'}, platform: 'ios'),
        player('u3', 'Kit', doing: {'kind': 'home'}),
      ],
      'byKind': {'match': 1, 'cash': 1, 'home': 1},
      'byGame': {'spades': 1},
      'versions': {'1.6.0': 7, '1.5.2': 2},
      'platforms': {'android': 6, 'ios': 3},
      'seenDay': 9,
      'seenToday': 8,
      'total': 41,
    },
    'players': {
      'players': [
        for (var i = 0; i < 12; i++)
          player('uid$i', ['Luca', 'Sam', 'Kit', 'Jo'][i % 4], seenAgo: i * 3600000),
      ],
      'next': {'seen': 1, 'id': 'uid11'},
    },
    'tables': {
      'at': now,
      'reads': 23,
      'hours': 6,
      'parties': [
        {
          'id': 'p1',
          'code': 'KX7Q2M',
          'host': 'u1',
          'hostName': 'Luca',
          'members': [
            {'uid': 'u1', 'name': 'Luca'},
            {'uid': 'u2', 'name': 'Sam'},
          ],
          'bots': 2,
          'last': now - 3 * min,
          'live': 'spades',
          'lingering': false,
        },
        {
          'id': 'p2',
          'code': 'AB34CD',
          'hostName': 'Jo',
          'members': [
            {'uid': 'u4', 'name': 'Jo'},
          ],
          'bots': 0,
          'last': now - 30 * 3600000,
          'lingering': true,
        },
      ],
      'partyCount': 14,
      'lingeringParties': 9,
      'matches': [
        {
          'id': 'm1',
          'game': 'spades',
          'party': 'p1',
          'names': ['Luca', 'Sam', 'Ace', 'Bo'],
          'people': 2,
          'bots': 2,
          'left': 0,
          'turn': 'Sam',
          'stake': 50,
          'paused': false,
          'last': now - min,
          'stuck': false,
          'lingering': false,
        },
        {
          'id': 'm2',
          'game': 'connect4',
          'party': 'p3',
          'names': ['Kit', 'Jo'],
          'people': 2,
          'bots': 0,
          'left': 1,
          'turn': 'Jo',
          'stake': 0,
          'paused': true,
          'last': now - 70 * min,
          'stuck': true,
          'lingering': false,
        },
      ],
      'liveCount': 2,
      'matchCount': 30,
      'cash': [
        {
          'table': 'cash:kitchen',
          'name': 'Kitchen Table',
          'people': [
            {'uid': 'u2', 'name': 'Sam', 'stack': 1200, 'away': false, 'out': false},
          ],
          'bots': 4,
          'hands': 1834,
          'handLive': true,
          'last': now - 20000,
          'stuck': false,
        },
        {
          'table': 'cash:backRoom',
          'name': 'Back Room',
          'people': <Doc>[],
          'bots': 5,
          'hands': 902,
          'handLive': false,
          'stuck': false,
        },
      ],
      'bj': [
        {
          'table': 'bj:main',
          'name': 'Main floor',
          'people': [
            {'uid': 'u5', 'name': 'Ann'},
          ],
          'bots': 2,
          'phase': 'playing',
          'round': 77,
          'last': now - 9 * min,
          'stuck': true,
        },
      ],
      'here': [
        {
          'id': 'cash.kitchen',
          'phones': {'u2': 4000},
        },
      ],
      'decks': [
        {'id': 'p1', 'members': 2, 'last': now - 3 * min, 'lingering': false},
      ],
      'boards': <Doc>[],
    },
    'admin': {
      'oops': [
        {
          'id': 'aaa',
          'source': 'app',
          'error': 'Null check operator used on a null value',
          'stack': '#0 TableView.build (package:duel/games/poker/ui/table_view.dart:41:9)',
          'count': 3,
          'first': now - 3 * 60 * min,
          'last': now - 2 * min,
          'versions': {'1.13.0': 2, '1.12.1': 1},
          'platforms': {'android': 3},
          'screens': {'phone': 3},
          'log': ['12:00:01 screen: poker'],
        },
        {
          'id': 'bbb',
          'source': 'server',
          'error': 'Bad state: boom',
          'stack': '#0 Referee.createParty',
          'count': 40,
          'first': now - 26 * 60 * min,
          'last': now - 50 * min,
          'versions': {'duel-referee-00042': 40},
          'platforms': {'referee': 40},
          'screens': {'POST v1/parties': 40},
          'log': <String>[],
        },
      ],
      'at': now,
      'notice': {'message': 'Updating the server: back in 10 minutes', 'paused': true, 'at': now - 4 * min},
      'mods': [
        {'uid': 'u1', 'name': 'Luca', 'since': now - 20 * 86400000},
        {'uid': 'u9', 'name': 'Rae', 'since': now - 2 * 86400000},
      ],
      'words': ['grumpus', 'zork'],
      'allow': ['cockburn'],
      'held': [
        {
          'uid': 'u7',
          'sus': {
            'until': now + 20 * 3600000,
            'at': now - 4 * 3600000,
            'byName': 'Rae',
            'reason': 'stalling',
            'who': 'Max',
          },
        },
        {
          'uid': 'u8',
          'name': {'as': 'Player 4821', 'was': 'Grumpus', 'until': 0, 'at': now - 86400000, 'byName': 'Luca'},
        },
      ],
    },
    'log': {'at': now, 'log': logEntries, 'next': null},
    'reports': {
      'at': now,
      'open': 4,
      'full': false,
      'groups': [
        {
          'uid': 'u6',
          'name': 'Grumpus99',
          'names': ['Grumpus99', 'Grump'],
          'count': 3,
          'reasons': {'name': 2, 'play': 1},
          'latest': now - 6 * min,
          'first': now - 5 * 3600000,
          'where': ['Kitchen Table', 'a party'],
          'reporters': [
            {'uid': 'u2', 'name': 'Sam', 'at': now - 6 * min, 'reason': 'name'},
            {'uid': 'u3', 'name': 'Kit', 'at': now - 3600000, 'reason': 'name'},
            {'uid': 'u4', 'name': 'Jo', 'at': now - 5 * 3600000, 'reason': 'play'},
          ],
          'ids': ['r1', 'r2', 'r3'],
          'held': <String, Object?>{},
        },
        {
          'uid': 'u7',
          'name': 'Max',
          'names': ['Max'],
          'count': 1,
          'reasons': {'other': 1},
          'latest': now - 2 * 3600000,
          'first': now - 2 * 3600000,
          'where': ['Main floor'],
          'reporters': [
            {'uid': 'u2', 'name': 'Sam', 'at': now - 2 * 3600000, 'reason': 'other'},
          ],
          'ids': ['r4'],
          'held': {
            'sus': {'until': now + 20 * 3600000},
          },
        },
      ],
    },
  };

  static final logEntries = <Doc>[
    {
      'id': 'l0',
      'at': now - 2 * min,
      'by': 'u9',
      'byName': 'Rae',
      'kind': 'suspend',
      'target': 'u7',
      'about': 'u7',
      'aboutName': 'Max',
      'detail': {
        'hours': 24,
        'left': ['party:p9'],
      },
      'reason': 'stalling every hand',
    },
    {
      'id': 'l1',
      'at': now - 3 * min,
      'by': 'u1',
      'byName': 'Luca',
      'kind': 'wallet',
      'target': 'u2',
      'about': 'u2',
      'aboutName': 'Sam',
      'detail': {'before': 100, 'balance': 600},
      'reason': 'lost a pot to a bug',
    },
    {
      'id': 'l3',
      'at': now - 9 * min,
      'by': 'u1',
      'byName': 'Luca',
      'kind': 'resetName',
      'target': 'u8',
      'about': 'u8',
      'aboutName': 'Player 4821',
      'detail': {'was': 'Grumpus', 'name': 'Player 4821', 'days': 0, 'blocked': true},
    },
    {
      'id': 'l4',
      'at': now - 12 * min,
      'by': 'u9',
      'byName': 'Rae',
      'kind': 'note',
      'target': 'u2',
      'about': 'u2',
      'aboutName': 'Sam',
      'detail': {'text': 'Asked nicely to stop stalling'},
    },
    {
      'id': 'l2',
      'at': now - 30 * min,
      'by': 'u1',
      'byName': 'Luca',
      'kind': 'endMatch',
      'target': 'm7',
      'detail': {'ended': true, 'game': 'spades'},
    },
    {
      'id': 'l5',
      'at': now - 3 * 3600000,
      'by': 'u1',
      'byName': 'Luca',
      'kind': 'notice',
      'target': 'notice',
      'detail': {
        'notice': {'message': 'Back in 10 minutes', 'paused': true},
      },
    },
  ];

  /// What the next player sheet says is held against them.
  Doc held = {};

  @override
  Future<Doc> call(String what, [Doc body = const {}]) async {
    calls.add((what, body));
    if (what == 'register') {
      if (body['password'] != password) throw const OnlineError("That's not the password");
      return {'mod': true};
    }
    if (revoked) throw const OnlineError('Moderators only');
    if (what == 'player') {
      return {
        'player': {
          ...player('${body['uid']}', 'Sam', doing: {'kind': 'cash', 'id': 'kitchen'}),
          'known': true,
          'who': 'real',
          'signs': ['back', 'device'],
          'human': 70,
          'confidence': 0.88,
        },
        'balance': 1200,
        'mod': false,
        'table': 'cash:kitchen',
        'party': 'p1',
        'held': held,
        'history': [logEntries[1], logEntries[3]],
        'reports': {
          'total': 2,
          'open': 1,
          'made': 1,
          'latest': [
            {
              'id': 'r9',
              'reason': 'play',
              'aboutName': 'Sam',
              'by': 'u3',
              'byName': 'Kit',
              'where': {'kind': 'cash', 'id': 'kitchen', 'label': 'Kitchen Table'},
              'at': now - 40 * min,
              'open': true,
            },
            {
              'id': 'r8',
              'reason': 'name',
              'aboutName': 'Sammy',
              'by': 'u4',
              'byName': 'Jo',
              'where': {'kind': 'party', 'id': 'p1', 'label': 'a party'},
              'at': now - 3 * 86400000,
              'open': false,
              'closed': {'how': 'dismissed'},
            },
          ],
        },
      };
    }
    if (what == 'action') {
      return switch (body['kind']) {
        'suspend' => () {
          held = {
            ...held,
            'sus': {'until': now + 86400000, 'at': now, 'byName': 'Luca', 'reason': body['reason']},
          };
          return <String, Object?>{'ok': true, 'hours': body['hours']};
        }(),
        'unsuspend' => () {
          held = {...held}..remove('sus');
          return <String, Object?>{'ok': true};
        }(),
        'resetName' => {'ok': true, 'was': 'Grumpus99', 'name': 'Player 4821'},
        'dismissReports' => {
          'ok': true,
          'ids': ['r1', 'r2', 'r3'],
        },
        _ => {'ok': true},
      };
    }
    if (what == 'names') {
      final bad = '${body['test']}'.toLowerCase().contains('grumpus');
      return {
        'name': body['test'],
        'shown': bad ? 'Player 4821' : body['test'],
        'ok': !bad,
        'caught': bad ? 'grumpus' : null,
      };
    }
    if (what == 'search') {
      return {
        'q': body['q'],
        'players': [player('u2', 'Sam')],
        'parties': [(answers['parties']!['parties']! as List).first],
      };
    }
    if (what == 'usage') return {...answers['usage']!, 'server': answers['server']};
    return answers[what] ?? (throw OnlineError('No $what'));
  }
}

void main() {
  late Account account;

  Widget app(Widget home) => AccountScope(
    account: account,
    child: PlaySetupScope(
      setup: PlaySetup(),
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  setUp(() => account = Account()..name = 'Luca');

  Future<void> open(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await settle(tester);
    await tester.tap(find.byKey(key));
    await settle(tester);
  }

  for (final dark in [false, true]) {
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      testWidgets('dashboard ${dark ? 'dark' : 'light'} on $phone: every tab reads', (tester) async {
        usePhone(tester, size);
        Toon.dark = dark;
        addTearDown(() => Toon.dark = false);
        final api = FakeModApi();
        await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
        await settle(tester);
        for (final t in ModTab.values) {
          await tester.ensureVisible(find.byKey(Key('mod tab ${t.name}')));
          await tester.tap(find.byKey(Key('mod tab ${t.name}')));
          await settle(tester);
          expect(find.byKey(const Key('mod error')), findsNothing, reason: t.name);
          expect(find.byKey(Key('mod body ${t.name}')), findsOneWidget);
          expect(tester.takeException(), isNull, reason: '${t.name} on $phone');
          await shot(tester, 'mod_${t.name}_${phone}_${dark ? 'dark' : 'light'}');
        }
        expect(
          api.calls.map((c) => c.$1).toSet(),
          containsAll([
            'overview',
            'numbers',
            'reports',
            'parties',
            'players',
            'tables',
            'log',
            'usage',
            'admin',
          ]),
        );
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('usage: the outlook, a bar per limit, the chart; a tap picks a day', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(app(ModDashboard(api: FakeModApi(), every: const Duration(hours: 1))));
    await settle(tester);
    await open(tester, const Key('mod tab usage'));
    expect(find.textContaining('Needing to go paid: Medium'), findsOneWidget);
    expect(find.byKey(const Key('mod usage reads')), findsOneWidget);
    expect(find.text('Estimates'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('mod chart firestore')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('Dec 15:'), findsWidgets, reason: 'the latest day');
    final chart = find.byKey(const Key('mod chart firestore'));
    await settle(tester); // let the scroll come to rest, or it swallows the tap
    await tester.tapAt(tester.getTopLeft(chart) + const Offset(60, 80));
    await tester.pump();
    expect(find.textContaining('Dec 2:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('launch: the invite number first, how far new players get, the games, what is left out', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    final api = FakeModApi();
    await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
    await settle(tester);
    await open(tester, const Key('mod tab numbers'));
    Color? headline() => tester.widget<ToonBox>(find.byKey(const Key('mod launch'))).color;
    expect(find.text('17 of 24 people who came by an invite finished a game'), findsOneWidget);
    expect(headline(), Toon.green);
    expect(find.text('33 · 57%'), findsOneWidget);
    expect(find.text('19 of 46 · 41%'), findsOneWidget);
    expect(find.text('From Dec 24'), findsOneWidget, reason: 'too soon to say who came back next week');
    final list = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.byKey(const Key('mod game cash')), 200, scrollable: list);
    expect(find.text('18 sat down'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Games against bots'), 200, scrollable: list);
    expect(find.textContaining('never reach the referee'), findsOneWidget);

    // Too few to judge: said so, and no colour either way.
    api.answers['numbers'] = {...api.answers['numbers']!, 'invited': 4, 'invitedGame': 0};
    await tester.tap(find.byKey(const Key('mod refresh')));
    await settle(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('mod launch')), -300, scrollable: list);
    expect(find.textContaining('Too few to say yet'), findsOneWidget);
    expect(headline(), Toon.card);
    // Enough, and poor.
    api.answers['numbers'] = {...api.answers['numbers']!, 'invited': 10, 'invitedGame': 1};
    await tester.tap(find.byKey(const Key('mod refresh')));
    await settle(tester);
    expect(headline(), Toon.red);
    // The first day: nothing yet, and nothing breaks.
    api.answers['numbers'] = {
      'since': '2026-12-22',
      'window': 14,
      'days': <Doc>[],
      'games': <Doc>[],
      'day': {'on': '2026-12-25'},
      'week': {'on': '2027-01-06'},
    };
    await tester.tap(find.byKey(const Key('mod refresh')));
    await settle(tester);
    expect(find.text('Nobody new has come by an invite yet'), findsOneWidget);
    expect(find.text('From Jan 6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('actions: confirm, then the referee is asked (and a wallet needs a reason)', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final api = FakeModApi();
    await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
    await settle(tester);
    await tester.tap(find.byKey(const Key('mod tab parties')));
    await settle(tester);
    final end = find.descendant(of: find.byKey(const Key('mod match m2')), matching: find.text('End'));
    await tester.ensureVisible(end);
    await settle(tester);
    await tester.tap(end);
    await settle(tester);
    expect(find.byKey(const Key('mod confirm')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('mod reason')), 'stuck for an hour');
    await tester.tap(find.byKey(const Key('mod go')));
    await settle(tester);
    expect(api.calls.where((c) => c.$1 == 'action').single.$2, {
      'kind': 'endMatch',
      'match': 'm2',
      'reason': 'stuck for an hour',
    });

    // A player: change their pips.
    await open(tester, const Key('mod tab overview'));
    await open(tester, const Key('mod player u2'));
    expect(find.byKey(const Key('mod player sheet')), findsOneWidget);
    expect(find.text('0.88 · probably real'), findsOneWidget);
    await shot(tester, 'mod_player_sheet');
    await open(tester, const Key('mod pips'));
    await tester.enterText(find.byKey(const Key('mod field')), '500');
    await tester.pump();
    final go = find.byKey(const Key('mod go'));
    expect(tester.widget<ToonButton>(go).onPressed, isNull, reason: 'no reason yet');
    await tester.enterText(find.byKey(const Key('mod reason')), 'refund');
    await tester.pump();
    expect(find.descendant(of: go, matching: find.text('Give 500')), findsOneWidget);
    await tester.tap(go);
    await settle(tester);
    expect(api.calls.where((c) => c.$1 == 'action').last.$2, {
      'kind': 'wallet',
      'uid': 'u2',
      'delta': 500,
      'reason': 'refund',
    });
    // Undo takes it back.
    await tester.tap(find.byKey(const Key('mod undo')));
    await settle(tester);
    expect(api.calls.where((c) => c.$1 == 'action').last.$2, {
      'kind': 'wallet',
      'uid': 'u2',
      'delta': -500,
      'reason': 'Undo: refund',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reports: a card per player; suspend needs a reason, dismiss can be undone, reset blocks the name',
    (tester) async {
      usePhone(tester, phones['pixel9pro']!);
      final api = FakeModApi();
      await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
      await settle(tester);
      await open(tester, const Key('mod tab reports'));
      final card = find.byKey(const Key('mod report u6'));
      expect(find.descendant(of: card, matching: find.text('Grumpus99')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.textContaining('Offensive name ×2')), findsOneWidget);
      expect(find.byKey(const Key('mod report suspend u7')), findsNothing, reason: 'suspended already');
      Doc last() => api.calls.where((c) => c.$1 == 'action').last.$2;

      // Suspend: how long, and why.
      await open(tester, const Key('mod report suspend u6'));
      expect(find.byKey(const Key('mod confirm')), findsOneWidget);
      await shot(tester, 'mod_suspend_dialog');
      expect(
        tester.widget<ToonButton>(find.byKey(const Key('mod go'))).onPressed,
        isNull,
        reason: 'no reason yet',
      );
      await tester.tap(find.byKey(const Key('mod pick 168')));
      await tester.enterText(find.byKey(const Key('mod reason')), 'that name, three times');
      await tester.pump();
      await tester.tap(find.byKey(const Key('mod go')));
      await settle(tester);
      expect(last(), {'kind': 'suspend', 'uid': 'u6', 'hours': 168, 'reason': 'that name, three times'});
      expect(find.text('Grumpus99 suspended for 7 days'), findsOneWidget);
      await shot(tester, 'mod_suspended_toast');
      await tester.tap(find.byKey(const Key('mod undo')));
      await settle(tester);
      expect(last(), {'kind': 'unsuspend', 'uid': 'u6', 'reason': 'Undo'});

      // Reset the name, and block it for everyone; undo gives both back.
      await open(tester, const Key('mod report rename u6'));
      await tester.tap(find.byKey(const Key('mod tick')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('mod go')));
      await settle(tester);
      expect(last(), {'kind': 'resetName', 'uid': 'u6', 'days': 7, 'block': true});
      await tester.tap(find.byKey(const Key('mod undo')));
      await settle(tester);
      expect(api.calls.where((c) => c.$1 == 'action').map((c) => c.$2).toList().reversed.take(2), [
        {
          'kind': 'words',
          'unblock': ['Grumpus99'],
          'reason': 'Undo',
        },
        {'kind': 'unlockName', 'uid': 'u6', 'reason': 'Undo'},
      ]);

      // Dismiss; undo reopens those very reports.
      await open(tester, const Key('mod report dismiss u6'));
      await tester.tap(find.byKey(const Key('mod go')));
      await settle(tester);
      expect(last(), {'kind': 'dismissReports', 'uid': 'u6'});
      await tester.tap(find.byKey(const Key('mod undo')));
      await settle(tester);
      expect(last(), {
        'kind': 'reopenReports',
        'uid': 'u6',
        'ids': ['r1', 'r2', 'r3'],
        'reason': 'Undo',
      });

      // None left: says so.
      api.answers['reports'] = {'at': FakeModApi.now, 'open': 0, 'groups': <Doc>[]};
      await tester.tap(find.byKey(const Key('mod refresh')));
      await settle(tester);
      expect(find.text('No open reports'), findsOneWidget);
      await shot(tester, 'mod_reports_empty');
      expect(tester.takeException(), isNull);
    },
  );

  for (final MapEntry(key: phone, value: size) in {...phones, 'laptop': desktops['laptop']!}.entries) {
    testWidgets(
      '$phone: a player’s sheet: suspend, then it says so and can be lifted; a note; their history',
      (tester) async {
        if (phone == 'laptop') {
          useDesktop(tester, size);
        } else {
          usePhone(tester, size);
        }
        final api = FakeModApi();
        await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
        await settle(tester);
        await open(tester, const Key('mod player u2'));
        expect(find.byKey(const Key('mod player sheet')), findsOneWidget);
        expect(find.byKey(const Key('mod lift')), findsNothing);
        expect(find.byKey(const Key('mod copy u2')), findsOneWidget);
        Doc last() => api.calls.where((c) => c.$1 == 'action').last.$2;

        await open(tester, const Key('mod suspend'));
        await tester.enterText(find.byKey(const Key('mod reason')), 'stalling');
        await tester.pump();
        await shot(tester, 'mod_suspend_$phone');
        await tester.ensureVisible(find.byKey(const Key('mod go')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('mod go')));
        await settle(tester);
        expect(last(), {'kind': 'suspend', 'uid': 'u2', 'hours': 24, 'reason': 'stalling'});
        // The sheet reads again: suspended, with Lift; no second Suspend.
        expect(find.byKey(const Key('mod lift')), findsOneWidget);
        expect(find.byKey(const Key('mod suspend')), findsNothing);
        expect(find.textContaining('Suspended ·'), findsOneWidget);
        await shot(tester, 'mod_player_$phone');

        // Reports and history are further down.
        final list = find
            .descendant(of: find.byKey(const Key('mod player sheet')), matching: find.byType(Scrollable))
            .first;
        await tester.scrollUntilVisible(find.textContaining('Cheating or stalling'), 120, scrollable: list);
        await tester.scrollUntilVisible(find.textContaining('Asked nicely to stop'), 120, scrollable: list);
        await settle(tester);
        await shot(tester, 'mod_player_history_$phone');
        await tester.scrollUntilVisible(find.byKey(const Key('mod lift')), -120, scrollable: list);
        await settle(tester);
        await open(tester, const Key('mod lift'));
        await tester.tap(find.byKey(const Key('mod go')));
        await settle(tester);
        expect(last(), {'kind': 'unsuspend', 'uid': 'u2'});
        expect(find.byKey(const Key('mod lift')), findsNothing);

        await open(tester, const Key('mod note'));
        expect(tester.widget<ToonButton>(find.byKey(const Key('mod go'))).onPressed, isNull);
        await tester.enterText(find.byKey(const Key('mod reason')), 'second warning');
        await tester.pump();
        await tester.tap(find.byKey(const Key('mod go')));
        await settle(tester);
        expect(last(), {'kind': 'note', 'uid': 'u2', 'text': 'second warning'});
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('players: only likely bots are marked, filtered and removed', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final api = FakeModApi();
    Doc judged(String uid, String name, String who, List<String> signs, [String platform = 'android']) => {
      ...FakeModApi.player(uid, name, platform: platform, seenAgo: 5 * 3600000),
      'who': who,
      'signs': signs,
    };
    final robots = [judged('r1', 'Alex', 'bot', []), judged('r2', '李伟', 'bot', [], 'ios')];
    api.answers['players'] = {
      'at': 0,
      'next': null,
      'players': [
        judged('u2', 'Sam', 'real', ['back', 'friends']),
        judged('n1', 'Max', 'fresh', []),
        ...robots,
      ],
    };
    await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
    await settle(tester);
    await open(tester, const Key('mod tab players'));
    expect(find.text('likely a bot'), findsNWidgets(2));
    expect(find.byKey(const Key('mod remove bots')), findsNothing);
    await shot(tester, 'mod_players');

    api.answers['players'] = {'at': 0, 'next': null, 'looked': 212, 'players': robots};
    await open(tester, const Key('mod players who WhoIs.bot'));
    expect(api.calls.last.$2, {'who': 'bot'});
    expect(find.text('Sam'), findsNothing);
    expect(find.text('2 of the last 212 seen'), findsOneWidget);
    await shot(tester, 'mod_players_bots');
    await open(tester, const Key('mod remove bots'));
    await tester.tap(find.text('Remove'));
    await settle(tester);
    expect(api.calls.where((c) => c.$1 == 'action').last.$2, {
      'kind': 'forgetBots',
      'uids': ['r1', 'r2'],
    });
    await open(tester, const Key('mod players on ios'));
    expect(api.calls.last.$2, {'who': 'bot', 'platform': 'ios'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('a run of sweeps is one line; a tap opens it; filtered to them, each one shows', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    final now = FakeModApi.now, min = FakeModApi.min;
    Doc sweep(int i, Doc detail) => {
      'id': 'sw$i',
      'at': now - (60 + 60 * i) * min,
      'by': 'sweep',
      'byName': 'Sweep',
      'kind': 'sweep',
      'target': 'idle 12 h',
      'detail': detail,
    };
    final api = FakeModApi();
    api.answers['log'] = {
      'at': now,
      'next': null,
      'log': [
        for (var i = 0; i < 3; i++) sweep(i, {'games': i == 0 ? 1 : 0, 'parties': 1, 'visitors': 0}),
        {...FakeModApi.logEntries.first, 'at': now - 300 * min},
        sweep(9, {'games': 0, 'parties': 0, 'visitors': 1}),
      ],
    };
    await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
    await settle(tester);
    await open(tester, const Key('mod tab log'));
    expect(find.text('3 sweeps'), findsOneWidget);
    expect(find.text('1 game ended · 3 parties closed'), findsOneWidget);
    // On its own past the suspension: an ordinary line.
    expect(find.text('Sweep tidied up'), findsOneWidget);
    expect(find.text('1 one-time visitor removed'), findsOneWidget);
    await shot(tester, 'mod_log_folded');
    await open(tester, const Key('mod log run sw2'));
    expect(find.text('Sweep tidied up'), findsNWidgets(4));
    await shot(tester, 'mod_log_open');
    await open(tester, const Key('mod log run sw2'));
    expect(find.text('Sweep tidied up'), findsOneWidget);
    await open(tester, const Key('mod log kind LogGroup.upkeep'));
    expect(find.text('3 sweeps'), findsNothing);
    expect(find.text('Sweep tidied up'), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the log filters by kind, moderator and word; search finds players and parties from any tab', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    final api = FakeModApi();
    await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
    await settle(tester);
    await open(tester, const Key('mod tab log'));
    expect(find.text('Rae suspended Max'), findsOneWidget);
    expect(find.text('Luca ended a spades game'), findsOneWidget);
    await open(tester, const Key('mod log kind LogGroup.people'));
    expect(find.text('Luca ended a spades game'), findsNothing);
    expect(find.text('Luca changed Sam’s pips'), findsOneWidget);
    await open(tester, const Key('mod log by Rae'));
    expect(find.text('Luca changed Sam’s pips'), findsNothing);
    expect(find.text('Rae noted on Sam'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('mod log filter')), 'max');
    await settle(tester);
    expect(find.text('Rae noted on Sam'), findsNothing);
    expect(find.text('Rae suspended Max'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('mod log filter')), 'zzz');
    await settle(tester);
    expect(find.text('Nothing matches'), findsOneWidget);

    // The search button: the Players tab, ready to type.
    await tester.tap(find.byKey(const Key('mod find')));
    await settle(tester);
    expect(find.byKey(const Key('mod body players')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('mod search')), 'KX7Q2M');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
    expect(api.calls.last.$1, 'search');
    expect(api.calls.last.$2, {'q': 'KX7Q2M'});
    expect(find.byKey(const Key('mod party p1')), findsOneWidget, reason: 'the party by its code');
    expect(find.byKey(const Key('mod player u2')), findsOneWidget);
    await shot(tester, 'mod_search');
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin: a notice that clears itself; blocked words; try a name; who’s held', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final api = FakeModApi();
    await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
    await settle(tester);
    await open(tester, const Key('mod tab admin'));
    expect(api.calls.last.$1, 'admin');
    expect(api.calls.last.$2, {'lean': true});
    Doc last() => api.calls.where((c) => c.$1 == 'action').last.$2;

    await open(tester, const Key('mod notice for 60'));
    await open(tester, const Key('mod notice save'));
    expect(find.textContaining('clears itself'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mod go')));
    await settle(tester);
    expect(last(), {
      'kind': 'notice',
      'message': 'Updating the server: back in 10 minutes',
      'paused': true,
      'minutes': 60,
    });

    // The switches: the shared tables (asked first), and the versions.
    await open(tester, const Key('mod shared tables'));
    expect(find.text('Open the shared tables?'), findsOneWidget);
    await shot(tester, 'mod_switches');
    await tester.tap(find.byKey(const Key('mod go')));
    await settle(tester);
    expect(last(), {'kind': 'features', 'sharedTables': true});
    await tester.ensureVisible(find.byKey(const Key('mod min version')));
    await tester.enterText(find.byKey(const Key('mod min version')), '2.0.0');
    await open(tester, const Key('mod versions save'));
    await tester.tap(find.byKey(const Key('mod go')));
    await settle(tester);
    expect(last(), {'kind': 'features', 'minVersion': '2.0.0', 'latestVersion': ''});

    // Errors (1.13): one row an error with its count; a tap for the detail.
    await tester.ensureVisible(find.byKey(const Key('mod oops aaa')));
    expect(find.textContaining('Seen in 1.13.0 ×2, 1.12.1 ×1'), findsOneWidget);
    double y(String id) => tester.getTopLeft(find.byKey(Key('mod oops $id'))).dy;
    expect(y('aaa'), lessThan(y('bbb')), reason: 'newest first');
    await shot(tester, 'mod_errors');
    await open(tester, const Key('mod oops sort'));
    expect(y('bbb'), lessThan(y('aaa')), reason: 'most seen first');
    await open(tester, const Key('mod oops aaa'));
    expect(find.byKey(const Key('mod oops detail')), findsOneWidget);
    expect(find.textContaining('table_view.dart'), findsOneWidget);
    expect(find.textContaining('screen: poker'), findsOneWidget);
    await shot(tester, 'mod_error_detail');
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);

    expect(find.byKey(const Key('mod held u7')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('mod word')));
    await tester.enterText(find.byKey(const Key('mod word')), 'blorp');
    await tester.pump();
    await open(tester, const Key('mod word block'));
    expect(last(), {
      'kind': 'words',
      'block': ['blorp'],
    });
    await tester.tap(find.byKey(const Key('mod undo')));
    await settle(tester);
    expect(last(), {
      'kind': 'words',
      'unblock': ['blorp'],
    });

    await tester.ensureVisible(find.byKey(const Key('mod try name')));
    await tester.enterText(find.byKey(const Key('mod try name')), 'xGrumpusx');
    await open(tester, const Key('mod try go'));
    expect(find.textContaining('would show as Player 4821'), findsOneWidget);
    await shot(tester, 'mod_names');
    expect(tester.takeException(), isNull);
  });

  testWidgets('overview: what needs a look first, the numbers, the free tier, the sweep; More unfolds', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    final api = FakeModApi();
    await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
    await settle(tester);
    expect(api.calls.first.$1, 'overview', reason: 'the first tab');
    // Red first; a tap goes where it's dealt with.
    final stuck = tester.getTopLeft(find.text('1 stuck game')).dy;
    expect(stuck, lessThan(tester.getTopLeft(find.text('2 open reports')).dy));
    expect(find.text('Open reports'), findsOneWidget);
    expect(find.byKey(const Key('mod reports badge')), findsOneWidget);
    await open(tester, const Key('mod attention reports'));
    expect(find.byKey(const Key('mod body reports')), findsOneWidget);
    await open(tester, const Key('mod tab overview'));
    expect(find.text('Played today'), findsOneWidget);
    expect(find.text('Document reads today: 4% of free · on course for 9%'), findsOneWidget);
    expect(find.text('Data stored: under 1% of free'), findsOneWidget);
    expect(find.text('Last sweep 23m ago: 1 game ended, 2 parties closed'), findsOneWidget);
    expect(find.textContaining('Next sweep in about 3'), findsOneWidget);
    expect(find.text('Platforms (last day)'), findsNothing, reason: 'folded away');
    final more = find.byKey(const Key('mod more More'));
    await tester.ensureVisible(more);
    await settle(tester);
    await tester.tap(more);
    await settle(tester);
    expect(find.text('Platforms (last day)'), findsOneWidget);

    // All good: green, in so many words.
    api.answers['overview'] = {...api.answers['overview']!, 'attention': <Doc>[]};
    await tester.tap(find.byKey(const Key('mod refresh')));
    await settle(tester);
    expect(find.text('All good'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mod to usage')));
    await settle(tester);
    expect(find.textContaining('Needing to go paid'), findsOneWidget);
    expect(find.text('Every instance'), findsNothing, reason: 'server details folded away');
    final details = find.byKey(const Key('mod more Server details'));
    await tester.scrollUntilVisible(details, 300, scrollable: find.byType(Scrollable).last);
    await settle(tester);
    await tester.tap(details);
    await settle(tester);
    expect(find.text('Every instance'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('parties: each with its members; kick one, end its game, end the party', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final api = FakeModApi();
    await tester.pumpWidget(app(ModDashboard(api: api, every: const Duration(hours: 1))));
    await settle(tester);
    await tester.tap(find.byKey(const Key('mod tab parties')));
    await settle(tester);
    expect(api.calls.last.$1, 'parties');
    expect(api.calls.last.$2, {'hours': 6});
    final p1 = find.byKey(const Key('mod party p1'));
    expect(find.descendant(of: p1, matching: find.text('Luca')), findsOneWidget);
    expect(find.descendant(of: p1, matching: find.text('Sam')), findsOneWidget);
    expect(find.descendant(of: p1, matching: find.text('away')), findsOneWidget);
    expect(find.descendant(of: p1, matching: find.textContaining('Playing spades')), findsOneWidget);

    Future<Doc> confirm(Key key) async {
      await open(tester, key);
      expect(find.byKey(const Key('mod confirm')), findsOneWidget);
      await tester.tap(find.byKey(const Key('mod go')));
      await settle(tester);
      return api.calls.where((c) => c.$1 == 'action').last.$2;
    }

    expect(await confirm(const Key('mod kick p1 u2')), {'kind': 'kick', 'party': 'p1', 'uid': 'u2'});
    expect(await confirm(const Key('mod end game m1')), {'kind': 'endMatch', 'match': 'm1'});
    expect(await confirm(const Key('mod end party p2')), {'kind': 'endParty', 'party': 'p2'});

    // Idle after 24 h: the parties are asked again with it.
    await open(tester, const Key('mod hours 24'));
    expect(api.calls.where((c) => c.$1 == 'parties').last.$2, {'hours': 24});
    expect(tester.takeException(), isNull);
  });

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: the password once; wrong says so, right opens the dashboard for good', (
      tester,
    ) async {
      usePhone(tester, size);
      final api = FakeModApi();
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => openModerator(context, api: api),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(find.byKey(const Key('mod login')), findsOneWidget);
      await shot(tester, 'mod_login_$phone');
      await tester.enterText(find.byKey(const Key('mod password')), 'nope');
      await tester.tap(find.byKey(const Key('mod unlock')));
      await settle(tester);
      expect(find.byKey(const Key('mod login error')), findsOneWidget);
      expect(account.moderator, isFalse);
      await tester.enterText(find.byKey(const Key('mod password')), 'open sesame');
      await tester.tap(find.byKey(const Key('mod unlock')));
      await settle(tester);
      expect(account.moderator, isTrue);
      expect(find.byKey(const Key('mod status line')), findsOneWidget);
      expect(api.calls.where((c) => c.$1 == 'register').last.$2, {'password': 'open sesame', 'name': 'Luca'});

      // Next time: straight in (once the login has slid away).
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('mod login')), findsNothing);
      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(find.byKey(const Key('mod login')), findsNothing);
      expect(find.byKey(const Key('mod status line')), findsOneWidget);

      // Revoked: back to the password.
      api.revoked = true;
      await tester.tap(find.byKey(const Key('mod refresh')));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('mod login')), findsOneWidget);
      expect(account.moderator, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('offline (no party service): the moderator entry says so', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => openModerator(context), child: const Text('open')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.textContaining('Online is off'), findsOneWidget);
  });
}
