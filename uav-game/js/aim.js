'use strict';
// Aiming in the mode seen from above.
// Crosshair: cannon and rockets. Bracket: missiles. Ring: where the bomb lands and how far it reaches.
// Three ways to aim: the pointer (mouse), the aim stick (dragging the cannon button, or a gamepad), or neither, and the cannon picks its own target.
// A tap on an enemy marks it: cannon and missiles stay on that one until it is gone or the player aims by hand.

const SIGHT = { reach: 165,                                          // how far the cannon looks for targets on its own, over the ground
  first: { aa: -30, sam: -30, truck: -8, boss: 10 },                  // what the cannon takes first: a kind counts as this much further away. Aircraft are in choose()
};
const FALL = { v: 30, g: 42, keep: .45, pull: 28 };                   // the bomb: speed down, gravity, share of the aircraft's speed it keeps, how far it is steered toward enemies
const sight = {
  how: 'auto', unit: null, lock: null, mark: null,                    // 'auto' | 'stick' | 'pointer', the cannon's target, the missiles' target, the marked one
  p: V(), fresh: true, bombs: 0, markT: -9,                           // what the crosshair is on, first step of a flight, how many units the bomb would reach, when a unit was marked
};
const { topAim, aimFor, throwBomb, tapMark, drawSight } = (() => {
const s1 = V(), s2 = V(), sightRay = new T.Raycaster(), sightAt = new T.Vector2();
const mid = u => u.y + (KIND[u.k].man ? 1.6 : 2);
const pxAt = u => HH / (2 * Math.tan(cam.fov * Math.PI / 360) * Math.max(20, cam.position.distanceTo(s2.set(u.x, u.y, u.z)))); // pixels per unit of length, at this place
function behindHouse(u) { // a wall would catch the rounds
  const dx = D.p.x - u.x, dz = D.p.z - u.z, l = Math.hypot(dx, dz) || 1, up = (D.p.y - u.y - 2) / l;
  for (let d = u.r + 1; d < 27 && d < l; d += 3) { const h = houseAt(u.x + dx / l * d, u.z + dz / l * d); if (h && h.y + h.h > u.y + 2 + up * d) return true; }
  return false;
}

/* ---------- choosing a target ---------- */
function choose() { // nobody aims: the nearest, dangerous ones first, preferring what lies ahead and what the crosshair is on already
  let best = null, b = 1e9;
  for (const u of units) {
    if (!u.seen || u.veil > 0) continue; const dx = u.x - D.p.x, dz = u.z - D.p.z, g = Math.hypot(dx, dz); if (g > SIGHT.reach) continue;
    let s = g + (KIND[u.k].air ? -30 : SIGHT.first[u.k] || 0) + dist(u, sight.p) * .3 + (u.wall ? 70 : 0) - (u === sight.unit ? 45 : 0);
    if (D.sp > 10) s -= 25 * (dx * D.v.x + dz * D.v.z) / (g * D.sp + 1);
    if (s < b) { b = s; best = u; }
  }
  return best;
}
function along(ax, ay) { // the aim stick: whatever lies in that direction, about 11 degrees to either side
  const l = Math.hypot(ax, ay), ux = ax / l, uz = -ay / l; let best = null, b = 9;
  for (const u of units) {
    if (!u.seen || u.veil > 0) continue; const dx = u.x - D.p.x, dz = u.z - D.p.z, go = dx * ux + dz * uz; if (go < 3) continue;
    const mine = u === sight.unit, off = Math.max(0, Math.abs(dx * uz - dz * ux) - u.r), lim = 7 + go * .2 + (mine ? 5 : 0), s = off / lim + go / 400 + (u.wall ? .4 : 0) - (mine ? .25 : 0);
    if (off < lim && s < b) { b = s; best = u; }
  }
  return best;
}
function under(px, py, slack) { // the unit at a place on the screen
  let best = null, b = 1;
  for (const u of units) { if (!u.seen) continue; const s = Math.hypot(u.sx - px, u.sy - py) / (u.r * pxAt(u) + slack + (u === sight.unit ? 8 : 0)); if (s < b) { b = s; best = u; } }
  return best;
}
function tapMark(px, py) { // a tap on the battlefield. Tapping the marked one again lets it go
  const u = under(px, py, 30); if (!u) return null;
  sight.mark = u === sight.mark ? null : u; sight.markT = time; snd.click(); return sight.mark;
}

/* ---------- every step, called by weapons.js ---------- */
function topAim(dt) { // writes aim, gunMark, bombPoint and sight
  for (const u of units) {
    const [x, y, front] = scr(u.x, u.y + 2, u.z); u.sx = x; u.sy = y; u.seen = front && x > 12 && x < W - 12 && y > 12 && y < HH - 12;
    if (!((u.wallT -= dt) > 0)) { u.wallT = R(.2, .35); u.wall = !KIND[u.k].air && behindHouse(u); }
  }
  const m = sight.mark; if (m && (!m.on || dist(m, D.p) > 420)) sight.mark = null;
  const mark = sight.mark, was = sight.unit; let u = null; sight.how = Math.hypot(input.ax, input.ay) > .2 ? 'stick' : input.px !== null ? 'pointer' : 'auto';
  // s1 becomes the place to point at
  if (sight.how === 'pointer') { // the ground under the pointer, or the unit it is on
    sightRay.setFromCamera(sightAt.set(input.px / W * 2 - 1, 1 - input.py / HH * 2), cam); const o = sightRay.ray.origin, d = sightRay.ray.direction; let y = groundY(D.p.x, D.p.z);
    for (let i = 0; i < 4; i++) { s1.copy(o).addScaledVector(d, (y - o.y) / Math.min(-.05, d.y)); y = groundY(s1.x, s1.z); } s1.y = y; u = under(input.px, input.py, 14);
  } else if (sight.how === 'stick') {
    const l = Math.hypot(input.ax, input.ay), far = 30 + 115 * Math.min(1, l); u = along(input.ax, input.ay); s1.set(D.p.x + input.ax / l * far, 0, D.p.z - input.ay / l * far); s1.y = groundY(s1.x, s1.z);
  } else {
    u = mark && mark.seen && dist(mark, D.p) < SIGHT.reach + 60 ? mark : choose(); s1.set(D.p.x + Math.sin(D.h) * 60, 0, D.p.z + Math.cos(D.h) * 60); s1.y = groundY(s1.x, s1.z);
  }
  const vx = u ? Math.sin(u.yaw) * u.v : 0, vz = u ? Math.cos(u.yaw) * u.v : 0; if (u) s1.set(u.x, mid(u), u.z);
  if (sight.fresh) { sight.fresh = false; sight.p.copy(s1); }
  if (u && u === was) { sight.p.x += vx * dt; sight.p.z += vz * dt; }    // stay on a moving unit, glide to a new one
  sight.p.lerp(s1, sight.how === 'pointer' ? (u ? ease(24, dt) : 1) : ease(u ? 20 : 10, dt)); sight.unit = gunMark = u; aimFor(GUNV, aim);

  // missiles: the marked unit, else a vehicle near the crosshair that has none on its way yet, else the cannon's target
  let lock = mark && mark.seen ? mark : null;
  if (!lock) {
    let b = sight.how === 'auto' ? 130 : 65;
    for (const e of units) { if (!e.seen || e.veil > 0) continue; const d = dist(e, sight.p) + (KIND[e.k].man ? 60 : 0) + (e.inb * 140 >= e.hp ? 70 : 0) - (e === sight.lock ? 14 : 0); if (d < b) { b = d; lock = e; } }
  }
  sight.lock = lock || u; aimBomb(dt);
}
function aimFor(speed, out) { // where to shoot so that a round of this speed meets the target
  const u = sight.unit, t = u ? sight.p.distanceTo(D.p) / speed : 0; return out.set(sight.p.x + (u ? Math.sin(u.yaw) * u.v * t : 0), sight.p.y, sight.p.z + (u ? Math.cos(u.yaw) * u.v * t : 0));
}

/* ---------- the bomb ---------- */
const fallTime = h => (Math.sqrt(FALL.v * FALL.v + 2 * FALL.g * Math.max(1, h)) - FALL.v) / FALL.g;
function aimBomb(dt) { // a little ahead of the aircraft, drawn toward the thickest group of enemies close to that spot
  const t = fallTime(D.p.y - groundY(bombPoint.x, bombPoint.z)), x = D.p.x + D.v.x * FALL.keep * t, z = D.p.z + D.v.z * FALL.keep * t, r = G.bombR * .75; let bx = x, bz = z, b = 0;
  for (const u of units) {
    if (KIND[u.k].air) continue; const ux = u.x + Math.sin(u.yaw) * u.v * t, uz = u.z + Math.cos(u.yaw) * u.v * t, off = Math.hypot(ux - x, uz - z); if (off > FALL.pull) continue;
    let s = -off / FALL.pull * 2; for (const e of units) if (dist(e, u) < r) s += KIND[e.k].man ? 1 : 3; if (s > b) { b = s; bx = ux; bz = uz; }
  }
  const k = dist(bombPoint, D.p) > 200 ? 1 : ease(12, dt); bombPoint.set(lerp(bombPoint.x + D.v.x * dt, bx, k), 0, lerp(bombPoint.z + D.v.z * dt, bz, k)); bombPoint.y = groundY(bombPoint.x, bombPoint.z);
  sight.bombs = 0; for (const u of units) if (!KIND[u.k].air && dist(u, bombPoint) < G.bombR + u.r) sight.bombs++;
}
function throwBomb(p) { const t = fallTime(p.y - bombPoint.y); return V((bombPoint.x - p.x) / t, -FALL.v, (bombPoint.z - p.z) / t); } // the speed that lands it in the ring, with gravity FALL.g

/* ---------- the marks on the screen, called by ui.js ---------- */
function drawSight(c) {
  const DK = '#26261b', PALE = '#f6ecd2', HOT = '#ff4a2a', on = !!sight.unit; let [x, y] = scr(sight.p.x, sight.p.y, sight.p.z); if (sight.how === 'pointer' && !on) { x = input.px; y = input.py; }
  const ink = (col, w, a, path) => { c.globalAlpha = a; c.beginPath(); path(); c.lineWidth = w + 2.6; c.strokeStyle = DK; c.stroke(); c.lineWidth = w; c.strokeStyle = col; c.stroke(); c.globalAlpha = 1; };
  c.lineCap = 'round';
  if (G.bomb > 0) { // the ring lies on the ground: broken and pale, or closed and red with somebody inside
    const n = 32, hot = sight.bombs > 0, pts = []; for (let i = 0; i <= n; i++) { const a = i / n * Math.PI * 2, gx = bombPoint.x + Math.cos(a) * G.bombR, gz = bombPoint.z + Math.sin(a) * G.bombR; pts.push(scr(gx, groundY(gx, gz) + .4, gz)); }
    ink(hot ? HOT : PALE, 1.5, hot ? .75 : .35, () => { for (let i = 0; i < n; i++) if (hot || i % 4 < 2) { c.moveTo(pts[i][0], pts[i][1]); c.lineTo(pts[i + 1][0], pts[i + 1][1]); } });
  }
  if (sight.how === 'stick') { // a dotted line shows where the thumb points
    const [ax, ay] = scr(D.p.x, D.p.y, D.p.z), l = Math.hypot(x - ax, y - ay) || 1; c.fillStyle = PALE; for (let d = 34; d < l - 20; d += 13) { c.beginPath(); c.arc(ax + (x - ax) / l * d, ay + (y - ay) / l * d, 2.2, 0, 7); c.fill(); }
  }
  const mk = sight.mark; if (mk) { const [mx, my, front] = scr(mk.x, mk.y + 2, mk.z); if (front) { const r = mk.r * pxAt(mk) + 15 + 26 * Math.max(0, 1 - (time - sight.markT) * 4); ink(HOT, 3, 1, () => { for (let i = 0; i < 4; i++) { const a = i * Math.PI / 2 + .3; c.moveTo(mx + Math.cos(a) * r, my + Math.sin(a) * r); c.arc(mx, my, r, a, a + .97); } }); } }
  const r = 15 + G.heat * 8, g = on ? 4 : 9; sight.sx = x; sight.sy = y;
  ink(G.jam ? HOT : on ? '#ffd48a' : '#fff', 2.4, 1, () => { c.arc(x, y, r, 0, 7); for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { c.moveTo(x + i * (r - g), y + j * (r - g)); c.lineTo(x + i * (r + 8), y + j * (r + 8)); } });
  if (time - seen.hit < .09) ink('#fff', 2.6, 1, () => { for (const [i, j] of [[1, 1], [-1, 1], [1, -1], [-1, -1]]) { c.moveTo(x + i * (r + 2) * .7, y + j * (r + 2) * .7); c.lineTo(x + i * (r + 11) * .7, y + j * (r + 11) * .7); } });
  if (sight.how === 'pointer') { c.fillStyle = PALE; c.beginPath(); c.arc(input.px, input.py, 3, 0, 7); c.fill(); }
}
return { topAim, aimFor, throwBomb, tapMark, drawSight };
})();
onReset(() => { sight.unit = sight.lock = sight.mark = null; sight.fresh = true; });
