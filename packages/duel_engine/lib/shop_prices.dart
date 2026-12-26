/// What everything in the store costs, by its id (`hat.crown`,
/// `back.ghost`): the app's shelves and the referee's gifts agree on it.
/// Anything not here is free. Prices are a first guess.
const shopPrices = <String, int>{
  // Faces: the everyday parts are free, the fun ones cost.
  'color.mint': 100, 'color.lilac': 100, 'color.sky': 100, 'color.pink': 100, 'color.coral': 100, //
  'color.lime': 150, 'color.aqua': 150, 'color.grape': 150,
  'eyes.wink': 100, 'eyes.worried': 100, 'eyes.angry': 100, 'eyes.big': 100, //
  'eyes.shiny': 150, 'eyes.hearts': 250, 'eyes.dizzy': 250,
  'nose.piggy': 150, 'nose.clown': 200,
  'mouth.tongue': 100, 'mouth.wavy': 100, 'mouth.laugh': 100, 'mouth.whistle': 100, //
  'mouth.buck': 150, 'mouth.fangs': 250,
  'hat.headphones': 150, 'hat.bow': 150, 'hat.flower': 150, 'hat.party': 200, 'hat.chef': 250, //
  'hat.cowboy': 300, 'hat.bunny': 300, 'hat.cat': 300, 'hat.propeller': 400, 'hat.pirate': 400,
  'hat.viking': 500, 'hat.topHat': 500, 'hat.wizard': 600, 'hat.horns': 600, 'hat.halo': 800,
  'hat.crown': 1000,
  'extra.bandage': 80, 'extra.tear': 80, 'extra.earrings': 120, 'extra.mustache': 150, //
  'extra.beard': 150, 'extra.goatee': 150, 'extra.scar': 150, 'extra.shades': 200, 'extra.star': 200,
  'extra.eyepatch': 300, 'extra.monocle': 400,
  // Card backs.
  'back.navy': 100, 'back.stripes': 200, 'back.polka': 200, 'back.stars': 300, 'back.ghost': 400, //
  'back.royal': 600,
  // The table: felts, dice, chips.
  'felt.ocean': 200, 'felt.berry': 200, 'felt.teal': 300, 'felt.desert': 300, 'felt.plum': 300, //
  'felt.midnight': 500,
  'dice.cherry': 200, 'dice.ocean': 200, 'dice.mint': 200, 'dice.tangerine': 250, 'dice.bubblegum': 250, //
  'dice.grape': 300, 'dice.midnight': 500, 'dice.gold': 800,
  'chips.candy': 250, 'chips.dots': 250, 'chips.diamonds': 300, 'chips.suits': 400, 'chips.stars': 400, //
  'chips.royal': 800,
  // Duel's own records.
  'music.lateDeal': 1500, 'music.nylonSunday': 1500, 'music.ghostLight': 1500, //
  'music.smallBlind': 1500, 'music.riverboat': 1500, 'music.goldenHour': 1500,
  'music.smokeRings': 1500, 'music.coolHand': 1500, 'music.nightOwl': 1500,
  'music.velvetRoom': 1500, 'music.blueFelt': 1500, 'music.secondHand': 1500,
  'music.pocketAces': 1500, 'music.cityLights': 1500, 'music.softShuffle': 1500,
  'music.penthouse': 1500,
};
