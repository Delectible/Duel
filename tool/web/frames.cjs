// Checks full speed (web/frames.js) in a real browser, as Chrome on Android:
// on by default there and nowhere else. Duel runs on the worker's beats, looks the same, follows
// a resize, and copes when the worker stops or breaks. (Whether it beats 60
// only a phone with a faster screen can say: Performance, Copy.)
//   flutter build web --release --wasm && node tool/web/frames.cjs [player.json]
const { chromium } = require('playwright'), fs = require('fs'), path = require('path');
const root = path.join(__dirname, '../../build/web'), AT = 'https://duel.dingodigital.app';
const player = process.argv[2] ? JSON.parse(fs.readFileSync(process.argv[2], 'utf8')) : {};
const types = { html: 'text/html', js: 'text/javascript', mjs: 'text/javascript', wasm: 'application/wasm', json: 'application/json', png: 'image/png' };
const UA = 'Mozilla/5.0 (Linux; Android 16; Pixel 9 Pro) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36';
let bad = 0;
const say = (ok, what, more = '') => { if (!ok) bad++; console.log(ok ? 'ok  ' : 'BAD ', what, ok ? '' : more); };

// [frames]: what's stored about it (null: nothing, as for everyone).
async function open(browser, frames, ua = UA, change = (js) => js, seed = () => {}) {
  const ctx = await browser.newContext({ viewport: { width: 412, height: 915 }, userAgent: ua });
  await ctx.route('**/*', (r) => {
    const u = new URL(r.request().url());
    // The renderer from Google's CDN is the same file as the build's own.
    let f = /gstatic/.test(u.host) && /canvaskit|skwasm/.test(u.pathname) ? path.join(root, 'canvaskit', path.basename(u.pathname)) : u.origin === AT ? path.join(root, u.pathname) : null;
    if (!f) return r.abort();
    if (fs.existsSync(f) && fs.statSync(f).isDirectory()) f = path.join(f, 'index.html');
    if (!fs.existsSync(f)) return r.fulfill({ status: 404 });
    return r.fulfill({ body: f.endsWith('/frames.js') ? change(fs.readFileSync(f, 'utf8')) : fs.readFileSync(f), contentType: types[path.extname(f).slice(1)] || 'application/octet-stream', headers: { 'cross-origin-opener-policy': 'same-origin', 'cross-origin-embedder-policy': 'credentialless', 'cross-origin-resource-policy': 'cross-origin' } });
  });
  await ctx.addInitScript(([p, v]) => {
    if (sessionStorage.seeded) return;
    sessionStorage.seeded = 1;
    localStorage.setItem('duel.moved', '1');
    for (const k in p) localStorage.setItem(k, p[k]);
    if (v) localStorage.setItem('duel.frames', v);
  }, [player, frames]);
  await ctx.addInitScript(seed);
  const page = await ctx.newPage(), errors = [];
  // (Firebase is out of reach here.)
  page.on('pageerror', (e) => /firebase/.test(e) || errors.push(String(e)));
  let starts = 0;
  page.on('domcontentloaded', () => starts++);
  await page.goto(AT + '/');
  await page.waitForTimeout(8000);
  // Past the day's bonus.
  await page.mouse.click(206, 556);
  await page.waitForTimeout(2500);
  return { ctx, page, errors, starts: () => starts, state: () => page.evaluate(() => ({ ...window.duelFrames, set: 0, w: [document, ...[...document.querySelectorAll('*')].map((e) => e.shadowRoot)].map((r) => r?.querySelector('flt-canvas-container canvas')?.width).find(Boolean) })) };
}
// How different two pictures are: the share of pixels far apart.
const apart = (page, a, b) => page.evaluate(async ([a, b]) => {
  const px = async (s) => { const i = await createImageBitmap(await (await fetch('data:image/png;base64,' + s)).blob()); const c = new OffscreenCanvas(i.width, i.height).getContext('2d'); c.drawImage(i, 0, 0); return c.getImageData(0, 0, i.width, i.height).data; };
  const [x, y] = [await px(a), await px(b)];
  if (x.length !== y.length) return 1;
  let n = 0;
  for (let i = 0; i < x.length; i += 4) if (Math.abs(x[i] - y[i]) + Math.abs(x[i + 1] - y[i + 1]) + Math.abs(x[i + 2] - y[i + 2]) > 60) n++;
  return n / (x.length / 4);
}, [a.toString('base64'), b.toString('base64')]);
const wheel = async (page, by) => { await page.mouse.move(206, 600); for (let i = 0; i < 20; i++) { await page.mouse.wheel(0, by); await page.waitForTimeout(16); } await page.waitForTimeout(900); };

