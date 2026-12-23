// Duel moved from duel.darkroomcamera.app to duel.dingodigital.app
// (2026-12-23). A browser keeps its player per address, so the first visit
// to the new address asks the old one for it, before Duel starts:
//   new (no 'duel.moved' yet)  -> old/#duel-ask=NONCE,PATH
//   old, asked                 -> new/PATH#duel-here=NONCE,DATA
//   old, anything else         -> the same page at the new address
//   new, in a frame, not asked -> a Play button that opens it whole, first
// DATA is what Duel keeps in localStorage ('flutter.' keys: the account, the
// games half played, and the key that signs the same player in again:
// lib/core/online/identity.dart). It travels in the part after #, which
// never leaves the browser, and only counts with the NONCE this browser made.
// index.html starts Duel with duelStart(start). Tested: tool/web/moved.cjs.
(function () {
  var OLD = 'https://duel.darkroomcamera.app', NEW = 'https://duel.dingodigital.app';
  var FLAG = 'duel.moved', NONCE = 'duel.moved.nonce';
  var here = location.origin, hash = location.hash;
  window.duelFramed = window.top !== window; // (WebInfo.framed)

  // The page's colour, for the strips round it (the phone's status and
  // gesture bars): yellow while the opening plays, then Duel's own page
  // (WebInfo.pageColour). In dingodigital.app's frame the strips are its.
  window.duelColour = function (c) {
    var meta = document.querySelector('meta[name=theme-color]');
    if (meta) meta.content = c;
    document.documentElement.style.background = c;
    if (document.body) document.body.style.background = c;
    if (window.duelFramed) window.parent.postMessage({ type: 'page-colour', colour: c }, 'https://dingodigital.app');
  };
  if (window.duelFramed) window.duelColour('#FFC745');

  function get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }
  function put(k, v) { try { localStorage.setItem(k, v); return true; } catch (e) { return false; } }
  function pack(o) { return btoa(unescape(encodeURIComponent(JSON.stringify(o)))).replace(/\+/g, '-').replace(/\//g, '_'); }
  function unpack(s) { return JSON.parse(decodeURIComponent(escape(atob(s.replace(/-/g, '+').replace(/_/g, '/'))))); }
  // Duel opened once and never played: still the "You" everyone starts as.
  function blank(d) {
    try {
      var a = JSON.parse(d['flutter.duel.account']);
      if (typeof a === 'string') a = JSON.parse(a);
      return a.name === 'You' && !Object.keys(a.stats || {}).length;
    } catch (e) { return !d['flutter.duel.id.uid']; }
  }
  function rest() { return location.pathname + location.search; }

  function kept() {
    var all = {}, who = {};
    try {
      for (var i = 0; i < localStorage.length; i++) {
        var k = localStorage.key(i);
        if (k.indexOf('flutter.') !== 0) continue;
        all[k] = localStorage.getItem(k);
        if (k === 'flutter.duel.account' || k.indexOf('flutter.duel.id.') === 0) who[k] = all[k];
      }
    } catch (e) { return ''; }
    // Nobody ever played here.
    if (!all['flutter.duel.account'] && !all['flutter.duel.id.uid']) return '';
    var s = pack(all);
    return s.length < 1000000 ? s : pack(who);
  }

  if (here === OLD) {
    var ask = /^#duel-ask=([\w-]+),(.*)$/.exec(hash);
    var to = NEW + rest() + hash;
    if (ask) {
      var path = '/';
      try { path = decodeURIComponent(ask[2]); } catch (e) { /* home */ }
      // Only ever a page of the new address.
      if (path.charAt(0) !== '/') path = '/';
      to = NEW + path + '#duel-here=' + ask[1] + ',' + kept();
    }
    window.duelStart = function () {}; // Duel doesn't start here any more.
    location.replace(to);
    return;
  }

  // Everywhere else Duel just starts; at the new address, once it has asked.
  window.duelStart = function (start) { start(); };
  if (here !== NEW) return;

  // Inside another page (dingodigital.app's installed app opens Duel in a
  // frame) the old address is another site: the browser hides its player
  // from us, and asking there would lose it for good. So the first visit has
  // to happen in the whole window, which takes a tap: one Play button.
  if (window.duelFramed && !get(FLAG)) {
    window.duelStart = function () {
      var box = document.getElementById('loading'), play = document.createElement('a');
      play.id = 'play';
      play.href = NEW + rest();
      play.target = '_top';
      play.textContent = 'Play';
      document.documentElement.className = '';
      box.replaceChild(play, box.lastElementChild);
    };
    return;
  }

  var back = /^#duel-here=([\w-]+),([\w=-]*)$/.exec(hash);
  if (back) {
    // Out of the address bar (and the history) first.
    try { history.replaceState(null, '', rest()); } catch (e) { /* never mind */ }
    var mine = get(NONCE);
    if (mine && mine === back[1] && !get(FLAG)) {
      try {
        var data = back[2] ? unpack(back[2]) : null;
        if (data && !(blank(data) && get('flutter.duel.account'))) {
          var old = [];
          for (var i = 0; i < localStorage.length; i++) old.push(localStorage.key(i));
          // The old address's player wins over one only just made here
          // (unless nobody ever played there).
          old.forEach(function (k) { if (k.indexOf('flutter.') === 0) localStorage.removeItem(k); });
          for (var k in data) if (k.indexOf('flutter.') === 0 && typeof data[k] === 'string') localStorage.setItem(k, data[k]);
        }
      } catch (e) { /* what arrived, arrived */ }
      put(FLAG, '1');
      try { localStorage.removeItem(NONCE); } catch (e) { /* never mind */ }
    }
    return;
  }
  // Asked already; or nowhere to keep the answer; or a search engine.
  if (get(FLAG) || /bot|crawl|spider|preview|facebookexternalhit/i.test(navigator.userAgent)) return;
  var made = '';
  try { crypto.getRandomValues(new Uint8Array(16)).forEach(function (b) { made += (b + 256).toString(16).slice(1); }); } catch (e) { return; }
  if (!put(NONCE, made)) return;
  window.duelStart = function (start) {
    // Is the old address there at all (some networks block it)? If not,
    // Duel starts without it, and asks again next time.
    var done = false;
    function go(ok) {
      if (done) return;
      done = true;
      if (ok) location.replace(OLD + '/#duel-ask=' + made + ',' + encodeURIComponent(rest() + hash.replace(/^#duel.*/, '')));
      else start();
    }
    setTimeout(function () { go(false); }, 2500);
    fetch(OLD + '/favicon.png', { mode: 'no-cors', cache: 'no-store' }).then(function () { go(true); }, function () { go(false); });
  };
})();
