/// Things to chase in Hold'em against bots (Sit & Go, Boss Tables,
/// tournaments). Earned ones are kept in the
/// [Account] (id -> when); the profile lists them all.
enum Achievement {
  firstWin('First table', 'Win a Hold\'em game against bots.'),
  fullTable('Full house party', 'Win against five bots.'),
  hardWin('Shark tank', 'Win a game on Hard.'),
  sevenDeuce('Seven-deuce glory', 'Win a pot holding 7 and 2, the worst hand there is.'),
  bluffRock('Moved the Rock', 'Bluff the Rock off a pot: win with little while the Rock folds.'),
  underdog('Underdog', 'Win an all-in with under 25% to win.'),
  comeback('Back from the dead', 'Win a game after dropping to 2 big blinds or less.'),
  bounty('Bounty hunter', 'Knock out the bounty bot.'),
  rival('Settled the score', 'Finish ahead of a rival.'),
  quads('Four of a kind', 'Win a showdown with four of a kind.'),
  royal('Royal flush', 'Win with the best hand in poker.'),
  bossLou('Luck ran out', 'Beat Lucky Lou at the Boss Tables.'),
  bossGranny('Sprang the trap', 'Beat Granny Gold at the Boss Tables.'),
  bossChaos('Calm in the storm', 'Beat Captain Chaos at the Boss Tables.'),
  bossMime('Read the unreadable', 'Beat The Mime at the Boss Tables.'),
  bossMadame('Out-studied', 'Beat Madame Nine, the final boss.'),
  ladder('Top of the ladder', 'Beat all five bosses.'),
  tourneyCash('In the money', 'Finish in the top three of a tournament.'),
  tourneyWin('Champion', 'Win a tournament.'),
  mainEvent('Main Event champion', 'Win the Main Event.'),
  finalTable('Boss of Bosses', 'Last one standing at the Final Table, against all five bosses at once.');

  const Achievement(this.title, this.text);

  final String title;
  final String text;

  /// Kept out of sight until the Final Table unlocks (Madame Nine beaten).
  bool get secret => this == finalTable;

  /// Pips paid the first time.
  int get reward => switch (this) {
    finalTable => 10000,
    firstWin || hardWin || fullTable => 100,
    ladder || mainEvent || royal => 1000,
    bossMadame || tourneyWin || quads => 500,
    _ => 250,
  };
}
