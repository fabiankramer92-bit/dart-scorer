'use strict';

// ---------- Speicher (lokal auf dem Gerät) ----------
const Store = {
  get(k, d) { try { return JSON.parse(localStorage.getItem(k)) ?? d; } catch { return d; } },
  set(k, v) { localStorage.setItem(k, JSON.stringify(v)); },
  del(k) { localStorage.removeItem(k); },
};

const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const uid = () => Math.random().toString(36).slice(2, 10) + Date.now().toString(36);
const $app = document.getElementById('app');

let screen = 'home';
let match = Store.get('ds.current', null);   // {id, players, settings, events, created}
let mult = 1;
let form = Store.get('ds.form', {
  names: ['Spieler 1', 'Spieler 2'], mode: '501', inRule: 'straight', outRule: 'double', legs: 3, sets: 1,
});

function save() {
  Store.set('ds.form', form);
  if (match) Store.set('ds.current', match); else Store.del('ds.current');
}

function state() { return DS.replay(match.players, match.settings, match.events); }

// ---------- Startseite ----------
function renderHome() {
  const known = Store.get('ds.knownPlayers', []);
  const modes = ['301', '501', '701', 'cricket'];
  $app.innerHTML = `
    <header class="bar"><h1>Dart Scorer</h1><button class="icon" data-act="stats" aria-label="Statistik">📊</button></header>
    ${match ? `<button class="primary wide" data-act="resume">Laufendes Spiel fortsetzen</button>` : ''}
    <section class="card">
      <h2>Spieler</h2>
      ${form.names.map((n, i) => `
        <div class="row"><input data-name="${i}" value="${esc(n)}" maxlength="20" autocomplete="off">
        ${form.names.length > 1 ? `<button class="icon" data-act="delp" data-i="${i}" aria-label="Entfernen">✕</button>` : ''}</div>`).join('')}
      ${form.names.length < 8 ? `<button class="ghost" data-act="addp">+ Spieler</button>` : ''}
      ${known.length ? `<div class="chips">${known.slice(0, 12).map(k => `<button class="chip" data-act="known" data-n="${esc(k)}">${esc(k)}</button>`).join('')}</div>` : ''}
    </section>
    <section class="card">
      <h2>Modus</h2>
      <div class="seg">${modes.map(m => `<button class="${form.mode === m ? 'on' : ''}" data-act="mode" data-v="${m}">${m === 'cricket' ? 'Cricket' : m}</button>`).join('')}</div>
      ${form.mode !== 'cricket' ? `
        <label>Start<select data-f="inRule">
          <option value="straight">Straight In</option><option value="double">Double In</option><option value="master">Master In</option>
        </select></label>
        <label>Finish<select data-f="outRule">
          <option value="double">Double Out</option><option value="master">Master Out</option><option value="straight">Straight Out</option>
        </select></label>` : ''}
      <label>Legs pro Set (first to)<input type="number" min="1" max="11" data-f="legs" value="${form.legs}"></label>
      <label>Sets (first to)<input type="number" min="1" max="7" data-f="sets" value="${form.sets}"></label>
    </section>
    <button class="primary wide" data-act="start">Spiel starten</button>
    <p class="note">Alle Daten bleiben auf diesem Gerät. Automatische Kamera-Erkennung folgt in der nativen iOS-App.</p>`;
  $app.querySelectorAll('select[data-f]').forEach(s => (s.value = form[s.dataset.f]));
}

function startMatch() {
  const names = form.names.map(n => n.trim()).filter(Boolean);
  if (!names.length) return;
  const known = Store.get('ds.knownPlayers', []);
  Store.set('ds.knownPlayers', [...new Set([...names, ...known])].slice(0, 30));
  const cricket = form.mode === 'cricket';
  match = {
    id: uid(), created: Date.now(),
    players: names.map(name => ({ id: name.toLowerCase(), name })),
    settings: cricket
      ? { mode: 'cricket', legs: +form.legs || 1, sets: +form.sets || 1 }
      : { mode: 'x01', start: +form.mode, inRule: form.inRule, outRule: form.outRule, legs: +form.legs || 1, sets: +form.sets || 1 },
    events: [],
  };
  mult = 1;
  screen = 'game';
  save();
  render();
}

