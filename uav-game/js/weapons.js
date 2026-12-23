'use strict';
// The player's weapons, enemy guided missiles, damage, and the refits offered between waves of an endless mission.

addState({
  gun: 12, cool: 1, heat: 0, jam: false, gunT: 0,                     // cannon: damage per round, heating factor, heat 0..1, overheated, time to next round
  mis: 6, misMax: 6, misRate: 7, misT: 0,                             // guided missiles: count, most, seconds to reload one, progress 0..1
  rock: 3, rockMax: 3, rockRate: 12, rockT: 0,                        // rocket salvos
  bomb: 2, bombMax: 2, bombRate: 20, bombT: 0, bombR: 34,
  fl: 4, flMax: 4, flRate: 9, flT: 0,
  home: false,                                                        // over the airfield: repairing and rearming
  fired: 0, hits: 0,                                                  // cannon rounds, for the accuracy on the end screen
});
function armFrom(p) { // load the aircraft's own numbers into the mission
  Object.assign(G, { hull: p.hull, hullMax: p.hull, gun: p.gun, misMax: p.mis, rockMax: p.rock, bombMax: p.bomb, flMax: p.fl }); rearm();
}
function rearm() { Object.assign(G, { hull: G.hullMax, mis: G.misMax, rock: G.rockMax, bomb: G.bombMax, fl: G.flMax, misT: 0, rockT: 0, bombT: 0, flT: 0, heat: 0, jam: false }); }

// The buttons on screen and their keys. ui.js builds itself from this list, in this order.
const ARMS = [
  { id: 'mis', name: 'Missile', key: 'Space', label: 'Space', count: () => G.mis, max: () => G.misMax, load: () => G.misT, fire: fireMissile },
  { id: 'rock', name: 'Rockets', key: 'KeyR', label: 'R', count: () => G.rock, max: () => G.rockMax, load: () => G.rockT, fire: fireRockets },
  { id: 'bomb', name: 'Bomb', key: 'KeyB', label: 'B', count: () => G.bomb, max: () => G.bombMax, load: () => G.bombT, fire: dropBomb },
  { id: 'fl', name: 'Flares', key: 'KeyF', label: 'F', count: () => G.fl, max: () => G.flMax, load: () => G.flT, fire: popFlares },
];
const bombs = [], flares = [], w1 = V(), w2 = V(), w3 = V();
const GUNV = 430, GUNR = 620, LOCKR = 950;                            // cannon round speed and reach, missile lock reach
const hard = (x, y, z) => w1.set(x, y, z).applyQuaternion(D.q).add(D.p); // a point on the aircraft, in the world. w1 is reused: clone to keep it

/* ---------- aiming ---------- */
// The unit nearest the nose within a cone, weighing vehicles above people.
function ahead(reach, cone, men) {
  let best = null, score = cone;
  for (const u of units) {
    if (u.veil > 0) continue; const d = w2.set(u.x, u.y + 2, u.z).sub(D.p).length(); if (d > reach) continue;
    const s = Math.acos(clamp(w2.dot(D.f) / d, -1, 1)) + (KIND[u.k].man ? men : 0) + u.inb * .15; if (s < score) { score = s; best = u; }
  }
  return best;
}
const lockTarget = () => mode === 'top' ? (sight.lock && sight.lock.on ? sight.lock : null) : ahead(LOCKR, .42, .1); // what a missile would go for. aim.js decides in the mode seen from above
function lead(u, speed, out) { const t = w2.set(u.x, u.y, u.z).sub(D.p).length() / speed; return out.set(u.x + Math.sin(u.yaw) * u.v * t, u.y + (KIND[u.k].man ? 1.6 : 2), u.z + Math.cos(u.yaw) * u.v * t); }
let gunMark = null;                                                   // the unit the cannon is helped toward
const bombPoint = V();                                                // where a bomb dropped now would land
function stepAim(dt) {
  if (mode === 'top' && state === 'play') return topAim(dt);
  gunMark = ahead(GUNR, .075, .01);
  aim.copy(D.p); for (let d = 0; d < GUNR; d += 14) { aim.addScaledVector(D.f, 14); if (aim.y < groundY(aim.x, aim.z)) break; }
  bombPoint.copy(D.p); w3.copy(D.v); for (let i = 0; i < 160 && bombPoint.y > groundY(bombPoint.x, bombPoint.z); i++) { w3.y -= GRAV * .06; bombPoint.addScaledVector(w3, .06); }
}