(async () => {
  const browser = await chromium.launch({ args: ['--enable-unsafe-swiftshader'] });
  const [plain, fast] = await Promise.all([open(browser, 'off'), open(browser, null)]);
  let s = await plain.state();
  say(s.offered && !s.on && s.shown === 0, 'off when chosen, offered on Android', JSON.stringify(s));
  s = await fast.state();
  say(s.on && s.clock === 'worker' && s.shown > 0 && s.hz > 40, 'on by itself: beats and pictures through the worker', JSON.stringify(s));
  let d = await apart(plain.page, await plain.page.screenshot(), await fast.page.screenshot());
  say(d < 0.02, 'home looks the same', d);
  if (process.env.SHOT) fs.writeFileSync(process.env.SHOT, await fast.page.screenshot());
  const before = await fast.page.screenshot();
  await wheel(fast.page, 60);
  d = await apart(fast.page, before, await fast.page.screenshot());
  say(d > 0.05, 'home scrolls', d);
  // A finger drags the page: as many pixels as the finger went, one move a
  // beat at most, and a flick glides on.
  const touch = await fast.ctx.newCDPSession(fast.page), put = (type, y) => touch.send('Input.dispatchTouchEvent', { type, touchPoints: y === null ? [] : [{ x: 206, y }] });
  const heard = await fast.page.evaluate(() => {
    window.ys = [];
    window.addEventListener('pointermove', (e) => { if (!e.isTrusted) window.ys.push([e.timeStamp, e.clientY]); });
    return window.duelFrames.moves;
  });
  const calm = await fast.page.screenshot();
  await put('touchStart', 300);
  for (let y = 300; y <= 700; y += 20) { await put('touchMove', y); await fast.page.waitForTimeout(12); }
  await put('touchEnd', null);
  await fast.page.waitForTimeout(1500);
  const ys = await fast.page.evaluate(() => window.ys);
  const steady = ys.every((p, i) => !i || (p[0] > ys[i - 1][0] && p[1] >= ys[i - 1][1]));
  say((await fast.state()).moves - heard > 5 && steady && ys.length && Math.abs(ys[ys.length - 1][1] - 700) < 21, 'a finger: moves in order, to where it let go', JSON.stringify(ys));
  d = await apart(fast.page, calm, await fast.page.screenshot());
  say(d > 0.05, 'a finger drags the page', d);
  const n = (await fast.state()).shown;
  await fast.page.waitForTimeout(1500);
  say((await fast.state()).shown - n < 80, 'a still page asks for little');
  await fast.page.setViewportSize({ width: 915, height: 412 });
  await fast.page.waitForTimeout(2500);
  await plain.page.setViewportSize({ width: 915, height: 412 });
  await wheel(plain.page, 60);
  await wheel(plain.page, -200);
  await wheel(fast.page, -200);
  s = await fast.state();
  d = await apart(plain.page, await plain.page.screenshot(), await fast.page.screenshot());
  say(s.w === 915 && d < 0.02, 'turned on its side: whole again', s.w + ' ' + d);
  say(!fast.errors.length, 'no errors', fast.errors.join('\n'));
  await fast.ctx.close();
  await plain.ctx.close();

  const broken = (js) => js.replace('} else if (m.picture) {', '$& throw new Error("broken");');
  // A worker that never beats: the page's own frames take over.
  const some = [
    () => open(browser, null, UA, (js) => js.replace('postMessage({ t: performance.timeOrigin', 'if (0) $&')),
    () => open(browser, null, UA, broken),
    // Broken, and nothing can be stored: once round, not for ever.
    () => open(browser, null, UA, broken, () => {
      Storage.prototype.setItem = () => { throw new Error('full'); };
    }),
    // A desktop, and Chrome on Android a day after it couldn't keep up.
    () => open(browser, null, UA.replace('Linux; Android 16; Pixel 9 Pro', 'X11; Linux x86_64').replace(' Mobile', '')),
    () => open(browser, 'rest ' + (Date.now() - 864e5)),
    () => open(browser, 'rest ' + (Date.now() - 30 * 864e5)),
  ];
  // (Two at a time: more, and a slow computer hasn't opened them yet.)
  const mute = [];
  for (let i = 0; i < some.length; i += 2) mute.push(...(await Promise.all(some.slice(i, i + 2).map((f) => f()))));
  s = await mute[0].state();
  const was = await mute[0].page.screenshot();
  await wheel(mute[0].page, 60);
  d = await apart(mute[0].page, was, await mute[0].page.screenshot());
  say(s.clock === 'page' && d > 0.05, 'a silent worker: the page carries on', JSON.stringify(s) + d);
  s = await mute[1].state();
  say(!s.on && (await mute[1].page.evaluate(() => localStorage.getItem('duel.frames'))).startsWith('rest '), 'a broken worker: noted, and Duel starts again without', JSON.stringify(s));
  s = await mute[2].state();
  const starts = mute[2].starts();
  say(!s.on && s.resting && s.w && starts === 2, 'broken with no storage: starts again once', starts + JSON.stringify(s));
  say(!(await mute[3].state()).on, 'not on a desktop');
  s = await mute[4].state();
  say(!s.on && s.resting, 'resting for two weeks after a struggle', JSON.stringify(s));
  say((await mute[5].state()).on, 'then it tries again');
  await browser.close();
  process.exit(bad ? 1 : 0);
})();