// ---------- Spiel ----------
function renderGame() {
  const s = state();
  const st = DS.stats(s);
  const x01 = s.settings.mode !== 'cricket';
  const title = (x01 ? s.settings.start : 'Cricket') + ` · Set ${s.setNo} · Leg ${s.legNo}`;
  const co = x01 && s.winner === null ? DS.checkout(s.legs[s.cur].rem, 3 - s.visit.length, s.settings.outRule) : null;

  $app.innerHTML = `
    <header class="bar">
      <button class="icon" data-act="home" aria-label="Zur Startseite">✕</button>
      <h1 class="small">${esc(title)}</h1>
      <button class="icon" data-act="undo" aria-label="Rückgängig" ${match.events.length ? '' : 'disabled'}>↶</button>
    </header>
    <section class="board-list">
      ${s.players.map((p, i) => `
        <div class="player ${i === s.cur && s.winner === null ? 'cur' : ''}">
          <div class="pname">${esc(p.name)}<small>${s.settings.sets > 1 ? `S ${s.setsWon[i]} · ` : ''}L ${s.legsWon[i]} · Ø ${(x01 ? DS.avg(st[i]) : DS.mpr(st[i])).toFixed(x01 ? 1 : 2)}${x01 ? '' : ' MPR'}</small></div>
          <div class="pscore">${x01 ? s.legs[i].rem : s.legs[i].pts}</div>
        </div>`).join('')}
    </section>
    ${x01 ? '' : cricketGrid(s)}
    <section class="visit">${[0, 1, 2].map(i => `<div>${s.visit[i] ? DS.label(s.visit[i]) : '–'}</div>`).join('')}</section>
    <div class="checkout">${co ? 'Checkout: ' + co.map(DS.label).join(' · ') : '&nbsp;'}</div>
    ${s.winner !== null ? `
      <section class="card win"><h2>🏆 ${esc(s.players[s.winner].name)} gewinnt!</h2>
        <button class="primary wide" data-act="finish">Spiel speichern & beenden</button></section>` : `
      <section class="pad">
        <div class="seg mult">
          ${[[1, 'Single'], [2, 'Double'], [3, 'Triple']].map(([m, t]) => `<button class="${mult === m ? 'on' : ''}" data-act="mult" data-v="${m}">${t}</button>`).join('')}
          <button data-act="boardpick" aria-label="Auf der Scheibe antippen">🎯</button>
        </div>
        <div class="nums">${Array.from({ length: 20 }, (_, i) => `<button data-act="num" data-v="${i + 1}">${i + 1}</button>`).join('')}</div>
        <div class="nums three">
          <button data-act="miss">Miss</button><button data-act="outer">25</button><button data-act="bull">Bull</button>
        </div>
        <button class="ghost wide" data-act="endvisit">Aufnahme beenden (Rest = Miss)</button>
      </section>`}
    <div id="toast" class="toast"></div>`;
}

function cricketGrid(s) {
  const sym = m => ['·', '/', 'X', 'Ⓧ'][Math.min(3, m)];
  return `<table class="cricket"><tr><th></th>${s.players.map(p => `<th>${esc(p.name)}</th>`).join('')}</tr>
    ${DS.CRICKET.map(n => `<tr><td>${n === 25 ? 'Bull' : n}</td>${s.legs.map(l => `<td>${sym(l.marks[n] || 0)}</td>`).join('')}</tr>`).join('')}</table>`;
}

function throwDart(n, m) {
  match.events.push({ t: 'dart', n, m, id: uid() });
  mult = 1;
  afterEvent();
}

function afterEvent() {
  save();
  const s = state();
  render();
  const msg = { bust: 'Bust!', leg: 'Leg gewonnen', set: 'Set gewonnen', match: 'Match gewonnen!' }[s.lastResult];
  if (msg) toast(msg);
  if (navigator.vibrate && s.lastResult && s.lastResult !== 'ok') navigator.vibrate(30);
}

