'use strict';
// Input, heads-up display, minimap and menus. Writes input, aimPx and zoom; reads everything else.

const set = (id, t) => { const e = $(id); if (e.textContent !== '' + t) e.textContent = t; };
const num = n => Math.round(n).toLocaleString('en-US');

/* ---------- weapon buttons ---------- */
$('arms').innerHTML = [...ARMS.map(a => `<button id="arm-${a.id}" tabindex="-1"><u></u><b></b><span>${a.name}</span><small>${a.label}</small></button>`), '<button id="arm-ir" tabindex="-1"><b>IR</b><span>Thermal</span><small>T</small></button>'].join('');
function setIR(on) { heat.value = on ? 1 : 0; $('arm-ir').classList.toggle('on', !!on); }
function useArm(a) { if (state !== 'play') return; if (!a.fire()) { snd.empty(); $('arm-' + a.id).animate?.([{ transform: 'translateX(-4px)' }, { transform: 'translateX(4px)' }, { transform: 'none' }], 140); } }
for (const a of ARMS) $('arm-' + a.id).addEventListener('pointerdown', e => { e.preventDefault(); useArm(a); });
$('arm-ir').addEventListener('pointerdown', e => { e.preventDefault(); if (state === 'play') setIR(!heat.value); });

/* ---------- drawn over the scene: crosshair, brackets, arrows, points ---------- */
const over = $('over'), cx = over.getContext('2d'), mp = $('map').getContext('2d');
let dpr = 1, pops = [];
function sizeUi(d) { dpr = d; over.width = W * d; over.height = HH * d; }
function popup(x, z, text, big) { pops.push({ x, z, text, big, t: 0 }); } // a short text rising from a spot on the field
function overlay(dt) {
  cx.setTransform(dpr, 0, 0, dpr, 0, 0); cx.clearRect(0, 0, W, HH); if (state !== 'play' && state !== 'pause') return;
  const lock = G.dead ? null : lockTarget(); cx.lineCap = 'round';
  units.forEach((u, n) => {
    const [x, y] = scr(u.x, 1, u.z), k = KIND[u.k];
    if (x < 14 || x > W - 14 || y < 14 || y > HH - 14) { // off screen: an arrow on the edge
      if (u.k === 'man' && n % 3) return;
      const a = Math.atan2(y - HH / 2, x - W / 2), q = Math.min((W / 2 - 14) / Math.abs(Math.cos(a) || 1e-6), (HH / 2 - 14) / Math.abs(Math.sin(a) || 1e-6)), s = k.man ? 6 : 11;
      cx.save(); cx.translate(W / 2 + Math.cos(a) * q, HH / 2 + Math.sin(a) * q); cx.rotate(a); cx.fillStyle = '#ff4a2a'; cx.beginPath(); cx.moveTo(s, 0); cx.lineTo(-s * .7, s * .75); cx.lineTo(-s * .7, -s * .75); cx.fill(); cx.restore(); return;
    }
    if (!k.man && u.hp < u.max || k.boss) { const w = k.boss ? 110 : 40, yy = y - (k.boss ? 62 : 36); cx.fillStyle = '#26261b'; cx.fillRect(x - w / 2 - 1, yy - 1, w + 2, 7); cx.fillStyle = '#ff4a2a'; cx.fillRect(x - w / 2, yy, w * clamp(u.hp / u.max, 0, 1), 5); }
    if (u === lock) { const s = k.man ? 17 : k.boss ? 52 : 29, c = s * .4; cx.strokeStyle = '#fff'; cx.lineWidth = 2.5; cx.beginPath(); for (const [i, j] of [[-1, -1], [1, -1], [1, 1], [-1, 1]]) { cx.moveTo(x + i * s, y + j * (s - c)); cx.lineTo(x + i * s, y + j * s); cx.lineTo(x + i * (s - c), y + j * s); } cx.stroke(); }
  });
  for (const m of missiles) if (m.side === 'foe') { const [x, y] = scr(m.p.x, m.p.y, m.p.z); cx.strokeStyle = m.decoy ? '#f6ecd2' : '#ff4a2a'; cx.lineWidth = 3; cx.beginPath(); cx.arc(x, y, 15, 0, 7); cx.stroke(); }
  cx.textAlign = 'center'; pops = pops.filter(p => (p.t += dt) < 1.1);
  for (const p of pops) { const [x, y] = scr(p.x, 2, p.z), yy = y - 20 - p.t * 30; cx.globalAlpha = Math.min(1, (1.1 - p.t) * 3); cx.font = `700 ${p.big ? 24 : 17}px "Saira Condensed",sans-serif`; cx.lineWidth = 4; cx.strokeStyle = '#26261b'; cx.strokeText(p.text, x, yy); cx.fillStyle = '#fff'; cx.fillText(p.text, x, yy); }
  cx.globalAlpha = 1;
  const { x, y } = aimPx, r = 15 + G.heat * 7; // the crosshair has a dark outline so it reads on straw
  for (const [c, w] of [['#26261b', 5], [G.jam ? '#ff4a2a' : '#fff', 2.4]]) { cx.strokeStyle = c; cx.lineWidth = w; cx.beginPath(); cx.arc(x, y, r, 0, 7); for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { cx.moveTo(x + i * (r - 5), y + j * (r - 5)); cx.lineTo(x + i * (r + 8), y + j * (r + 8)); } cx.moveTo(x, y); cx.lineTo(x + .1, y); cx.stroke(); }
}
function minimap() {
  const X = x => (x + 84) / 168 * 192, Z = z => (z + 128) / 236 * 280; mp.clearRect(0, 0, 192, 280);
  mp.strokeStyle = '#6b6750'; mp.lineWidth = 5; mp.beginPath(); for (let z = -128; z <= 66; z += 6) mp.lineTo(X(roadX(z)), Z(z)); mp.stroke();
  mp.fillStyle = '#6b6750'; for (const h of houses) mp.fillRect(X(h.x) - 3, Z(h.z) - 4, 7, 8);
  mp.fillStyle = '#f6ecd2'; mp.fillRect(X(-26), Z(67), X(26) - X(-26), 5); mp.fillStyle = '#ff4a2a';
  for (const u of units) { const k = KIND[u.k], s = k.man ? 5 : k.boss ? 18 : 11; mp.fillRect(X(u.x) - s / 2, Z(u.z) - s / 2, s, s); }
  if (!G.dead) { mp.save(); mp.translate(X(D.p.x), Z(D.p.z)); mp.rotate(-D.h); mp.fillStyle = '#fff'; mp.beginPath(); mp.moveTo(0, 15); mp.lineTo(10, -9); mp.lineTo(-10, -9); mp.fill(); mp.restore(); }
}

