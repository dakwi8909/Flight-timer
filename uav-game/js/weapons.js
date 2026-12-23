'use strict';
// The player's weapons, enemy guided missiles, damage, and the refits offered between waves.

addState({
  gun: 1, cool: 1, heat: 0, jam: false, gunT: 0,                      // cannon: damage factor, heating factor, heat 0..1, overheated, time to next round
  mis: 4, misMax: 4, misRate: 3.6, misT: 0,                           // guided missiles: count, most, seconds to reload one, progress 0..1
  bomb: 1, bombMax: 1, bombRate: 13, bombT: 0, bombR: 11,
  fl: 3, flMax: 3, flRate: 7, flT: 0,
  home: false,                                                        // over the base: repairing and rearming
  fired: 0, hits: 0,                                                  // cannon rounds, for the accuracy on the end screen
});

// The buttons on screen and their keys. ui.js builds itself from this list, in this order.
const ARMS = [
  { id: 'mis', name: 'Missile', key: 'Space', label: 'Space', count: () => G.mis, max: () => G.misMax, load: () => G.misT, fire: fireMissile },
  { id: 'bomb', name: 'Bomb', key: 'KeyE', label: 'E', count: () => G.bomb, max: () => G.bombMax, load: () => G.bombT, fire: dropBomb },
  { id: 'fl', name: 'Flares', key: 'KeyF', label: 'F', count: () => G.fl, max: () => G.flMax, load: () => G.flT, fire: popFlares },
];
const bombs = [], flares = [];
const nose = (side = 0) => V(D.p.x + Math.sin(D.h) * 2 + Math.cos(D.h) * side, D.p.y - .5, D.p.z + Math.cos(D.h) * 2 - Math.sin(D.h) * side); // where rounds leave the drone

/* ---------- aiming ---------- */
function lockTarget() { // the unit a missile would go for: near the crosshair, vehicles first, not already targeted
  let best = null, bd = touch ? 26 : 13;
  for (const u of units) { if (u.veil > 0) continue; const d = dist(u, aim) + (KIND[u.k].man ? 7 : 0) + u.inb * 9; if (d < bd) { bd = d; best = u; } }
  return best;
}

/* ---------- firing: each returns false when it can't ---------- */
function fireMissile() {
  if (!ready() || G.mis < 1) return false;
  G.mis--; const t = lockTarget(); if (t) t.inb++;
  missiles.push({ side: 'me', p: nose(G.mis % 2 ? 2 : -2), v: V(Math.sin(D.h) * 16, -3, Math.cos(D.h) * 16), t, aim: aim.clone(), life: 5, sp: 16 }); snd.whoosh(); return true;
}
const gBomb = merge([[cyl(.4, .4, 1.6), 0x5e6246, [0, 0, 0], [H, 0, 0]], [ball(.4), 0x5e6246, [0, 0, .8]], [box(1.2, .08, .5), 0x24241f, [0, 0, -.9]], [box(.08, 1.2, .5), 0x24241f, [0, 0, -.9]]]);
function dropBomb() {
  if (!ready() || G.bomb < 1) return false;
  G.bomb--; const p = nose(), t = 1.15, m = mesh(gBomb, mCold); m.position.copy(p); scene.add(m);
  bombs.push({ p, v: V((aim.x - p.x) / t, -2, (aim.z - p.z) / t), g: (p.y - 2 * t) * 2 / t / t, m }); snd.drop(); return true;
}
function popFlares() {
  if (!ready() || G.fl < 1) return false;
  G.fl--; snd.flare(); const pack = [];
  for (let i = 0; i < 8; i++) { const a = D.h + Math.PI + (i - 3.5) * .42; pack.push({ p: D.p.clone(), v: V(Math.sin(a) * 13, R(1, 4), Math.cos(a) * 13), t: 2.6 }); }
  flares.push(...pack); for (const m of missiles) if (m.side === 'foe' && !m.decoy) m.decoy = pick(pack);
  return true;
}
function launchSam(p, opt = {}) { missiles.push({ side: 'foe', p: p.clone(), v: V(0, 9, 0), life: 6, sp: 9, dmg: 27, ...opt }); snd.whoosh(loud(p)); } // an enemy fires a homing missile at the drone
const samInbound = () => ready() && missiles.some(m => m.side === 'foe' && !m.decoy);