function toast(text) {
  const t = document.getElementById('toast');
  if (!t) return;
  t.textContent = text;
  t.classList.add('show');
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => t.classList.remove('show'), 1400);
}

function finishMatch() {
  const history = Store.get('ds.history', []);
  history.unshift({ ...match, finished: Date.now() });
  Store.set('ds.history', history.slice(0, 500));
  match = null;
  screen = 'home';
  save();
  render();
}

// ---------- Scheibe antippen ----------
function boardSVG(points = []) {
  const R = 200, G = DS.G;
  const pol = (r, a) => [r * Math.sin((a * Math.PI) / 180), -r * Math.cos((a * Math.PI) / 180)];
  const sector = (r1, r2, a1, a2, fill) => {
    const [x1, y1] = pol(r2, a1), [x2, y2] = pol(r2, a2), [x3, y3] = pol(r1, a2), [x4, y4] = pol(r1, a1);
    return `<path d="M${x1} ${y1}A${r2} ${r2} 0 0 1 ${x2} ${y2}L${x3} ${y3}A${r1} ${r1} 0 0 0 ${x4} ${y4}Z" fill="${fill}"/>`;
  };
  let svg = `<circle r="${R}" fill="#111"/>`;
  DS.ORDER.forEach((n, i) => {
    const a1 = i * 18 - 9, a2 = a1 + 18, even = i % 2 === 0;
    svg += sector(G.ob, G.ti, a1, a2, even ? '#1b1b1b' : '#efe6d2');
    svg += sector(G.ti, G.to, a1, a2, even ? '#d22' : '#1a8a3a');
    svg += sector(G.to, G.di, a1, a2, even ? '#1b1b1b' : '#efe6d2');
    svg += sector(G.di, G.do, a1, a2, even ? '#d22' : '#1a8a3a');
    const [tx, ty] = pol(185, i * 18);
    svg += `<text x="${tx}" y="${ty}" font-size="18" fill="#fff" text-anchor="middle" dominant-baseline="central" font-weight="700">${n}</text>`;
  });
  svg += `<circle r="${G.ob}" fill="#1a8a3a"/><circle r="${G.ib}" fill="#d22"/>`;
  points.forEach(([x, y]) => (svg += `<circle cx="${x}" cy="${-y}" r="5" fill="none" stroke="#ffd400" stroke-width="2.5"/>`));
  return `<svg class="dartboard" viewBox="-${R} -${R} ${2 * R} ${2 * R}">${svg}</svg>`;
}

function openBoardPicker() {
  const dlg = document.createElement('div');
  dlg.className = 'modal';
  dlg.innerHTML = `<div class="sheet"><div class="bar"><h2>Treffer antippen</h2><button class="icon" data-close>✕</button></div>
    ${boardSVG()}<p class="note" id="pickinfo">Tippe auf die Stelle, an der der Pfeil steckt.</p></div>`;
  document.body.appendChild(dlg);
  const svg = dlg.querySelector('svg');
  svg.addEventListener('click', ev => {
    const pt = svg.createSVGPoint();
    pt.x = ev.clientX; pt.y = ev.clientY;
    const p = pt.matrixTransform(svg.getScreenCTM().inverse());
    const sg = DS.segmentAt(p.x, -p.y);
    dlg.remove();
    throwDart(sg.n, sg.m);
  });
  dlg.addEventListener('click', ev => { if (ev.target === dlg || ev.target.closest('[data-close]')) dlg.remove(); });
}

// ---------- Statistik ----------
function aggregate() {
  const all = Store.get('ds.history', []);
  const rows = {};
  for (const m of all) {
    let s;
    try { s = DS.replay(m.players, m.settings, m.events); } catch { continue; }
    const st = DS.stats(s);
    m.players.forEach((p, i) => {
      const r = rows[p.id] ?? (rows[p.id] = { name: p.name, st: DS.emptyStats(), played: 0, won: 0 });
      r.st = DS.mergeStats(r.st, st[i]);
      r.played++;
      if (s.winner === i) r.won++;
    });
  }
  return { rows: Object.values(rows).sort((a, b) => DS.avg(b.st) - DS.avg(a.st)), count: all.length };
}

