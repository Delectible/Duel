// Full speed (web/frames.js) with Duel as a page inside another, 65 px down (as
// the Dingo Digital app shows it), and on its own: a finger's moves, as
// Flutter hears them, are where the finger is and never jump at the end (2 px, where it
// stops dead, is the guess ahead).
//   node tool/web/frames_nested.cjs [frames.js]
const { chromium } = require('playwright'), http = require('http'), fs = require('fs'), path = require('path');
const js = fs.readFileSync(process.argv[2] || path.join(__dirname, '../../web/frames.js'), 'utf8');
const inside = `<body style="margin:0;touch-action:none"><div style="height:800px"></div><script>localStorage.setItem('duel.frames','on')</script><script src="/frames.js"></script><script>
window.heard = [];
for (const k of ['pointerdown', 'pointermove', 'pointerup']) document.querySelector('div').addEventListener(k, (e) => heard.push([k, e.clientY]));
const loop = () => requestAnimationFrame(loop); loop();</script>`;
const PORT = 8899, at = (host, p) => `http://${host}:${PORT}/${p}`;
const outside = (host) => `<body style="margin:0"><div style="height:65px"></div><iframe src="${at(host, 'in')}" style="border:0;width:412px;height:800px"></iframe>`;
(async () => {
  const server = http.createServer((q, r) => {
    r.setHeader('content-type', q.url === '/frames.js' ? 'text/javascript' : 'text/html');
    r.end(q.url === '/frames.js' ? js : q.url === '/in' ? inside : outside(q.url === '/other' ? '127.0.0.1' : 'localhost'));
  }).listen(PORT);
  const browser = await chromium.launch();
  let bad = 0;
  const near = (a, b) => Math.abs(a - b) < 0.01;
  for (const [name, page, down] of [['on its own', 'in', 0], ['inside a page of the same site', 'same', 65], ['inside another site', 'other', 65]]) {
    const ctx = await browser.newContext({ viewport: { width: 412, height: 915 }, hasTouch: true, isMobile: true, userAgent: 'Mozilla/5.0 (Linux; Android 16; Pixel 9 Pro) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36' });
    const p = await ctx.newPage();
    await p.goto(at('localhost', page));
    await p.waitForTimeout(1200);
    const cdp = await ctx.newCDPSession(p), put = (type, y) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: y === null ? [] : [{ x: 200, y }] });
    const frame = p.frames().find((f) => f.url().endsWith('/in'));
    // Twice: the first drag learns, the second knows.
    for (const drag of [1, 2]) {
      await frame.evaluate(() => { heard.length = 0; });
      await put('touchStart', 300);
      for (let y = 304; y <= 500; y += 4) { await put('touchMove', y); await p.waitForTimeout(8); }
      await put('touchEnd', null);
      await p.waitForTimeout(200);
      const all = await frame.evaluate(() => heard), ys = all.map((e) => e[1]), clock = await frame.evaluate(() => duelFrames.clock);
      const steps = ys.slice(1).map((y, i) => y - ys[i]);
      const ok = clock === 'worker' && all.length > 15 && near(ys[0], 300 - down) && near(ys[ys.length - 1], 500 - down) && Math.min(...steps) >= -2.1 && Math.max(...steps) < 40;
      if (!ok) bad++;
      console.log(ok ? 'ok  ' : 'BAD ', `${name}, drag ${drag}: ${all.length} moves, steps ${Math.min(...steps).toFixed(1)} to ${Math.max(...steps).toFixed(1)} px`, ok ? '' : JSON.stringify(all.slice(0, 4).concat(all.slice(-4))) + clock);
    }
    await ctx.close();
  }
  await browser.close();
  server.close();
  process.exit(bad ? 1 : 0);
})();