/* ---------- firing: each returns false when it can't ---------- */
function fireMissile() {
  if (!ready() || G.mis < 1) return false;
  G.mis--; const t = lockTarget(); if (t) t.inb++;
  missiles.push({ side: 'me', p: hard((G.mis % 2 ? 1 : -1) * plane.span * .22, -.8, 0).clone(), v: D.v.clone().addScaledVector(D.u, -6), t, aim: aim.clone(), life: 7, sp: D.sp }); snd.whoosh(); return true;
}
const salvo = { n: 0, t: 0 };
function fireRockets() { if (!ready() || G.rock < 1) return false; G.rock--; salvo.n = 8; salvo.t = 0; return true; }
const gBomb = merge([[cyl(.55, .55, 2.4), 0x5e6246, [0, 0, 0], [H, 0, 0]], [ball(.55), 0x5e6246, [0, 0, 1.2]], [box(1.7, .1, .7), 0x24241f, [0, 0, -1.3]], [box(.1, 1.7, .7), 0x24241f, [0, 0, -1.3]]]);
function dropBomb() {
  if (!ready() || G.bomb < 1) return false;
  G.bomb--; const p = hard(0, -1.4, 0).clone(), m = mesh(gBomb, mCold); m.position.copy(p); scene.add(m); bombs.push(mode === 'top' ? { p, v: throwBomb(p), g: FALL.g, m } : { p, v: D.v.clone(), g: GRAV, m }); snd.drop(); return true;
}
function popFlares() {
  if (!ready() || G.fl < 1) return false;
  G.fl--; snd.flare(); const pack = [];
  for (let i = 0; i < 10; i++) pack.push({ p: D.p.clone(), v: D.v.clone().multiplyScalar(.55).addScaledVector(D.r, (i - 4.5) * 5).addScaledVector(D.u, R(-10, 4)), t: 3 });
  flares.push(...pack); for (const m of missiles) if (m.side === 'foe' && !m.decoy) m.decoy = pick(pack);
  return true;
}
function launchSam(p, opt = {}) { missiles.push({ side: 'foe', p: p.clone(), v: V(0, 40, 0), life: 9, sp: 40, dmg: 30, ...opt }); snd.whoosh(loud(p)); } // an enemy fires a homing missile at the player
const samInbound = () => ready() && missiles.some(m => m.side === 'foe' && !m.decoy && !m.lost);
// An enemy rocket in the mode seen from above. It flies to where the aircraft will be, brakes in tight turns and hits whoever ignores it.
// Flares draw it away. A sharp turn at the last moment makes it overshoot: then it has lost the aircraft and burns out.
const HUNT = { fast: 138, acc: 80, turn: 2.7, late: 1, reach: 7, close: 62 }; // speed, how fast it gets there, radians per second far away and close by, how near counts as a hit, what close by means
function hunt(m, dt) { // returns true when the rocket is gone
  const free = m.lost || G.dead && !m.decoy, d = w1.copy(m.decoy ? m.decoy.p : D.p).sub(m.p), l = d.length();
  if (!free && !m.decoy && D.rolling > .2 && l < 110) { m.lost = true; m.life = Math.min(m.life, .7); } // a dash at the right moment shakes it off
  else if (!free) {
    if (!m.decoy) d.addScaledVector(D.v, Math.min(1.1, l / m.sp)); d.normalize(); const v = m.v.normalize(), c = clamp(v.dot(d), -1, 1), off = Math.acos(c), most = (l < HUNT.close && !m.decoy ? HUNT.late : HUNT.turn) * dt;
    m.sp = Math.min(HUNT.fast * lerp(.5, 1, clamp(c * 1.4, 0, 1)), m.sp + HUNT.acc * dt); if (off > .001) v.lerp(d, Math.min(1, most / off)).normalize(); v.multiplyScalar(m.sp);
    // the nearest the two come during this step
    const rx = m.v.x - (m.decoy ? 0 : D.v.x), ry = m.v.y - (m.decoy ? 0 : D.v.y), rz = m.v.z - (m.decoy ? 0 : D.v.z), to = m.decoy ? m.decoy.p : D.p, gx = to.x - m.p.x, gy = to.y - m.p.y, gz = to.z - m.p.z, t = clamp((gx * rx + gy * ry + gz * rz) / (rx * rx + ry * ry + rz * rz + 1e-6), 0, dt);
    const near = Math.hypot(gx - rx * t, gy - ry * t, gz - rz * t);
    if (near < HUNT.reach) { m.p.copy(to); blast(m.p, m.decoy ? 6 : 9); if (!m.decoy) hitDrone(m.dmg, w2.copy(m.p).sub(m.v)); return true; }
    if (!m.decoy && (m.best = Math.min(m.best ?? 1e9, near)) < HUNT.close && near > m.best + 4) { m.lost = true; m.life = Math.min(m.life, .7); }
  }
  m.p.addScaledVector(m.v, dt); trail(m.p, 'sam', dt); if (m.life > 0 && m.p.y > groundY(m.p.x, m.p.z) + .5) return false;
  blast(m.p, 6); return true;
}

