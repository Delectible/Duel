import 'package:duel/core/debug/diagnostics.dart';
import 'package:duel/core/debug/oops.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'comply_harness.dart';

class _Memory implements OopsStore {
  var saved = <String>[];
  @override
  Future<List<String>> load() async => saved;
  @override
  Future<void> save(List<String> reports) async => saved = reports;
}

/// The error beacon (1.13) from the app's side: each different error once,
/// a few an hour, nothing while sending fails, off at a switch.
void main() {
  late _Memory memory;
  setUp(() {
    Oops.reset();
    Oops.settle = const Duration(milliseconds: 20);
    Oops.clock = () => DateTime(2026, 12, 22, 10);
    memory = _Memory();
  });
  tearDown(Oops.reset);

  StackTrace at(String where) => StackTrace.fromString('#0 $where (package:duel/x.dart:10:3)\n#1 main');

  Future<Comply> opened(WidgetTester tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final c = Comply(tester);
    await c.open();
    await c.run(() => Oops.attach(c.luca.party, store: memory));
    return c;
  }

  Iterable<Doc> kept(Comply c) => [
    for (final e in c.srv.store.docs.entries)
      if (e.key.startsWith('oops/')) e.value,
  ];

  testWidgets('an error goes once, with the version and the log but nobody’s name', (tester) async {
    final c = await opened(tester);
    Diagnostics.add('screen: poker with Luca');
    // The same error over and over (a build that throws every frame).
    for (var i = 0; i < 50; i++) {
      Diagnostics.error('Null check operator used on a null value at seat $i', at('TableView.build'));
    }
    expect(Oops.queued, 1);
    expect(memory.saved, hasLength(1), reason: 'kept for the next start if the app dies now');
    await c.wait(200);
    expect(Oops.queued, 0);
    expect(memory.saved, isEmpty);
    final doc = kept(c).single;
    expect(doc['count'], 1);
    expect(doc['source'], 'app');
    expect((doc['versions']! as Map).keys.single, isNotEmpty);
    expect((doc['log']! as List).join('\n'), contains('screen: poker with ·'));
    expect(
      '${c.srv.store.docs.entries.where((e) => e.key.startsWith('oops/')).toList()}',
      isNot(contains('Luca')),
    );
    expect(c.srv.calls.where((x) => x.path == '/v1/oops'), hasLength(1));
    await c.close();
  });

  testWidgets('a few an hour at most; the next hour is open again', (tester) async {
    final c = await opened(tester);
    for (var i = 0; i < 30; i++) {
      Diagnostics.error('Something else', at('Screen${String.fromCharCode(65 + i)}.build'));
    }
    await c.wait(200);
    expect(c.srv.calls.where((x) => x.path == '/v1/oops'), hasLength(Oops.perHour));
    Oops.clock = () => DateTime(2026, 12, 22, 11, 1);
    Diagnostics.error('Another', at('Late.build'));
    await c.wait(200);
    expect(c.srv.calls.where((x) => x.path == '/v1/oops'), hasLength(Oops.perHour + 1));
    await c.close();
  });

  testWidgets('sending that fails is never itself reported, and never retried on a timer', (tester) async {
    final c = await opened(tester);
    c.srv.offline = true;
    Diagnostics.error('Broke offline', at('Home.build'));
    await c.wait(2000);
    expect(Oops.queued, 1, reason: 'it waits');
    expect(memory.saved, hasLength(1));
    await c.wait(60000);
    expect(Oops.queued, 1, reason: 'no retry loop, no report about the report');
    // The next start (or the next new error) sends what waited.
    c.srv.offline = false;
    Oops.reset();
    await c.run(() => Oops.attach(c.luca.party, store: memory));
    await c.wait(200);
    expect(kept(c).single['error'], 'Broke offline');
    expect(memory.saved, isEmpty);
    await c.close();
  });

  testWidgets('the referee falling over (a 500) is reported; a plain no and a dropped call are not', (
    tester,
  ) async {
    final c = await opened(tester);
    Oops.callFailed('/v1/parties/abcDEF123456789/start', const OnlineError('Not your turn', status: 409));
    Oops.callFailed('/v1/hello', StateError('offline'));
    expect(Oops.queued, 0);
    Oops.callFailed(
      '/v1/parties/abcDEF123456789/start',
      const OnlineError('Something went wrong', status: 500),
    );
    Oops.callFailed(
      '/v1/parties/zzzYYY987654321/start',
      const OnlineError('Something went wrong', status: 500),
    );
    Oops.callFailed('/v1/oops', const OnlineError('Something went wrong', status: 500));
    expect(Oops.queued, 1, reason: 'one route, one report; its own call never');
    await c.wait(200);
    expect(kept(c).single['error'], 'Call /v1/parties/…/start failed: 500');
    await c.close();
  });

  testWidgets('Settings > Send error reports: on to begin with; off sends nothing and drops what waited', (
    tester,
  ) async {
    final c = await opened(tester);
    await c.go(const SettingsScreen());
    await c.see(find.byKey(const Key('send error reports')));
    expect(Oops.enabled(c.luca.account), isTrue);
    await shot(tester, 'settings_error_reports');
    c.srv.offline = true;
    Diagnostics.error('Waiting', at('A.build'));
    expect(Oops.queued, 1);
    await tester.tap(find.byKey(const Key('send error reports')));
    await c.wait();
    expect(Oops.enabled(c.luca.account), isFalse);
    expect(Oops.queued, 0);
    c.srv.offline = false;
    Diagnostics.error('While off', at('B.build'));
    await c.wait(200);
    expect(kept(c), isEmpty);
    await tester.tap(find.byKey(const Key('send error reports')));
    await c.wait();
    Diagnostics.error('Back on', at('C.build'));
    await c.wait(200);
    expect(kept(c).single['error'], 'Back on');
    await c.close();
  });
}