/* ---------- every frame ---------- */
function stepWeapons(dt) {
  if (state === 'play') {
    G.home = Math.hypot(D.p.x, D.p.z - BASEZ) < 26; const k = G.home ? 3.5 : 1;
    if (G.home && !G.dead) G.hull = Math.min(G.hullMax, G.hull + 14 * dt);
    for (const n of ['mis', 'bomb', 'fl']) { if (G[n] >= G[n + 'Max']) G[n + 'T'] = 0; else if ((G[n + 'T'] += dt * k / G[n + 'Rate']) >= 1) { G[n]++; G[n + 'T'] = 0; } }
    G.gunT -= dt; const firing = input.fire && !G.jam && !G.dead;
    if (firing && G.gunT <= 0) {
      G.gunT = .085; G.heat += .03 * G.cool; if (G.heat >= 1) { G.heat = 1; G.jam = true; }
      const p = nose(R(-.4, .4)), v = V(aim.x + R(-.9, .9), .6, aim.z + R(-.9, .9)).sub(p).setLength(115);
      addShot({ p, v, life: 1.5, dmg: 13 * G.gun, side: 'me', kind: 'gun' }); G.fired++; muzzle(p, D.h, 1); snd.gun();
    } else if (!firing) { G.heat = Math.max(0, G.heat - dt * (G.jam ? .5 : .62)); if (G.heat <= .02) G.jam = false; }
  }
  for (let i = missiles.length; i--;) {
    const m = missiles[i], foe = m.side === 'foe'; m.life -= dt; let end = m.life <= 0;
    if (m.t && m.t.on) m.aim.set(m.t.x, 1, m.t.z);
    const to = foe ? (m.decoy ? m.decoy.p : G.dead ? null : D.p) : m.aim;
    m.sp = Math.min(foe ? 31 : 62, m.sp + dt * (foe ? 14 : 75));
    if (to) { const d = p2.copy(to).sub(m.p), l = d.length(); d.setLength(m.sp); m.v.lerp(d, ease(foe ? 2.3 : 8, dt)).setLength(m.sp); if (l < 2) end = true; }
    m.p.addScaledVector(m.v, dt); if (m.p.y < .4) { m.p.y = .4; end = true; }
    trail(m.p, foe ? 'sam' : 'missile', dt);
    if (end) { if (foe) { blast(m.p, 2.8); if (!m.decoy && m.p.distanceTo(D.p) < 3.4) hitDrone(m.dmg, m.p); } else { if (m.t) m.t.inb--; explode(m.p, 5.5, 145); } missiles.splice(i, 1); }
  }
  if (samInbound()) snd.alarm();
  for (let i = bombs.length; i--;) {
    const b = bombs[i]; b.v.y -= b.g * dt; b.p.addScaledVector(b.v, dt); b.m.position.copy(b.p); b.m.lookAt(p2.copy(b.p).add(b.v));
    if (b.p.y <= .5) { b.p.y = .5; scene.remove(b.m); bombs.splice(i, 1); explode(b.p, G.bombR, 280); }
  }
  for (let i = flares.length; i--;) { const f = flares[i]; f.t -= dt; f.v.y -= 5 * dt; f.v.multiplyScalar(Math.exp(-.7 * dt)); f.p.addScaledVector(f.v, dt); trail(f.p, 'flare', dt); if (f.t < 0) flares.splice(i, 1); }
}