/* ---------- every frame ---------- */
function stepWeapons(dt) {
  stepAim(dt);
  if (state === 'play') {
    G.home = dist(D.p, BASE) < BASE.r && D.alt < 160; const k = G.home ? 5 : 1; if (G.home && !G.dead) G.hull = Math.min(G.hullMax, G.hull + 14 * dt);
    for (const n of ['mis', 'rock', 'bomb', 'fl']) { if (G[n] >= G[n + 'Max']) G[n + 'T'] = 0; else if ((G[n + 'T'] += dt * k / G[n + 'Rate']) >= 1) { G[n]++; G[n + 'T'] = 0; } }
    G.gunT -= dt; const firing = input.fire && !G.jam && !G.dead;
    if (firing && G.gunT <= 0) {
      G.gunT = .07; G.heat += .02 * G.cool; if (G.heat >= 1) { G.heat = 1; G.jam = true; }
      const p = hard(R(-.4, .4), -.7, plane.len * .5).clone(), to = mode === 'top' ? w3.copy(aim) : gunMark ? lead(gunMark, GUNV, w3) : w3.copy(D.p).addScaledVector(D.f, GUNR), v = to.clone().sub(p).setLength(GUNV); v.x += R(-3, 3); v.y += R(-3, 3); v.z += R(-3, 3);
      addShot({ p, v, life: GUNR / GUNV, dmg: G.gun, side: 'me', kind: 'gun' }); G.fired++; muzzle(p, D.h, 1); snd.gun();
    } else if (!firing) { G.heat = Math.max(0, G.heat - dt * (G.jam ? .5 : .6)); if (G.heat <= .02) G.jam = false; }
    if (salvo.n && !G.dead && (salvo.t -= dt) <= 0) { salvo.t = .07; salvo.n--; const p = hard((salvo.n % 2 ? 1 : -1) * plane.span * .3, -.8, 1).clone(), v = (mode === 'top' ? aimFor(230, V()) : aim.clone()).sub(p).setLength(230); v.x += R(-9, 9); v.y += R(-4, 4); v.z += R(-9, 9); addShot({ p, v, life: 4, dmg: 60, side: 'me', kind: 'rocket' }); snd.whoosh(.6); }
  }
  for (const s of shots) if (s.kind === 'rocket') trail(s.p, 'missile', dt);
  for (let i = missiles.length; i--;) {
    const m = missiles[i], foe = m.side === 'foe'; m.life -= dt; let end = m.life <= 0; if (foe && mode === 'top') { if (hunt(m, dt)) missiles.splice(i, 1); continue; }
    if (m.t && m.t.on) m.aim.set(m.t.x, m.t.y + 2, m.t.z);
    const to = foe ? (m.decoy ? m.decoy.p : G.dead ? null : D.p) : m.aim; m.sp = Math.min(foe ? 158 : 260, m.sp + dt * (foe ? 70 : 190));
    if (to) { const d = w1.copy(to).sub(m.p), l = d.length(); d.setLength(m.sp); m.v.lerp(d, ease(foe ? (D.rolling && l < 130 ? .1 : 1.5) : 5, dt)).setLength(m.sp); if (l < Math.max(4, m.sp * dt)) end = true; }
    m.p.addScaledVector(m.v, dt); if (m.p.y < groundY(m.p.x, m.p.z) + .5) end = true;
    trail(m.p, foe ? 'sam' : 'missile', dt);
    if (end) { if (foe) { blast(m.p, 7); jolt(m.p, 7); if (!m.decoy && m.p.distanceTo(D.p) < 12) hitDrone(m.dmg, m.p); } else { if (m.t) m.t.inb--; explode(m.p, 13, 150); } missiles.splice(i, 1); }
  }
  if (samInbound()) snd.alarm();
  for (let i = bombs.length; i--;) {
    const b = bombs[i]; b.v.y -= b.g * dt; b.p.addScaledVector(b.v, dt); b.m.position.copy(b.p); b.m.lookAt(w1.copy(b.p).add(b.v));
    if (b.p.y <= groundY(b.p.x, b.p.z) + .5) { scene.remove(b.m); bombs.splice(i, 1); explode(b.p, G.bombR, 330); }
  }
  for (let i = flares.length; i--;) { const f = flares[i]; f.t -= dt; f.v.y -= 9 * dt; f.v.multiplyScalar(Math.exp(-.8 * dt)); f.p.addScaledVector(f.v, dt); trail(f.p, 'flare', dt); if (f.t < 0) flares.splice(i, 1); }
}

