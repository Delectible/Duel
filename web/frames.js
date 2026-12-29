// Full speed: the screen's own rate (90, 120) in Chrome on Android, on for
// everyone there. Chrome holds a page to 60 frames a second on any screen
// (its ThrottleMainFrameTo60Hz): the page's own requestAnimationFrame, and
// whatever the page puts on a canvas. A worker isn't held, so a worker
//   - says when to draw (it stands in for requestAnimationFrame), and
//   - shows Flutter's finished pictures (it's given the canvas), each a
//     fixed number of beats after it was asked for: shown as they come, one
//     done just before a beat and the next just after make uneven steps.
// A finger's moves come on Chrome's rhythm, not on these beats: each beat
// gets one, worked out for its own moment (as Android does for its apps).
// Flutter asks for frames and shows them in one place each
// (frame_service.dart, render_canvas.dart), so nothing in it is changed.
// What if it doesn't work here:
//   - no beats for a while: frames come from the page again, at 60;
//   - the pictures can't be shown: noted, and the page starts again at 60;
//   - a phone that keeps coming late with its pictures (not one hiccup, and
//     not a screen at 60 anyway): back to the page's 60 on the spot, noted.
// A note ('duel.frames': 'rest <when>') holds for two weeks, then it tries
// again. 'on' and 'off' are a person's own choice (Settings > Developer >
// Performance): 'on' isn't undone for being late, 'off' is never undone.
// Tested: tool/web/frames.cjs.
(function () {
  var KEY = 'duel.frames';
  var REST = 14 * 24 * 3600 * 1000;
  var said = null;
  try { said = localStorage.getItem(KEY); } catch (e) { /* no storage: as new */ }
  // Broken in this very tab: known without any storage, so a browser that
  // can't keep the note doesn't start again for ever.
  var here = window.name === 'duel.rest';
  var rested = /^rest (\d+)$/.exec(said || '');
  var resting = here || (!!rested && Math.abs(Date.now() - rested[1]) < REST);
  // Only Chrome on Android is held to 60 (WebInfo asks before offering it).
  var held = /Android/.test(navigator.userAgent) && /Chrome\//.test(navigator.userAgent);
  var on = held && said !== 'off' && !resting;
  var can = !!(window.Worker && window.OffscreenCanvas && HTMLCanvasElement.prototype.transferControlToOffscreen);
  var state = window.duelFrames = {
    offered: held && can,
    on: false,
    resting: resting, // it stopped by itself, here or lately
    clock: 'page',
    hz: 0, // the worker's own rate, once it's known
    shown: 0, // pictures put on screen
    slipped: 0, // of them, after the beat they were meant for
    moves: 0, // finger moves, one a beat
    early: 0, // whether the early word is used
    lag: 8, // ms before the beat a finger's place is worked out for
    set: function (v) {
      if (window.name === 'duel.rest') window.name = '';
      keep(v ? 'on' : 'off');
    },
  };
  function keep(v) { try { localStorage.setItem(KEY, v); } catch (e) { /* only for now */ } }
  function rest() { state.resting = true; keep('rest ' + Date.now()); }
  if (!on || !can) return;

  function work() {
    var canvases = {}, awake = false, idle = 0, last = 0, beat = 0, slipped = 0;
    function show(c, picture) {
      if (c.el.width !== picture.width) c.el.width = picture.width;
      if (c.el.height !== picture.height) c.el.height = picture.height;
      c.to.transferFromImageBitmap(picture);
      c.shownAt = beat;
    }
    // The newest picture whose beat has come; any before it are too old.
    function due(c) {
      var p = null;
      while (c.line.length && c.line[0].due <= beat) {
        if (p) p.picture.close();
        p = c.line.shift();
      }
      if (p) show(c, p.picture);
    }
    function tick(t) {
      beat++;
      for (var id in canvases) due(canvases[id]);
      postMessage({ t: performance.timeOrigin + t, gap: last ? t - last : 0, beat: beat, slipped: slipped });
      last = t;
      // A few more beats once nobody asks, so a pause of a frame or two
      // costs no start; then it sleeps (no beats, no battery).
      if (++idle < 8) requestAnimationFrame(tick);
      else {
        awake = false;
        last = 0;
        for (var k in canvases) canvases[k].line.forEach(function (p) { p.due = 0; }), due(canvases[k]);
      }
    }
    onmessage = function (e) {
      var m = e.data;
      if (m.canvas) {
        canvases[m.id] = { el: m.canvas, to: m.canvas.getContext('bitmaprenderer'), line: [], shownAt: -1 };
      } else if (m.picture) {
        var c = canvases[m.id];
        if (m.due < beat) slipped++;
        c.line.push(m);
        // Late, or nothing is moving: now (once a beat; else with the next).
        if (!awake || (m.due <= beat && c.shownAt !== beat)) {
          if (!awake) m.due = 0;
          due(c);
        }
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
  var dead = false; // the worker broke
  var beat = 0, lead = 1, asked = []; // the beats Flutter drew for, oldest first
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
  // Which beat a finished picture is for: Flutter finishes them in order,
  // and may leave one out, so nothing older than three beats counts.
  function meant() {
    while (asked.length && asked[0] < beat - 3) asked.shift();
    return (asked.length ? asked.shift() : beat) + lead;
  }
  // Is the phone keeping up? Counted every 90 pictures: a third of them
  // late is a bad stretch, and each good one makes up for a bad one. Six
  // more bad than good (about ten seconds of moving) is no hiccup. Opening
  // Duel doesn't count, nor does a screen that's at 60 itself.
  var struggles = 0, countedAt = null, from = Date.now() + 15000;
  function judge() {
    var c = countedAt;
    if (said === 'on' || state.clock !== 'worker' || document.hidden || state.hz < 70 || Date.now() < from) return (countedAt = null);
    if (c && state.shown - c.shown < 90) return;
    if (c) {
      var bad = state.slipped - c.slipped > (state.shown - c.shown) / 3;
      struggles = Math.max(0, struggles + (bad ? 1 : -1));
      if (struggles >= 6) {
        // (The worker still shows the pictures: the canvas stays its own.)
        state.clock = 'page';
        rest();
        if (waiting.size) byPage();
        return;
      }
    }
    countedAt = { shown: state.shown, slipped: state.slipped };
  }
  worker.onmessage = function (e) {
    missed = 0;
    beat = e.data.beat;
    state.slipped = e.data.slipped;
    // Building and drawing side by side take most of a beat at 120: two
    // beats' room there, one at 60.
    if (e.data.gap > 2) lead = e.data.gap < 11 ? 2 : 1;
    if (e.data.gap > 2 && e.data.gap < 40) {
      gaps.push(e.data.gap);
      if (gaps.length >= 60) {
        gaps.sort(function (a, b) { return a - b; });
        state.hz = Math.round(1000 / gaps[30]);
        gaps = [];
      }
    }
    judge();
    if (state.clock !== 'worker') return;
    var t = e.data.t - performance.timeOrigin;
    fingers(t);
    if (waiting.size) asked.push(beat);
    run(t);
  };
  worker.onerror = function () {
    if (dead) return;
    dead = true;
    state.clock = 'page';
    rest();
    if (waiting.size) byPage();
    // The canvas went with the worker: only a new page has one.
    if (given) { window.name = 'duel.rest'; location.reload(); }
  };
  window.requestAnimationFrame = function (f) {
    if (state.clock !== 'worker') return pageFrame(f);
    waiting.set(++ids, f);
    if (waiting.size === 1) { worker.postMessage({ wake: 1 }); look(); }
    return ids;
  };
  window.cancelAnimationFrame = function (id) { if (!waiting.delete(id)) pageCancel(id); };

  // A finger down: its moves are kept back and Flutter hears one a beat, for
  // where the finger was `lag` before it, or, when the last word is older
  // than that, where it was heading (4 ms on at most): what Android's own
  // apps get. The lag is how old the last word usually is on this phone,
  // worked out from each drag for the next.
  var touching = new Map(), ours = null, lag = 8;
  function at(line, t) {
    var n = line.length, b = line[n - 1], a, k;
    if (n < 2 || t <= line[0].t) return line[0];
    if (t <= b.t) {
      var i = n - 1;
      while (line[i - 1].t >= t) i--;
      a = line[i - 1];
      b = line[i];
      k = (t - a.t) / (b.t - a.t);
    } else {
      // Its speed over 6 ms or more: two words close together say little.
      for (var m = n - 2; m > 0 && b.t - line[m].t < 6; ) m--;
      a = line[m];
      // Nor do the first few, while the finger sets off.
      if (n < 5 || b.t - a.t > 40 || b.t - a.t < 2) return b;
      t = Math.min(t, b.t + 4);
      k = (t - a.t) / (b.t - a.t);
    }
    return { x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k, t: t };
  }
  function move(f, p) {
    if (p.t <= f.said) return;
    f.said = p.t;
    if (p.x === f.x && p.y === f.y) return;
    f.x = p.x;
    f.y = p.y;
    var o = f.last, e = new PointerEvent('pointermove', {
      bubbles: true, cancelable: true, composed: true, view: window,
      pointerId: o.pointerId, pointerType: 'touch', isPrimary: o.isPrimary, button: -1, buttons: 1,
      pressure: o.pressure, width: o.width, height: o.height, clientX: p.x, clientY: p.y, screenX: p.x, screenY: p.y,
    });
    Object.defineProperty(e, 'timeStamp', { value: p.t });
    ours = e;
    state.moves++;
    try { f.target.dispatchEvent(e); } finally { ours = null; }
  }
  function fingers(t) {
    touching.forEach(function (f) {
      var age = t - f.line[f.line.length - 1].t;
      if (f.line.length > 2 && age < 25) f.ages.push(age);
      move(f, at(f.line, t - lag));
    });
  }
  function learn(f) {
    if (f.ages.length < 8) return;
    f.ages.sort(function (a, b) { return a - b; });
    state.lag = lag = Math.max(5, Math.min(22, f.ages[Math.floor(f.ages.length * 0.9)]));
  }
  // The early word (pointerrawupdate) is measured from the top of the whole
  // tab when Duel is a page inside another (a Chrome bug; the Dingo Digital
  // app does that): [off] is how far that is from Duel's own top, learnt
  // where the page's own move tells of the same moment. Not used until then.
  var off = null;
  window.addEventListener('resize', function () { off = null; });
  function add(f, x, y, t) {
    if (t <= f.line[f.line.length - 1].t) return;
    f.line.push({ x: x, y: y, t: t });
    if (f.line.length > 12) f.line.shift();
    worker.postMessage({ wake: 1 });
  }
  function each(e, f) {
    var all = e.getCoalescedEvents ? e.getCoalescedEvents() : [];
    (all.length ? all : [e]).forEach(f);
  }
  function hear(kind, f) { window.addEventListener(kind, f, { capture: true, passive: true }); }
  hear('pointerdown', function (e) {
    if (e.pointerType !== 'touch' || state.clock !== 'worker') return;
    var from = e.composedPath()[0] || e.target;
    touching.set(e.pointerId, { target: from, last: e, said: e.timeStamp, x: e.clientX, y: e.clientY, raw: [], ages: [], line: [{ x: e.clientX, y: e.clientY, t: e.timeStamp }] });
  });
  // (As the screen feels them, not saved up for the page's own frame.)
  hear('pointerrawupdate', function (e) {
    var f = touching.get(e.pointerId);
    if (!f) return;
    each(e, function (c) {
      f.raw.push({ x: c.clientX, y: c.clientY, t: c.timeStamp });
      if (f.raw.length > 24) f.raw.shift();
      if (off) add(f, c.clientX - off.x, c.clientY - off.y, c.timeStamp);
    });
  });
  hear('pointermove', function (e) {
    var f = touching.get(e.pointerId);
    if (!f || e === ours) return;
    f.last = e;
    each(e, function (c) {
      var same = f.raw.filter(function (p) { return p.t === c.timeStamp; })[0];
      if (same) {
        var x = same.x - c.clientX, y = same.y - c.clientY;
        // The page has moved in the tab: what was worked out moves with it.
        if (off && Math.abs(x - off.x) + Math.abs(y - off.y) > 1) f.line = [{ x: c.clientX, y: c.clientY, t: c.timeStamp }];
        off = { x: x, y: y };
        state.early = 1;
      }
      add(f, c.clientX, c.clientY, c.timeStamp);
    });
    if (state.clock === 'worker') return e.stopImmediatePropagation();
    touching.delete(e.pointerId);
  });
  // Up: first the last place it really was, so a flick keeps its speed.
  ['pointerup', 'pointercancel'].forEach(function (kind) {
    hear(kind, function (e) {
      var f = touching.get(e.pointerId);
      if (!f) return;
      touching.delete(e.pointerId);
      learn(f);
      if (kind === 'pointerup') move(f, f.line[f.line.length - 1]);
    });
  });

  // Flutter's canvas on the page: from its first picture on, the worker's.
  var context = HTMLCanvasElement.prototype.getContext;
  HTMLCanvasElement.prototype.getContext = function (kind) {
    var el = this, box = el.parentNode;
    if (dead || kind !== 'bitmaprenderer' || !box || box.localName !== 'flt-canvas-container') return context.apply(el, arguments);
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
        worker.postMessage({ picture: picture, id: id, due: meant() }, [picture]);
      },
    });
  };
})();
