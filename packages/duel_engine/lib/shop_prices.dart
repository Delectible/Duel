/// What everything in the store costs, by its id (`hat.crown`,
/// `back.ghost`): the app's shelves and the referee's gifts agree on it.
/// Anything not here is free. Prices are a first guess, set against a day of
/// light play (its challenges and the streak: some 700 pips): something small
/// a day, a showpiece in a week. The Gameplay shelf costs far more.
const shopPrices = <String, int>{
  // Faces: the everyday parts are free, the fun ones cost.
  'color.mint': 200, 'color.lilac': 200, 'color.sky': 200, 'color.pink': 200, 'color.coral': 200, //
  'color.lime': 300, 'color.aqua': 300, 'color.grape': 300,
  'eyes.wink': 200, 'eyes.worried': 200, 'eyes.angry': 200, 'eyes.big': 200, //
  'eyes.shiny': 300, 'eyes.hearts': 600, 'eyes.dizzy': 600,
  'nose.piggy': 300, 'nose.clown': 400,
  'mouth.tongue': 200, 'mouth.wavy': 200, 'mouth.laugh': 200, 'mouth.whistle': 200, //
  'mouth.buck': 300, 'mouth.fangs': 600,
  'hat.headphones': 300, 'hat.bow': 300, 'hat.flower': 300, 'hat.party': 400, 'hat.chef': 600, //
  'hat.cowboy': 750, 'hat.bunny': 750, 'hat.cat': 750, 'hat.propeller': 1000, 'hat.pirate': 1000,
  'hat.viking': 1500, 'hat.topHat': 1500, 'hat.wizard': 2000, 'hat.horns': 2000, 'hat.halo': 3000,
  'hat.crown': 5000,
  'extra.bandage': 150, 'extra.tear': 150, 'extra.earrings': 200, 'extra.mustache': 300, //
  'extra.beard': 300, 'extra.goatee': 300, 'extra.scar': 300, 'extra.shades': 400, 'extra.star': 400,
  'extra.eyepatch': 750, 'extra.monocle': 1000,
  // Card backs.
  'back.navy': 200, 'back.stripes': 400, 'back.polka': 400, 'back.stars': 750, 'back.ghost': 1000, //
  'back.royal': 2000,
  // The table: felts, dice, chips.
  'felt.ocean': 400, 'felt.berry': 400, 'felt.teal': 750, 'felt.desert': 750, 'felt.plum': 750, //
  'felt.midnight': 1500,
  'dice.cherry': 400, 'dice.ocean': 400, 'dice.mint': 400, 'dice.tangerine': 600, 'dice.bubblegum': 600, //
  'dice.grape': 750, 'dice.midnight': 1500, 'dice.gold': 3000,
  'chips.candy': 600, 'chips.dots': 600, 'chips.diamonds': 750, 'chips.suits': 1000, 'chips.stars': 1000, //
  'chips.royal': 3000,
  // Duel's own records.
  'music.lateDeal': 2500, 'music.nylonSunday': 2500, 'music.ghostLight': 2500, //
  'music.smallBlind': 2500, 'music.riverboat': 2500, 'music.goldenHour': 2500,
  'music.smokeRings': 2500, 'music.coolHand': 2500, 'music.nightOwl': 2500,
  'music.velvetRoom': 2500, 'music.blueFelt': 2500, 'music.secondHand': 2500,
  'music.pocketAces': 2500, 'music.cityLights': 2500, 'music.softShuffle': 2500,
  'music.penthouse': 2500,
};
