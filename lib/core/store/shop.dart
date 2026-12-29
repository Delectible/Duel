import 'package:duel_engine/hash.dart';
import 'package:duel_engine/shop_prices.dart';
import 'package:flutter/material.dart';

import '../avatars/faces.dart';
import '../sound/sound.dart';
import 'cosmetics.dart';

/// What a store item is.
enum ItemKind { face, back, felt, dice, chips, music }

/// One thing in the store: a face part, a card back, a table felt, dice,
/// chips or a music track. [id]s are saved in the account: `hat.crown`,
/// `back.ghost`, `felt.ocean`, `dice.gold`, `chips.stars`, `music.lateDeal`.
class ShopItem {
  const ShopItem._(
    this.id,
    this.name,
    this.price,
    this.kind, {
    this.part,
    this.value,
    this.back,
    this.felt,
    this.dice,
    this.chips,
    this.track,
  });

  final String id;
  final String name;
  final int price;
  final ItemKind kind;

  /// A face item: which part, and its value.
  final FacePart? part;
  final Enum? value;
  final CardBack? back;
  final TableFelt? felt;
  final DiceStyle? dice;
  final ChipStyle? chips;
  final Track? track;

  bool get free => price == 0;

  /// Its name on its own, away from its shelf: "Star chips".
  String get fullName => switch (kind) {
    ItemKind.back => '$name card back',
    ItemKind.felt => '$name felt',
    ItemKind.dice => '$name dice',
    ItemKind.chips => '$name chips',
    ItemKind.face || ItemKind.music => name,
  };

  static ShopItem face(FacePart part, Enum value) => ShopItem._(
    faceId(part, value),
    _title(value.name),
    Shop.price(faceId(part, value)),
    ItemKind.face,
    part: part,
    value: value,
  );

  static ShopItem ofBack(CardBack b) =>
      ShopItem._('back.${b.name}', b.label, Shop.price('back.${b.name}'), ItemKind.back, back: b);

  static ShopItem ofFelt(TableFelt f) =>
      ShopItem._('felt.${f.name}', f.label, Shop.price('felt.${f.name}'), ItemKind.felt, felt: f);

  static ShopItem ofDice(DiceStyle d) =>
      ShopItem._('dice.${d.name}', d.label, Shop.price('dice.${d.name}'), ItemKind.dice, dice: d);

  static ShopItem ofChips(ChipStyle c) =>
      ShopItem._('chips.${c.name}', c.label, Shop.price('chips.${c.name}'), ItemKind.chips, chips: c);

  static ShopItem ofTrack(Track t) =>
      ShopItem._('music.${t.name}', t.label, Shop.price('music.${t.name}'), ItemKind.music, track: t);

  static String faceId(FacePart part, Enum value) => '${part.name}.${value.name}';

  /// "topHat" -> "Top hat".
  static String _title(String name) {
    final words = name.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]!.toLowerCase()}');
    return words[0].toUpperCase() + words.substring(1);
  }

  @override
  bool operator ==(Object other) => other is ShopItem && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// A set of items: own them all and it pays [prize] once and puts a badge
/// on your profile.
class Collection {
  const Collection(this.id, this.name, this.icon, this.color, this.items, this.prize);

  final String id;
  final String name;

  /// The badge.
  final IconData icon;
  final Color color;
  final List<String> items;
  final int prize;
}

/// Prices ([shopPrices], shared with the referee), sets and lookups.
/// Everyday parts are free; the fun ones cost pips.
abstract final class Shop {
  /// What [id] costs (0: free, everyone's).
  static int price(String id) => shopPrices[id] ?? 0;

  static const collections = [
    Collection('pirate', 'Pirate', Icons.sailing_rounded, Color(0xFF2E9BFF), [
      'hat.pirate',
      'extra.eyepatch',
      'extra.scar',
      'felt.ocean',
    ], 500),
    Collection('party', 'Party animal', Icons.celebration_rounded, Color(0xFFFF8A3D), [
      'hat.party',
      'eyes.hearts',
      'mouth.laugh',
      'back.polka',
    ], 500),
    Collection('west', 'Wild West', Icons.landscape_rounded, Color(0xFFC07A3C), [
      'hat.cowboy',
      'extra.mustache',
      'mouth.whistle',
      'felt.desert',
    ], 600),
    Collection('spooky', 'Spooky', Icons.blur_on_rounded, Color(0xFF9B6BFF), [
      'hat.horns',
      'mouth.fangs',
      'eyes.dizzy',
      'back.ghost',
    ], 800),
    Collection('night', 'Night sky', Icons.nights_stay_rounded, Color(0xFF262A44), [
      'hat.wizard',
      'extra.star',
      'back.stars',
      'felt.midnight',
    ], 1000),
    Collection('royal', 'Royalty', Icons.workspace_premium_rounded, Color(0xFFD9A93A), [
      'hat.crown',
      'extra.monocle',
      'back.royal',
      'felt.berry',
    ], 1500),
    Collection('roller', 'High roller', Icons.casino_rounded, Color(0xFFD8343C), [
      'dice.gold',
      'chips.royal',
      'extra.shades',
      'felt.midnight',
    ], 2000),
  ];

  /// Face parts the store shows (the profile's tabs, Head aside: all free).
  static const faceParts = [
    FacePart.color,
    FacePart.eyes,
    FacePart.nose,
    FacePart.mouth,
    FacePart.hat,
    FacePart.extra,
  ];

  static List<Enum> valuesOf(FacePart part) => switch (part) {
    FacePart.color => AvatarColor.values,
    FacePart.shape => HeadShape.values,
    FacePart.eyes => Eyes.values,
    FacePart.nose => Nose.values,
    FacePart.mouth => Mouth.values,
    FacePart.hat => Hat.values,
    FacePart.extra => Extra.values,
  };

  /// Every item, free ones too.
  static final List<ShopItem> all = [
    for (final part in FacePart.values)
      for (final v in valuesOf(part)) ShopItem.face(part, v),
    for (final b in CardBack.values) ShopItem.ofBack(b),
    for (final f in TableFelt.values) ShopItem.ofFelt(f),
    for (final d in DiceStyle.values) ShopItem.ofDice(d),
    for (final c in ChipStyle.values) ShopItem.ofChips(c),
    for (final t in Track.values) ShopItem.ofTrack(t),
  ];

  static final Map<String, ShopItem> byId = {for (final i in all) i.id: i};

  /// Items worth buying (the store's shelves).
  static List<ShopItem> forSale(ItemKind kind, {FacePart? part}) => [
    for (final i in all)
      if (i.kind == kind && !i.free && (part == null || i.part == part)) i,
  ];

  /// There's a deal of the day (off in tests, which run on any date).
  static bool deals = true;

  /// How much the day's deal takes off (percent).
  static const dealOff = 40;

  /// [item]'s price as the day's deal: rounded to a neat 10.
  static int dealPrice(ShopItem item) => (item.price * (100 - dealOff) / 1000).round() * 10;

  /// The deal for [day] ("2026-12-26"): something you don't have yet,
  /// cheaper until midnight. The same all day, whatever you buy (the
  /// account keeps it). Null: you have it all.
  static ShopItem? dealFor(String day, bool Function(ShopItem) owns) {
    final left = [
      for (final i in all)
        if (!i.free && !owns(i)) i,
    ];
    return left.isEmpty ? null : left[fnv1a32('deal $day') % left.length];
  }

  /// The ids of [avatar]'s parts (owned by whoever wears them).
  static Iterable<String> idsOf(Avatar avatar) => [
    for (final part in FacePart.values) ShopItem.faceId(part, avatar.partValue(part)),
  ];
}
