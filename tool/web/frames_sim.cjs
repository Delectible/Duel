// How even full speed's steps are at 120 beats a second: the
// real web/frames.js on a pretend clock, with the Pixel's own timings
// (building and drawing 7.5 ms give or take, finger moves at 60 or so, off
// the beat). A finger moves 1 px a ms, so every beat should show 8.33 px on.
// Measured on the second drag (the first teaches it the phone's timing), with
// and without Chrome's early word of a finger (pointerrawupdate).
// Then a minute of moving on other phones: one that keeps up, one that can't
// (it goes back to the page's 60 and remembers), one hiccup, a screen at 60.
//   node tool/web/frames_sim.cjs [frames.js]
if (!process.env.EARLY) {
  const run = (e) => require('child_process').spawnSync(process.execPath, process.argv.slice(1), { env: { ...process.env, EARLY: e }, stdio: 'inherit' }).status;
  process.exit(run('yes') + run('no') + run('fine') + run('slow') + run('hiccup') + run('saver') + run('chosen') ? 1 : 0);
}
const early = process.env.EARLY === 'yes', mode = process.env.EARLY, minute = mode !== 'yes' && mode !== 'no';
const vm = require('vm'), fs = require('fs'), path = require('path');
const js = fs.readFileSync(process.argv[2] || path.join(__dirname, '../../web/frames.js'), 'utf8');
const BEAT = mode === 'saver' ? 1000 / 60 : 1000 / 120;
let seed = 7;
const rand = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
let now = 0, order = 0;
const todo = [];
const at = (t, f) => { todo.push([Math.max(t, now), order++, f]); };
const nextBeat = () => (Math.floor(now / BEAT + 1e-6) + 1) * BEAT;
const kept = [];
const common = { Date: { now: () => Math.floor(now) }, Map, Math, Object, console, URL: { createObjectURL: (b) => b }, Blob: function (p) { this.text = p.join(''); }, setTimeout: (f, d) => { const h = { f }; at(now + d, () => h.f && h.f()); return h; }, clearTimeout: (h) => { if (h) h.f = null; } };
const clock = { timeOrigin: 0, now: () => now };
const shown = [];
class Worker {
  constructor(b) {
    const me = this, to = (t, m) => at(t, () => me.onmessage({ data: m }));
    this.inside = { ...common, performance: clock, postMessage: (m) => to(now + 0.2 + rand() * 0.3, m), requestAnimationFrame: (f) => { const t = nextBeat(); at(t, () => f(t)); } };
    vm.runInNewContext(b.text, this.inside);
  }
  postMessage(m) { at(now + 0.1 + rand() * 0.2, () => this.inside.onmessage({ data: m })); }
}
const hears = {};
const canvas = { width: 1, height: 1, parentNode: { localName: 'flt-canvas-container' } };
function Canvas() {}
Canvas.prototype = { getContext() {}, transferControlToOffscreen: () => ({ width: 1, height: 1, getContext: () => ({ transferFromImageBitmap: (p) => shown.push([Math.floor(now / BEAT + 1e-6), p.y]) }) }) };
Object.setPrototypeOf(canvas, Canvas.prototype);
const fire = (e) => { for (const f of hears[e.type] || []) { let stop = false; e.stopImmediatePropagation = () => { stop = true; }; f(e); if (stop) return; } };
const target = { dispatchEvent: fire };
const win = { ...common, performance: clock, navigator: { userAgent: 'Android Chrome/143' }, localStorage: { getItem: () => (minute && mode !== 'chosen' ? null : 'on'), setItem: (k, v) => kept.push(v) }, document: { hidden: false }, location: { reload() {} }, Worker, OffscreenCanvas: function () {}, HTMLCanvasElement: Canvas, requestAnimationFrame: (f) => { if (minute) { const t = (Math.floor(now / (1000 / 60) + 1e-6) + 1) * (1000 / 60); at(t, () => f(t)); } return 0; }, cancelAnimationFrame: () => 0, addEventListener: (k, f) => (hears[k] = hears[k] || []).push(f), PointerEvent: function (type, o) { Object.assign(this, o, { type }); } };
win.window = win;
vm.runInNewContext(js, win);
// Flutter: hears moves, asks for frames, builds then draws, one of each at a time.
let y = 0, drawing = 0;
(hears.pointermove = hears.pointermove || []).push((e) => { y = e.clientY; });
const context = canvas.getContext('bitmaprenderer');
const frame = () => {
  const mine = y, built = now + 3 + rand() * 1.5;
  win.requestAnimationFrame(frame);
  // (Slow: two beats and more for every picture. Saver: slow, but at 60.)
  const heavy = mode === 'slow' || mode === 'chosen' || mode === 'saver' || (mode === 'hiccup' && now > 25000 && now < 28000);
  drawing = Math.max(built, drawing) + (heavy ? 18 : 3) + rand() * 1.5;
  at(drawing, () => context.transferFromImageBitmap({ width: 1, height: 1, y: mine, close() {} }));
};
win.requestAnimationFrame(frame);
const finger = (type, t) => ({ type, pointerId: 1, pointerType: 'touch', clientX: 0, clientY: t, timeStamp: t, composedPath: () => [target], target, getCoalescedEvents: () => [] });
// Two drags. The screen feels the finger every 4.17 ms; Chrome says so as it
// goes (raw), and every fourth to the page, with the four it stands for.
for (const from of minute ? [] : [100, 2000]) {
  const to = from + 1800;
  at(from, () => fire(finger('pointerdown', from)));
  let four = [];
  for (let n = 1, t; (t = from + n * 4.17) < to; n++) {
    const e = finger('pointerrawupdate', t);
    if (early) at(t + 1.5 + rand(), () => fire(e));
    four.push(finger('pointermove', t));
    if (n % 4) continue;
    const all = four, last = finger('pointermove', t);
    last.getCoalescedEvents = () => all;
    four = [];
    at(t + 2.6 + rand() * 1.5, () => fire(last));
  }
  at(to + 3, () => fire(finger('pointerup', to)));
}
while (todo.length && now < (minute ? 60000 : 4000)) { todo.sort((a, b) => a[0] - b[0] || a[1] - b[1]); const [t, , f] = todo.shift(); now = t; f(); }
if (minute) {
  const rests = win.duelFrames.clock === 'page', noted = /^rest \d+$/.test(kept[0] || '');
  const ok = mode === 'slow' ? rests && noted : !rests && !kept.length;
  console.log(ok ? 'ok  ' : 'BAD ', { fine: 'keeps up: stays', slow: "can't keep up: back to 60, noted", hiccup: 'three bad seconds: stays', saver: 'a screen at 60: stays', chosen: 'slow, but switched on by hand: stays' }[mode], ok ? '' : `${win.duelFrames.clock} ${kept} ${win.duelFrames.hz} ${win.duelFrames.slipped}/${win.duelFrames.shown}`);
  process.exit(ok ? 0 : 1);
}
// What each beat showed, and how far it moved on from the one before.
const last = new Map(shown), steps = [];
let had = null, still = 0;
for (let b = Math.ceil(2200 / BEAT); b < Math.floor(3750 / BEAT); b++) {
  const v = last.has(b) ? last.get(b) : had;
  if (!last.has(b)) still++;
  if (had !== null) steps.push(v - had);
  had = v;
}
const off = steps.filter((s) => Math.abs(s - BEAT) > BEAT / 4).length;
console.log(`${early ? 'with' : 'without'} the early word: ${steps.length} beats, ${still} with nothing new, ${off} uneven steps (over a quarter off), worst ${Math.max(...steps.map((s) => Math.abs(s - BEAT))).toFixed(1)} px off`);
process.exit(off > steps.length / 50 ? 1 : 0);
