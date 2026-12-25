// The store pictures (style A, "bold colour"), from the screens
// `STORE=dir flutter test test/store_shots_test.dart` saves:
//   node tool/store/pictures.cjs dir
// Writes Play's phone, 7 and 10 inch tablet pictures and its banner
// (fastlane/metadata/android/en-AU/images) and the App Store's iPhone
// 6.9 inch and iPad 13 inch ones (fastlane/screenshots/en-AU).
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const shots = process.argv[2];
if (!shots) throw 'node tool/store/pictures.cjs DIR (the screens)';
const root = path.join(__dirname, '../..');
const uri = (file, type) => `data:${type};base64,${fs.readFileSync(file).toString('base64')}`;
const face = (weight, name) =>
  `@font-face{font-family:F;font-weight:${weight};src:url(${uri(`${root}/assets/fonts/Fredoka-${name}.ttf`, 'font/ttf')})}`;
const fonts = face(700, 'Bold') + face(500, 'Medium');
const ink = '#2d2a45';

const pictures = [
  ['friends', 'Friends in.\nCards out.', 'Send a link. They’re at your table.', '#9b6bff'],
  ['holdem', 'Bluff someone\nyou know', 'Hold’em with friends, or five bosses.', '#ffc745'],
  ['liars', 'Everyone lies.\nBy how much?', 'Liar’s Dice, with a cup each.', '#ff7a70'],
  ['home', 'One party.\nEvery game.', 'Finish one, pick the next, stay together.', '#4d9bff'],
  ['spades', 'Bid big.\nBlame partner.', 'Spades for two or four.', '#56c271'],
  ['mahjong', 'Mahjong,\nminus the setup', 'The Card and a guide are built in.', '#ff8a3d'],
  ['tabletop', 'Real cards?\nBring Duel too', 'Scores, dice, chips and a dealer.', '#2ec4b6'],
];

const play = 'fastlane/metadata/android/en-AU/images';
const sizes = [
  // screens, folder, file prefix, width, height, device width
  ['phone', `${play}/phoneScreenshots`, '', 1080, 1920, 800],
  ['tablet', `${play}/sevenInchScreenshots`, '', 1200, 1920, 960],
  ['tablet', `${play}/tenInchScreenshots`, '', 1600, 2560, 1280],
  ['iphone', 'fastlane/screenshots/en-AU', 'iphone_', 1320, 2868, 1070],
  ['ipad', 'fastlane/screenshots/en-AU', 'ipad_', 2064, 2752, 1700],
];

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const save = async (html, w, h, file, type) => {
    await page.setViewportSize({ width: w, height: h });
    await page.setContent(`<!doctype html><style>${fonts}*{box-sizing:border-box;margin:0}
      body{width:${w}px;height:${h}px;overflow:hidden;position:relative;font-family:F;color:${ink}}</style>${html}`);
    await page.evaluate(() => document.fonts.ready);
    // Words that run off the picture: say so.
    const wide = await page.evaluate(() => document.documentElement.scrollWidth > innerWidth);
    if (wide) console.log('BAD  too wide:', file);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    await page.screenshot({ path: file, type, ...(type === 'jpeg' ? { quality: 90 } : {}) });
  };
  for (const [device, folder, prefix, w, h, dw] of sizes) {
    const u = Math.min(w, h * 0.5625) / 1080;
    const top = 560 * u;
    for (const [i, [name, title, line, colour]] of pictures.entries()) {
      await save(
        `<style>body{background:${colour};text-align:center}
        h1{white-space:pre;font-size:${132 * u}px;line-height:1.02;letter-spacing:-.01em;padding-top:${92 * u}px}
        p{font-weight:500;font-size:${44 * u}px;margin-top:${26 * u}px}
        div{position:absolute;top:${top}px;left:${(w - dw) / 2}px;width:${dw}px;height:${h}px;overflow:hidden;
          border:${14 * u}px solid ${ink};border-radius:${76 * u}px;background:#fff6e5}
        img{display:block;width:100%}</style><h1>${title}</h1><p>${line}</p>
        <div><img src="${uri(`${shots}/${device}_${name}.png`, 'image/png')}"></div>`,
        w, h, `${root}/${folder}/${prefix}${i + 1}_${name}.jpg`, 'jpeg',
      );
    }
  }
  const phone = (name, left, top, turn) =>
    `<img src="${uri(`${shots}/phone_${name}.png`, 'image/png')}" style="position:absolute;left:${left}px;top:${top}px;width:215px;transform:rotate(${turn}deg);border:6px solid ${ink};border-radius:26px">`;
  await save(
    `<style>body{background:#9b6bff}h1{position:absolute;left:56px;top:122px;font-size:128px;line-height:1}
    p{position:absolute;left:60px;top:262px;font-weight:500;font-size:37px;line-height:1.2}</style>
    <h1>Duel</h1><p>Card games with friends,<br>wherever they are.</p>
    ${phone('liars', 540, 96, -7)}${phone('holdem', 768, 48, 6)}`,
    1024, 500, `${root}/${play}/featureGraphic.png`, 'png',
  );
  await browser.close();
})();
