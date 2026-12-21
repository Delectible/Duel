/// Screens the names players type (at most 14 characters, shown to
/// friends and to strangers at the shared tables). Conservative on
/// purpose: a short built-in list of slurs and crude words, plus what the
/// moderators add (`config/moderation`). A name that fails isn't refused:
/// others see a neutral one ("Player 4821") instead.
///
/// How a name is read: split into words (spaces, punctuation, and where a
/// small letter meets a capital), spelled-out letters joined ("f u c k"),
/// look-alike digits and signs turned into letters (0 o, 1 i or l, 3 e,
/// 4 a, 5 s, 7 t, @ a, $ s), accents dropped, repeated letters allowed
/// ("fuuuck"). Strong words are caught anywhere inside a word; short or
/// ambiguous ones only as a whole word, so Scunthorpe, Essex, a raccoon
/// and a therapist are all fine. Words are never joined across a space
/// ("Sushi Time" is fine).
class NameScreen {
  NameScreen({Iterable<String> block = const [], Iterable<String> allow = const []})
    : _inside = [
        for (final w in _builtInside) _pattern(w),
        for (final w in block.map(letters))
          if (w.length >= longWord) _pattern(w),
      ],
      _whole = [
        for (final w in _builtWhole) _pattern(w, whole: true),
        for (final w in block.map(letters))
          if (w.length >= 2 && w.length < longWord) _pattern(w, whole: true),
      ],
      _allow = [
        ..._builtAllow,
        for (final w in allow.map(letters))
          if (w.length >= 2) w,
      ]..sort((a, b) => b.length.compareTo(a.length));

  /// The screen every name goes through ([Referee.cleanName]): the
  /// built-in list until the moderators' words are read.
  static NameScreen shared = NameScreen();

  /// A moderator's word this long is caught inside longer words too;
  /// shorter ones only as a whole word.
  static const longWord = 5;

  final List<RegExp> _inside;
  final List<RegExp> _whole;
  final List<String> _allow;

  // Caught anywhere inside a word.
  static const _builtInside = [
    'fuck', 'fvck', 'phuck', 'nigger', 'nigga', 'faggot', 'cunt', 'bitch', 'asshole', 'arsehole',
    'shithead', 'shitface', 'bullshit', 'dipshit', 'cocksuck', 'dickhead', 'pussy', 'whore', 'slut',
    'tranny', 'retard', 'penis', 'vagina', 'pornhub', 'pornstar', 'jizz', 'molest', 'pedophil', 'paedophil',
    'rapist', 'hitler', 'blowjob', 'handjob', 'wanker', 'wetback', 'killyourself', //
  ];

  // Caught only as a whole word (inside longer words they're often
  // innocent: Harshit, Somporn, Hancock, Essex, grape).
  static const _builtWhole = [
    'fuk', 'fck', 'fuq', 'fuc', 'nigg', 'fag', 'fags', 'shit', 'shits', 'shitty', 'shite', 'chink',
    'chinks', 'spic', 'spics', 'coon', 'coons', 'gook', 'gooks', 'beaner', 'paki', 'pakis', 'nazi', 'nazis',
    'kkk', 'cock', 'cocks', 'sex', 'porn', 'porno', 'anal', 'anus', 'cum', 'cums', 'tits', 'titties', 'rape',
    'raped', 'rapes', 'raping', 'pedo', 'pedos', 'paedo', 'twat', 'twats', 'wank', 'dildo', 'dildos',
    'kys', //
  ];

  // Innocent words that hold one of the above.
  static const _builtAllow = [
    'scunthorpe', 'penistone', 'pussycat', 'pussywillow', 'therapist', 'snigger', 'sniggle', 'slutsk', //
  ];

  static const _accents = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e',
    'ë': 'e', 'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o',
    'ö': 'o', 'ø': 'o', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y', //
  };

  static const _leet = {
    '0': 'o', '1': 'i', '3': 'e', '4': 'a', '5': 's', '6': 'g', '7': 't', '8': 'b', '9': 'g', '@': 'a',
    r'$': 's', '!': 'i', //
  };

  static final _leetL = {..._leet, '1': 'l'};

  /// [word] as a pattern: each letter once or more, a doubled letter at
  /// least twice ("nigger" never matches Niger).
  static RegExp _pattern(String word, {bool whole = false}) {
    final b = StringBuffer(whole ? '^' : '');
    for (var i = 0; i < word.length; i++) {
      var n = 1;
      while (i + 1 < word.length && word[i + 1] == word[i]) {
        n++;
        i++;
      }
      b.write(n == 1 ? '${word[i]}+' : '${word[i]}{$n,}');
    }
    if (whole) b.write(r'$');
    return RegExp(b.toString());
  }

  /// [text] in small letters a–z only (accents dropped).
  static String letters(String text) => _fold(text, const {});

  static String _fold(String text, Map<String, String> signs) {
    final b = StringBuffer();
    for (final rune in text.toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      final c = _accents[ch] ?? signs[ch] ?? ch;
      if (c.length == 1 && c.codeUnitAt(0) >= 97 && c.codeUnitAt(0) <= 122) b.write(c);
    }
    return b.toString();
  }

  static final _breaks = RegExp(r'''[\s_\-.,:;/\\+*~^'"()\[\]{}<>=#%&?|]+''');
  static final _camel = RegExp('(?<=[a-zà-ÿ])(?=[A-Z])');

  /// The words in [name], spelled-out letters joined, each in every
  /// reading (digits as letters, digits dropped).
  static Set<String> _words(String name) {
    final out = <String>{};
    for (final split in [name, name.replaceAll(_camel, ' ')]) {
      final parts = split.split(_breaks).where((p) => p.isNotEmpty).toList();
      final joined = <String>[];
      var run = '';
      for (final p in parts) {
        if (p.runes.length == 1) {
          run += p;
          continue;
        }
        if (run.isNotEmpty) joined.add(run);
        run = '';
        joined.add(p);
      }
      if (run.isNotEmpty) joined.add(run);
      for (final w in joined) {
        out
          ..add(_fold(w, _leet))
          ..add(_fold(w, _leetL))
          ..add(_fold(w, const {}));
      }
    }
    return out..remove('');
  }

  /// The word in [name] that fails (as read), or null: the name is fine.
  String? caught(String name) {
    if (name.contains('1488')) return '1488';
    for (var w in _words(name)) {
      final read = w;
      for (final a in _allow) {
        w = w.replaceAll(a, ' ');
      }
      if (_inside.any((p) => p.hasMatch(w))) return read;
      for (final part in w.split(' ')) {
        if (_whole.any((p) => p.hasMatch(part))) return read;
      }
    }
    return null;
  }

  bool ok(String name) => caught(name) == null;

  /// [name], or the neutral name shown in its place.
  String clean(String name) => ok(name) ? name : neutral(name);

  /// "Player 4821": the same number for the same name every time (so a
  /// player is the same Player at every table), never a word.
  static String neutral(String seed) {
    var h = 0x811c9dc5;
    for (final c in seed.toLowerCase().codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return 'Player ${1000 + h % 9000}';
  }

  /// Characters that don't show but can break a layout or pass one name
  /// off as another (zero-width, direction overrides, control codes).
  static final _hidden = RegExp('[\u0000-\u001F\u007F\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]');

  /// [name] trimmed, without hidden characters.
  static String tidy(String name) => name.replaceAll(_hidden, '').trim();
}
