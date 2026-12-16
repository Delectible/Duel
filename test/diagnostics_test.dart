import 'package:duel/core/debug/diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryLog implements LogStore {
  List<String> saved = [];

  @override
  Future<List<String>> load() async => List.of(saved);

  @override
  Future<void> save(List<String> lines) async => saved = List.of(lines);
}

void main() {
  test('the log is kept over a restart, errors saved at once', () async {
    final store = _MemoryLog();
    Diagnostics.lines.clear();
    Diagnostics.add('first run');
    await Diagnostics.restore(store: store, started: 'run 1');
    Diagnostics.error('boom', null);
    await Future<void>.delayed(Duration.zero);
    expect(store.saved.any((l) => l.contains('ERROR boom')), isTrue);

    // A restart: this run's lines follow the earlier ones.
    Diagnostics.lines.clear();
    Diagnostics.add('second run');
    await Diagnostics.restore(store: store, started: 'run 2');
    final all = Diagnostics.lines.toList();
    expect(
      all.indexWhere((l) => l.contains('first run')),
      lessThan(all.indexWhere((l) => l.contains('run 2'))),
    );
    expect(
      all.indexWhere((l) => l.contains('run 2')),
      lessThan(all.indexWhere((l) => l.contains('second run'))),
    );
    expect(all.any((l) => l.contains('ERROR boom')), isTrue);

    Diagnostics.clear();
    await Future<void>.delayed(Duration.zero);
    expect(store.saved, isEmpty);
  });
}
