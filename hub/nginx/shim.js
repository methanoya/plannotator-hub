/* Serve Plannotator under /<sandbox>/: prefix root-absolute same-origin URLs.
   Based on Plannotator's door shim (packages/shared/inbox/door-base-shim.ts, MIT OR Apache-2.0),
   plus per-sandbox names for Web Locks / BroadcastChannel (its shared SSE streams), history, open. */
(function () {
  var W = window, B = W.__hubBase, L = W.location, N = W.navigator;
  if (!B) return;
  function fix(u) {
    if (u instanceof URL) u = u.href;
    if (typeof u !== "string") return u;
    if (u.charAt(0) === "/" && u.charAt(1) !== "/") return u === B || u.indexOf(B + "/") === 0 ? u : B + u;
    if (u.indexOf("://") < 0) return u;
    try {
      var x = new URL(u), ws = L.protocol === "https:" ? "wss:" : "ws:";
      if (x.host === L.host && (x.protocol === L.protocol || x.protocol === ws) && x.pathname.indexOf(B + "/") !== 0) {
        x.pathname = B + x.pathname; return x.href;
      }
    } catch (e) {}
    return u;
  }
  var F = W.fetch;
  if (F) W.fetch = function (i, o) {
    if (typeof i === "string" || i instanceof URL) return F.call(W, fix(i), o);
    if (W.Request && i instanceof W.Request) { var n = fix(i.url); return F.call(W, n === i.url ? i : new W.Request(n, i), o); }
    return F.call(W, i, o);
  };
  var X = W.XMLHttpRequest && W.XMLHttpRequest.prototype;
  if (X) { var xo = X.open; X.open = function (m, u) { var a = [].slice.call(arguments); a[1] = fix(u); return xo.apply(this, a); }; }
  function wrap(name, map) {
    var C = W[name]; if (!C) return;
    var D = function (u, o) { return new C(map(u), o); };
    D.prototype = C.prototype;
    for (var k in C) { try { D[k] = C[k]; } catch (e) {} }
    ["CONNECTING", "OPEN", "CLOSING", "CLOSED"].forEach(function (s) { if (s in C) D[s] = C[s]; });
    W[name] = D;
  }
  wrap("EventSource", fix);
  wrap("WebSocket", fix);
  wrap("BroadcastChannel", function (n) { return B + "|" + n; });
  if (N && N.sendBeacon) { var sb = N.sendBeacon.bind(N); N.sendBeacon = function (u, d) { return sb(fix(u), d); }; }
  if (N && N.locks && N.locks.request) {
    var lk = N.locks, lr = lk.request.bind(lk);
    try { lk.request = function (n) { var a = [].slice.call(arguments); a[0] = B + "|" + n; return lr.apply(null, a); }; } catch (e) {}
  }
  ["pushState", "replaceState"].forEach(function (k) {
    var o = W.history[k];
    W.history[k] = function (s, t, u) { return o.call(W.history, s, t, u == null ? u : fix(String(u))); };
  });
  var wo = W.open;
  W.open = function (u) { var a = [].slice.call(arguments); if (a.length && a[0] != null) a[0] = fix(String(a[0])); return wo.apply(W, a); };
})();