/* ---------- damage ---------- */
// A blast by the player at p: radius r, damage dmg at the centre.
function explode(p, r, dmg) {
  blast(p, r); scorch(p.x, p.z, r * .55);
  for (const u of [...units]) { const d = Math.hypot(u.x - p.x, u.z - p.z) - u.r; if (d < r) hurt(u, dmg * (d <= 0 ? 1 : lerp(1, .35, d / r)), 'blast'); }
  pushBlast(p, r, dmg);
}
function hurt(u, dmg, by) { // by: 'gun' | 'blast' | 'ally'. Armour only helps against the cannon.
  if (!u.on) return; u.hp -= dmg * (by === 'gun' ? KIND[u.k].armor : 1); u.hitT = 1.6; if (by !== 'ally') seen.hit = time; if (u.hp <= 0) kill(u, by);
}
// physics.js reports what a bullet or shell ran into: 'drone', 'base', 'ground', or 'house' with the house as target.
function shotHit(s, what, target) {
  if (what === 'drone') return hitDrone(s.dmg, V().copy(s.p).addScaledVector(s.v, -1));
  if (what === 'house') { sparks(s.p, 1); return hitHouse(target, s.dmg * .5); }
  if (what === 'base') { blast(s.p, 3.4); return hitBase(s.dmg); }
  const reach = s.side === 'ally' ? 2.5 : 1.35; let hit = false;
  for (const u of [...units]) if (Math.hypot(u.x - s.p.x, u.z - s.p.z) < u.r * .85 + reach) { hurt(u, s.dmg, s.side === 'ally' ? 'ally' : 'gun'); hit = true; }
  if (s.side === 'ally') blast(s.p, 2.6); else { dirt(s.p.x, s.p.z); if (hit) { G.hits++; sparks(s.p, 2); } }
}
function hitDrone(d, from) { // from: any point back toward the attacker
  if (!ready() || G.safe > 0) return;
  seen.hurt = time; if (from) seen.from.copy(from);
  G.hull -= d; addShake(d * .035); snd.hit(); sparks(D.p, 4); if (G.hull <= 0) droneDown();
}
function hitBase(d) { if (state !== 'play') return; G.base = Math.max(0, G.base - d); if (G.base <= 0) finish('The base has fallen'); }

/* ---------- refits: one of three after each wave ---------- */
// { kind, name, text, take(G), when(G) }: kind groups them for the player; when is optional and hides a refit that would be no use.
const UPS = [
  { kind: 'Cannon', name: 'Heavier rounds', text: 'Cannon damage up 35%', take: g => g.gun *= 1.35 },
  { kind: 'Cannon', name: 'Cooling jacket', text: 'Cannon heats 25% slower', take: g => g.cool *= .75 },
  { kind: 'Missile', name: 'Extra rail', text: 'Carry one more missile', take: g => g.misMax++ },
  { kind: 'Missile', name: 'Fast loader', text: 'Missiles reload 25% faster', take: g => g.misRate *= .75 },
  { kind: 'Bomb', name: 'Bigger bomb', text: 'Blast radius up 25%', take: g => g.bombR *= 1.25, when: g => g.bombR < 20 },
  { kind: 'Bomb', name: 'Second bomb', text: 'Carry one more bomb', take: g => g.bombMax++, when: g => g.bombMax < 4 },
  { kind: 'Drone', name: 'Composite hull', text: '30 more hull strength', take: g => g.hullMax += 30 },
  { kind: 'Flares', name: 'Flare pack', text: 'Carry two more flares', take: g => g.flMax += 2, when: g => g.wave > 1 && g.flMax < 9 },
  { kind: 'Base', name: 'Engineers', text: 'Repair the base by 35%', take: g => g.base = Math.min(100, g.base + 35), when: g => g.base < 80 },
  { kind: 'Drone', name: 'Spare drone', text: 'One more drone in reserve', take: g => g.lives++, when: g => g.lives < 3 },
];
function rearm() { Object.assign(G, { hull: G.hullMax, mis: G.misMax, bomb: G.bombMax, fl: G.flMax, misT: 0, bombT: 0, flT: 0, heat: 0, jam: false }); } // a fresh drone or a new wave
onReset(() => { for (const b of bombs) scene.remove(b.m); bombs.length = flares.length = missiles.length = 0; });
