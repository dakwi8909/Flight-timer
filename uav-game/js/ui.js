'use strict';
// Input, heads-up display, minimap and menus. Writes input; reads everything else.

const set = (id, t) => { const e = $(id); if (e.textContent !== '' + t) e.textContent = t; };
const num = n => Math.round(n).toLocaleString('en-US');

/* ---------- weapon buttons ---------- */
$('arms').innerHTML = [...ARMS.map(a => `<button id="arm-${a.id}" tabindex="-1"><u></u><b></b><span>${a.name}</span><small>${a.label}</small></button>`), '<button id="arm-ir" tabindex="-1"><b>IR</b><span>Thermal</span><small>T</small></button>', '<button id="arm-gun" tabindex="-1"><b></b><span>Cannon</span></button>'].join('');
function setIR(on) { heat.value = on ? 1 : 0; $('arm-ir').classList.toggle('on', !!on); }
function useArm(a) { if (state !== 'play') return; if (!a.fire()) { snd.empty(); $('arm-' + a.id).animate?.([{ transform: 'translateX(-4px)' }, { transform: 'translateX(4px)' }, { transform: 'none' }], 140); } }
for (const a of ARMS) $('arm-' + a.id).addEventListener('pointerdown', e => { e.preventDefault(); useArm(a); });
$('arm-ir').addEventListener('pointerdown', e => { e.preventDefault(); if (state === 'play') setIR(!heat.value); });

