'use strict';
// Motion: the aircraft, ground units, bullets and shells, debris, falling trees and collapsing houses.
// Physics decides where things are and what touched what. What a hit does is up to weapons.js.

const p1 = V(), p2 = V(), p3 = V(), q1 = new T.Quaternion(), q2 = new T.Quaternion();
const GRAV = 26;                                                      // shells, bombs and debris fall this fast

/* ---------- the aircraft ---------- */
let rise = 0;                                                         // how fast the nose is moving up
function place() { // attitude angles to everything other files read
  craft.position.copy(D.p); craft.rotation.set(-D.pitch, D.h, D.bank); D.q.copy(craft.quaternion);
  D.f.set(0, 0, 1).applyQuaternion(D.q); D.u.set(0, 1, 0).applyQuaternion(D.q); D.r.set(-1, 0, 0).applyQuaternion(D.q); D.alt = D.p.y - groundY(D.p.x, D.p.z);
}
function putAircraft(x, y, z, h) { // start of a mission, or a new aircraft after a loss
  D.p.set(x, y, z); D.h = h; D.pitch = D.bank = D.turn = rise = 0; D.sp = plane.speed; place(); D.v.copy(D.f).multiplyScalar(D.sp); craft.visible = true; snap = true;
}
const TOPALT = 75;                                                    // height above the ground in the mode seen from above
function stepTop(dt) { // moves where the stick points and holds its height; the cannon aims on its own
  const l = Math.max(1, Math.hypot(input.x, input.y)), e = ease(3.2, dt), sp = plane.speed * 1.05; let gx = input.x / l * sp, gz = -input.y / l * sp;
  if (Math.abs(D.p.x) > HALF * .9 && gx * D.p.x > 0) gx = 0; if (Math.abs(D.p.z) > HALF * .9 && gz * D.p.z > 0) gz = 0;
  D.v.x += (gx - D.v.x) * e; D.v.z += (gz - D.v.z) * e; D.v.y = (groundY(D.p.x + D.v.x * .5, D.p.z + D.v.z * .5) + TOPALT - D.p.y) * 1.6; D.sp = Math.hypot(D.v.x, D.v.z);
  const face = input.fire ? Math.atan2(aim.x - D.p.x, aim.z - D.p.z) : D.sp > 6 ? Math.atan2(D.v.x, D.v.z) : D.h, d = clamp(wrap(face - D.h) * 5, -4, 4); D.turn = lerp(D.turn, d, ease(8, dt));
  D.h = wrap(D.h + D.turn * dt); D.pitch = lerp(D.pitch, 0, ease(5, dt)); D.bank = lerp(D.bank, clamp(-D.turn * .3, -.7, .7), ease(6, dt)); D.p.addScaledVector(D.v, dt); place();
  craft.visible = !(G.safe > 0 && time * 8 % 1 > .6); if (G.hull < G.hullMax * .35) trail(D.p, 'smoke', dt);
}
function stepFlight(dt) {
  if (G.dead) { // shot down: tumble into the ground, main.js launches the next one
    if (!craft.visible) return;
    D.v.y -= GRAV * dt; D.p.addScaledVector(D.v, dt); D.pitch = lerp(D.pitch, -.9, ease(1, dt)); D.bank += dt * 4; D.h += dt; place(); trail(D.p, 'smoke', dt);
    if (D.alt < 1) { blast(D.p, 16); scorch(D.p.x, D.p.z, 9); craft.visible = false; } return;
  }
  if (mode === 'top' && state === 'play') return stepTop(dt);
  const auto = state !== 'play', P = plane; let ix = auto ? -.3 : input.x, iy = auto ? clamp((95 - D.alt) / 50, -.5, .5) : input.y; const thr = auto ? 0 : input.thr;
  if (Math.max(Math.abs(D.p.x), Math.abs(D.p.z)) > HALF) ix = clamp(-2 * wrap(Math.atan2(-D.p.x, -D.p.z) - D.h), -1, 1); // the edge of the field: turn home
  const goal = P.speed * (thr > 0 ? lerp(1, P.boost, thr) : lerp(1, P.brake, -thr));
  D.sp = Math.max(24, D.sp + (goal - D.sp) * ease(.9, dt) - D.f.y * 18 * dt);
  D.turn = lerp(D.turn, -ix * P.turn, ease(4.5, dt)); D.h = wrap(D.h + D.turn * dt);
  const low = groundY(D.p.x + D.v.x, D.p.z + D.v.z) + 14 - (D.p.y + D.v.y);              // a second ahead: too close to the ground?
  rise = lerp(rise, (low > 0 ? Math.max(iy, Math.min(1, low / 22)) : iy) * P.climb, ease(5, dt)); if (D.p.y > 380 && rise > 0) rise *= .5;
  D.pitch = clamp(D.pitch + rise * dt, -1.25, 1.1); if (Math.abs(iy) < .06 || D.p.y > 400) D.pitch = lerp(D.pitch, D.p.y > 400 ? -.1 : 0, ease(.5, dt));
  D.bank = lerp(D.bank, ix * 1.1, ease(4.5, dt)); place(); D.v.copy(D.f).multiplyScalar(D.sp); D.p.addScaledVector(D.v, dt); craft.position.copy(D.p);
  if (state !== 'play') return;
  const h = houseAt(D.p.x, D.p.z);
  if (D.alt < 1.6 || h && D.p.y < h.y + h.h + 3) { G.hull = 0; droneDown('You flew into the ground'); }
  craft.visible = !(G.safe > 0 && time * 8 % 1 > .6); if (G.hull < G.hullMax * .35) trail(D.p, 'smoke', dt);
}

