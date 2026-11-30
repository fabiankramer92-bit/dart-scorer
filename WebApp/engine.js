// Dart-Scorer Spiellogik – Portierung des Swift-Kerns (Core/Sources) nach JavaScript.
// Event Sourcing: Der Spielstand ist eine reine Funktion der Ereignisliste.
'use strict';

const DS = (() => {
  const ORDER = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5];
  const G = { ib: 6.35, ob: 15.9, ti: 99, to: 107, di: 162, do: 170 };
  const CRICKET = [20, 19, 18, 17, 16, 15, 25];

  // ---------- Segmente ----------
  // {n: 0..20 | 25, m: 0..3}; Miss = {n:0,m:0}; 25 = {n:25,m:1}; Bull = {n:25,m:2}
  const seg = (n, m) => ({ n, m });
  const MISS = seg(0, 0), OUTER = seg(25, 1), BULL = seg(25, 2);
  const points = s => s.n * s.m;
  const isDouble = s => s.m === 2;
  function label(s) {
    if (s.m === 0) return 'Miss';
    if (s.n === 25) return s.m === 2 ? 'Bull' : '25';
    return ['', 'S', 'D', 'T'][s.m] + s.n;
  }
  function valid(s) {
    if (s.m === 0) return true;
    if (s.n === 25) return s.m === 1 || s.m === 2;
    return s.n >= 1 && s.n <= 20 && s.m >= 1 && s.m <= 3;
  }

  /** Scheibenkoordinaten (mm, +y = Richtung 20) → Segment */
  function segmentAt(x, y) {
    const r = Math.hypot(x, y);
    if (r <= G.ib) return BULL;
    if (r <= G.ob) return OUTER;
    if (r > G.do) return MISS;
    const ang = ((Math.atan2(x, y) * 180) / Math.PI + 360) % 360;
    const n = ORDER[Math.floor(((ang + 9) % 360) / 18) % 20];
    if (r >= G.di) return seg(n, 2);
    if (r >= G.ti && r <= G.to) return seg(n, 3);
    return seg(n, 1);
  }

  // ---------- Spiel-Engine ----------
  const clone = o => JSON.parse(JSON.stringify(o));

  function initialLeg(settings) {
    if (settings.mode === 'cricket') {
      const marks = {};
      CRICKET.forEach(n => (marks[n] = 0));
      return { rem: 0, opened: true, marks, pts: 0, visits: 0 };
    }
    return { rem: settings.start, opened: settings.inRule === 'straight', marks: {}, pts: 0, visits: 0 };
  }

  function newState(players, settings) {
    const leg = initialLeg(settings);
    return {
      players, settings,
      legs: players.map(() => clone(leg)),
      cur: 0, visit: [], visitStart: clone(leg),
      legsWon: players.map(() => 0), setsWon: players.map(() => 0),
      legStarter: 0, setStarter: 0, setNo: 1, legNo: 1,
      visits: [], legWinners: [], winner: null,
    };
  }

  function finishVisit(s, bust, checkout) {
    const p = s.cur, start = s.visitStart, end = s.legs[p];
    const cricket = s.settings.mode === 'cricket';
    s.visits.push({
      player: p, set: s.setNo, leg: s.legNo,
      darts: s.visit.slice(),
      used: checkout ? s.visit.length : 3,
      scored: cricket ? end.pts - start.pts : bust ? 0 : start.rem - end.rem,
      startRem: start.rem, bust, checkout,
      marks: cricket ? s.visit.filter(d => CRICKET.includes(d.n)).reduce((a, d) => a + d.m, 0) : 0,
      idx: start.visits,
    });
    s.legs[p].visits += 1;
    s.visit = [];
    if (checkout) return winLeg(s, p);
    s.cur = (p + 1) % s.players.length;
    s.visitStart = clone(s.legs[s.cur]);
    return bust ? 'bust' : 'visit';
  }

  function winLeg(s, p) {
    const n = s.players.length;
    s.legWinners.push(p);
    s.legsWon[p] += 1;
    let result = 'leg';
    if (s.legsWon[p] >= s.settings.legs) {
      s.setsWon[p] += 1;
      result = 'set';
      if (s.setsWon[p] >= s.settings.sets) { s.winner = p; return 'match'; }
      s.legsWon = s.players.map(() => 0);
      s.setNo += 1;
      s.setStarter = (s.setStarter + 1) % n;
      s.legStarter = s.setStarter;
    } else {
      s.legStarter = (s.legStarter + 1) % n;
    }
    s.legNo += 1;
    const leg = initialLeg(s.settings);
    s.legs = s.players.map(() => clone(leg));
    s.cur = s.legStarter;
    s.visitStart = clone(leg);
    return result;
  }

  function applyX01(s, d) {
    const st = s.settings, p = s.cur, ls = s.legs[p];
    if (!ls.opened) {
      const opens = st.inRule === 'straight' || (st.inRule === 'double' ? isDouble(d) : d.m >= 2);
      if (opens) ls.opened = true;
    }
    if (ls.opened) {
      const nr = ls.rem - points(d);
      const validFinish = st.outRule === 'straight' || (st.outRule === 'double' ? isDouble(d) : d.m >= 2);
      const bust = nr < 0 || (nr === 0 && !validFinish) || (nr === 1 && st.outRule !== 'straight');
      if (bust) { s.legs[p] = clone(s.visitStart); return finishVisit(s, true, false); }
      ls.rem = nr;
      if (nr === 0) return finishVisit(s, false, true);
    }
    return s.visit.length >= 3 ? finishVisit(s, false, false) : 'ok';
  }

  function applyCricket(s, d) {
    const p = s.cur;
    if (CRICKET.includes(d.n)) {
      const ls = s.legs[p];
      const before = ls.marks[d.n] || 0, after = before + d.m;
      ls.marks[d.n] = Math.min(3, after);
      const surplus = Math.max(0, after - Math.max(3, before));
      if (surplus > 0 && s.legs.some((o, i) => i !== p && (o.marks[d.n] || 0) < 3)) ls.pts += surplus * d.n;
      const allClosed = CRICKET.every(n => ls.marks[n] >= 3);
      const leads = s.legs.every((o, i) => i === p || ls.pts >= o.pts);
      if (allClosed && leads) return finishVisit(s, false, true);
    }
    return s.visit.length >= 3 ? finishVisit(s, false, false) : 'ok';
  }

  function apply(s, e) {
    if (s.winner !== null) return 'finished';
    if (e.t === 'end') return finishVisit(s, false, false);
    const d = { n: e.n, m: e.m, id: e.id };
    if (!valid(d)) return 'invalid';
    s.visit.push(d);
    return s.settings.mode === 'cricket' ? applyCricket(s, d) : applyX01(s, d);
  }

  function replay(players, settings, events) {
    const s = newState(players, settings);
    let last = null;
    for (const e of events) last = apply(s, e);
    s.lastResult = last;
    return s;
  }

  // ---------- Checkout ----------
  const PREF_DOUBLES = [20, 16, 8, 18, 12, 10, 4, 14, 6, 2, 1, 25, 19, 17, 15, 13, 11, 9, 7, 5, 3]
    .map(n => (n === 25 ? BULL : seg(n, 2)));
  const ALL = (() => {
    const a = [];
    for (let n = 1; n <= 20; n++) a.push(seg(n, 1), seg(n, 2), seg(n, 3));
    a.push(OUTER, BULL);
    return a;
  })();
  const setupRank = s => (s.n === 25 ? 300 + s.m : s.m === 3 ? 100 - s.n : s.m === 1 ? 200 - s.n : 400 - s.n);
  const SETUP = ALL.slice().sort((a, b) => setupRank(a) - setupRank(b));

  function checkout(rem, darts = 3, outRule = 'double') {
    if (rem <= 0 || darts <= 0) return null;
    const fin = outRule === 'straight' ? ALL.slice().sort((a, b) => points(b) - points(a))
      : outRule === 'double' ? PREF_DOUBLES
      : PREF_DOUBLES.concat([...Array(20)].map((_, i) => seg(20 - i, 3)));
    const search = (r, k) => {
      if (k === 1) { const f = fin.find(x => points(x) === r); return f ? [f] : null; }
      for (const x of SETUP) {
        if (points(x) >= r) continue;
        const rest = search(r - points(x), k - 1);
        if (rest) return [x, ...rest];
      }
      return null;
    };
    for (let k = 1; k <= Math.min(3, darts); k++) {
      const r = search(rem, k);
      if (r) return r;
    }
    return null;
  }

  // ---------- Statistik ----------
  function emptyStats() {
    return { darts: 0, pts: 0, f9d: 0, f9p: 0, visits: 0, busts: 0, s100: 0, s140: 0, s180: 0,
      hiVisit: 0, hiCo: 0, coHit: 0, coAtt: 0, legs: 0, marks: 0, rounds: 0, hits: {} };
  }

  function stats(s) {
    const out = s.players.map(emptyStats);
    const x01 = s.settings.mode !== 'cricket';
    for (const v of s.visits) {
      const t = out[v.player];
      t.visits++;
      v.darts.forEach(d => (t.hits[label(d)] = (t.hits[label(d)] || 0) + 1));
      if (x01) {
        t.darts += v.used; t.pts += v.scored;
        if (v.idx < 3) { t.f9d += v.used; t.f9p += v.scored; }
        if (v.bust) t.busts++;
        if (v.scored >= 100) t.s100++;
        if (v.scored >= 140) t.s140++;
        if (v.scored === 180) t.s180++;
        t.hiVisit = Math.max(t.hiVisit, v.scored);
        if (v.checkout) { t.coHit++; t.hiCo = Math.max(t.hiCo, v.scored); }
        if (s.settings.outRule !== 'straight') {
          let r = v.startRem;
          for (const d of v.darts) {
            if ((r <= 40 && r % 2 === 0) || r === 50) t.coAtt++;
            r -= points(d);
            if (r <= 1) break;
          }
        }
      } else { t.marks += v.marks; t.rounds++; }
    }
    s.legWinners.forEach(w => out[w].legs++);
    return out;
  }

  function mergeStats(a, b) {
    const r = { ...a, hits: { ...a.hits } };
    for (const k of ['darts', 'pts', 'f9d', 'f9p', 'visits', 'busts', 's100', 's140', 's180', 'coHit', 'coAtt', 'legs', 'marks', 'rounds']) r[k] += b[k];
    r.hiVisit = Math.max(a.hiVisit, b.hiVisit);
    r.hiCo = Math.max(a.hiCo, b.hiCo);
    for (const [k, v] of Object.entries(b.hits)) r.hits[k] = (r.hits[k] || 0) + v;
    return r;
  }

  const avg = t => (t.darts ? (t.pts / t.darts) * 3 : 0);
  const f9 = t => (t.f9d ? (t.f9p / t.f9d) * 3 : 0);
  const coPct = t => (t.coAtt ? (t.coHit / t.coAtt) * 100 : 0);
  const mpr = t => (t.rounds ? t.marks / t.rounds : 0);

  return { ORDER, G, CRICKET, seg, MISS, OUTER, BULL, points, label, valid, segmentAt,
    replay, checkout, stats, emptyStats, mergeStats, avg, f9, coPct, mpr };
})();