/* ---------- drawn over the scene: crosshair, brackets, arrows, points ---------- */
const over = $('over'), cx = over.getContext('2d'), mp = $('map').getContext('2d'), WARN = '#ff4a2a', CREAM = '#f6ecd2', DARK = '#26261b';
let dpr = 1, pops = [];
function sizeUi(d) { dpr = d; over.width = W * d; over.height = HH * d; }
function popup(x, y, z, text, big) { pops.push({ x, y, z, text, big, t: 0 }); } // a short text rising from a spot on the field
const line = (...lines) => { for (const [c, w] of [[DARK, 4.5], [null, 2]]) { cx.lineWidth = w; if (c) cx.strokeStyle = c; else cx.strokeStyle = line.c; cx.beginPath(); for (const l of lines) for (let i = 0; i < l.length; i += 2) i ? cx.lineTo(l[i], l[i + 1]) : cx.moveTo(l[0], l[1]); cx.stroke(); } };
function overlay(dt) {
  cx.setTransform(dpr, 0, 0, dpr, 0, 0); cx.clearRect(0, 0, W, HH); if (state !== 'play' && state !== 'pause') return;
  cx.lineCap = 'round'; cx.textAlign = 'center'; const lock = G.dead ? null : lockTarget(), arrows = [];
  for (const u of units) {
    const k = KIND[u.k], [x, y, front] = scr(u.x, u.y + 2, u.z), d = Math.hypot(u.x - D.p.x, u.y - D.p.y, u.z - D.p.z);
    if (!front || x < 10 || x > W - 10 || y < 10 || y > HH - 10) { if (!k.man || u.k === 'sam') arrows.push([d, x, y, k]); continue; }
    if (d > 1100) continue; const s = clamp(2600 / d, k.man ? 5 : 9, k.boss ? 70 : 44);
    if (u === lock) { line.c = CREAM; const c = s * .4; line(...[[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([i, j]) => [x + i * s, y + j * (s - c), x + i * s, y + j * s, x + i * (s - c), y + j * s])); cx.font = '600 15px "Saira Condensed",sans-serif'; cx.fillStyle = CREAM; cx.fillText(`${k.name} ${Math.round(d)}`, x, y + s + 17); }
    else if (!k.man || d < 500) { cx.fillStyle = WARN; cx.beginPath(); cx.moveTo(x, y - s - 2); cx.lineTo(x - 5, y - s - 10); cx.lineTo(x + 5, y - s - 10); cx.fill(); }
    if (!k.man && u.hp < u.max) { cx.fillStyle = DARK; cx.fillRect(x - 21, y - s - 20, 42, 6); cx.fillStyle = WARN; cx.fillRect(x - 20, y - s - 19, 40 * clamp(u.hp / u.max, 0, 1), 4); }
  }
  for (const [d, x, y, k] of arrows.sort((a, b) => a[0] - b[0]).slice(0, 6)) {
    const a = Math.atan2(y - HH / 2, x - W / 2), q = Math.min((W / 2 - 16) / Math.abs(Math.cos(a) || 1e-6), (HH / 2 - 16) / Math.abs(Math.sin(a) || 1e-6)), s = k.man ? 7 : 11;
    cx.save(); cx.translate(W / 2 + Math.cos(a) * q, HH / 2 + Math.sin(a) * q); cx.rotate(a); cx.fillStyle = WARN; cx.beginPath(); cx.moveTo(s, 0); cx.lineTo(-s * .7, s * .75); cx.lineTo(-s * .7, -s * .75); cx.fill(); cx.restore();
  }
  for (const m of missiles) if (m.side === 'foe') { const [x, y, front] = scr(m.p.x, m.p.y, m.p.z); if (!front) continue; cx.strokeStyle = m.decoy ? CREAM : WARN; cx.lineWidth = 3; cx.beginPath(); cx.arc(x, y, 15, 0, 7); cx.stroke(); }
  pops = pops.filter(p => (p.t += dt) < 1.1);
  for (const p of pops) { const [x, y, front] = scr(p.x, p.y, p.z), yy = y - 20 - p.t * 30; if (!front) continue; cx.globalAlpha = Math.min(1, (1.1 - p.t) * 3); cx.font = `700 ${p.big ? 24 : 17}px "Saira Condensed",sans-serif`; cx.lineWidth = 4; cx.strokeStyle = DARK; cx.strokeText(p.text, x, yy); cx.fillStyle = '#fff'; cx.fillText(p.text, x, yy); }
  { const t = (time - seen.hurt) / .4; if (t < 1 && t >= 0) { cx.globalAlpha = (1 - t) * .75; cx.strokeStyle = WARN; cx.lineWidth = 26; cx.strokeRect(0, 0, W, HH); } } // hit: a red edge
  cx.globalAlpha = 1; if (G.dead) return;
  if (mode === 'top') return drawSight(cx);
  if (G.bomb > 0) { const [x, y, front] = scr(bombPoint.x, bombPoint.y, bombPoint.z); if (front) { line.c = CREAM; line([x - 13, y, x, y - 7, x + 13, y, x, y + 7, x - 13, y]); } } // where a bomb would land
  { const [x, y] = scr(D.p.x + D.f.x * 500, D.p.y + D.f.y * 500, D.p.z + D.f.z * 500), r = 15 + G.heat * 8; line.c = G.jam ? WARN : gunMark ? '#ffd9a0' : '#fff'; for (const [c, w] of [[DARK, 5], [line.c, 2.4]]) { cx.strokeStyle = c; cx.lineWidth = w; cx.beginPath(); cx.arc(x, y, r, 0, 7); cx.stroke(); } line([x - r - 9, y, x - r, y], [x + r, y, x + r + 9, y], [x, y - .5, x, y + .5]); }
  if (!touch && mouse.on) { cx.fillStyle = CREAM; cx.beginPath(); cx.arc(mouse.x, mouse.y, 4, 0, 7); cx.fill(); }
}
function minimap() {
  const X = x => (x + HALF) / HALF * 96, Z = z => (z + HALF) / HALF * 96, m = mp; m.clearRect(0, 0, 192, 192);
  m.strokeStyle = '#6b6750'; m.lineWidth = 4; m.beginPath(); for (let z = -HALF; z <= 440; z += 30) m.lineTo(X(roadX(z)), Z(z)); m.stroke();
  m.fillStyle = '#6b6750'; for (const h of houses) m.fillRect(X(h.x) - 2, Z(h.z) - 2, 4, 4);
  m.strokeStyle = CREAM; m.lineWidth = 4; m.beginPath(); m.moveTo(X(-330), Z(FRONT)); m.lineTo(X(330), Z(FRONT)); m.moveTo(X(0), Z(480)); m.lineTo(X(0), Z(740)); m.stroke();
  m.fillStyle = WARN; for (const u of units) { const k = KIND[u.k], s = k.man ? 4 : k.boss ? 16 : 9; m.fillRect(X(u.x) - s / 2, Z(u.z) - s / 2, s, s); }
  if (!G.dead) { m.save(); m.translate(X(D.p.x), Z(D.p.z)); m.rotate(-D.h); m.fillStyle = '#fff'; m.beginPath(); m.moveTo(0, 14); m.lineTo(9, -8); m.lineTo(-9, -8); m.fill(); m.restore(); }
}

/* ---------- panels of the display ---------- */
function hud() {
  const bar = (id, v, low) => { $(id).style.transform = `scaleX(${clamp(v, 0, 1)})`; $(id).classList.toggle('low', v < low); };
  bar('hull', G.hull / G.hullMax, .35); bar('base', G.base / 100, .35); bar('heatB', G.heat, -1); $('heatB').style.background = G.jam ? 'var(--red)' : ''; set('heatT', G.jam ? 'Overheated' : 'Cannon');
  set('lives', G.home && G.hull < G.hullMax ? 'Repairing' : G.lives > 1 ? `${G.lives - 1} in reserve` : 'Last one'); set('bpct', Math.ceil(G.base) + '%'); set('score', num(G.score)); set('wave', mission.endless ? `Wave ${G.wave}, ${enemiesLeft()} left` : mission.goals.map(g => `${g.text}: ${g.left() || 'done'}`).join('\n')); set('speed', `${Math.round(D.sp * 9)} km/h`); set('alt', `${Math.round(D.alt)} m`);
  const c = Math.floor(G.combo); $('combo').hidden = c < 2; set('combo', `x${c} streak`); $('warn').hidden = !samInbound();
  for (const a of ARMS) { const e = $('arm-' + a.id), b = e.querySelector('b'), n = a.count(); if (b.textContent !== '' + n) b.textContent = n; e.classList.toggle('empty', n < 1); e.firstElementChild.style.transform = `scaleY(${a.load()})`; }
}
let toastT = 0, toastHold = 0, tick = 0;
function toast(text, minor) { // a line in the upper middle; minor ones never cover an important one
  if (minor && time < toastHold) return; if (!minor) toastHold = time + 1.6;
  $('toast').classList.toggle('minor', !!minor); set('toast', text); $('toast').classList.add('show'); toastT = minor ? 1 : 2;
}
function stepUi(dt) {
  steer(); overlay(dt); if (state === 'play') { hud(); if (++tick % 5 === 0) minimap(); }
  if (state !== 'pause' && (toastT -= dt) < 0) $('toast').classList.remove('show');
}

/* ---------- menus ---------- */
function show() {
  for (const p of ['title', 'menu', 'ups', 'pause', 'end']) $(p).hidden = state !== p;
  document.body.classList.toggle('top', mode === 'top'); document.body.classList.toggle('play', state === 'play' || state === 'pause' || state === 'ups'); if (state !== 'play') $('warn').hidden = true; if (state === 'menu') lists(); letGo();
}
function lists() {
  for (const b of $('modes').children) b.setAttribute('aria-pressed', b.dataset.mode === mode);
  const done = store.get('done', []);
  $('missions').innerHTML = MISSIONS.map(m => `<button data-m="${m.id}"><b>${m.name}</b><span>${m.text}</span><small>${done.includes(m.id) ? 'Completed. ' : ''}${store.get(bestKey(m.id), 0) ? 'Best ' + num(store.get(bestKey(m.id), 0)) : ''}</small></button>`).join('');
  $('planes').innerHTML = PLANES.map(p => `<button data-p="${p.id}" aria-pressed="${p === plane}"><b>${p.name}</b><span>${p.type}. ${p.text}</span></button>`).join('');
}
$('missions').addEventListener('click', e => { const b = e.target.closest('button'); if (b) { snd.init(); snd.click(); begin(b.dataset.m); } });
$('planes').addEventListener('click', e => { const b = e.target.closest('button'); if (b) { snd.click(); setPlane(b.dataset.p); store.set('plane', b.dataset.p); lists(); } });
let offer = [];
function showRefits(bonus, list) {
  offer = list; set('upH', `Wave ${G.wave} stopped`); set('upP', `Bonus ${num(bonus)} points. Choose one refit before the next wave.`);
  $('picks').innerHTML = list.map((u, i) => `<button id="pick${i}"><b>${u.name}</b><span>${u.text}</span></button>`).join('');
}
$('picks').addEventListener('click', e => { const b = e.target.closest('button'); if (b) { snd.click(); takeRefit(offer[+b.id.slice(4)]); } });
function showEnd({ won, why, record, best }) {
  set('endH', why); set('endP', record ? 'That is your best score for this mission.' : `Your best here is ${num(best)}.`);
  $('stats').innerHTML = [[num(G.score), 'points'], [G.kills.tank + G.kills.other, 'vehicles'], [G.kills.man, 'infantry'], [G.fired ? Math.round(G.hits / G.fired * 100) + '%' : '0%', 'accuracy']].map(([a, b]) => `<div><b>${a}</b>${b}</div>`).join('');
}
function sound() { snd.mute(snd.on); $('bSound').classList.toggle('off', !snd.on); }
$('bSound').classList.toggle('off', !snd.on);
const enter = m => { snd.init(); setMode(m); help(); state = 'menu'; show(); }; $('bStart').onclick = () => enter('flight'); $('bTop').onclick = () => enter('top');
$('modes').addEventListener('click', e => { const b = e.target.closest('button'); if (b) { snd.click(); setMode(b.dataset.mode); help(); lists(); } }); $('bAgain').onclick = () => begin(mission.id); $('bMenu').onclick = () => toMenu();
$('bResume').onclick = () => { snd.init(); pause(false); }; $('bPause').onclick = () => pause(true); $('bSound').onclick = sound; $('bView').onclick = () => setView(view === 'chase' ? 'cockpit' : 'chase');
$('bQuit').onclick = () => { pause(false); finish(false, 'Mission ended'); };
function help() {
  document.body.classList.toggle('touch', touch);
  $('help').innerHTML = (mode === 'top' ? touch ? [['Left thumb', 'move'], ['Cannon', 'hold to fire, drag to aim'], ['Tap an enemy', 'mark it as target'], ['Airfield', 'repair and rearm']]
    : [['W A S D', 'move'], ['Mouse', 'aim, hold to fire'], ...ARMS.map(a => [a.label, a.name.toLowerCase()]), ['T', 'thermal camera'], ['Airfield', 'repair and rearm']]
    : touch ? [['Left thumb', 'steer'], ['Right thumb', 'weapons'], ['Eye button', 'cockpit view'], ['Airfield', 'repair and rearm']]
    : [['Mouse', 'steer, hold to fire'], ['W and S', 'faster, slower'], ...ARMS.map(a => [a.label, a.name.toLowerCase()]), ['C', 'cockpit view'], ['T', 'thermal camera'], ['Airfield', 'repair and rearm']]).map(([a, b]) => `<dt>${a}</dt><dd>${b}</dd>`).join('');
}

/* ---------- input ---------- */
const stage = $('stage'), keys = {}, mouse = { x: 0, y: 0, on: false }, stick = { id: null, ox: 0, oy: 0, t: 0, far: 0 }, hand = { id: null, ox: 0, oy: 0, t: 0, far: 0, on: false }; let gunPtr = null;
const curve = v => Math.sign(v) * Math.max(0, Math.abs(v) - .06) / .94;
function steer() { // keys win over the mouse; the mouse steers by how far it is from the middle of the screen
  if (hand.id !== null && !hand.on && performance.now() - hand.t > 180) fireHand();
  if (stick.id !== null || hand.id !== null || gunPtr !== null) { input.px = null; if (stick.id !== null || touch) return; } if (state !== 'play') return; const k = (...c) => c.some(c => keys[c]) ? 1 : 0, kx = k('KeyD', 'ArrowRight') - k('KeyA', 'ArrowLeft'), ky = k('ArrowUp') - k('ArrowDown'), m = Math.min(W, HH) * .42;
  if (mode === 'top') { // keys or stick move, the pointer aims
    input.x = kx; input.y = k('KeyW', 'ArrowUp') - k('KeyS', 'ArrowDown'); input.thr = 0; input.px = !touch && mouse.on ? mouse.x : null; input.py = mouse.y; return;
  }
  const on = !touch && mouse.on; input.x = kx || (on ? curve(clamp((mouse.x - W / 2) / m, -1, 1)) : 0); input.y = ky || (on ? curve(clamp((HH / 2 - mouse.y) / m, -1, 1)) : 0); input.thr = k('KeyW', 'ShiftLeft') - k('KeyS', 'ControlLeft');
}
function moveStick(e) { const r = 52, dx = e.clientX - stick.ox, dy = e.clientY - stick.oy, l = Math.max(r, Math.hypot(dx, dy)); input.x = curve(dx / l); input.y = -curve(dy / l); $('stick').firstElementChild.style.transform = `translate(${dx / l * r}px,${dy / l * r}px)`; }
// The right thumb when seen from above: it holds the cannon button or rests anywhere on the free right half. Holding fires, dragging aims by hand, a short tap marks an enemy.
function fireHand() { hand.on = input.fire = true; }
function moveHand(e) {
  const dx = e.clientX - hand.ox, dy = e.clientY - hand.oy, l = Math.hypot(dx, dy), r = 56; hand.far = Math.max(hand.far, l); if (!hand.on && l > 12) fireHand();
  const k = l > 13 ? Math.min(1, l / r) / l : 0; input.ax = dx * k; input.ay = -dy * k; const s = $('aimpad'); s.hidden = !k; s.style.left = hand.ox + 'px'; s.style.top = hand.oy + 'px'; s.firstElementChild.style.transform = `translate(${dx * k * r}px,${dy * k * r}px)`;
}
function dropHand() { hand.id = null; hand.on = false; input.ax = input.ay = 0; input.fire = false; $('aimpad').hidden = true; }
const tapped = p => performance.now() - p.t < 220 && p.far < 12;
function letGo() { if (stick.id !== null) { stick.id = null; input.x = input.y = 0; $('stick').hidden = true; } if (state !== 'play') { gunPtr = null; input.fire = false; dropHand(); } }
stage.addEventListener('pointerdown', e => {
  const t = e.pointerType !== 'mouse'; if (t !== touch) { touch = t; help(); }
  if (state !== 'play') return; e.preventDefault(); try { stage.setPointerCapture(e.pointerId); } catch { }
  if (!touch) { if (e.button === 2) useArm(ARMS[0]); else if (e.button === 0) input.fire = true; return; }
  if (stick.id === null && e.clientX < W * .5) { Object.assign(stick, { id: e.pointerId, ox: e.clientX, oy: e.clientY, t: performance.now(), far: 0 }); const s = $('stick'); s.hidden = false; s.style.left = e.clientX + 'px'; s.style.top = e.clientY + 'px'; moveStick(e); }
  else if (mode === 'top' && hand.id === null && e.clientX >= W * .5) Object.assign(hand, { id: e.pointerId, ox: e.clientX, oy: e.clientY, t: performance.now(), far: 0, on: false });
});
$('arm-gun').addEventListener('pointerdown', e => { e.preventDefault(); if (state !== 'play') return; if (mode === 'top') { if (hand.id === null) { Object.assign(hand, { id: e.pointerId, ox: e.clientX, oy: e.clientY, t: 0, far: 99 }); fireHand(); } } else { gunPtr = e.pointerId; input.fire = true; } });
addEventListener('pointermove', e => { if (e.pointerId === stick.id) { stick.far = Math.max(stick.far, Math.hypot(e.clientX - stick.ox, e.clientY - stick.oy)); moveStick(e); } else if (e.pointerId === hand.id) moveHand(e); else if (e.pointerType === 'mouse') { mouse.x = e.clientX; mouse.y = e.clientY; mouse.on = true; } });
const lift = e => { if (e.pointerId === stick.id) { if (mode === 'top' && e.type === 'pointerup' && tapped(stick)) tapMark(e.clientX, e.clientY); letGo(); } else if (e.pointerId === hand.id) { const tap = !hand.on && e.type === 'pointerup' && tapped(hand); dropHand(); if (tap) tapMark(e.clientX, e.clientY); } else if (e.pointerId === gunPtr) { gunPtr = null; input.fire = false; } else if (!touch && (e.button === 0 || e.type === 'pointercancel')) input.fire = false; };
addEventListener('pointerup', lift); addEventListener('pointercancel', lift);
addEventListener('contextmenu', e => e.preventDefault());
addEventListener('keydown', e => {
  if (e.metaKey || e.altKey) return; const c = e.code;
  if (c === 'KeyP' || c === 'Escape') { if (!e.repeat) pause(state === 'play'); return; }
  if (c === 'KeyM') { if (!e.repeat) sound(); return; }
  if (state !== 'play') return;
  if (/^(Arrow|Space)/.test(c)) e.preventDefault(); keys[c] = true; if (e.repeat) return;
  if (c === 'KeyT') setIR(!heat.value); if (c === 'KeyC' && mode !== 'top') setView(view === 'chase' ? 'cockpit' : 'chase'); const a = ARMS.find(a => a.key === c); if (a) useArm(a);
});
addEventListener('keyup', e => { keys[e.code] = false; });
const away = () => { for (const k in keys) keys[k] = false; gunPtr = null; pause(true); };
addEventListener('blur', away); document.addEventListener('visibilitychange', () => { if (document.hidden) away(); });
help();