/* ---------- units ---------- */
// enemies.js sets u.go (wanted heading), u.gas (wanted speed) and, for aircraft, u.alt (wanted height above the ground).
// This turns it into u.x, u.y, u.z, u.yaw, u.v and the model's place.
let crush = 0;
function moveUnits(dt) {
  crush += dt; const doCrush = crush > .25; if (doCrush) crush = 0;
  for (const u of units) {
    const k = KIND[u.k], turn = k.turn * dt;
    u.v = lerp(u.v, u.gas, ease(k.acc, dt)); if (u.gas > 0 || k.air) u.yaw += clamp(wrap(u.go - u.yaw), -turn, turn);
    u.x += Math.sin(u.yaw) * u.v * dt; u.z += Math.cos(u.yaw) * u.v * dt;
    if (k.air) { u.y = lerp(u.y, groundY(u.x, u.z) + u.alt, ease(.7, dt)); u.g.position.set(u.x, u.y, u.z); u.g.rotation.set(u.v * .006, u.yaw, 0, 'YXZ'); continue; }
    for (const s of solid) {
      const dx = u.x - s.x, dz = u.z - s.z, d = Math.hypot(dx, dz) || .01, q = s.r + u.r * .7;
      if (d < q) { u.x = s.x + dx / d * q + Math.sign(dx || 1) * dt * u.v * .8; u.z = s.z + dz / d * q; }
    }
    u.y = groundY(u.x, u.z); u.g.position.set(u.x, u.y, u.z);
    if (k.man) { u.g.rotation.y = u.yaw; continue; }
    for (const o of units) if (o !== u && !KIND[o.k].man && !KIND[o.k].air) { const d = dist(u, o), q = (u.r + o.r) * 1.1; if (d < q && d > .01) { u.x += (u.x - o.x) / d * (q - d) * .1; u.z += (u.z - o.z) / d * (q - d) * .1; } }
    u.g.quaternion.setFromUnitVectors(UP, groundN(u.x, u.z, p1)).multiply(q1.setFromAxisAngle(UP, u.yaw));
    if (u.v > 1) { if (doCrush) fell(u.x, u.z, u.r); if (R() < dt * 7) dust(u.x - Math.sin(u.yaw) * u.r, u.z - Math.cos(u.yaw) * u.r, 1.4); }
  }
}
function kick(u, yaw, force) { }                                      // recoil: a unit fired its gun along yaw

