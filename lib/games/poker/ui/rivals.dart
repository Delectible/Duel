import 'dart:math';

import 'package:duel_engine/poker/bot.dart';

import '../../../core/avatars/characters.dart';
import '../../../core/avatars/faces.dart';

/// A bot who keeps coming back: same name, face and way of playing every
/// game, remembers how it's gone against you and says so (and plays on
/// what it remembers of you).
class Rival {
  const Rival(
    this.name,
    this.look,
    this.style, {
    required this.hello,
    required this.beatYou,
    required this.lostToYou,
    required this.back,
    required this.backAhead,
    required this.backBehind,
    this.again = const [],
  });

  final String name;
  final Look look;
  final BotStyle style;

  /// At the start, given your record: (their wins, your wins).
  final String Function(int theirs, int yours) hello;

  /// Other ways to say hello once you've met.
  final List<String> again;

  /// You're back in a game left mid-way: any time, with more chips than
  /// you, with fewer.
  final List<String> back, backAhead, backBehind;

  /// When it knocks you out.
  final List<String> beatYou;

  /// When you knock it out.
  final List<String> lostToYou;

  Persona get persona =>
      Persona(name: name, look: look, avatar: CharacterFaces.byName[name] ?? Avatar.forName(name));

  static String _score(int theirs, int yours) => theirs == yours
      ? "we're all square at $theirs–$yours"
      : (theirs > yours ? "I'm up $theirs–$yours" : "you're up $yours–$theirs");

  static final all = [
    Rival(
      'Vinnie',
      Look.fin,
      BotStyle.shark,
      hello: (t, y) => t + y == 0
          ? "New face. I'm Vinnie. Remember it."
          : 'You again. ${_score(t, y)}. ${t >= y ? 'Let\'s keep it that way.' : 'Not for long.'}',
      beatYou: ['Same as last time.', 'Write that one down.', 'Better luck next game, pal.'],
      lostToYou: ['Fine. Next game.', 'This isn\'t over.', 'You got lucky. Again.'],
      again: ['Well, well. Pull up a chair.', 'I kept your seat warm. For my money.'],
      back: [
        'There you are. Your cards were getting lonely.',
        'Took you long enough.',
        'Right. Where were we?',
      ],
      backAhead: ['Count the chips. I did.', "Back to give me the rest? Kind of you."],
      backBehind: ["Don't get comfy with those chips.", 'You left ahead. Should\'ve stayed gone.'],
    ),
    Rival(
      'Roxy',
      Look.spiky,
      BotStyle.maniac,
      hello: (t, y) => t + y == 0
          ? 'Ooh, fresh chips! Hi, I\'m Roxy.'
          : 'My favourite opponent! ${_score(t, y)}. Shall we?',
      beatYou: ['Wheee! Bye bye!', 'Roxy wins again!', 'Told you I\'d get you.'],
      lostToYou: ['Rematch! Rematch!', 'Okay, okay, you\'re good.', 'Nooo, my chips!'],
      again: ['Yay, it\'s you! Deal, deal, deal!', 'Ooh, this is going to be loud.'],
      back: ['You\'re back! I was so bored!', 'Finally! I had a great hand. Had.', 'Okay okay okay, go!'],
      backAhead: ['Look at my tower! Look at it!', 'I named all my chips while you were gone.'],
      backBehind: ['I\'m coming for that pile!', 'You\'ve got my chips. I want them back!'],
    ),
    Rival(
      'The Professor',
      Look.shades,
      BotStyle.rock,
      hello: (t, y) =>
          t + y == 0 ? 'Good evening. I shall be studying you.' : 'Ah, my student returns. ${_score(t, y)}.',
      beatYou: ['Patience, as ever, prevails.', 'Class dismissed.', 'Study harder.'],
      lostToYou: ['Well played. I shall review my notes.', 'Impressive. Most impressive.', 'Hm. An anomaly.'],
      again: ['Do sit. I have prepared a lesson.', 'Ah. Section two of your education.'],
      back: [
        'We resume. I kept the page marked.',
        'Ah, there you are. Class is in session.',
        'I used the time to think.',
      ],
      backAhead: ['The figures favour me, I believe.', 'You will find the arithmetic unchanged.'],
      backBehind: ['You lead. For the moment.', 'A small sample. It will correct itself.'],
    ),
  ];

  /// Who sits in this game: the rival you've played least lately.
  static Rival pick(Random rng, int Function(String name) played) {
    final least = all.map((r) => played(r.name)).reduce(min);
    final pool = all.where((r) => played(r.name) == least).toList();
    return pool[rng.nextInt(pool.length)];
  }
}
