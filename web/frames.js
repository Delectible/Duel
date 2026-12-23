// Faster frames (a trial: Settings > Developer > Performance, off unless
// 'duel.frames' is 'on'). Chrome on Android holds a page to 60 frames a
// second on any screen (its ThrottleMainFrameTo60Hz): the page's own
// requestAnimationFrame, and whatever the page puts on a canvas. A worker
// isn't held, so with the trial on a worker
//   - says when to draw (it stands in for requestAnimationFrame), and
//   - shows Flutter's finished pictures (it's given the canvas).
// Flutter asks for frames and shows them in one place each
// (frame_service.dart, render_canvas.dart), so nothing in it is changed.
// Whatever goes wrong, frames come from the page again; if the pictures
// can't be shown, the trial turns itself off and the page starts again.
// Tested: tool/web/frames.cjs.
(function () {
  var KEY = 'duel.frames';
  var on = false;
  try { on = localStorage.getItem(KEY) === 'on'; } catch (e) { /* no storage: off */ }
  // Only Chrome on Android is held to 60 (WebInfo asks before offering it).
  var held = /Android/.test(navigator.userAgent) && /Chrome\//.test(navigator.userAgent);
  var can = !!(window.Worker && window.OffscreenCanvas && HTMLCanvasElement.prototype.transferControlToOffscreen);
  var state = window.duelFrames = {
    offered: held && can,
    on: false,
    clock: 'page',
    hz: 0, // the worker's own rate, once it's known
    shown: 0, // pictures put on screen
    set: function (v) { try { localStorage.setItem(KEY, v ? 'on' : 'off'); } catch (e) { /* stays */ } },
  };
  if (!on || !can) return;

  function work() {
    var canvases = {}, awake = false, idle = 0, last = 0;
    function show(c, picture) {
      if (c.el.width !== picture.width) c.el.width = picture.width;
      if (c.el.height !== picture.height) c.el.height = picture.height;
      c.to.transferFromImageBitmap(picture);
      c.fresh = true;
    }
    function tick(t) {
      for (var id in canvases) {
        var c = canvases[id];
        c.fresh = false;
        if (c.next) { var p = c.next; c.next = null; show(c, p); }
      }
      postMessage({ t: performance.timeOrigin + t, gap: last ? t - last : 0 });
      last = t;
      // A few more beats once nobody asks, so a pause of a frame or two
      // costs no start; then it sleeps (no beats, no battery).
      if (++idle < 8) requestAnimationFrame(tick);
      else { awake = false; last = 0; }
    }
    onmessage = function (e) {
      var m = e.data;
      if (m.canvas) {
        canvases[m.id] = { el: m.canvas, to: m.canvas.getContext('bitmaprenderer'), next: null, fresh: false };
      } else if (m.picture) {
        var c = canvases[m.id];
        // One picture a beat: a second waits for the next, a third takes its place.
        if (!c.fresh || !awake) return show(c, m.picture);
        if (c.next) c.next.close();
        c.next = m.picture;
      } else if (m.gone) {
        delete canvases[m.id];
      }
      idle = 0;
      if (!awake) { awake = true; requestAnimationFrame(tick); }
    };
    if (typeof requestAnimationFrame !== 'function') throw new Error('no frames in a worker here');
  }

  var worker;
  try {
    worker = new Worker(URL.createObjectURL(new Blob(['(' + work + ')()'], { type: 'text/javascript' })));
  } catch (e) { return; }

  var pageFrame = window.requestAnimationFrame.bind(window);
  var pageCancel = window.cancelAnimationFrame.bind(window);
  var waiting = new Map(), ids = 1e9, missed = 0, watch = 0, gaps = [], newest = 0, given = 0;
  state.on = true;
  state.clock = 'worker';

  function run(t) {
    if (!waiting.size) return;
    // Never backwards, whichever clock it came from.
    newest = Math.max(newest, t);
    var now = waiting;
    waiting = new Map();
    now.forEach(function (f) { try { f(newest); } catch (e) { setTimeout(function () { throw e; }); } });
  }
  function byPage() { pageFrame(run); }
  // Asked and no beat for a while, though the page is showing: the page's
  // own frame does it, and after three of those, for good.
  function look() {
    clearTimeout(watch);
    watch = setTimeout(function () {
      if (!waiting.size) return;
      if (!document.hidden && ++missed >= 3) state.clock = 'page';
      byPage();
    }, 400);
  }
  worker.onmessage = function (e) {
    missed = 0;
    if (e.data.gap > 2 && e.data.gap < 40) {
      gaps.push(e.data.gap);
      if (gaps.length >= 60) {
        gaps.sort(function (a, b) { return a - b; });
        state.hz = Math.round(1000 / gaps[30]);
        gaps = [];
      }
    }
    if (state.clock === 'worker') run(e.data.t - performance.timeOrigin);
  };
  worker.onerror = function () {
    state.clock = 'page';
    if (waiting.size) byPage();
    // The canvas went with the worker: only a new page has one.
    if (given) { state.set(false); location.reload(); }
  };
  window.requestAnimationFrame = function (f) {
    if (state.clock !== 'worker') return pageFrame(f);
    waiting.set(++ids, f);
    if (waiting.size === 1) { worker.postMessage({ wake: 1 }); look(); }
    return ids;
  };
  window.cancelAnimationFrame = function (id) { if (!waiting.delete(id)) pageCancel(id); };

  // Flutter's canvas on the page: from its first picture on, the worker's.
  var context = HTMLCanvasElement.prototype.getContext;
  HTMLCanvasElement.prototype.getContext = function (kind) {
    var el = this, box = el.parentNode;
    if (kind !== 'bitmaprenderer' || !box || box.localName !== 'flt-canvas-container') return context.apply(el, arguments);
    if (el.duelShown) return el.duelShown;
    var id = ++given, sizes = { width: el.width, height: el.height };
    var off = el.transferControlToOffscreen();
    // (Its size now follows each picture; Flutter still sets it here.)
    ['width', 'height'].forEach(function (k) {
      Object.defineProperty(el, k, { get: function () { return sizes[k]; }, set: function (v) { sizes[k] = v; } });
    });
    worker.postMessage({ canvas: off, id: id }, [off]);
    return (el.duelShown = {
      canvas: el,
      transferFromImageBitmap: function (picture) {
        if (!picture) return;
        state.shown++;
        worker.postMessage({ picture: picture, id: id }, [picture]);
      },
    });
  };
})();
