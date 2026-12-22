import 'dart:math';

import '../avatars/faces.dart';
import 'account.dart';
import '../store/shop.dart';

/// A random face from the parts [account] owns ("Surprise me", and the
/// face a new player starts with).
Avatar surpriseFace(Account account, [Random? rng]) {
  var face = Avatar.random(rng ?? Random());
  for (final part in FacePart.values) {
    if (!account.owns(ShopItem.face(part, face.partValue(part)))) {
      face = face.withPart(part, account.avatar.partValue(part));
    }
  }
  return face;
}