// ---------- Selbsttest (spiegelt die Swift-Tests) ----------
DS.selfTest = function () {
  const fails = [];
  const eq = (a, b, msg) => { if (JSON.stringify(a) !== JSON.stringify(b)) fails.push(`${msg}: ${JSON.stringify(a)} ≠ ${JSON.stringify(b)}`); };
  const P = [{ id: 'a', name: 'A' }, { id: 'b', name: 'B' }];
  const X = (start, extra = {}) => ({ mode: 'x01', start, inRule: 'straight', outRule: 'double', legs: 1, sets: 1, ...extra });
  const d = (n, m) => ({ t: 'dart', n, m });
  const polar = (r, a) => [r * Math.sin((a * Math.PI) / 180), r * Math.cos((a * Math.PI) / 180)];
  const L = s => DS.label(s);

  eq(L(DS.segmentAt(0, 0)), 'Bull', 'Bull');
  eq(L(DS.segmentAt(10, 0)), '25', 'Outer bull');
  eq(L(DS.segmentAt(...polar(103, 0))), 'T20', 'T20');
  eq(L(DS.segmentAt(...polar(166, 90))), 'D6', 'D6');
  eq(L(DS.segmentAt(...polar(60, 351))), 'S20', 'Grenze 20');
  eq(L(DS.segmentAt(...polar(60, 350.9))), 'S5', 'Grenze 5');
  eq(L(DS.segmentAt(...polar(171, 0))), 'Miss', 'Miss');
  DS.ORDER.forEach((n, i) => eq(L(DS.segmentAt(...polar(103, i * 18))), 'T' + n, 'T' + n));

  let s = DS.replay(P, X(501), [d(20, 3), d(20, 3), d(20, 3)]);
  eq([s.legs[0].rem, s.cur], [321, 1], '180');
  s = DS.replay(P, X(101), [d(1, 1), d(1, 1), d(1, 1), d(1, 1), d(1, 1), d(1, 1), d(20, 3), d(20, 3)]);
  eq([s.legs[0].rem, s.cur, s.lastResult], [98, 1, 'bust'], 'Bust');
  s = DS.replay(P, X(41), [d(20, 2)]);
  eq([s.legs[0].rem, s.lastResult], [41, 'bust'], 'Rest 1');
  s = DS.replay(P, X(40), [d(20, 2)]);
  eq([s.winner, s.lastResult], [0, 'match'], 'Checkout');
  s = DS.replay(P, X(50), [d(25, 2)]);
  eq(s.winner, 0, 'Bull-Finish');
  s = DS.replay(P, X(501, { inRule: 'double' }), [d(20, 3), d(5, 1), d(10, 2)]);
  eq(s.legs[0].rem, 481, 'Double-In');
  s = DS.replay(P, X(40, { legs: 2, sets: 2 }), [d(20, 2), d(0, 0), { t: 'end' }, d(20, 2)]);
  eq([s.lastResult, s.setsWon, s.legsWon, s.cur], ['set', [1, 0], [0, 0], 1], 'Sets');

  s = DS.replay(P, { mode: 'cricket', legs: 1, sets: 1 }, [d(20, 3), d(20, 3), d(1, 1), d(20, 3), d(20, 1), d(0, 0)]);
  eq([s.legs[0].marks[20], s.legs[0].pts, s.legs[1].pts, s.visits[0].marks], [3, 60, 0, 6], 'Cricket');

  eq(DS.checkout(170).map(L), ['T20', 'T20', 'Bull'], 'CO 170');
  eq(DS.checkout(100).map(L), ['T20', 'D20'], 'CO 100');
  eq(DS.checkout(40).map(L), ['D20'], 'CO 40');
  eq(DS.checkout(169), null, 'CO 169');
  eq(DS.checkout(100, 1), null, 'CO 100/1');

  s = DS.replay(P, X(101), [d(20, 3), d(1, 1), d(0, 0), d(0, 0), d(0, 0), d(0, 0), d(10, 2), d(10, 2)]);
  const st = DS.stats(s)[0];
  eq([st.darts, st.pts, +DS.avg(st).toFixed(1), st.coAtt, st.coHit, st.hiCo], [5, 101, 60.6, 3, 1, 40], 'Statistik');
  return fails;
};