/* ---------- panels of the display ---------- */
function hud() {
  const bar = (id, v, low) => { $(id).style.transform = `scaleX(${clamp(v, 0, 1)})`; $(id).classList.toggle('low', v < low); };
  bar('hull', G.hull / G.hullMax, .35); bar('base', G.base / 100, .35); bar('heatB', G.heat, -1); $('heatB').style.background = G.jam ? 'var(--red)' : ''; set('heatT', G.jam ? 'Overheated' : 'Cannon');
  set('lives', G.home && G.hull < G.hullMax ? 'Repairing' : G.lives > 1 ? `${G.lives - 1} in reserve` : 'Last one'); set('bpct', Math.ceil(G.base) + '%'); set('score', num(G.score)); set('wave', `Wave ${G.wave}, ${enemiesLeft()} left`);
  const c = Math.floor(G.combo); $('combo').hidden = c < 2; set('combo', `x${c} streak`); $('warn').hidden = !samInbound();
  for (const a of ARMS) { const e = $('arm-' + a.id), b = e.querySelector('b'), n = a.count(); if (b.textContent !== '' + n) b.textContent = n; e.classList.toggle('empty', n < 1); e.firstElementChild.style.transform = `scaleY(${a.load()})`; }
}
let toastT = 0, toastHold = 0, tick = 0;
function toast(text, minor) { // a line in the upper middle; minor ones never cover an important one
  if (minor && time < toastHold) return; if (!minor) toastHold = time + 1.6;
  $('toast').classList.toggle('minor', !!minor); set('toast', text); $('toast').classList.add('show'); toastT = minor ? 1 : 2;
}
function stepUi(dt) {
  overlay(dt); if (state === 'play') { hud(); if (++tick % 5 === 0) minimap(); }
  if (state !== 'pause' && (toastT -= dt) < 0) $('toast').classList.remove('show');
}

