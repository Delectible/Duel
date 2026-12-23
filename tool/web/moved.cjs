// Checks the move to duel.dingodigital.app (web/moved.js) in a real browser:
// both addresses are answered from build/web, nothing reaches the network.
//   flutter build web --release --wasm && node tool/web/moved.cjs [shot.png]
const { chromium } = require('playwright'), fs = require('fs'), path = require('path');
const OLD = 'https://duel.darkroomcamera.app', NEW = 'https://duel.dingodigital.app', HUB = 'https://dingodigital.app';
const root = path.join(__dirname, '../../build/web');
const types = { html: 'text/html', js: 'text/javascript', mjs: 'text/javascript', wasm: 'application/wasm', json: 'application/json', png: 'image/png', css: 'text/css' };
const me = { 'flutter.duel.account': JSON.stringify(JSON.stringify({ name: 'Zoë ♠' })), 'flutter.duel.id.uid': '"u1"', 'flutter.duel.id.key': '"k-1"', 'flutter.duel.saved': '"hand"' };

async function visit(browser, { url, old = {}, now = {}, oldUp = true, ua }) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, ...(ua ? { userAgent: ua } : {}) });
  const hops = [];
  let seeding = true;
  await ctx.route('**/*', async (r) => {
    const u = new URL(r.request().url());
    if (seeding) return r.fulfill({ contentType: 'text/html', body: 'seed' });
    if (u.origin === HUB) return r.fulfill({ contentType: 'text/html', body: `<script>said=[];onmessage=(e)=>said.push([e.origin,e.data])</script><iframe src="${NEW}/j/ABC123" style="width:380px;height:800px"></iframe>` });
    if (u.origin !== OLD && u.origin !== NEW) return r.abort();
    if (u.origin === OLD && !oldUp) return r.abort();
    if (r.request().isNavigationRequest()) hops.push(u.origin === OLD ? 'old' : 'new');
    let f = path.join(root, decodeURIComponent(u.pathname));
    if (!fs.existsSync(f)) f = path.join(root, 'index.html');
    if (fs.statSync(f).isDirectory()) f = path.join(f, 'index.html');
    // Duel itself is only started when asked to (ctx.real).
    const body = f.endsWith('flutter_bootstrap.js') && !ctx.real ? 'window.started = location.href;' : fs.readFileSync(f);
    return r.fulfill({ body, contentType: types[path.extname(f).slice(1)] ?? 'application/octet-stream', headers: { 'Cross-Origin-Opener-Policy': 'same-origin', 'Cross-Origin-Embedder-Policy': 'credentialless', 'Referrer-Policy': 'strict-origin-when-cross-origin' } });
  });
  const page = await ctx.newPage();
  for (const [o, data] of [[OLD, old], [NEW, now]]) {
    await page.goto(o + '/seed');
    await page.evaluate((d) => { for (const k in d) localStorage.setItem(k, d[k]); }, data);
  }
  await page.goto('about:blank');
  seeding = false;
  const go = async (to) => {
    hops.length = 0;
    await page.goto(to).catch(() => {}); // (a page that moves on at once)
    await page.waitForFunction(() => window.started, null, { timeout: 8000 });
    return { url: page.url(), hops: hops.join(' '), store: await page.evaluate(() => ({ ...localStorage })) };
  };
  return { ctx, page, go, first: url ? await go(url) : null };
}

