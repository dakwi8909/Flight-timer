'use strict';
// Motion: the drone, ground units, bullets and shells, debris, falling trees and collapsing houses.
// Physics decides where things are and what touched what. What a hit does is up to weapons.js.

const p1 = V(), p2 = V();

/* ---------- the drone ---------- */
// Reads input; writes D and the drone model. With no input it circles D.orbit, which gives a steady view to shoot from.
function stepDrone(dt) {
  if (G.dead) { // shot down: spin into the ground, main.js launches the next one
    D.p.y = Math.max(.5, D.p.y - dt * 17); D.h += dt * 5; D.v.set(Math.sin(D.h) * 6, 0, Math.cos(D.h) * 6); D.p.x += D.v.x * dt; D.p.z += D.v.z * dt;
    drone.position.copy(D.p); drone.rotation.set(.5, D.h, D.h * 1.3);
    if (drone.visible) { trail(D.p, 'smoke', dt); if (D.p.y <= .6) { blast(D.p, 6); scorch(D.p.x, D.p.z, 3); drone.visible = false; } }
    return;
  }
  const ix = state === 'play' ? input.x : 0, iz = state === 'play' ? input.y : 0, mag = Math.min(1, Math.hypot(ix, iz));
  let want, sp, rate;
  if (mag > .15) { D.orbit = null; want = Math.atan2(ix, iz); sp = lerp(15, input.boost ? 38 : 27, mag); rate = 3.4; }
  else {
    if (!D.orbit) D.orbit = V(clamp(D.p.x + Math.cos(D.h) * 10, -MAPX + 10, MAPX - 10), 0, clamp(D.p.z - Math.sin(D.h) * 10, -95, 88));
    const lx = D.orbit.x - D.p.x, lz = D.orbit.z - D.p.z;
    want = Math.atan2(-lz, lx) + clamp((Math.hypot(lx, lz) - 10) * .12, -.9, .9); sp = 13; rate = 2.6;
  }
  D.turn = lerp(D.turn, clamp(wrap(want - D.h) * 5, -rate, rate), ease(9, dt)); D.h += D.turn * dt; D.sp = lerp(D.sp, sp, ease(3, dt));
  D.v.set(Math.sin(D.h) * D.sp, 0, Math.cos(D.h) * D.sp);
  D.p.x = clamp(D.p.x + D.v.x * dt, -MAPX, MAPX); D.p.z = clamp(D.p.z + D.v.z * dt, -104, 96); D.p.y = lerp(D.p.y, ALT, ease(3, dt));
  drone.position.copy(D.p); drone.position.y += Math.sin(time * 1.7) * .25; drone.rotation.set(0, D.h, -D.turn * .27); prop.rotation.z += dt * 38;
  drone.visible = !(G.safe > 0 && time * 8 % 1 > .6);
  if (state === 'play' && G.hull < G.hullMax * .35) trail(D.p, 'smoke', dt);
}

/* ---------- ground units ---------- */
// enemies.js sets u.go (wanted heading) and u.gas (wanted speed); this turns that into movement, u.x, u.z, u.yaw, u.v and the model's place.
let crush = 0;
function moveUnits(dt) {
  crush += dt; const doCrush = crush > .2; if (doCrush) crush = 0;
  for (const u of units) {
    const k = KIND[u.k], turn = k.turn * dt;
    u.v = lerp(u.v, u.gas, ease(k.acc, dt));
    if (u.gas > 0) u.yaw += clamp(wrap(u.go - u.yaw), -turn, turn);
    u.x += Math.sin(u.yaw) * u.v * dt; u.z += Math.cos(u.yaw) * u.v * dt;
    for (const s of solid) {
      const dx = u.x - s.x, dz = u.z - s.z, d = Math.hypot(dx, dz) || .01, q = s.r + u.r * .7;
      if (d < q) { u.x = s.x + dx / d * q + Math.sign(dx || 1) * dt * u.v * .8; u.z = s.z + dz / d * q; }
    }
    if (!k.man) {
      for (const o of units) if (o !== u && !KIND[o.k].man) { const d = dist(u, o), q = (u.r + o.r) * 1.1; if (d < q && d > .01) { u.x += (u.x - o.x) / d * (q - d) * .1; u.z += (u.z - o.z) / d * (q - d) * .1; } }
      if (u.v > 1) { if (doCrush) fell(u.x, u.z, u.r * .9); if (R() < dt * 9) dust(u.x - Math.sin(u.yaw) * u.r, u.z - Math.cos(u.yaw) * u.r); }
    }
    u.g.position.set(u.x, 0, u.z); u.g.rotation.y = u.yaw;
  }
}
function kick(u, yaw, force) { }                                      // recoil: a unit fired its gun along yaw