/* ---------- bullets and shells ---------- */
// addShot({ p, v, life, dmg, side: 'me' | 'foe' | 'ally', kind: 'gun' | 'mg' | 'flak' | 'shell' | 'rocket' }). Shells fall; use lob() to aim them.
// Impacts go to shotHit(s, what, target) in weapons.js: 'drone', 'unit' with the unit, 'house' with the house, or 'ground'.
const addShot = s => { shots.push(s); return s; };
const lob = (p, to, speed) => { const t = p.distanceTo(to) / speed; return to.clone().sub(p).divideScalar(t).setY((to.y - p.y) / t + GRAV * t / 2); }; // the velocity that lands a shell from p on to
const near = (a, b, x, y, z) => { // how close the path a to b comes to a point
  const dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z, t = clamp(((x - a.x) * dx + (y - a.y) * dy + (z - a.z) * dz) / (dx * dx + dy * dy + dz * dz || 1), 0, 1);
  return Math.hypot(a.x + dx * t - x, a.y + dy * t - y, a.z + dz * t - z);
};
function stepShots(dt) {
  for (let i = shots.length; i--;) {
    const s = shots[i]; s.life -= dt; p1.copy(s.p); if (s.kind === 'shell') s.v.y -= GRAV * dt; s.p.addScaledVector(s.v, dt); let end = s.life <= 0;
    if (s.side === 'foe') { if (s.kind !== 'shell' && !G.dead && near(p1, s.p, D.p.x, D.p.y, D.p.z) < 2.6) { shotHit(s, 'drone'); end = true; } }
    else for (const u of units) if (near(p1, s.p, u.x, u.y + (KIND[u.k].man ? 1.6 : 1.8), u.z) < u.r + .5) { shotHit(s, 'unit', u); end = true; break; }
    if (!end && s.p.y < 60) {
      const h = s.side !== 'foe' && houseAt(s.p.x, s.p.z), y = groundY(s.p.x, s.p.z);
      if (h && s.p.y < h.y + h.h + 1) { shotHit(s, 'house', h); end = true; }
      else if (s.p.y <= y + .3) { s.p.y = y + .3; shotHit(s, 'ground'); if (s.side !== 'foe') for (const f of fuel) if (dist(f, s.p) < f.r + 1.5) ignite(f); end = true; }
    }
    if (end) shots.splice(i, 1);
  }
}
function houseAt(x, z) { // the standing house over this spot, if any
  for (const h of houses) if (!h.down) { const dx = x - h.x, dz = z - h.z, c = Math.cos(h.a), n = Math.sin(h.a); if (Math.abs(dx * c - dz * n) < h.w / 2 && Math.abs(dx * n + dz * c) < h.d / 2) return h; }
  return null;
}
function hitHouse(h, dmg) { if (!h.down && (h.hp -= dmg) <= 0) collapse(h); }
const lit = [];
function ignite(f) { if (f.live) { f.live = false; lit.push({ f, t: .18 }); } } // the short fuse makes dumps go off one after another