(async () => {
  const browser = await chromium.launch();
  let bad = 0;
  const is = (what, ok, saw) => { if (!ok) bad++; console.log(`${ok ? 'ok  ' : 'FAIL'} ${what}${ok ? '' : ': ' + JSON.stringify(saw)}`); };
  const all = (s, d) => Object.keys(d).every((k) => s[k] === d[k]);
  await Promise.all([
    (async () => {
      const v = await visit(browser, { url: OLD + '/j/ABC123', old: me }), f = v.first;
      is('an old link lands at the same party, with the player', f.url === NEW + '/j/ABC123' && all(f.store, me), f);
      await v.page.evaluate(() => localStorage.setItem('flutter.duel.saved', '"later"'));
      const again = await v.go(OLD + '/');
      is('the second time goes straight there and keeps what is new', again.hops === 'old new' && again.store['flutter.duel.saved'] === '"later"', again);
      const direct = await v.go(NEW + '/f/ABCDEFG');
      is('the new address no longer asks', direct.hops === 'new' && direct.url === NEW + '/f/ABCDEFG', direct);
    })(),
    (async () => {
      const f = (await visit(browser, { url: NEW + '/j/ABC123?from=x', old: me })).first;
      is('a new link finds the player kept at the old address', f.url === NEW + '/j/ABC123?from=x' && all(f.store, me), f);
    })(),
    (async () => {
      const f = (await visit(browser, { url: NEW + '/', old: me, now: { 'flutter.duel.id.uid': '"new"', 'flutter.x': '1' } })).first;
      is('the old player wins over one just made', all(f.store, me) && !f.store['flutter.x'], f);
    })(),
    (async () => {
      const f = (await visit(browser, { url: NEW + '/', now: { 'flutter.duel.id.uid': '"new"' } })).first;
      is('nobody at the old address: who is here stays', f.store['flutter.duel.id.uid'] === '"new"' && f.store['duel.moved'] === '1' && f.url === NEW + '/', f);
    })(),
    (async () => {
      const acc = (name) => ({ 'flutter.duel.account': JSON.stringify(JSON.stringify({ name, stats: {} })), 'flutter.duel.id.uid': `"${name}"` });
      const f = (await visit(browser, { url: OLD + '/', old: acc('You'), now: acc('Ana') })).first;
      is('an old address nobody played at changes nothing', all(f.store, acc('Ana')) && f.store['duel.moved'] === '1', f);
    })(),
    (async () => {
      const f = (await visit(browser, { url: NEW + '/j/ABC123', oldUp: false })).first;
      is('the old address is blocked: Duel still starts, and asks next time', f.url === NEW + '/j/ABC123' && !f.store['duel.moved'], f);
    })(),
    (async () => {
      const evil = Buffer.from(JSON.stringify({ 'flutter.duel.id.uid': '"evil"' })).toString('base64url');
      const f = (await visit(browser, { url: `${NEW}/#duel-here=abc,${evil}` })).first;
      is('a made-up player in a link is ignored', !JSON.stringify(f.store).includes('evil') && !f.url.includes('duel-here'), f);
    })(),
    (async () => {
      const f = (await visit(browser, { url: NEW + '/', old: me, ua: 'Mozilla/5.0 (compatible; Googlebot/2.1)' })).first;
      is('search engines stay on the page', f.hops === 'new', f);
    })(),
    (async () => {
      const v = await visit(browser, { old: me });
      await v.page.goto(OLD + '/privacy/').catch(() => {});
      await v.page.waitForURL(NEW + '/privacy/');
      is('the legal pages forward', (await v.page.title()).includes('Privacy'), v.page.url());
    })(),
    // From dingodigital.app's yellow splash: "Loading Duel" waits 2 s, also
    // on a first visit (by way of the old address), but no longer.
    ...[true, false].map(async (first) => {
      const v = await visit(browser, { now: first ? {} : { 'duel.moved': '1' } });
      const shown = () => v.page.evaluate(() => getComputedStyle(document.getElementById('loading')).visibility === 'visible');
      const open = async (referer) => {
        await v.page.goto('about:blank');
        await v.page.goto(NEW + '/', { referer }).catch(() => {});
        await v.page.waitForFunction(() => window.started, null, { timeout: 8000 });
        return shown();
      };
      const at = Date.now(), early = await open('https://dingodigital.app/'), took = Date.now() - at;
      await v.page.waitForTimeout(2300);
      const late = await shown(), other = await open('https://example.com/');
      is(`from the splash${first ? ', first visit' : ''}: quiet, then the wait shows`, !early && late && other, { early, late, other, took });
    }),
    // In dingodigital.app's frame: the first time a Play button that opens
    // Duel whole (the old player comes along), after that Duel itself.
    (async () => {
      const v = await visit(browser, { old: me });
      const framed = async () => {
        await v.page.goto(HUB + '/');
        const f = await (await v.page.waitForSelector('iframe')).contentFrame();
        await f.waitForFunction(() => window.started || document.getElementById('play'), null, { timeout: 8000 });
        return f;
      };
      const f = await framed(), before = await f.evaluate(() => [window.started, localStorage.getItem('duel.moved')]);
      if (process.argv[2]) await v.page.screenshot({ path: process.argv[2] });
      await f.click('#play');
      await v.page.waitForURL(NEW + '/j/ABC123');
      await v.page.waitForFunction(() => window.started, null, { timeout: 8000 });
      const store = await v.page.evaluate(() => ({ ...localStorage }));
      is('framed, first time: Play opens it whole, with the old player', !before[0] && !before[1] && all(store, me), { before, store });
      const again = await (await framed()).evaluate((k) => [!!window.started, !!document.getElementById('play'), localStorage.getItem(k)], 'flutter.duel.id.uid');
      const said = await v.page.evaluate(() => said);
      is('framed: the page round it hears its colour', said.length === 1 && said[0][0] === NEW && said[0][1].type === 'page-colour' && said[0][1].colour === '#FFC745', said);
      is('framed after that: Duel starts, same player', again[0] && !again[1] && again[2] === '"u1"', again);
    })(),
  ]);
  await browser.close();
  process.exit(bad ? 1 : 0);
})();
