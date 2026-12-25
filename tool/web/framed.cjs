// The real Duel as a page inside dingodigital.app (its installed app), with
// the headers of web/_headers: the hub isolated or not, faster frames on or
// off. It opens, draws, follows a swipe, and has its own drawing thread
// (crossOriginIsolated) as soon as the hub allows it.
//   flutter build web --release --wasm && node tool/web/framed.cjs player.json [shots dir]
const { chromium } = require('playwright'), fs = require('fs'), path = require('path');
const root = path.join(__dirname, '../../build/web'), HUB = 'https://dingodigital.app', AT = 'https://duel.dingodigital.app';
const player = JSON.parse(fs.readFileSync(process.argv[2], 'utf8')), shots = process.argv[3];
const types = { html: 'text/html', js: 'text/javascript', mjs: 'text/javascript', wasm: 'application/wasm', json: 'application/json', png: 'image/png' };
// What /* says in web/_headers.
const ours = Object.fromEntries(fs.readFileSync(path.join(__dirname, '../../web/_headers'), 'utf8').split('\n/*\n')[1].split('\n\n')[0].trim().split('\n').map((l) => l.trim().split(/: (.*)/)).map(([k, v]) => [k.toLowerCase(), v]));
const UA = 'Mozilla/5.0 (Linux; Android 16; Pixel 9 Pro) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36';
let bad = 0;
async function look(browser, isolated, faster) {
  const name = `hub ${isolated ? 'isolated' : 'plain'}, faster frames ${faster ? 'on' : 'off'}`;
  const ctx = await browser.newContext({ viewport: { width: 412, height: 915 }, hasTouch: true, isMobile: true, userAgent: UA });
  await ctx.route('**/*', (r) => {
    const u = new URL(r.request().url());
    if (u.origin === HUB) return r.fulfill({ contentType: 'text/html', headers: isolated ? { 'cross-origin-opener-policy': 'same-origin', 'cross-origin-embedder-policy': 'credentialless' } : {}, body: `<meta name="viewport" content="width=device-width"><body style="margin:0;background:#222"><div style="height:65px"></div><iframe src="${AT}/" allow="cross-origin-isolated" style="border:0;width:412px;height:850px"></iframe>` });
    const f = /gstatic/.test(u.host) && /canvaskit|skwasm/.test(u.pathname) ? path.join(root, 'canvaskit', path.basename(u.pathname)) : u.origin === AT ? path.join(root, u.pathname === '/' ? 'index.html' : decodeURIComponent(u.pathname)) : null;
    if (!f) return r.abort();
    if (!fs.existsSync(f)) return r.fulfill({ status: 404 });
    return r.fulfill({ body: fs.readFileSync(f), headers: { ...ours, ...(u.origin === AT ? {} : { 'cross-origin-resource-policy': 'cross-origin', 'access-control-allow-origin': '*' }), 'content-type': types[path.extname(f).slice(1)] || 'application/octet-stream' } });
  });
  await ctx.addInitScript(([p, on, at]) => {
    if (location.origin !== at) return;
    localStorage.setItem('duel.moved', '1');
    for (const k in p) localStorage.setItem(k, p[k]);
    localStorage.setItem('duel.frames', on ? 'on' : 'off');
  }, [player, faster, AT]);
  const page = await ctx.newPage(), errors = [];
  page.on('pageerror', (e) => /firebase/i.test(e) || errors.push(String(e)));
  await page.goto(HUB + '/');
  await page.waitForTimeout(11000);
  const frame = page.frames().find((f) => f.url().startsWith(AT));
  if (!frame) { bad++; console.log('BAD ', name, 'Duel was not let in'); return ctx.close(); }
  const state = () => frame.evaluate(() => ({ isolated: crossOriginIsolated, shared: typeof SharedArrayBuffer !== 'undefined', clock: duelFrames.clock, on: duelFrames.on, shown: duelFrames.shown }));
  // Past the day's bonus, then a swipe up.
  await page.touchscreen.tap(206, 590);
  await page.waitForTimeout(1500);
  const before = await page.screenshot(shots ? { path: `${shots}/framed_${+isolated}${+faster}_a.png` } : {}), was = await state();
  const cdp = await ctx.newCDPSession(page), put = (type, y) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: y === null ? [] : [{ x: 200, y }] });
  await put('touchStart', 700);
  for (let y = 690; y >= 400; y -= 10) { await put('touchMove', y); await page.waitForTimeout(12); }
  await put('touchEnd', null);
  await page.waitForTimeout(1200);
  const after = await page.screenshot(shots ? { path: `${shots}/framed_${+isolated}${+faster}_b.png` } : {}), now = await state();
  const wrong = [
    [now.isolated === isolated && now.shared === isolated, 'isolation'],
    [now.on === faster && now.clock === (faster ? 'worker' : 'page'), 'whose clock'],
    [!faster || now.shown > was.shown, 'no pictures shown'],
    [!before.equals(after), 'the swipe moved nothing'],
    [!errors.length, 'errors ' + errors.slice(0, 2)],
  ].filter(([ok]) => !ok).map(([, w]) => w);
  if (wrong.length) bad++;
  console.log(wrong.length ? 'BAD ' : 'ok  ', name, wrong.join('; '), JSON.stringify(now));
  await ctx.close();
}
(async () => {
  const browser = await chromium.launch({ args: ['--enable-unsafe-swiftshader'] });
  for (const isolated of [false, true]) await Promise.all([look(browser, isolated, false), look(browser, isolated, true)]);
  await browser.close();
  process.exit(bad ? 1 : 0);
})();