/* ---------- bullets and shells ---------- */
// addShot({ p, v, life, dmg, side: 'me' | 'foe' | 'ally', kind: 'gun' | 'mg' | 'flak' | 'shell' }).
// Impacts go to shotHit(s, what, target) in weapons.js: 'drone', 'base', 'ground', or 'house' with the house as target.
const addShot = s => { shots.push(s); return s; };
function stepShots(dt) {
  for (let i = shots.length; i--;) {
    const s = shots[i]; s.life -= dt; s.p.addScaledVector(s.v, dt); let end = s.life <= 0;
    if (s.side === 'foe' && s.kind !== 'shell') { if (!G.dead && s.p.distanceToSquared(D.p) < 3.6) { shotHit(s, 'drone'); end = true; } }
    else {
      const h = s.side !== 'foe' && houseAt(s.p.x, s.p.z);
      if (h && s.p.y < h.h + 1) { shotHit(s, 'house', h); end = true; }
      else if (s.p.y <= .6) { shotHit(s, s.side === 'foe' ? 'base' : 'ground'); if (s.side !== 'foe') for (const f of fuel) if (Math.hypot(f.x - s.p.x, f.z - s.p.z) < f.r + .6) ignite(f); end = true; }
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
  fell(p.x, p.z, r * .75);
  for (const u of units) if (KIND[u.k].man) { const d = Math.hypot(u.x - p.x, u.z - p.z); if (d > r * .8 && d < r * 2.2) scare(u, Math.atan2(u.x - p.x, u.z - p.z)); }
  for (const h of houses) { const d = Math.hypot(h.x - p.x, h.z - p.z) - h.r * .7; if (d < r) hitHouse(h, dmg * (d < 0 ? 1 : 1 - d / r)); }
  for (const f of fuel) if (Math.hypot(f.x - p.x, f.z - p.z) < r + f.r) ignite(f);
}
function collapse(h) {
  h.down = true; h.mesh.visible = false; h.rubble.visible = true; snd.crash(loud(h));
  for (let i = 0; i < 24; i++) dust(h.x + R(-h.w, h.w) / 2, h.z + R(-h.d, h.d) / 2, 2.4);
}
const falling = [];
function fell(x, z, r) { // knock down trees within r of a point
  for (const t of trees) if (!t.down && Math.abs(t.x - x) < r && Math.abs(t.z - z) < r && Math.hypot(t.x - x, t.z - z) < r) { t.down = true; t.f = .02; t.dir = Math.atan2(t.x - x, t.z - z); falling.push(t); }
}

/* ---------- wrecks ---------- */
const wrecks = [];
function wreck(u) { // a unit has just died: take over its model
  if (KIND[u.k].man) { wrecks.push({ g: u.g, t: 0, man: true, a: R() < .5 ? 1 : -1 }); return; }
  u.body.material = mChar; scorch(u.x, u.z, u.r * 1.5);
  const w = { g: u.g, t: 0, x: u.x, z: u.z };
  if (u.tur) { u.tur.material = mChar; scene.attach(u.tur); w.tur = u.tur; w.v = V(R(-4, 4), R(11, 17), R(-4, 4)); w.spin = V(R(-5, 5), 0, R(-5, 5)); }
  wrecks.push(w);
}
function stepDebris(dt) {
  for (let i = lit.length; i--;) if ((lit[i].t -= dt) <= 0) { const { f } = lit.splice(i, 1)[0]; f.mesh.visible = false; explode({ x: f.x, y: .6, z: f.z }, 7, 170); }
  for (let i = wrecks.length; i--;) {
    const w = wrecks[i]; w.t += dt; let gone = false;
    if (w.man) { w.g.rotation.order = 'YXZ'; w.g.rotation.x = w.a * Math.min(H, w.t * 5); w.g.position.y = Math.min(.25, w.t) - Math.max(0, w.t - 5) * .4; gone = w.t > 7; }
    else {
      if (w.tur && !w.rest) { w.v.y -= 24 * dt; w.tur.position.addScaledVector(w.v, dt); w.tur.rotation.x += w.spin.x * dt; w.tur.rotation.z += w.spin.z * dt; if (w.tur.position.y < .5) { w.tur.position.y = .5; w.rest = true; } }
      if (w.t < 14) burn(p1.set(w.x, 1.7, w.z), 1, dt);
      if (w.t > 22) { w.g.position.y -= dt * .5; if (w.tur) w.tur.position.y -= dt * .5; }
      gone = w.t > 28;
    }
    if (gone) { scene.remove(w.g); if (w.tur) scene.remove(w.tur); wrecks.splice(i, 1); }
  }
  for (let i = falling.length; i--;) { const t = falling[i]; t.f = Math.min(1, t.f + dt * 2.6 * (t.f + .25)); placeTree(t); if (t.f >= 1) falling.splice(i, 1); }
}
onReset(() => { for (const w of wrecks) { scene.remove(w.g); if (w.tur) scene.remove(w.tur); } wrecks.length = falling.length = shots.length = lit.length = 0; });

/* ---------- the drone's model ---------- */
const drone = new T.Group(), prop = new T.Group();
{
  const L = 0xe6e3d6, M = 0xbdbaab, DK = 0x24241f, RED = 0xe23a20;
  const p = [[cyl(.5, .42, 4.4, 10), L, [0, 0, -.1], [H, 0, 0], [1, 1, .9]], [ball(.66, 2), L, [0, .14, 2.05], [0, 0, 0], [.85, .82, 1.6]], [cyl(.42, .22, 1.2, 10), M, [0, 0, -2.8], [-H, 0, 0]], [box(.5, .3, 1.3), DK, [0, .42, -1.4]], [ball(.34, 1), DK, [0, -.5, 1.9]]];
  for (const s of [-1, 1]) {
    p.push([box(2.6, .15, 1.05), L, [s * 1.6, .1, .1], [0, s * .05, s * .02]], [box(2.6, .1, .75), M, [s * 4, .17, -.02], [0, s * .07, s * .03]], [box(.6, .1, .55), RED, [s * 5.5, .23, -.12], [0, s * .1, s * .05]],
      [box(1.9, .1, .75), L, [s * .85, .6, -2.5], [0, s * .25, s * .72]], [box(.12, .3, .6), DK, [s * 2.1, -.1, .1]]);
    for (const k of [-.22, .22]) p.push([cyl(.11, .11, 1.3, 6), 0x5e6246, [s * 2.1 + k, -.32, .2], [H, 0, 0]], [new T.ConeGeometry(.11, .25, 6), DK, [s * 2.1 + k, -.32, .97], [H, 0, 0]]);
  }
  drone.add(mesh(merge(p), mCold, true, false));
  prop.add(mesh(merge([[box(2.2, .16, .06), DK]]), mCold, false)); prop.position.z = -3.45; drone.add(prop);
  drone.scale.setScalar(.95); drone.rotation.order = 'YXZ'; scene.add(drone);
}