function renderStats() {
  const { rows, count } = aggregate();
  $app.innerHTML = `
    <header class="bar"><button class="icon" data-act="home" aria-label="Zurück">‹</button><h1>Statistik</h1><span></span></header>
    ${rows.length ? '' : '<p class="note">Noch keine abgeschlossenen Spiele.</p>'}
    ${rows.map(r => {
      const t = r.st;
      return `<details class="card"><summary><b>${esc(r.name)}</b><span>Ø ${DS.avg(t).toFixed(1)}</span></summary>
        <dl>
          <dt>Spiele gewonnen</dt><dd>${r.won} / ${r.played}</dd>
          <dt>3-Dart-Average</dt><dd>${DS.avg(t).toFixed(2)}</dd>
          <dt>First-9-Average</dt><dd>${DS.f9(t).toFixed(2)}</dd>
          <dt>Checkout-Quote</dt><dd>${DS.coPct(t).toFixed(1)} % (${t.coHit}/${t.coAtt})</dd>
          <dt>Höchstes Finish</dt><dd>${t.hiCo}</dd>
          <dt>Höchste Aufnahme</dt><dd>${t.hiVisit}</dd>
          <dt>100+ / 140+ / 180</dt><dd>${t.s100} / ${t.s140} / ${t.s180}</dd>
          <dt>Busts</dt><dd>${t.busts}</dd>
          <dt>Legs gewonnen</dt><dd>${t.legs}</dd>
          <dt>Cricket MPR</dt><dd>${DS.mpr(t).toFixed(2)}</dd>
          <dt>Häufigste Felder</dt><dd>${Object.entries(t.hits).sort((a, b) => b[1] - a[1]).slice(0, 5).map(([k, v]) => `${k} (${v})`).join(', ') || '–'}</dd>
        </dl></details>`;
    }).join('')}
    ${count ? `<button class="ghost wide danger" data-act="clearhist">Alle Statistiken löschen (${count} Spiele)</button>` : ''}`;
}

// ---------- Ereignisse ----------
function render() {
  if (screen === 'game' && !match) screen = 'home';
  ({ home: renderHome, game: renderGame, stats: renderStats })[screen]();
}

$app.addEventListener('click', ev => {
  const b = ev.target.closest('[data-act]');
  if (!b || b.disabled) return;
  const v = b.dataset.v;
  switch (b.dataset.act) {
    case 'stats': screen = 'stats'; return render();
    case 'home': screen = 'home'; return render();
    case 'resume': screen = 'game'; return render();
    case 'addp': form.names.push(`Spieler ${form.names.length + 1}`); save(); return render();
    case 'delp': form.names.splice(+b.dataset.i, 1); save(); return render();
    case 'known': if (!form.names.includes(b.dataset.n) && form.names.length < 8) form.names.push(b.dataset.n); save(); return render();
    case 'mode': form.mode = v; save(); return render();
    case 'start':
      if (match && !confirm('Das laufende Spiel wird verworfen. Neues Spiel starten?')) return;
      return startMatch();
    case 'mult': mult = +v; return render();
    case 'num': return throwDart(+v, mult);
    case 'miss': return throwDart(0, 0);
    case 'outer': return throwDart(25, 1);
    case 'bull': return throwDart(25, 2);
    case 'boardpick': return openBoardPicker();
    case 'endvisit': match.events.push({ t: 'end' }); return afterEvent();
    case 'undo': match.events.pop(); save(); return render();
    case 'finish': return finishMatch();
    case 'clearhist': if (confirm('Alle gespeicherten Spiele und Statistiken unwiderruflich löschen?')) { Store.del('ds.history'); render(); } return;
  }
});

$app.addEventListener('input', ev => {
  const t = ev.target;
  if (t.dataset.name !== undefined) form.names[+t.dataset.name] = t.value;
  else if (t.dataset.f) form[t.dataset.f] = t.type === 'number' ? Math.max(1, +t.value || 1) : t.value;
  save();
});

if ('serviceWorker' in navigator && location.protocol.startsWith('http')) {
  navigator.serviceWorker.register('sw.js');
}

render();
