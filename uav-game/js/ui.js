'use strict';
// What the player sees over the scene, and every way to control the game: touch, mouse, keyboard and gamepad, in both modes.
// Writes input; reads everything else. All names are private except the ones on the next line.
const { show, showRefits, showEnd, toast, popup, setIR, stepUi, sizeUi, steer } = (() => {

const RED = '#ff4a2a', CREAM = '#f6ecd2', INK = 'rgba(29,29,20,.8)';
const num = n => Math.round(n).toLocaleString('en-US');

// Writing to the page is slow, so the last value of every spot is remembered and only changes are written.
const memo = {};
const put = (key, v, write) => { if (memo[key] !== v) { memo[key] = v; write(v); } };
const text = (id, v) => put(id, v, v => { $(id).textContent = v; });
const html = (id, v) => put(id, v, v => { $(id).innerHTML = v; });
const flag = (id, cls, on) => put(id + '.' + cls, !!on, v => $(id).classList.toggle(cls, v));
const hide = (id, on) => put(id + '.hidden', !!on, v => { $(id).hidden = v; });
const fill = (id, v) => put(id + '.fill', Math.round(clamp(v, 0, 1) * 200), v => { $(id).style.transform = `scaleX(${v / 200})`; });

/* ---------- icons ---------- */
// 32 x 32, filled with the text colour; class l means a line. The first pattern that matches a weapon's name or a refit's kind wins.
const ROCKET = (x, y) => `<path d="M${x} ${y}q2.6 3.2 2.6 7v8h-5.2v-8q0-3.8 2.6-7zM${x - 2.6} ${y + 11}l-2.2 3v3.4l2.2-1.4zM${x + 2.6} ${y + 11}l2.2 3v3.4l-2.2-1.4zM${x - 1.6} ${y + 16.4}h3.2l-1.6 5z"/>`;
const ROUND = (x, y) => `<path d="M${x} ${y}q3 4 3 8.4h-6q0-4.4 3-8.4zM${x - 3} ${y + 9.8}h6v10.4h-6zM${x - 3.6} ${y + 21.4}h7.2v2.4h-7.2z"/>`;
const PLANE = '<path d="M16 1.6q2.3 2.6 2.3 7v2.2l12.7 1.4v3.4l-12.7.8-.7 8 5.2 2.8v2.4l-6.8-1.4-6.8 1.4v-2.4l5.2-2.8-.7-8-12.7-.8v-3.4l12.7-1.4v-2.2q0-4.4 2.3-7z"/>';
const ICONS = [
  [/rocket|salvo/, ROCKET(7, 8) + ROCKET(16, 3) + ROCKET(25, 8)],
  [/missile/, '<g transform="rotate(45 16 16)"><path d="M16-1q3.4 4 3.4 9.4v14.8h-6.8v-14.8q0-5.4 3.4-9.4zM12.6 9.4v5l-4 2.6v-2.6zM19.4 9.4v5l4 2.6v-2.6zM12.6 18l-5.4 5v4.6l5.4-3zM19.4 18l5.4 5v4.6l-5.4-3zM14 24.6h4l-2 7.4z"/></g>'],
  [/bomb/, '<path d="M16 31q-6.6-5.4-6.6-11.6 0-5.4 4-8.4v-2.4h-4.6v-7.2h3v4.2h8.4v-4.2h3v7.2h-4.6v2.4q4 3 4 8.4 0 6.2-6.6 11.6z"/>'],
  [/flare/, '<path class="l" d="M14.6 5q-1 9-8 14M16 5v18M17.4 5q1 9 8 14"/><circle cx="5.6" cy="21.5" r="3.6"/><circle cx="16" cy="26.6" r="4"/><circle cx="26.4" cy="21.5" r="3.6"/><circle cx="16" cy="4.4" r="2.6"/>'],
  [/cannon|gun|round/, ROUND(7, 6) + ROUND(16, 2.4) + ROUND(25, 6)],
  [/boost/, '<path class="l" d="M7 17l9-9 9 9M7 26l9-9 9 9"/>'],
  [/brake/, '<path class="l" d="M7 6l9 9 9-9M7 15l9 9 9-9"/>'],
  [/roll/, '<path class="l" d="M25.5 20a10.5 10.5 0 1 1 .8-6.5M27 6v8h-8"/>'],
  [/view/, '<path class="l" d="M2.5 16q13.5-16 27 0-13.5 16-27 0z"/><circle cx="16" cy="16" r="4.4"/>'],
  [/engine|speed|motor|wing/, '<path d="M16 12.4q-5.5-3-4.5-10.9 6.5 1.5 7 7.5zM19.3 17.5q5.4 3.2 11.7-1.6-4.6-4.8-10-2.6zM13.3 18.7q-.2 6.2-7.4 8.9-2-6.3 2.7-10.1z"/><circle cx="16" cy="16" r="3.2"/>'],
  [/drone|hull|aircraft/, PLANE],
  [/base|engineer/, '<path d="M2.5 30v-10h6v3.2h4.5v-3.2h6v3.2h4.5v-3.2h6v10zM9.6 18v-16h2.4l12 4.6-12 4.6v6.8z"/>'],
  [/thermal|camera|sensor/, '<path class="l" d="M3.5 10v-6.5h6.5M22 3.5h6.5v6.5M28.5 22v6.5h-6.5M10 28.5h-6.5v-6.5"/><path d="M16.6 6.5q6.4 5.2 6.4 11.3a7 7 0 0 1-14 0q0-3.6 2.6-6.3.3 2.6 2.2 3.5-.6-4.7 2.8-8.5z"/>'],
  [/star/, '<path d="M16 2l4.1 8.9 9.7 1.1-7.2 6.6 1.9 9.6-8.5-4.8-8.5 4.8 1.9-9.6-7.2-6.6 9.7-1.1z"/>'],
  [/lock/, '<path d="M6 14h20v15h-20z"/><path class="l" d="M10 14v-4q0-6 6-6t6 6v4"/>'],
  [/done/, '<path class="l" d="M6 17l7 7 13-15" style="stroke-width:4"/>'],
  [/goal/, '<circle class="l" cx="16" cy="16" r="10"/><circle cx="16" cy="16" r="3.6"/>'],
];
const WRENCH = '<path d="M29 8.5a7.5 7.5 0 0 1-10 7.9l-10.6 11.6a3 3 0 0 1-4.4-4.4l11.6-10.6a7.5 7.5 0 0 1 9.3-9.7l-4.6 4.6.6 3.4 3.4.6 4.6-4.6q.1.6.1 1.2z"/>';
const icon = name => `<svg viewBox="0 0 32 32" aria-hidden="true">${(ICONS.find(([r]) => r.test(String(name).toLowerCase())) || [0, WRENCH])[1]}</svg>`;

/* ---------- buttons of the display ---------- */
// On touch they form a block under the right thumb; the letters are the places in the grid of index.html.
const SLOT = { mis: 'a', fl: 'f', rock: 'b', bomb: 'c' }, spare = ['d', 'e'];
const THUMB = [['tView', 'v', 'View', 'flight'], ['tRoll', 'r', 'Roll', 'flight'], ['tSlow', 'k', 'Brake', 'flight'], ['tFast', 'o', 'Boost', 'flight'], ['arm-gun', 'g', 'Cannon', '']];
$('arms').innerHTML = ARMS.map(a => `<button type="button" id="arm-${a.id}" tabindex="-1" aria-label="${a.name}" style="grid-area:${SLOT[a.id] || spare.shift()}">${icon(a.name)}<b id="arm-${a.id}-n"></b><span>${a.name}</span><kbd>${a.label}</kbd><u id="arm-${a.id}-u"></u></button>`).join('')
  + THUMB.map(([id, area, name, cls]) => `<button type="button" id="${id}" class="finger ${cls}" tabindex="-1" aria-label="${name}" style="grid-area:${area}">${icon(name)}<span id="${id}-t">${name}</span>${id === 'arm-gun' ? '<u id="arm-gun-u"></u>' : ''}</button>`).join('');
$('arms').classList.toggle('more', ARMS.length > 4); $('arm-ir').innerHTML = icon('Thermal'); $('bView').innerHTML = icon('View');
const arms = ARMS.map(a => ({ a, id: 'arm-' + a.id, had: 1 }));
const missileArm = ARMS.find(a => a.id === 'mis') || ARMS[0], flareArm = ARMS.find(a => a.id === 'fl' || /flare/i.test(a.name));

function setIR(on) { heat.value = on ? 1 : 0; flag('arm-ir', 'on', on); $('arm-ir').setAttribute('aria-pressed', !!on); }
const toggleIR = () => { if (state === 'play') { setIR(!heat.value); snd.click(); } };
const swapView = () => { if (state === 'play' && mode !== 'top') { setView(view === 'chase' ? 'cockpit' : 'chase'); snd.click(); } };
function useArm(a) {
  if (!a || state !== 'play') return;
  if (a.fire()) { if (a === missileArm) learn('mis'); if (a === flareArm) learn('fl'); return; }
  snd.empty(); const el = $('arm-' + a.id); el.classList.remove('no'); void el.offsetWidth; el.classList.add('no'); // shake it: nothing to fire
}
// Buttons used in the middle of a fight act on touch-down: a phone sends no click while other fingers are on the glass.
// A keyboard or a screen reader sends only the click.
function onPress(el, f) {
  let done = false;
  el.addEventListener('pointerdown', e => { e.preventDefault(); if (e.button > 0) return; done = true; f(); });
  el.addEventListener('click', e => { if (e.detail === 0 || !done) f(); done = false; });
}
for (const w of arms) onPress($(w.id), () => useArm(w.a));
onPress($('arm-ir'), toggleIR); onPress($('bView'), swapView); onPress($('tView'), swapView); onPress($('tRoll'), () => dodge());

/* ---------- geometry of the screen ---------- */
const over = $('over'), cx = over.getContext('2d'), mp = $('map').getContext('2d'), lv = V();
let dpr = 1, plates = [], focal = 1, ringX = 300, ringY = 200; // plates: where the display covers the field. ring: marks for things out of sight stand on it
const at = { x: 0, y: 0, k: 1, front: true };                  // what look() found: pixels, pixels per unit over there, in front of the camera
function look(x, y, z) {
  lv.set(x, y, z).applyMatrix4(cam.matrixWorldInverse); at.front = lv.z < -1; at.k = focal / Math.max(1, Math.abs(lv.z));
  at.x = W / 2 + lv.x * at.k; at.y = HH / 2 - lv.y * at.k; return at;
}
const inside = (x, y, m = 0) => x > -m && x < W + m && y > -m && y < HH + m;
function sizeUi(d) {
  dpr = d; over.width = W * d; over.height = HH * d; memo.blank = false; const upright = W < 600;
  ringX = upright ? W / 2 - 26 : Math.min(W * .31, 430); ringY = HH * (upright ? .19 : HH < 480 ? .3 : .31); restStick(); measure();
}
function measure() { plates = ['status', 'tally', 'right', 'arms', 'boss'].map(id => $(id).getBoundingClientRect()).filter(r => r.width > 0); }
document.fonts?.ready.then(measure);
// Which way something lies on the screen, as an angle: straight ahead is up in flight; seen from above it is simply where it is.
const bear = (x, z) => mode === 'top' ? Math.atan2(z - D.p.z, x - D.p.x) : -H - wrap(Math.atan2(x - D.p.x, z - D.p.z) - D.h);
function clearOf(x, y, m) { // the nearest spot that no plate covers
  for (const r of plates) if (x > r.left - m && x < r.right + m && y > r.top - m && y < r.bottom + m) {
    let least = 1e9, nx = x, ny = y; for (const [a, b] of [[r.left - m, y], [r.right + m, y], [x, r.top - m], [x, r.bottom + m]]) { const d = Math.abs(a - x) + Math.abs(b - y); if (d < least && inside(a, b, -14)) { least = d; nx = a; ny = b; } } x = nx; y = ny;
  }
  return [x, y];
}
function rim(a, m = 18) { // where the mark for something out of sight goes: on the ring in flight, at the edge of the screen seen from above
  const c = Math.cos(a), s = Math.sin(a); if (mode !== 'top') return clearOf(W / 2 + c * ringX, HH / 2 + s * ringY, m);
  const p = look(D.p.x, D.p.y, D.p.z), q = Math.min((c > 0 ? W - 24 - p.x : p.x - 24) / Math.max(1e-6, Math.abs(c)), (s > 0 ? HH - 24 - p.y : p.y - 24) / Math.max(1e-6, Math.abs(s))); return clearOf(p.x + c * q, p.y + s * q, m);
}

/* ---------- drawn over the scene ---------- */
// Everything gets a dark edge first, so it reads on bright straw and snow as well as on black smoke.
const inked = (w, c) => { cx.lineWidth = w + 3.2; cx.strokeStyle = INK; cx.stroke(); cx.lineWidth = w; cx.strokeStyle = c; cx.stroke(); };
const inkedFill = c => { cx.lineWidth = 3.4; cx.strokeStyle = INK; cx.stroke(); cx.fillStyle = c; cx.fill(); };
function arrow(x, y, a, s) { // a triangle with its middle at x, y pointing along a
  const c = Math.cos(a), n = Math.sin(a); cx.beginPath();
  cx.moveTo(x + c * s, y + n * s); cx.lineTo(x - c * s * .7 - n * s * .8, y - n * s * .7 + c * s * .8); cx.lineTo(x - c * s * .7 + n * s * .8, y - n * s * .7 - c * s * .8); cx.closePath();
}
function diamond(x, y, s) { cx.beginPath(); cx.moveTo(x, y - s); cx.lineTo(x + s, y); cx.lineTo(x, y + s); cx.lineTo(x - s, y); cx.closePath(); }
function crescent(x, y, r, a, half, thick) { // a piece of a ring that tapers to its ends
  cx.beginPath();
  for (let i = -6; i <= 6; i++) { const b = a + i / 6 * half, q = r + thick * (1 - i * i / 36); cx.lineTo(x + Math.cos(b) * q, y + Math.sin(b) * q); }
  for (let i = 6; i >= -6; i--) { const b = a + i / 6 * half; cx.lineTo(x + Math.cos(b) * r, y + Math.sin(b) * r); }
  cx.closePath();
}
function label(t, x, y, size, c = '#fff', weight = 700) {
  cx.font = `${weight} ${size}px "Saira Condensed",sans-serif`; cx.lineWidth = 3.6; cx.strokeStyle = INK; cx.strokeText(t, x, y); cx.fillStyle = c; cx.fillText(t, x, y);
}

const lock = { u: null, t: 9, rung: true }, boss = { hp: 0, max: 0, n: 0, name: '' }, was = { hit: seen.hit, kill: seen.kill, hurt: seen.hurt, hull: 100 };
const signs = [], far = [], hits = [], pops = [];
let squads = [], squadT = 0, hitT = 0, killT = 0, pullT = 0, inView = null, goalKinds = null;

// Which units the mission asks for. A goal may name its kinds, or a unit may carry goal: true or false; otherwise they are read from the text of left().
function readGoals() {
  goalKinds = new Set(); if (mission.endless) return;
  for (const g of mission.goals) for (const k of g.kinds || (String(g.left).match(/['"](\w+)['"]/g) || []).map(s => s.slice(1, -1))) if (KIND[k]) goalKinds.add(k);
}
const wanted = u => !!(u.goal ?? (!goalKinds?.size || goalKinds.has(u.k)));

function regroup() { // infantry close together shares one mark
  squads = [];
  for (const u of units) {
    if (!KIND[u.k].man) continue; const s = squads.find(s => s.k === u.k && Math.hypot(s.x - u.x, s.z - u.z) < 42);
    if (s) { s.list.push(u); s.x += (u.x - s.x) / s.list.length; s.z += (u.z - s.z) / s.list.length; } else squads.push({ k: u.k, x: u.x, z: u.z, list: [u] });
  }
}
function sign(type, n, x, y, d, goal) { // type 0 a vehicle, 1 riflemen, 2 a missile team. Marks that would overlap become one with a number
  const m = signs.find(m => m.type === type && m.goal === goal && Math.abs(m.x - x) < 16 && Math.abs(m.y - y) < 13);
  if (m) { m.n += n; if (d < m.d) { m.d = d; m.x = x; m.y = y; } } else signs.push({ type, n, x, y, d, goal });
}
function note(x, z, d, goal, n = 1) { // something out of sight, for the arrows
  const a = bear(x, z), o = far.find(o => o.goal === goal && Math.abs(wrap(o.a - a)) < .34); if (o) { o.n += n; if (d < o.d) { o.d = d; o.a = a; } } else far.push({ a, d, goal, n });
}
function brackets(x, y, m, name, d) { // close in on a new target
  const settled = calm ? 1 : Math.min(1, lock.t / .24), s = clamp(m * 1.25 + 7, 16, 84) * (1 + .9 * (1 - settled) ** 2), c = s * .42, armed = missileArm.count() > 0;
  cx.globalAlpha = .35 + .65 * settled; cx.beginPath();
  for (const [i, j] of [[-1, -1], [1, -1], [1, 1], [-1, 1]]) { cx.moveTo(x + i * s, y + j * (s - c)); cx.lineTo(x + i * s, y + j * s); cx.lineTo(x + i * (s - c), y + j * s); }
  inked(2.4, armed ? '#fff' : '#b9b08f'); cx.textAlign = 'center';
  if (mode !== 'top') label(`${name} ${Math.round(d / 10) * 10} m`, x, y + s + 18, 15, armed ? '#fff' : '#d8d0b0'); else if (lock.t < 1.6) { cx.globalAlpha = Math.min(1, (1.6 - lock.t) * 4) * settled; label(name, x, y + s + 18, 15); }
  cx.globalAlpha = 1;
}
function drawUnits(dt) {
  const top = mode === 'top', u0 = G.dead ? null : lockTarget() || null; signs.length = far.length = 0; boss.hp = boss.max = boss.n = 0; inView = null;
  if ((squadT -= dt) < 0) { squadT = .25; regroup(); }
  if (u0 !== lock.u) { lock.u = u0; lock.t = 0; lock.rung = false; } else lock.t += dt;
  if (!top && !G.dead && seeker.u && seeker.t < 1 && G.mis >= 1) { // the missile's seeker closing in
    const u = seeker.u, p = look(u.x, u.y + 1.8, u.z), s = u.r * p.k + 8 + 26 * (1 - seeker.t);
    if (p.front) { cx.beginPath(); for (const [i, j] of [[-1, -1], [1, -1], [1, 1], [-1, 1]]) { cx.moveTo(p.x + i * s, p.y + j * (s - 8)); cx.lineTo(p.x + i * s, p.y + j * s); cx.lineTo(p.x + i * (s - 8), p.y + j * s); } cx.globalAlpha = .35 + .5 * seeker.t; inked(2, '#fff'); cx.globalAlpha = 1; }
  }
  if (u0 && !lock.rung && lock.t > .16) { lock.rung = true; if (!KIND[u0.k].man && missileArm.count() > 0) snd.lock(); } // not while sweeping past
  for (const u of units) {
    const k = KIND[u.k]; if (k.boss) { boss.hp += Math.max(0, u.hp); boss.max += u.max; boss.n++; boss.name = k.name; }
    if (k.man && u !== lock.u) continue;
    const d = Math.hypot(u.x - D.p.x, u.y - D.p.y, u.z - D.p.z), goal = wanted(u), p = look(u.x, u.y + (k.man ? 1.2 : 1.8), u.z), x = p.x, y = p.y, m = u.r * p.k;
    if (!p.front || !inside(x, y, m)) { if (!k.man) note(u.x, u.z, d, goal); continue; }
    if (!inView && d < 520) inView = u;
    if (u === lock.u) brackets(x, y, m, k.name, d); else if (d < 1250) sign(0, 1, x, y - Math.max(8, m * 1.15) - 3, d, goal);
    if (!k.man && !k.boss && u.hp < u.max && d < 700) { // how much is left of a damaged vehicle
      const w = clamp(m * 1.7, 30, 66), yy = y - Math.max(8, m * 1.15) - 25; cx.fillStyle = INK; cx.fillRect(x - w / 2 - 2, yy - 2, w + 4, 8); cx.fillStyle = RED; cx.fillRect(x - w / 2, yy, w * clamp(u.hp / u.max, 0, 1), 4);
    }
  }
  for (const s of squads) {
    let n = 0, x = 0, y = 0, z = 0, goal = false; for (const u of s.list) if (u.on) { n++; x += u.x; y += u.y; z += u.z; goal ||= wanted(u); } if (!n) continue; x /= n; y /= n; z /= n;
    const d = Math.hypot(x - D.p.x, y - D.p.y, z - D.p.z), p = look(x, y + 2.6, z), team = s.k !== 'man';
    if (!p.front || !inside(p.x, p.y, 8)) { if (goal || team && d < 500) note(x, z, d, goal, n); continue; }
    if (!inView && d < 520) inView = s.list.find(u => u.on);
    if (d < (goal ? 1100 : 720)) sign(team ? 2 : 1, n, p.x, p.y - (top ? 7 : 2) * p.k - 5, d, goal);
  }
  cx.textAlign = 'left';
  for (const m of signs) {
    const s = clamp(2700 / m.d, 5, 7.5), c = m.goal ? RED : CREAM; cx.globalAlpha = clamp(1.35 - m.d / (m.type === 1 ? 760 : 1150), .35, 1) * (m.goal ? 1 : .8);
    if (m.type === 2) { diamond(m.x, m.y - s, s); inkedFill(c); } else { cx.beginPath(); cx.moveTo(m.x, m.y); cx.lineTo(m.x - s, m.y - s * 1.3); cx.lineTo(m.x + s, m.y - s * 1.3); cx.closePath(); if (m.type) inked(1.8, c); else inkedFill(c); }
    if (m.n > 1) label(m.n, m.x + s + 4, m.y - 1, 13, c);
  }
  cx.globalAlpha = 1;
  if (!top && gunMark && gunMark.on && !G.dead) { // where the cannon has to point: a little ahead of a moving target
    const u = gunMark, t = Math.hypot(u.x - D.p.x, u.y - D.p.y, u.z - D.p.z) / GUNV, p = look(u.x + Math.sin(u.yaw) * u.v * t, u.y + 1.8, u.z + Math.cos(u.yaw) * u.v * t);
    if (p.front) { cx.beginPath(); cx.arc(p.x, p.y, 6.5, 0, 7); inked(2, '#ffd9a0'); }
  }
}
function drawFar() { // arrows to goals out of sight, and to anything else that is close
  far.sort((a, b) => b.goal - a.goal || a.d - b.d); let n = 0;
  for (const m of far) {
    if (!m.goal && m.d > 420 || ++n > (W < 600 ? 4 : 6)) continue; const [x, y] = rim(m.a), s = clamp(4600 / m.d, 8, 13);
    cx.globalAlpha = m.goal ? 1 : .8; arrow(x, y, m.a, s); inkedFill(m.goal ? RED : CREAM);
    if (n === 1 && m.goal) { cx.textAlign = 'center'; label(Math.round(m.d / 10) * 10, x - Math.cos(m.a) * 24, y - Math.sin(m.a) * 20 + 5, 14); }
  }
  cx.globalAlpha = 1; if (G.home || G.dead || !(G.hull < G.hullMax * .5 || ARMS.every(a => a === flareArm || a.count() < 1))) return;
  const p = look(BASE.x, groundY(BASE.x, BASE.z) + 4, BASE.z), d = dist(D.p, BASE); cx.textAlign = 'center'; // the way to the airfield
  if (p.front && inside(p.x, p.y, -30)) return label('Airfield', p.x, p.y, 17, CREAM);
  const a = bear(BASE.x, BASE.z), [x, y] = rim(a, 30); arrow(x, y, a, 13); inkedFill(CREAM); label(`Airfield ${Math.round(d / 10) * 10}`, clamp(x, 46, W - 46), y + (Math.sin(a) > .4 ? -20 : 32), 16, CREAM);
}

// What is coming at the aircraft: guided missiles on their way, and where the last hits came from.
const inbound = { m: null, d: 0 };
function drawThreats(dt) {
  let x = W / 2, y = HH / 2, ring = Math.min(ringX, ringY) * .8; if (mode === 'top') { const p = look(D.p.x, D.p.y, D.p.z); x = p.x; y = p.y; ring = Math.min(W * .3, plane.span * .62 * p.k + 8); }
  if (seen.hurt !== was.hurt) {
    was.hurt = seen.hurt; const a = bear(seen.from.x, seen.from.z), power = clamp((was.hull - G.hull) / 22, .25, 1);
    const h = hits.find(h => Math.abs(wrap(h.a - a)) < .6); if (h) { h.a = a; h.t = 0; h.power = Math.max(power, h.power * .8); } else { hits.push({ a, t: 0, power }); if (hits.length > 4) hits.shift(); }
  }
  was.hull = G.hull; inbound.m = null; inbound.d = 1e9;
  for (let i = hits.length; i--;) {
    const h = hits[i]; if ((h.t += dt) > 1.1 || G.dead) { hits.splice(i, 1); continue; }
    cx.globalAlpha = Math.min(1, (1.1 - h.t) * 2.2); crescent(x, y, ring, h.a, .42 + h.power * .3, 8 + h.power * 13); inkedFill(RED);
  }
  cx.globalAlpha = 1; const top = mode === 'top';
  for (const m of missiles) {
    if (m.side !== 'foe') continue; const p = look(m.p.x, m.p.y, m.p.z), px = p.x, py = p.y, seenNow = p.front && inside(px, py, -6);
    if (m.decoy) { if (seenNow) { cx.beginPath(); cx.arc(px, py, 11, 0, 7); inked(1.6, CREAM); } continue; } // fooled: no longer a worry
    const d = m.p.distanceTo(D.p); if (d < inbound.d) { inbound.d = d; inbound.m = m; } if (G.dead) continue;
    const a = bear(m.p.x, m.p.z), near = clamp(1 - (d - 50) / (top ? 210 : 350), 0, 1); m.beat = (m.beat || 0) + dt * (5 + 17 * near); const beat = calm ? 0 : Math.abs(Math.sin(m.beat)); // near: 0 far away .. 1 at the moment to turn
    crescent(x, y, ring + 6, a, .16 + near * (top ? .54 : .3), top ? 5 + near * 8 : 3 + near * 4); inkedFill(RED); const q = ring + 34 + (1 - near) * 22; const [mx, my] = clearOf(x + Math.cos(a) * q, y + Math.sin(a) * q, 18); arrow(mx, my, a, 11 + near * 6 + beat * 3); inkedFill(RED); // the shield grows and the arrow closes in as it comes
    if (seenNow) { diamond(px, py, 12 + near * 5 + beat * 4); inked(3 + near, RED); } else if (top) { const [ex, ey] = rim(a, 26); arrow(ex, ey, a, 16 + beat * 3); inkedFill(RED); cx.textAlign = 'center'; label(`${Math.round(d / 10) * 10} m`, clamp(ex - Math.cos(a) * 34, 26, W - 26), ey - Math.sin(a) * 30 + 5, 16); }
  }
}
function drawPops(dt) {
  cx.textAlign = 'center';
  for (let i = pops.length; i--;) {
    const p = pops[i]; if ((p.t += dt) > 1.1) { pops.splice(i, 1); continue; }
    const q = look(p.x, p.y, p.z); if (!q.front) continue; cx.globalAlpha = Math.min(1, (1.1 - p.t) * 3); label(p.text, clamp(q.x, 40, W - 40), q.y - 20 - p.t * 30, p.big ? 24 : 17);
  }
  cx.globalAlpha = 1;
}
function popup(x, y, z, t, big) { // a short text rising from a spot on the field; points scored close together add up to one number
  const pts = /^\+[\d,]+$/.test(t) ? +t.replace(/\D/g, '') : 0, p = pts && pops.find(p => p.pts && p.t < .45 && Math.abs(p.x - x) + Math.abs(p.z - z) < 26);
  if (p) { p.pts += pts; p.text = '+' + num(p.pts); p.big ||= big; p.t = Math.min(p.t, .1); return; }
  if (pops.length > 11) pops.shift(); pops.push({ x, y, z, text: t, pts, big, t: 0 });
}
function heatRing(x, y, r) { // the heat of the cannon: a ring that closes; it turns red before the gun stops
  const h = clamp(G.heat || 0, 0, 1); if (h < .04) return;
  cx.lineCap = 'butt'; cx.beginPath(); cx.arc(x, y, r, 0, 7); cx.lineWidth = 7; cx.strokeStyle = 'rgba(29,29,20,.5)'; cx.stroke();
  cx.beginPath(); cx.arc(x, y, r, -H, -H + h * Math.PI * 2); cx.lineWidth = 4.2; cx.strokeStyle = G.jam || h > .72 ? RED : CREAM; cx.stroke(); cx.lineCap = 'round';
  if (G.jam) { cx.textAlign = 'center'; label('Cooling', x, y - r - 9, 16); }
}
function hitMarks(dt, x, y, ticks) { // a hit: four ticks. A kill: longer, red, and they spread
  if (seen.hit !== was.hit) { was.hit = seen.hit; hitT = .14; } if (seen.kill !== was.kill) { was.kill = seen.kill; killT = .38; } hitT -= dt; killT -= dt; const kill = killT > 0; if (!kill && (hitT <= 0 || !ticks)) return;
  const a = 21 + (kill && !calm ? (.38 - killT) * 16 : 0), b = a + (kill ? 14 : 8); cx.beginPath();
  for (const [i, j] of [[.707, .707], [-.707, .707], [.707, -.707], [-.707, -.707]]) { cx.moveTo(x + i * a, y + j * a); cx.lineTo(x + i * b, y + j * b); }
  cx.globalAlpha = Math.min(1, (kill ? killT : hitT) * 9); inked(kill ? 4.4 : 3, kill ? RED : '#fff'); cx.globalAlpha = 1;
}
function drawAim(dt) {
  if (G.dead) return;
  if (mode === 'top') { drawSight(cx); heatRing(sight.sx, sight.sy, 36); return hitMarks(dt, sight.sx, sight.sy); } // aim.js draws the sight of this mode
  const p = look(D.p.x + D.f.x * 500, D.p.y + D.f.y * 500, D.p.z + D.f.z * 500), x = p.x, y = p.y, low = HH < 480, inPit = view === 'cockpit', r = touch ? 17 : 15, on = !!gunMark;
  if (inPit) plane.drone ? drawFeed() : drawGlass();
  if (G.bomb > 0) { // where a bomb would land: red when something is within its reach
    const b = look(bombPoint.x, bombPoint.y, bombPoint.z), bx = b.x, by = b.y;
    if (b.front && inside(bx, by, -10)) { const any = units.some(u => dist(u, bombPoint) < G.bombR * .8); cx.beginPath(); cx.moveTo(bx - 15, by); cx.lineTo(bx, by - 8); cx.lineTo(bx + 15, by); cx.lineTo(bx, by + 8); cx.closePath(); inked(2.2, any ? RED : CREAM); }
  }
  if (!touch && mouse.on && mouse.ease > 0) { // the pointer steers; a faint line shows how hard it pulls
    const dx = mouse.x - x, dy = mouse.y - y, l = Math.hypot(dx, dy); if (l > 44) { cx.globalAlpha = .4 * mouse.ease; cx.beginPath(); cx.moveTo(x + dx / l * 32, y + dy / l * 32); cx.lineTo(mouse.x - dx / l * 10, mouse.y - dy / l * 10); cx.lineWidth = 3.6; cx.strokeStyle = 'rgba(29,29,20,.45)'; cx.stroke(); cx.lineWidth = 1.6; cx.strokeStyle = CREAM; cx.stroke(); }
    cx.globalAlpha = .4 + .6 * mouse.ease; cx.beginPath(); cx.arc(mouse.x, mouse.y, 5, 0, 7); inkedFill(CREAM); cx.globalAlpha = 1;
  }
  cx.beginPath(); cx.arc(x, y, r, 0, 7); for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { cx.moveTo(x + i * (r - 4), y + j * (r - 4)); cx.lineTo(x + i * (r + 7), y + j * (r + 7)); } // the crosshair
  inked(2.2, G.jam ? RED : '#fff'); cx.beginPath(); cx.arc(x, y, on ? 3.4 : 1.8, 0, 7); inkedFill(on || G.jam ? RED : '#fff'); heatRing(x, y, r + 12); hitMarks(dt, x, y, true);
  if (W >= 600) { // speed and height beside the crosshair, where the eyes are. On an upright phone they stand in the corner
    const o = low ? 86 : 122, s = low ? 19 : 25, sx = W / 2, sy = HH / 2 + 8; cx.textAlign = 'right'; label(num(D.sp * 9), sx - o, sy, s); label('km/h', sx - o, sy + s * .72, s * .56, CREAM, 600); cx.textAlign = 'left'; label(num(D.alt), sx + o, sy, s, D.alt < 25 ? '#ffb09c' : '#fff'); label('m', sx + o, sy + s * .72, s * .56, CREAM, 600);
  }
  if (pullT > 0) { cx.textAlign = 'center'; const yy = clamp(y + 66, HH * .3, HH * .64), k = calm ? 0 : Math.abs(Math.sin(time * 8)) * 4; for (const i of [0, 1]) { cx.beginPath(); cx.moveTo(x - 17, yy - 22 - i * 9 - k); cx.lineTo(x, yy - 34 - i * 9 - k); cx.lineTo(x + 17, yy - 22 - i * 9 - k); inked(4, RED); } label('Pull up', x, yy + 8, 27); }
}
const compass = () => String((Math.round((Math.PI - D.h) * 180 / Math.PI) % 360 + 360) % 360).padStart(3, '0');
function drawGlass() { // the head-up glass of the two jets: horizon, pitch lines and heading
  const pt = (a, p) => { const c = Math.cos(p) * 500; return look(D.p.x + Math.sin(a) * c, D.p.y + Math.sin(p) * 500, D.p.z + Math.cos(a) * c); }; cx.globalAlpha = .75;
  for (let i = -5; i <= 5; i++) {
    const p = i * Math.PI / 18; if (Math.abs(p - D.pitch) > .27) continue; cx.beginPath();
    for (const s of [-1, 1]) { let q = pt(D.h + s * .055, p); cx.moveTo(q.x, q.y); q = pt(D.h + s * (i ? .1 : .19), p); cx.lineTo(q.x, q.y); }
    inked(i ? 1.3 : 2, CREAM); if (i) { const q = pt(D.h - .118, p); cx.textAlign = 'left'; label(Math.abs(i * 10), q.x, q.y + 4, 12, CREAM, 600); }
  }
  cx.textAlign = 'center'; label(compass(), W / 2, HH / 2 - Math.min(150, HH * .23), 18, CREAM); cx.globalAlpha = 1;
}
function drawFeed() { // the drones have no cockpit: this is the picture of the nose camera
  const upright = W < 600, x0 = upright ? 13 : W * .19, x1 = W - x0, y0 = HH * (upright ? .315 : .23), y1 = HH * (upright ? .655 : .77), c = Math.min(W, HH) * .07, t = Math.floor(G.t), s = HH < 480 ? 14 : 16; cx.beginPath();
  for (const [x, y, i, j] of [[x0, y0, 1, 1], [x1, y0, -1, 1], [x1, y1, -1, -1], [x0, y1, 1, -1]]) { cx.moveTo(x + i * c, y); cx.lineTo(x, y); cx.lineTo(x, y + j * c); }
  cx.globalAlpha = .85; inked(2, CREAM); cx.textAlign = 'left'; label(heat.value ? 'Thermal' : 'Nose camera', x0 + 2, y1 + s + 3, s, CREAM, 600);
  cx.textAlign = 'right'; label(`${t / 60 | 0}:${String(t % 60).padStart(2, '0')}`, x1 - 2, y1 + s + 3, s, CREAM, 600); cx.textAlign = 'center'; label(compass(), W / 2, y0 + 5, s, CREAM, 600); cx.globalAlpha = 1;
}
function overlay(dt) {
  if (state !== 'play') { put('blank', true, () => { cx.setTransform(1, 0, 0, 1, 0, 0); cx.clearRect(0, 0, over.width, over.height); }); return; }
  memo.blank = false; cx.setTransform(dpr, 0, 0, dpr, 0, 0); cx.clearRect(0, 0, W, HH); cx.lineCap = cx.lineJoin = 'round'; focal = HH / 2 * cam.projectionMatrix.elements[5];
  drawUnits(dt); drawFar(); drawThreats(dt); drawPops(dt); drawAim(dt);
}
function checkGround(dt) { // will the aircraft fly into the ground within a moment?
  let near = false; if (mode !== 'top' && ready()) for (let s = .3; s < 1.6 && !near; s += .3) near = D.p.y + D.v.y * s - groundY(D.p.x + D.v.x * s, D.p.z + D.v.z * s) < 4;
  pullT = near ? .4 : pullT - dt; if (G.dead) pullT = 0; if (pullT > 0) snd.pull();
  if (mode !== 'top' && ready() && Math.max(Math.abs(D.p.x), Math.abs(D.p.z)) > HALF * .99) toast('Turning back to the field', true);
}

/* ---------- minimap: the aircraft in the middle, straight ahead is up in flight, north is up seen from above ---------- */
const REACH = 560, MS = 120 / REACH, EDGE = HALF + 40; let chart = null; // roads, houses, trenches and the airfield never move, so they are drawn once per mission
function drawChart() {
  chart = document.createElement('canvas'); chart.width = chart.height = Math.ceil(EDGE * 2 * MS); const c = chart.getContext('2d'); c.scale(MS, MS); c.translate(EDGE, EDGE);
  c.strokeStyle = '#7b5b41'; c.lineWidth = 12; c.strokeRect(-HALF, -HALF, HALF * 2, HALF * 2); c.strokeStyle = c.fillStyle = '#77714f'; c.lineWidth = 20; c.beginPath(); for (let z = -HALF; z <= 440; z += 20) c.lineTo(roadX(z), z); c.stroke();
  for (const h of houses) c.fillRect(h.x - 9, h.z - 9, 18, 18);
  c.strokeStyle = CREAM; c.lineWidth = 15; c.beginPath(); c.moveTo(-330, FRONT); c.lineTo(330, FRONT); c.stroke(); c.fillStyle = CREAM; c.fillRect(BASE.x - 13, BASE.z - 120, 26, 250); c.lineWidth = 6; c.globalAlpha = .5; c.beginPath(); c.arc(BASE.x, BASE.z, BASE.r, 0, 7); c.stroke();
}
function minimap() {
  if (!chart) drawChart(); const top = mode === 'top', turn = top ? 0 : D.h - Math.PI, m = mp; m.setTransform(1, 0, 0, 1, 0, 0); m.clearRect(0, 0, 240, 240); m.save(); m.beginPath(); m.arc(120, 120, 119, 0, 7); m.clip(); m.translate(120, 120);
  if (!top) { const w = Math.atan(Math.tan(cam.fov * Math.PI / 360) * cam.aspect); m.fillStyle = 'rgba(246,236,210,.13)'; m.beginPath(); m.moveTo(0, 0); m.arc(0, 0, 119, -H - w, -H + w); m.fill(); } // what is in view
  m.rotate(turn); m.drawImage(chart, (-EDGE - D.p.x) * MS, (-EDGE - D.p.z) * MS);
  for (const big of [false, true]) for (const u of units) { // men first, so vehicles are never hidden under them
    const k = KIND[u.k]; if (!!k.man === big) continue; const goal = wanted(u); let x = (u.x - D.p.x) * MS, z = (u.z - D.p.z) * MS, s = k.boss ? 19 : k.man ? 5 : 11; const l = Math.hypot(x, z); if (l > 111) { if (!goal) continue; x *= 111 / l; z *= 111 / l; s = Math.min(s, 8); }
    if (big) { m.fillStyle = '#26261b'; m.fillRect(x - s / 2 - 2, z - s / 2 - 2, s + 4, s + 4); } m.fillStyle = goal ? RED : '#e3a78f'; m.fillRect(x - s / 2, z - s / 2, s, s);
  }
  for (const q of missiles) if (q.side === 'foe' && !q.decoy) { m.beginPath(); m.arc((q.p.x - D.p.x) * MS, (q.p.z - D.p.z) * MS, 6, 0, 7); m.fillStyle = '#fff'; m.fill(); }
  m.restore(); m.font = '700 23px "Saira Condensed",sans-serif'; m.textAlign = 'center'; m.fillStyle = CREAM; m.fillText('N', 120 + Math.sin(turn) * 104, 128 - Math.cos(turn) * 104);
  if (G.dead) return; m.save(); m.translate(120, 120); if (top) m.rotate(Math.PI - D.h); m.beginPath(); m.moveTo(0, -17); m.lineTo(12, 12); m.lineTo(0, 6); m.lineTo(-12, 12); m.closePath(); m.lineWidth = 6; m.strokeStyle = '#26261b'; m.stroke(); m.fillStyle = '#fff'; m.fill(); m.restore();
}

/* ---------- the plates of the display ---------- */
let score = 0, comboMax = 4, toastT = 0, toastHold = 0, mapT = 0, plateT = 0;
const goalText = g => { const n = g.left(); return n ? `<p><span>${g.text}</span><b>${typeof n === 'number' ? num(n) : n}</b></p>` : W < 600 ? '' : `<p class="done">${icon('done')}<span>${g.text}</span></p>`; };
function hud(dt) {
  const hull = G.hull / G.hullMax, lowHull = hull < .35, lowBase = G.base < 35, top = mode === 'top';
  fill('hull', hull); fill('hullG', hull); flag('hullBar', 'low', lowHull); fill('base', G.base / 100); fill('baseG', G.base / 100); flag('baseBar', 'low', lowBase);
  flag('edge', 'on', !G.dead && (lowHull || lowBase)); flag('edge', 'hurt', !G.dead && time - seen.hurt < .4); flag('feed', 'on', !top && view === 'cockpit' && plane.drone && !G.dead);
  text('bpct', Math.ceil(G.base) + '%'); if (W < 600 && !top) { text('speed', num(Math.round(D.sp * .9) * 10) + ' km/h'); text('alt', num(D.alt) + ' m'); }
  put('lives', G.lives, n => { $('lives').innerHTML = n > 1 ? `<svg viewBox="0 0 32 32">${PLANE}</svg>`.repeat(Math.min(3, n - 1)) : 'Last'; $('lives').setAttribute('aria-label', `${Math.max(0, n - 1)} aircraft in reserve`); });
  hide('home', !(G.home && !G.dead && (G.hull < G.hullMax || ARMS.some(a => a.count() < a.max()))));
  score = Math.abs(G.score - score) < 2 || score > G.score ? G.score : lerp(score, G.score, ease(12, dt)); text('score', num(score));
  html('goals', mission.endless ? `<p><span>Wave ${G.wave}</span><b>${enemiesLeft()} left</b></p>` : mission.goals.map(goalText).join(''));
  const c = Math.floor(G.combo); hide('combo', c < 2); if (c > 1) { text('comboT', `x${c} streak`); comboMax = Math.max(G.comboT, comboMax * .999); fill('comboB', G.comboT / comboMax); }
  const sam = samInbound() && inbound.m, flares = flareArm && flareArm.count() > 0; hide('warn', !sam);
  if (sam) { // from where, how far, and what helps, until it is known
    const b = wrap(bear(inbound.m.p.x, inbound.m.p.z) + H), way = top ? '' : Math.abs(b) < .6 ? ' ahead' : Math.abs(b) > 2.3 ? ' behind' : b > 0 ? ' right' : ' left';
    text('warn', (top ? inbound.d < 85 : samTime() < .8) ? 'Turn hard' : `Missile${way}, ${Math.round(inbound.d / 20) * 20} m` + (!flares ? '. No flares' : learnt.fl ? '' : `. ${touch ? 'Tap ' + flareArm.name : flareArm.label + ' for flares'}`));
  }
  for (const w of arms) {
    const n = w.a.count(); text(w.id + '-n', '' + n); flag(w.id, 'empty', n < 1); fill(w.id + '-u', w.a.load());
    flag(w.id, 'call', w.a === flareArm && sam && n > 0 || w.a === missileArm && hinting === 'mis'); if (n > 0 && w.had < 1) snd.ready(); w.had = n;
  }
  if (touch) { flag('arm-gun', 'down', input.fire); flag('arm-gun', 'jam', G.jam); text('arm-gun-t', G.jam ? 'Cooling' : 'Cannon'); fill('arm-gun-u', G.heat); flag('tFast', 'down', input.thr > 0); flag('tSlow', 'down', input.thr < 0); flag('tRoll', 'down', input.roll); }
  hide('boss', !boss.n); if (boss.n) { text('bossN', boss.n > 1 ? `${boss.name} x${boss.n}` : boss.name); fill('bossB', boss.hp / boss.max); fill('bossG', boss.hp / boss.max); }
  if ((plateT -= dt) < 0) { plateT = .5; measure(); }
}
function toast(msg, minor) { // a line in the upper middle; minor ones never cover an important one
  if (minor && time < toastHold) return; if (!minor) toastHold = time + 1.6;
  flag('toast', 'minor', minor); text('toast', msg); flag('toast', 'show', true); toastT = minor ? 1 : 2;
}
function stepUi(dt) {
  stepPad(); steer(dt);
  if (state === 'play') { checkGround(dt); stepHints(dt); hud(dt); if ((mapT -= dt) < 0) { mapT = .08; minimap(); } } else if (state === 'menu' || state === 'title') frameCraft();
  overlay(dt); if (state !== 'pause' && (toastT -= dt) < 0) flag('toast', 'show', false);
}

/* ---------- first flight: a few hints that appear when they matter and leave once done. Each mode has its own ---------- */
let learnt = {}, hinting = null; const practice = { steer: 0, fire: 0 }, shownFor = {};
const recall = () => { learnt = store.get('hints.' + mode, {}); practice.steer = practice.fire = 0; };
function learn(id) { if (!learnt[id]) { learnt[id] = 1; store.set('hints.' + mode, learnt); } }
const HINTS = { // each: when it matters, what it says
  steer: [() => true, () => mode === 'top' ? touch ? 'Drag on the left to move' : 'Move with W A S D' : touch ? 'Drag on the left to steer' : mouse.on ? 'Move the mouse to steer' : 'Steer with the mouse or the arrow keys'],
  fire: [() => inView && learnt.steer, () => mode === 'top' ? touch ? 'Hold the cannon to fire, drag it to aim' : 'Point at an enemy and hold the button' : touch ? 'Point the nose at an enemy and hold the cannon' : 'Point the nose at an enemy and hold the button'],
  mark: [() => mode === 'top' && touch && inView && learnt.fire, () => 'Tap an enemy to mark it'],
  mis: [() => lock.u && !KIND[lock.u.k].man && lock.t > .4 && missileArm.count() > 0 && learnt.steer && learnt.fire, () => `${KIND[lock.u.k].name} locked. ${touch ? 'Tap ' + missileArm.name : missileArm.label + ' fires a missile'}`],
};
function stepHints(dt) {
  if (Math.hypot(input.x, input.y) > .25 && (practice.steer += dt) > .9) learn('steer'); if (input.fire && (practice.fire += dt) > .7) learn('fire'); if (sight.mark) learn('mark');
  let id = null; if (!G.dead && !samInbound() && pullT <= 0) for (const k in HINTS) if (!learnt[k] && HINTS[k][0]()) { id = k; break; }
  if (id && (shownFor[id] = (shownFor[id] || 0) + dt) > 12) learn(id); // ignored for long enough: do not nag
  if (id && id !== hinting) text('hint', HINTS[id][1]()); hinting = id; hide('hint', !id);
  flag('stick', 'ghost', id === 'steer' && stick.id === null); flag('stick', 'idle', stick.id === null);
}

/* ---------- menus ---------- */
const PANELS = ['title', 'menu', 'brief', 'ups', 'pause', 'end'];
let panel = 'title', chosen = null, openedAt = 0, offer = [], starting = false;
const main = () => ({ title: mode === 'top' ? 'bTop' : 'bStart', brief: 'bGo', pause: 'bResume', end: memo['bNext.hidden'] ? 'bAgain' : 'bNext' })[panel]; // what Enter does
const done = () => store.get('done', []), best = m => store.get(bestKey(m.id), 0);
const before = m => m.endless ? null : MISSIONS.slice(0, MISSIONS.indexOf(m)).filter(o => o.chapter === m.chapter && !o.endless).pop(); // the mission that has to be won first
const isOpen = m => { const b = before(m), d = done(); return !b || d.includes(b.id) || d.includes(m.id); };
const nextAfter = m => MISSIONS.slice(MISSIONS.indexOf(m) + 1).find(isOpen);
const stars = (m, pts) => m.stars ? `<span class="stars" role="img" aria-label="${m.stars.filter(s => pts >= s).length} of ${m.stars.length} stars">${m.stars.map(s => icon('star').replace('<svg', pts >= s ? '<svg' : '<svg class="no"')).join('')}</span>` : '';

function show() { // the one place that switches panels
  const from = panel; if (state !== 'menu') chosen = null; panel = chosen ? 'brief' : state; openedAt = performance.now(); for (const p of PANELS) hide(p, panel !== p);
  document.body.dataset.state = state; document.body.classList.toggle('top', mode === 'top'); letGo(); snd.scene(state); if (state !== 'title' && state !== 'menu' && cam.view?.enabled) cam.clearViewOffset();
  if (state === 'play') {
    document.activeElement?.blur?.(); measure(); mapT = 0; mouse.way = mouse.ease = 0;
    if (from !== 'pause') { recall(); readGoals(); chart = null; score = Math.min(score, G.score); hits.length = pops.length = 0; squadT = pullT = 0; lock.u = null; if (from !== 'play') snd.wave(); }
    return;
  }
  if (panel === 'menu') lists(); else if (panel === 'brief') briefing(); else if (panel === 'pause') { text('bQuit', mission.endless ? 'End mission' : 'Missions'); html('paGoals', goalList(mission, true)); }
  if (panel === 'title') return; const p = $(panel); p.scrollTop = 0; if (document.hasFocus()) p.focus({ preventScroll: true });
  // A tap meant for the battlefield must not pick something in a panel that has just opened under the finger.
  if (from === 'play' && panel !== 'pause') { p.style.pointerEvents = 'none'; setTimeout(() => { p.style.pointerEvents = ''; }, 450); }
}
function frameCraft() { // slides the picture, so the aircraft flies in the part of the menu that is open
  let x = W / 2, y = HH / 2, z = 1;
  if (panel === 'menu') { const h = $('hangar').getBoundingClientRect(), a = $('about').getBoundingClientRect(); x = h.left + h.width / 2; y = a.top * .5; if (W < HH * 1.2) z = 1.45; }
  else if (panel === 'title') { const a = $('title').firstElementChild.getBoundingClientRect(), b = $('choice').getBoundingClientRect(); y = (a.bottom + b.top) / 2; if (W > HH * 1.2) { x = W * .7; y = HH * .56; } }
  cam.setViewOffset(W, HH, W / 2 - x * z, HH / 2 - y * z, W * z, HH * z); // z: further away
}
const goalList = (m, left) => (m.endless && !left ? [{ text: 'Last as many waves as you can' }] : m.goals).map(g => { const n = left ? g.left() : 1; return `<li>${icon(n ? 'goal' : 'done')}<span>${g.text}${left && n ? ': ' + n : ''}</span></li>`; }).join('');
const RATE = { Speed: p => p.speed * p.boost, Agility: p => p.turn * p.climb, Armour: p => p.hull, Weapons: p => p.gun / 14 + p.mis / 7 + p.rock / 7 + p.bomb / 6 };
function lists() {
  const focus = { ...document.activeElement?.dataset }, won = done(), next = MISSIONS.find(m => isOpen(m) && !won.includes(m.id) && !m.endless), chapters = [...new Set(MISSIONS.map(m => m.chapter))];
  for (const b of $('modes').children) b.setAttribute('aria-pressed', b.dataset.mode === mode);
  html('missions', chapters.map(c => `<section><h3>${c}</h3><div>${MISSIONS.filter(m => m.chapter === c).map(m => {
    if (!isOpen(m)) return `<button type="button" class="mission" data-m="${m.id}" aria-disabled="true"><b>${m.name}</b>${icon('lock')}<span class="txt">Win ${before(m).name} to open it</span></button>`;
    const b = best(m); return `<button type="button" class="mission${m === next ? ' next' : ''}" data-m="${m.id}"><b>${m.name}</b><small>${b ? 'Best ' + num(b) : won.includes(m.id) ? 'Won' : ''}</small>${stars(m, won.includes(m.id) ? b : 0)}<span class="txt">${m.text}</span></button>`;
  }).join('')}</div></section>`).join(''));
  text('about', `${plane.type}. ${plane.text}`); const most = {}; for (const k in RATE) most[k] = Math.max(...PLANES.map(RATE[k]));
  html('planes', PLANES.map(p => `<button type="button" class="craft" role="radio" aria-checked="${p === plane}" data-p="${p.id}"><b>${p.name}</b><em>${p.type}</em><span class="stat">${Object.keys(RATE).map(k => `${k}<i><u style="width:${Math.round(RATE[k](p) / most[k] * 100)}%"></u></i>`).join('')}</span></button>`).join(''));
  const k = ['m', 'p'].find(k => focus[k]); if (k) document.querySelector(`[data-${k}="${focus[k]}"]`)?.focus({ preventScroll: true });
}
const choosePlane = id => { if (!id || id === plane.id) return; snd.init(); snd.click(); setPlane(id); store.set('plane', id); lists(); document.querySelector(`[data-p="${id}"]`)?.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: calm ? 'auto' : 'smooth' }); };
const chooseMode = m => { snd.init(); snd.click(); setMode(m); recall(); document.body.classList.toggle('top', mode === 'top'); help(); };
$('missions').addEventListener('click', e => { const b = e.target.closest('button'), m = b && MISSIONS.find(m => m.id === b.dataset.m); if (!m) return; snd.init(); if (!isOpen(m)) return snd.empty(); snd.click(); chosen = m; show(); });
$('planes').addEventListener('click', e => choosePlane(e.target.closest('button')?.dataset.p));
$('modes').addEventListener('click', e => { const b = e.target.closest('button'); if (b) { chooseMode(b.dataset.mode); lists(); } });
for (const [id, m] of [['bStart', 'flight'], ['bTop', 'top']]) $(id).onclick = () => { chooseMode(m); state = 'menu'; show(); };
function briefing() {
  const m = chosen, n = m.lives || 1; text('brName', m.name); text('brText', m.text); html('brGoals', goalList(m)); help();
  text('brInfo', `You have ${n === 1 ? 'one aircraft' : n + ' aircraft'}. The mission is lost when ${n === 1 ? 'it is' : 'they are'} shot down or the trench line falls.`);
}
const back = () => { chosen = null; show(); };
$('bBack').onclick = () => { snd.click(); back(); };
$('bGo').onclick = e => { // the field may take a moment to build, so say so first
  if (!chosen || starting) return; const id = chosen.id; starting = true; snd.init(); snd.click(); text('bGo', 'Loading'); if (e.detail === 0) mouse.on = mouse.known = false;
  setTimeout(() => { starting = false; text('bGo', 'Take off'); if (panel === 'brief') begin(id); }, 40);
};
function showRefits(bonus, list) {
  offer = list; text('upH', `Wave ${G.wave} stopped`); text('upP', `Bonus ${num(bonus)} points. The line is at ${Math.ceil(G.base)}%. Choose one refit.`);
  html('picks', list.map((u, i) => `<button type="button" id="pick${i}">${icon(u.kind)}<em>${u.kind}</em><b>${u.name}</b><span>${u.text}</span><kbd>${i + 1}</kbd></button>`).join(''));
}
const take = i => { if (offer[i] && state === 'ups') { snd.init(); snd.fit(); takeRefit(offer[i]); } };
$('picks').addEventListener('click', e => { const b = e.target.closest('button'); if (b) take(+b.id.slice(4)); });
function showEnd({ won, why, record, best }) {
  const acc = G.fired ? Math.round(clamp(G.hits / G.fired, 0, 1) * 100) + '%' : 'None', next = won ? nextAfter(mission) : null; text('endH', why);
  html('hero', `<b>${num(G.score)}</b><span>points</span>${won ? stars(mission, G.score) : ''}` + (record ? '<span class="best">New best score</span>' : `<span>Best score ${num(best)}</span>`));
  html('stats', [mission.endless ? [G.wave, 'Wave'] : [Math.ceil(G.base) + '%', 'Line held'], [num(G.kills.tank + G.kills.other), 'Vehicles'], [num(G.kills.man), 'Infantry'], [acc, 'Accuracy']].map(([a, b]) => `<div><b>${a}</b>${b}</div>`).join(''));
  hide('bNext', !next); $('bAgain').className = next ? 'alt' : 'go';
}
const resume = () => { snd.init(); snd.click(); pause(false); }, again = () => { snd.init(); snd.click(); begin(mission.id); };
$('bNext').onclick = () => { snd.init(); snd.click(); chosen = nextAfter(mission) || null; toMenu(); };
$('bAgain').onclick = $('bRestart').onclick = again; $('bResume').onclick = resume; $('bMenu').onclick = () => { snd.click(); toMenu(); };
$('bQuit').onclick = () => { snd.click(); if (!mission.endless) return toMenu(); pause(false); snd.quit(); finish(false, 'Mission ended'); }; // an endless mission ends with its score
onPress($('bPause'), () => pause(true));

function paintSound() { for (const b of ['bSound', 'bMute']) { flag(b, 'off', !snd.on); $(b).setAttribute('aria-pressed', snd.on); } $('vol').value = snd.on ? Math.round(snd.vol * 100) : 0; }
function sound() { snd.init(); snd.mute(snd.on); paintSound(); snd.click(); }
onPress($('bSound'), sound); $('bMute').onclick = sound;
$('vol').oninput = e => { const v = +e.target.value / 100; snd.init(); snd.volume(v); if (snd.on !== v > 0) snd.mute(snd.on); snd.click(); for (const b of ['bSound', 'bMute']) flag(b, 'off', !snd.on); };
let invert = !!store.get('invert', false); const paintInvert = () => $('bInvert').setAttribute('aria-checked', invert);
$('bInvert').onclick = () => { invert = !invert; store.set('invert', invert); paintInvert(); snd.click(); };

function help() { // the list of controls, for this mode and whatever the player is using
  document.body.classList.toggle('touch', touch); const top = mode === 'top', gun = ARMS[0]?.name.toLowerCase(), own = ARMS.map(a => [a.label, a.name.toLowerCase()]);
  const list = touch ? top ? [['Left thumb', 'move'], ['Cannon', 'hold to fire, drag to aim'], ['Tap an enemy', 'mark it as the target'], ['Airfield', 'repair and rearm']]
      : [['Left thumb', 'steer, up raises the nose'], ['Cannon', 'hold to fire'], ['Boost, brake', 'hold'], ['Roll', 'dodge to the side'], ['Airfield', 'repair and rearm']]
    : top ? [['W A S D', 'move'], ['Mouse', 'aim'], ['Left button', 'cannon'], ['Right button', gun], ...own, ['T', 'thermal camera'], ['P', 'pause'], ['Airfield', 'repair, rearm']]
      : [['Mouse', 'steer'], ['Left button', 'cannon'], ['Right button', gun], ['Arrows', 'steer'], ['X', 'cannon'], ['W, S', 'boost, brake'], ['Q, E', 'roll'], ...own, ['C', 'cockpit view'], ['T', 'thermal camera'], ['P', 'pause'], ['Airfield', 'repair, rearm']];
  const rows = list.map(([a, b]) => `<dt>${a}</dt><dd>${b}</dd>`).join(''); html('help', rows); html('help2', rows); $('help').style.setProperty('--kc', touch ? 2 : 3); $('help2').style.setProperty('--kc', touch ? 1 : 2);
}

/* ---------- input ---------- */
const stage = $('stage'), keys = new Set(), TRAVEL = 52, AIMR = 56; // TRAVEL: how far the thumb moves to full deflection. AIMR: the same for aiming by hand
const held = new Map();                                      // fingers and buttons that are down: pointer id -> { what: 'gun' | 'fast' | 'slow' | 'free' (the right half) | 'tap', ox, oy, x, y, t, far, aims }
const stick = { id: null, x: 0, y: 0, vx: 0, vy: 0, t: 0, far: 0 };
const mouse = { x: 0, y: 0, on: false, known: false, down: false, way: 0, ease: 0 }; // on: in the window. known: it aims in the mode seen from above. way: moved since it last had no say. ease: how much say it has
const pad = { there: false, used: false, fire: false, x: 0, y: 0, ax: 0, ay: 0, thr: 0, was: [] };
const ramp = { x: 0, y: 0 }; let rollT = 0, rollSide = 1, wasFire = false, wasDead = false;
const has = w => { for (const h of held.values()) if (h.what === w) return true; return false; };
const key = (...c) => c.some(k => keys.has(k)) ? 1 : 0;
const soft = v => v * (.45 + .55 * v);                        // fine near the middle, full at the rim
const STEER = /^(Key[AD]|Arrow)/, GUN = ['KeyX', 'Enter', 'NumpadEnter'];

function letGo() { // nothing may stay held after a pause, a lost pointer, a lost window or a change of panel
  held.clear(); keys.clear(); stick.id = null; stick.vx = stick.vy = 0; mouse.down = pad.fire = wasFire = false; rollT = 0; restStick(); hide('aimpad', true); Object.assign(input, { x: 0, y: 0, thr: 0, roll: 0, fire: false, ax: 0, ay: 0 });
}
function setTouch(on) { if (on !== touch) { touch = on; help(); restStick(); measure(); } }
function dodge(side) { rollSide = side || (Math.abs(input.x) > .15 ? Math.sign(input.x) : D.bank < 0 ? -1 : 1); rollT = .3; }

function place(id, x, y, kx, ky) { const s = $(id); s.style.transform = `translate(${x}px,${y}px)`; s.firstElementChild.style.transform = kx || ky ? `translate(${kx}px,${ky}px)` : ''; }
function restStick() { place('stick', W < 600 ? 74 : Math.max(96, W * .13), HH - (HH < 480 ? 96 : W < 600 ? 104 : 170), 0, 0); }
function moveStick(e) {
  let dx = e.clientX - stick.x, dy = e.clientY - stick.y, l = Math.hypot(dx, dy); stick.far = Math.max(stick.far, l); const max = TRAVEL * 1.35;
  if (l > max) { const k = 1 - max / l; stick.x += dx * k; stick.y += dy * k; dx -= dx * k; dy -= dy * k; l = max; } // the base follows the thumb, so turning back is never a long way
  const m = l < 5 ? 0 : soft(Math.min(1, (l - 5) / (TRAVEL - 5))) / l, k = Math.min(1, TRAVEL / (l || 1)); stick.vx = dx * m; stick.vy = -dy * m; place('stick', stick.x, stick.y, dx * k, dy * k);
}
function trigger() { // is anything held that fires? Seen from above, a thumb on the free right half waits a moment, because a short tap there marks a target
  let fire = mouse.down || pad.fire || GUN.some(k => keys.has(k)); const now = performance.now(); for (const h of held.values()) if (h.what === 'gun' || h.what === 'free' && (mode !== 'top' || h.far > 12 || now - h.t > 180)) fire = true;
  if (fire !== wasFire) { wasFire = fire; input.fire = fire; }
}
function steer(dt = .033) { // puts everything the player holds together, once per frame
  if (state !== 'play') return; const top = mode === 'top'; let x = 0, y = 0, ax = 0, ay = 0, byMouse = false, aiming = null;
  if (wasDead && !G.dead) { mouse.ease = 0; wasFire = false; } wasDead = !!G.dead;                                     // the next aircraft also starts with a calm hand
  const kx = key('KeyD', 'ArrowRight') - key('KeyA', 'ArrowLeft'), ky = top ? key('KeyW', 'ArrowUp') - key('KeyS', 'ArrowDown') : key('ArrowUp') - key('ArrowDown');
  for (const [a, k] of [['x', kx], ['y', ky]]) ramp[a] = !k ? 0 : Math.sign(ramp[a]) !== k ? k * .35 : clamp(ramp[a] + k * dt * 1.9, -1, 1);   // a tap on a key is a small correction
  if (mouse.way > 8) mouse.ease = Math.min(1, mouse.ease + dt / 1.1);
  if (stick.id !== null) { x = stick.vx; y = stick.vy; } else if (pad.used) { x = pad.x; y = pad.y; } else if (top) { x = kx; y = ky; } else if (kx || ky) { x = ramp.x; y = ramp.y; }
  else if (!touch && mouse.on) { // the pointer pulls the nose, measured from the middle of the screen
    const r = Math.min(W, HH) * .4, mx = (mouse.x - W / 2) / r, my = (HH / 2 - mouse.y) / r, l = Math.hypot(mx, my) || 1, t = clamp((l - .06) / .94, 0, 1), v = t * (.35 + .65 * t) * smooth(mouse.ease); x = mx / l * v; y = my / l * v; byMouse = true;
  }
  if (!top && invert) y = -y;
  if (top) for (const h of held.values()) { // the right thumb: holding fires, dragging aims by hand
    if (h.what !== 'gun' && h.what !== 'free') continue; let dx = h.x - h.ox, dy = h.y - h.oy, l = Math.hypot(dx, dy);
    if (l > AIMR * 1.35) { const k = 1 - AIMR * 1.35 / l; h.ox += dx * k; h.oy += dy * k; dx -= dx * k; dy -= dy * k; l = AIMR * 1.35; }
    h.aims = l > (h.aims ? 9 : 13); if (h.aims) { const m = Math.min(1, l / AIMR) / l; ax = dx * m; ay = -dy * m; aiming = h; }
  }
  if (aiming) place('aimpad', aiming.ox, aiming.oy, ax * AIMR, -ay * AIMR); hide('aimpad', !aiming); if (top && pad.used && (pad.ax || pad.ay)) { ax = pad.ax; ay = pad.ay; }
  trigger(); if (!top && !byMouse && input.fire) [x, y] = settle(x, y);
  rollT -= dt; input.x = clamp(x, -1, 1); input.y = clamp(y, -1, 1); input.ax = ax; input.ay = ay;
  input.thr = top ? 0 : pad.used && pad.thr ? pad.thr : Math.max(key('KeyW', 'ShiftLeft', 'ShiftRight'), +has('fast')) - Math.max(key('KeyS'), +has('slow'));
  input.roll = rollT > 0 ? rollSide : key('KeyE') - key('KeyQ');
  const point = top && !touch && !pad.used && mouse.known; input.px = point ? mouse.x : null; input.py = point ? mouse.y : null;
}
// Thumbs and keys are coarse. While the cannon fires, the nose settles on a target it already almost points at; any clear wish of the player wins.
function settle(x, y) {
  const u = gunMark || lock.u; if (!u || !u.on || D.alt < 24 || pullT > 0) return [x, y]; const dx = u.x - D.p.x, dy = u.y + 1.8 - D.p.y, dz = u.z - D.p.z, d = Math.hypot(dx, dy, dz); if (d > GUNR * 1.1 || d < 50) return [x, y];
  const turn = wrap(Math.atan2(dx, dz) - D.h), up = Math.asin(dy / d) - D.pitch, err = Math.hypot(turn, up) / .2; if (err > 1) return [x, y];
  const w = (1 - err * err) * (1 - Math.min(1, Math.hypot(x, y) * 1.6)); return [x + clamp(-turn * 3.4, -.5, .5) * w, y + clamp(up * 3.4, -.5, .5) * w];
}

const grip = (what, e) => held.set(e.pointerId, { what, ox: e.clientX, oy: e.clientY, x: e.clientX, y: e.clientY, t: performance.now(), far: 0, aims: false });
for (const [id, what] of [['arm-gun', 'gun'], ['tFast', 'fast'], ['tSlow', 'slow']]) $(id).addEventListener('pointerdown', e => { e.preventDefault(); if (e.button > 0 || state !== 'play') return; pad.used = false; grip(what, e); trigger(); });
stage.addEventListener('pointerdown', e => {
  setTouch(e.pointerType !== 'mouse'); if (state !== 'play') return;
  e.preventDefault(); pad.used = false; try { stage.setPointerCapture(e.pointerId); } catch { } const x = e.clientX, y = e.clientY;
  if (!touch) { Object.assign(mouse, { x, y, on: true, known: true }); if (e.button === 2) useArm(ARMS[0]); else if (e.button === 0) mouse.down = true; return trigger(); }
  if (x >= W / 2 || stick.id !== null) { grip(x < W / 2 ? 'tap' : 'free', e); return trigger(); }
  Object.assign(stick, { id: e.pointerId, x, y, t: performance.now(), far: 0 }); flag('stick', 'ghost', false); flag('stick', 'idle', false); moveStick(e);
});
addEventListener('pointermove', e => {
  if (e.pointerId === stick.id) return moveStick(e);
  const h = held.get(e.pointerId); if (h) { h.x = e.clientX; h.y = e.clientY; h.far = Math.max(h.far, Math.hypot(h.x - h.ox, h.y - h.oy)); return; }
  if (e.pointerType !== 'mouse') return;
  if (e.button >= 0 && state === 'play') { mouse.down = !!(e.buttons & 1); if (e.button === 2 && e.buttons & 2) useArm(ARMS[0]); trigger(); } // a second mouse button arrives as a move, not as a press
  const m = Math.abs(e.clientX - mouse.x) + Math.abs(e.clientY - mouse.y); if (!m && mouse.on) return;
  setTouch(false); if (m > 2) pad.used = false; Object.assign(mouse, { x: e.clientX, y: e.clientY, on: true, known: true, way: mouse.way + m });
});
document.documentElement.addEventListener('pointerleave', e => { if (e.pointerType === 'mouse' && !mouse.down) mouse.on = false; }); // the pointer is gone: fly straight on
function lift(e) {
  const tap = p => { if (mode === 'top' && state === 'play' && e.type === 'pointerup' && performance.now() - p.t < 220 && p.far < 12) tapMark(e.clientX, e.clientY); };
  if (e.pointerId === stick.id) { stick.id = null; stick.vx = stick.vy = 0; restStick(); tap(stick); }
  else if (held.has(e.pointerId)) { const h = held.get(e.pointerId); held.delete(e.pointerId); trigger(); if (h.what === 'free' || h.what === 'tap') tap(h); }
  else if (e.pointerType === 'mouse') { mouse.down = false; trigger(); }
}
for (const t of ['pointerup', 'pointercancel', 'lostpointercapture']) addEventListener(t, lift, true);
// Phones now and then swallow the end of a touch: once no finger is left on the glass, nothing is held.
let glass = 0; for (const t of ['touchstart', 'touchend', 'touchcancel']) addEventListener(t, e => {
  glass = e.touches.length; if (!glass) setTimeout(() => { if (glass) return; held.clear(); if (stick.id !== null) { stick.id = null; stick.vx = stick.vy = 0; restStick(); } }, 0);
}, { passive: true, capture: true });
// Stops the magnifier, the callout and the double-tap zoom while playing. Menus keep their normal touches.
for (const el of [stage, $('hud')]) el.addEventListener('touchstart', e => e.preventDefault(), { passive: false });
for (const t of ['contextmenu', 'gesturestart', 'dblclick', 'selectstart', 'dragstart']) addEventListener(t, e => e.preventDefault(), { passive: false });
addEventListener('wheel', e => { if (e.ctrlKey) e.preventDefault(); }, { passive: false }); // ctrl + wheel is a pinch on a trackpad

const WAYS = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] };
function menuKey(e) {
  const c = e.code, el = document.activeElement, onControl = el?.matches?.('button,input') && !!el.closest('.panel'), justOpen = performance.now() - openedAt < 450;
  if (/^(Space|Enter|NumpadEnter|Digit|Numpad)/.test(c) && (justOpen && (panel === 'ups' || panel === 'end') || e.repeat)) return e.preventDefault(); // still pressing from the fight
  const n = /^(?:Digit|Numpad)([1-9])$/.exec(c); if (n) { const i = n[1] - 1; if (panel === 'ups') take(i); else if (panel === 'menu') choosePlane(PLANES[i]?.id); else if (panel === 'title') [$('bStart'), $('bTop')][i]?.click(); return; }
  if (WAYS[c]) { if (el?.type === 'range' && /Left|Right/.test(c)) return; e.preventDefault(); return moveFocus(...WAYS[c]); }
  if (/Enter|Space/.test(c) && !onControl) { e.preventDefault(); if (/Enter/.test(c) && main()) $(main()).click(); }
}
function moveFocus(dx, dy) { // to the nearest control in that direction
  const list = [...$(panel).querySelectorAll('button,input')].filter(e => e.offsetParent), a = document.activeElement, mid = e => { const r = e.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; };
  if (!list.includes(a)) return (list.find(e => e.id === main() || e.matches('.next')) || list[0])?.focus(); const [x, y] = mid(a); let to = null, b = 1e9;
  for (const e of list) { const [ex, ey] = mid(e), along = (ex - x) * dx + (ey - y) * dy, side = Math.abs((ex - x) * dy) + Math.abs((ey - y) * dx); if (e !== a && along > 6 && along + side * 2 < b) { b = along + side * 2; to = e; } }
  to?.focus(); to?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
}
addEventListener('keydown', e => {
  if (e.metaKey || e.ctrlKey || e.altKey) return; const c = e.code;
  if (c === 'KeyP' || c === 'Escape') { if (!e.repeat) { if (state === 'pause') resume(); else if (panel === 'brief') back(); else pause(true); } return; }
  if (c === 'KeyM') { if (!e.repeat) sound(); return; }
  if (state !== 'play') return menuKey(e);
  if (/^(Arrow|Space|Quote|Slash|Enter|Numpad)/.test(c)) e.preventDefault(); keys.add(c); if (e.repeat) return; pad.used = false;
  if (mode === 'top') { if (GUN.includes(c)) mouse.known = false; } else if (STEER.test(c)) mouse.way = mouse.ease = 0;           // whoever steers with the keys does not want the resting mouse to pull
  trigger(); const a = ARMS.find(a => a.key === c); if (a) return useArm(a);
  if (c === 'KeyT') toggleIR(); else if (c === 'KeyC') swapView(); else if (c === 'KeyQ') dodge(-1); else if (c === 'KeyE') dodge(1);
});
addEventListener('keyup', e => { if (/^Meta/.test(e.code)) keys.clear(); else keys.delete(e.code); trigger(); }); // macOS drops the other keyups while Meta is down
const away = () => { letGo(); pause(true); };
addEventListener('blur', away); document.addEventListener('visibilitychange', () => { if (document.hidden) away(); });
for (const t of ['pointerup', 'touchend', 'click', 'keydown']) addEventListener(t, () => snd.wake(), { passive: true }); // a phone may stop the sound after a call; only a touch can start it again

/* ---------- gamepad (standard layout) ---------- */
// Left stick steers or moves; seen from above, the right stick aims and fires. Right trigger cannon, A X B Y the weapons, right shoulder boost, left trigger brake, left shoulder roll, cross up view, cross left thermal.
addEventListener('gamepadconnected', () => { pad.there = true; });
function stepPad() {
  if (!pad.there) return; let g = null; try { g = [...navigator.getGamepads()].find(p => p && p.connected); } catch { }
  if (!g) { pad.there = false; if (pad.used) { pad.used = pad.fire = false; pause(true); } return; }
  const down = g.buttons.map(b => b.pressed || b.value > .35), hit = i => down[i] && !pad.was[i], two = (i, j) => { const x = g.axes[i] || 0, y = -(g.axes[j] || 0), l = Math.hypot(x, y), m = l < .16 ? 0 : soft(Math.min(1, (l - .16) / .78)) / l; return [x * m, y * m]; };
  [pad.x, pad.y] = two(0, 1); [pad.ax, pad.ay] = two(2, 3); const aims = mode === 'top' && Math.hypot(pad.ax, pad.ay) > .2;
  if (state === 'play') {
    if (pad.x || pad.y || pad.ax || pad.ay || down.some(Boolean)) pad.used = true; pad.fire = !!down[7] || aims; pad.thr = (down[5] ? 1 : 0) - (down[6] ? 1 : 0);
    [0, 2, 1, 3, 13, 15].forEach((b, i) => { if (ARMS[i] && hit(b)) useArm(ARMS[i]); }); if (hit(4)) dodge(); if (hit(12) || hit(11)) swapView(); if (hit(14)) toggleIR(); if (hit(9)) pause(true);
  } else {
    [[12, 0, -1], [13, 0, 1], [14, -1, 0], [15, 1, 0]].forEach(([b, x, y]) => { if (hit(b)) moveFocus(x, y); }); if (hit(1)) { if (panel === 'brief') back(); else if (state === 'pause') resume(); }
    if ((hit(0) || hit(9)) && performance.now() - openedAt > 450) { const el = document.activeElement; if (el?.matches?.('.panel button')) el.click(); else if (main()) $(main()).click(); else moveFocus(0, 1); }
  }
  pad.was = down;
}

recall(); paintSound(); paintInvert(); help();
return { show, showRefits, showEnd, toast, popup, setIR, stepUi, sizeUi, steer };
})();
