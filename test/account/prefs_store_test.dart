import 'package:duel/core/account/prefs_store.dart';
import 'package:duel/core/session/away.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => Away.set(false));

  testWidgets('a burst of changes is written once, after it settles; going away writes at once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = PrefsStore(prefs);
    for (var i = 0; i < 60; i++) {
      store.save('{"volume":$i}');
    }
    expect(prefs.getString('duel.account'), isNull, reason: 'not yet: still settling');
    expect(store.load(), '{"volume":59}', reason: 'the newest, read back at once');
    await tester.pump(const Duration(milliseconds: 300));
    expect(prefs.getString('duel.account'), '{"volume":59}');

    store.save('{"volume":7}');
    Away.set(true);
    expect(prefs.getString('duel.account'), '{"volume":7}', reason: 'the app may not come back');
    store.save('{"volume":8}');
    expect(prefs.getString('duel.account'), '{"volume":8}', reason: 'in the background: no waiting');
  });
}
