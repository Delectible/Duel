/// How well bots play.
enum Difficulty {
  easy('Easy'),
  normal('Normal'),
  hard('Hard'),

  /// Bots that think: they remember everything, work out what everyone
  /// could be holding and play the game ahead before each move. Never a
  /// look at anything a player couldn't see. (Bought in the store.)
  extraHard('Extra Hard');

  const Difficulty(this.label);

  final String label;

  /// Hard or above.
  bool get sharp => index >= hard.index;

  /// By [name]; one this version doesn't know (a newer app's) plays as
  /// Hard, none at all as [or].
  static Difficulty parse(Object? name, {Difficulty or = Difficulty.normal}) =>
      name is String ? values.asNameMap()[name] ?? hard : or;
}
