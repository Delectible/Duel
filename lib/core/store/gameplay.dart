import 'package:flutter/material.dart';

import '../theme/toon.dart';

/// Things from the store's Gameplay shelf: bought once, yours for good
/// (kept with everything else you own, as `play.<id>`).
class GameplayItem {
  const GameplayItem({
    required this.id,
    required this.name,
    required this.blurb,
    required this.points,
    required this.price,
    required this.icon,
    required this.color,
  });

  final String id, name, blurb;

  /// What you get, a few words each.
  final List<String> points;
  final int price;
  final IconData icon;
  final Color color;

  /// How it's saved among what you own.
  String get key => 'play.$id';
}

const extraHard = GameplayItem(
  id: 'extra_hard',
  name: 'Extra Hard',
  blurb: 'Bots that count, bluff and remember.',
  points: [
    'A fourth level, for every game with bots',
    'Fiercest at Spades, Hearts and Goofspiel',
    'Close to Hard at Farkle, Mahjong and poker',
  ],
  price: 10000,
  icon: Icons.local_fire_department_rounded,
  color: Toon.purple,
);

const gameplayItems = [extraHard];
