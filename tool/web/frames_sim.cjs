// How even the faster-frames trial's steps are at 120 beats a second: the
// real web/frames.js on a pretend clock, with the Pixel's own timings
// (building and drawing 7.5 ms give or take, finger moves at 60 or so, off
// the beat). A finger moves 1 px a ms, so every beat should show 8.33 px on.
//   node tool/web/frames_sim.cjs [frames.js]
const vm = require('vm'), fs = require('fs'), path = require('path');
const js = fs.readFileSync(process.argv[2] || path.join(__dirname, '../../web/frames.js'), 'utf8');
const BEAT = 1000 / 120;
let seed = 7;
const rand = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
let now = 0, order = 0;
const todo = [];
const at = (t, f) => { todo.push([Math.max(t, now), order++, f]); };
const nextBeat = () => (Math.floor(now / BEAT + 1e-6) + 1) * BEAT;
const common = { Map, Math, Object, console, URL: { createObjectURL: (b) => b }, Blob: function (p) { this.text = p.join(''); }, setTimeout: (f, d) => { const h = { f }; at(now + d, () => h.f && h.f()); return h; }, clearTimeout: (h) => { if (h) h.f = null; } };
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
const win = { ...common, performance: clock, navigator: { userAgent: 'Android Chrome/143' }, localStorage: { getItem: () => 'on', setItem() {} }, document: { hidden: false }, location: { reload() {} }, Worker, OffscreenCanvas: function () {}, HTMLCanvasElement: Canvas, requestAnimationFrame: () => 0, cancelAnimationFrame: () => 0, addEventListener: (k, f) => (hears[k] = hears[k] || []).push(f), PointerEvent: function (type, o) { Object.assign(this, o, { type }); } };
win.window = win;
vm.runInNewContext(js, win);
// Flutter: hears moves, asks for frames, builds then draws, one of each at a time.
let y = 0, drawing = 0;
(hears.pointermove = hears.pointermove || []).push((e) => { y = e.clientY; });
const context = canvas.getContext('bitmaprenderer');
const frame = () => {
  const mine = y, built = now + 3 + rand() * 1.5;
  win.requestAnimationFrame(frame);
  drawing = Math.max(built, drawing) + 3 + rand() * 1.5;
  at(drawing, () => context.transferFromImageBitmap({ width: 1, height: 1, y: mine, close() {} }));
};
win.requestAnimationFrame(frame);
const finger = (type, t) => ({ type, pointerId: 1, pointerType: 'touch', clientX: 0, clientY: t, timeStamp: t, composedPath: () => [target], target, getCoalescedEvents: () => [] });
at(100, () => fire(finger('pointerdown', 100)));
// The screen feels the finger every 4.17 ms; Chrome says so as it goes
// (raw), and once every 16.7 ms to the page.
for (let t = 104; t < 4000; t += 4.17) at(t + 1.5 + rand(), () => fire(finger('pointerrawupdate', t)));
for (let t = 108; t < 4000; t += 16.67) at(t + 1.5 + rand() * 2, () => fire(finger('pointermove', t)));
while (todo.length && now < 4000) { todo.sort((a, b) => a[0] - b[0] || a[1] - b[1]); const [t, , f] = todo.shift(); now = t; f(); }
// What each beat showed, and how far it moved on from the one before.
const last = new Map(shown), steps = [];
let had = null, kept = 0;
for (let b = Math.ceil(600 / BEAT); b < Math.floor(3900 / BEAT); b++) {
  const v = last.has(b) ? last.get(b) : had;
  if (!last.has(b)) kept++;
  if (had !== null) steps.push(v - had);
  had = v;
}
const off = steps.filter((s) => Math.abs(s - BEAT) > BEAT / 4).length;
console.log(`${steps.length} beats, ${kept} with nothing new, ${off} uneven steps (over a quarter off), worst ${Math.max(...steps.map((s) => Math.abs(s - BEAT))).toFixed(1)} px off`);
process.exit(off > steps.length / 50 ? 1 : 0);