/* ---------- damage ---------- */
// A blast by the player at p: radius r, damage dmg at the centre.
function explode(p, r, dmg) {
  blast(p, r); if (p.y - groundY(p.x, p.z) < r * .5) scorch(p.x, p.z, r * .5);
  for (const u of [...units]) { const d = Math.hypot(u.x - p.x, u.y + 1.5 - p.y, u.z - p.z) - u.r; if (d < r) hurt(u, dmg * (d <= 0 ? 1 : lerp(1, .35, d / r)), 'blast'); }
  pushBlast(p, r, dmg);
}
function hurt(u, dmg, by) { // by: 'gun' | 'blast' | 'ally'. Armour only helps against the cannon.
  if (!u.on) return; u.hp -= dmg * (by === 'gun' ? KIND[u.k].armor : 1); u.hitT = 1.6; if (by !== 'ally') seen.hit = time; if (u.hp <= 0) kill(u, by);
}
// physics.js reports what a bullet or shell ran into: 'drone', 'unit' with the unit, 'house' with the house, or 'ground'.
function shotHit(s, what, target) {
  if (what === 'drone') return hitDrone(s.dmg, w1.copy(s.p).addScaledVector(s.v, -1));
  if (s.kind === 'rocket') return explode(s.p, 9, s.dmg);
  if (s.kind === 'shell') { blast(s.p, 6); if (s.side === 'foe') { if (s.p.z > FRONT - 45) hitBase(s.dmg); } else for (const u of [...units]) if (dist(u, s.p) < u.r + 5) hurt(u, s.dmg, 'ally'); return; }
  if (what === 'house') { sparks(s.p, 1); return hitHouse(target, s.dmg * .5); }
  let hit = target; if (target) hurt(target, s.dmg, s.side === 'ally' ? 'ally' : 'gun');
  for (const u of [...units]) if (u !== target && KIND[u.k].man && dist(u, s.p) < 3.4 && Math.abs(u.y - s.p.y) < 4) { hurt(u, s.dmg * .7, 'gun'); hit = u; } // rounds throw splinters
  if (what === 'ground') dirt(s.p.x, s.p.z); if (hit) { if (s.side === 'me') G.hits++; if (!KIND[hit.k].man) sparks(s.p, 2); }
}
function hitDrone(d, from) { // from: any point back toward the attacker
  if (!ready() || G.safe > 0) return;
  seen.hurt = time; if (from) seen.from.copy(from); G.hull -= d; addShake(d * .03); snd.hit(); sparks(D.p, 3); if (G.hull <= 0) droneDown();
}
function hitBase(d) { if (state !== 'play') return; G.base = Math.max(0, G.base - d); if (G.base <= 0) finish(false, 'The line has fallen'); }

/* ---------- refits: one of three between waves of an endless mission ---------- */
// { kind, name, text, take(G), when(G) }: kind groups them for the player; when is optional and hides a refit that would be no use.
const UPS = [
  { kind: 'Cannon', name: 'Heavier rounds', text: 'Cannon damage up 35%', take: g => g.gun *= 1.35 },
  { kind: 'Cannon', name: 'Cooling jacket', text: 'Cannon heats 25% slower', take: g => g.cool *= .75 },
  { kind: 'Missile', name: 'Extra rail', text: 'Carry two more missiles', take: g => g.misMax += 2 },
  { kind: 'Missile', name: 'Fast loader', text: 'Missiles reload 25% faster', take: g => g.misRate *= .75 },
  { kind: 'Rockets', name: 'Extra pod', text: 'Carry one more rocket salvo', take: g => g.rockMax++, when: g => g.rockMax < 7 },
  { kind: 'Bomb', name: 'Bigger bomb', text: 'Blast radius up 25%', take: g => g.bombR *= 1.25, when: g => g.bombR < 60 },
  { kind: 'Drone', name: 'Composite hull', text: '30 more hull strength', take: g => g.hullMax += 30 },
  { kind: 'Flares', name: 'Flare pack', text: 'Carry two more flares', take: g => g.flMax += 2, when: g => g.flMax < 9 },
  { kind: 'Base', name: 'Engineers', text: 'Repair the line by 35%', take: g => g.base = Math.min(100, g.base + 35), when: g => g.base < 80 },
  { kind: 'Drone', name: 'Spare aircraft', text: 'One more aircraft in reserve', take: g => g.lives++, when: g => g.lives < 3 },
];
onReset(() => { for (const b of bombs) scene.remove(b.m); bombs.length = flares.length = missiles.length = salvo.n = 0; });