/* ---------- menus ---------- */
function show() { for (const p of ['title', 'ups', 'pause', 'end']) $(p).hidden = state !== p; document.body.classList.toggle('play', state !== 'title' && state !== 'end'); if (state !== 'play') $('warn').hidden = true; endStick(); }
let offer = [];
function showRefits(bonus, list) {
  offer = list; set('upH', `Wave ${G.wave} stopped`); set('upP', `Bonus ${num(bonus)} points. Choose one refit before the next wave.`);
  $('picks').innerHTML = list.map((u, i) => `<button id="pick${i}"><b>${u.name}</b><span>${u.text}</span></button>`).join('');
}
$('picks').addEventListener('click', e => { const b = e.target.closest('button'); if (b) { snd.click(); takeRefit(offer[+b.id.slice(4)]); } });
function showEnd(why, record, best) {
  set('endH', why); set('endP', record ? 'That is your best score so far.' : `Your best is ${num(best)}.`);
  $('stats').innerHTML = [[num(G.score), 'points'], [G.wave, G.wave === 1 ? 'wave reached' : 'waves reached'], [G.kills.tank + G.kills.other, 'vehicles'], [G.kills.man, 'infantry']].map(([a, b]) => `<div><b>${a}</b>${b}</div>`).join('');
}
function sound() { snd.mute(snd.on); $('bSound').classList.toggle('off', !snd.on); }
$('bSound').classList.toggle('off', !snd.on);
$('bStart').onclick = $('bAgain').onclick = () => { snd.init(); start(); };
$('bResume').onclick = () => { snd.init(); pause(false); }; $('bPause').onclick = () => pause(true); $('bSound').onclick = sound;
$('bQuit').onclick = () => { pause(false); finish('Mission ended'); };
function help() {
  document.body.classList.toggle('touch', touch);
  $('help').innerHTML = (touch ? [['Left thumb', 'fly'], ['Tap the field', 'fire cannon'], ['Buttons', 'missile, bomb, flares'], ['Over your base', 'repair and rearm']]
    : [['WASD', 'fly'], ['Mouse', 'aim, hold to fire'], ...ARMS.map(a => [a.label, a.name.toLowerCase()]), ['T', 'thermal camera'], ['Let go', 'orbit in place'], ['Over base', 'repair and rearm']]).map(([a, b]) => `<dt>${a}</dt><dd>${b}</dd>`).join('');
}
{ const b = store.get('best', 0); if (b) set('bestT', `Best score ${num(b)}`); }

/* ---------- input ---------- */
const stage = $('stage'), keys = {}, stick = { id: null, ox: 0, oy: 0 }; let gunPtr = null;
function steer() { if (stick.id !== null) return; const k = (...c) => c.some(c => keys[c]) ? 1 : 0; input.x = k('KeyD', 'ArrowRight') - k('KeyA', 'ArrowLeft'); input.y = k('KeyS', 'ArrowDown') - k('KeyW', 'ArrowUp'); input.boost = !!k('ShiftLeft', 'ShiftRight'); }
function moveStick(e) { const r = 48, dx = e.clientX - stick.ox, dy = e.clientY - stick.oy, l = Math.max(r, Math.hypot(dx, dy)); input.x = dx / l; input.y = dy / l; $('stick').firstElementChild.style.transform = `translate(${input.x * r}px,${input.y * r}px)`; }
function endStick() { if (stick.id === null) return; stick.id = null; input.x = input.y = 0; $('stick').hidden = true; }
const aimAt = e => { aimPx.x = e.clientX; aimPx.y = e.clientY - (touch ? 44 : 0); }; // on touch the crosshair sits above the finger
stage.addEventListener('pointerdown', e => {
  const t = e.pointerType !== 'mouse'; if (t !== touch) { touch = t; help(); }
  if (state !== 'play') return; e.preventDefault(); try { stage.setPointerCapture(e.pointerId); } catch { }
  if (!touch) { aimAt(e); if (e.button === 2) useArm(ARMS[0]); else if (e.button === 0) input.fire = true; return; }
  if (stick.id === null && e.clientX < W * .46 && e.clientY > HH * .5) { Object.assign(stick, { id: e.pointerId, ox: e.clientX, oy: e.clientY }); const s = $('stick'); s.hidden = false; s.style.left = e.clientX + 'px'; s.style.top = e.clientY + 'px'; moveStick(e); }
  else { gunPtr = e.pointerId; aimAt(e); input.fire = true; }
});
addEventListener('pointermove', e => { if (e.pointerId === stick.id) moveStick(e); else if (!touch || e.pointerId === gunPtr) aimAt(e); });
const lift = e => { if (e.pointerId === stick.id) endStick(); else if (e.pointerId === gunPtr) { gunPtr = null; input.fire = false; } else if (!touch && (e.button === 0 || e.type === 'pointercancel')) input.fire = false; };
addEventListener('pointerup', lift); addEventListener('pointercancel', lift);
addEventListener('contextmenu', e => e.preventDefault());
addEventListener('wheel', e => { zoom = clamp(zoom * Math.exp(e.deltaY * .0008), .7, 1.35); }, { passive: true });
addEventListener('keydown', e => {
  if (e.metaKey || e.ctrlKey || e.altKey) return; const c = e.code;
  if (c === 'KeyP' || c === 'Escape') { if (!e.repeat) pause(state === 'play'); return; }
  if (c === 'KeyM') { if (!e.repeat) sound(); return; }
  if (state !== 'play') return;
  if (/^(Arrow|Space)/.test(c)) e.preventDefault(); keys[c] = true; steer(); if (e.repeat) return;
  if (c === 'KeyT') setIR(!heat.value); const a = ARMS.find(a => a.key === c); if (a) useArm(a);
});
addEventListener('keyup', e => { keys[e.code] = false; steer(); });
const away = () => { for (const k in keys) keys[k] = false; gunPtr = null; pause(true); };
addEventListener('blur', away); document.addEventListener('visibilitychange', () => { if (document.hidden) away(); });
help();