/* ---------- blasts ---------- */
// Called by explode() in weapons.js: everything loose near p reacts. Damage to units is dealt separately.
function pushBlast(p, r, dmg) {
  if (p.y - groundY(p.x, p.z) > r) return;
  fell(p.x, p.z, r * .8);
  for (const u of units) if (KIND[u.k].man) { const d = dist(u, p); if (d > r * .8 && d < r * 2.2) scare(u, Math.atan2(u.x - p.x, u.z - p.z)); }
  for (const h of houses) { const d = dist(h, p) - h.r * .7; if (d < r) hitHouse(h, dmg * (d < 0 ? 1 : 1 - d / r)); }
  for (const f of fuel) if (dist(f, p) < r + f.r) ignite(f);
}
function collapse(h) {
  h.down = true; h.mesh.visible = false; h.rubble.visible = true; snd.crash(loud(h));
  for (let i = 0; i < 26; i++) dust(h.x + R(-h.w, h.w) / 2, h.z + R(-h.d, h.d) / 2, 3);
}
const falling = [];
function fell(x, z, r) { // knock down trees within r of a point
  for (const t of trees) if (!t.down && Math.abs(t.x - x) < r && Math.abs(t.z - z) < r && Math.hypot(t.x - x, t.z - z) < r) { t.down = true; t.f = .02; t.dir = Math.atan2(t.x - x, t.z - z); falling.push(t); }
}

/* ---------- wrecks ---------- */
const wrecks = [];
function wreck(u) { // a unit has just died: take over its model
  if (KIND[u.k].man) { wrecks.push({ g: u.g, y: u.y, t: 0, man: true, a: R() < .5 ? 1 : -1 }); return; }
  u.body.material = mChar; const w = { g: u.g, t: 0, x: u.x, y: u.y, z: u.z, air: !!KIND[u.k].air, vy: 0 };
  if (!w.air) scorch(u.x, u.z, u.r * 1.6);
  if (u.tur) { u.tur.material = mChar; scene.attach(u.tur); w.tur = u.tur; w.v = V(R(-7, 7), R(18, 28), R(-7, 7)); w.spin = V(R(-5, 5), 0, R(-5, 5)); }
  wrecks.push(w);
}
function stepDebris(dt) {
  for (let i = lit.length; i--;) if ((lit[i].t -= dt) <= 0) { const { f } = lit.splice(i, 1)[0]; f.mesh.visible = false; explode(V(f.x, f.y + 1.5, f.z), 18, 190); }
  for (let i = wrecks.length; i--;) {
    const w = wrecks[i]; w.t += dt; let gone = false;
    if (w.man) { w.g.rotation.order = 'YXZ'; w.g.rotation.x = w.a * Math.min(H, w.t * 5); w.g.position.y = w.y + Math.min(.4, w.t) - Math.max(0, w.t - 6) * .6; gone = w.t > 8; }
    else {
      if (w.air) { w.vy -= GRAV * dt; w.g.position.y += w.vy * dt; w.g.rotation.y += dt * 5; burn(w.g.position, 1, dt); const y = groundY(w.x, w.z); if (w.g.position.y <= y) { w.g.position.y = y; w.y = y; w.air = false; w.t = 0; blast(w.g.position, 14); scorch(w.x, w.z, 7); } continue; }
      if (w.tur && !w.rest) { w.v.y -= GRAV * dt; w.tur.position.addScaledVector(w.v, dt); w.tur.rotation.x += w.spin.x * dt; w.tur.rotation.z += w.spin.z * dt; const y = groundY(w.tur.position.x, w.tur.position.z) + 1; if (w.tur.position.y < y) { w.tur.position.y = y; w.rest = true; } }
      if (w.t < 24) burn(p1.set(w.x, w.y + 3, w.z), 1.5, dt);
      if (w.t > 40) { w.g.position.y -= dt * .6; if (w.tur) w.tur.position.y -= dt * .6; }
      gone = w.t > 48;
    }
    if (gone) { scene.remove(w.g); if (w.tur) scene.remove(w.tur); wrecks.splice(i, 1); }
  }
  for (let i = falling.length; i--;) { const t = falling[i]; t.f = Math.min(1, t.f + dt * 2.2 * (t.f + .25)); placeTree(t); if (t.f >= 1) falling.splice(i, 1); }
}
onReset(() => { for (const w of wrecks) { scene.remove(w.g); if (w.tur) scene.remove(w.tur); } wrecks.length = falling.length = shots.length = lit.length = 0; });
