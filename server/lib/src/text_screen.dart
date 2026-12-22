part of 'referee.dart';

/// What a host types into a Tabletop helper reaches the whole party (a
/// score counter's names and notes, the spinner's choices, team names), so
/// it goes past the same screen as players' names (1.13, [NameScreen]):
/// a name it turns down becomes a neutral one, other text "···". Only the
/// values under [keys] are looked at: ids and moves are never touched.
/// No reads: the screen is this instance's copy.
extension TextScreen on Referee {
  static const keys = {
    'name', 'names', 'note', 'label', 'title', 'text', 'choices', 'teams', 'results', 'result', 'picked', //
  };

  /// The switch.
  static bool on = true;

  static const hidden = '···';

  /// [op] (a helper's move, or its state) with its typed text screened.
  static Doc screen(Map<Object?, Object?> op) => on
      ? (_walk(op, false, null)! as Map).cast<String, Object?>()
      : {for (final e in op.entries) '${e.key}': e.value};

  static Object? _walk(Object? v, bool typed, String? key) => switch (v) {
    final Map<Object?, Object?> m => {
      for (final e in m.entries) '${e.key}': _walk(e.value, typed || keys.contains(e.key), '${e.key}'),
    },
    final List<Object?> l => [for (final x in l) _walk(x, typed, key)],
    final String s when typed && s.isNotEmpty && !NameScreen.shared.ok(NameScreen.tidy(s)) =>
      key == 'name' || key == 'names' ? NameScreen.neutral(s) : hidden,
    _ => v,
  };
}
