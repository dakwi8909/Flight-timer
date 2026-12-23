'use strict';
// The player's weapons, enemy guided missiles, damage, and the refits offered between waves of an endless mission.
// Other files use LOADOUT and the names handed out on the line "const { ARMS, ..."; the rest is private to this file.

/* ---------- every number worth tuning ---------- */
// Distances in game units (a tank is about 9 long), times in seconds, spread in radians. KIND in enemies.js holds each unit's hit points and armour.
const LOADOUT = {
  // The cannon of each aircraft; damage per round is in PLANES. gap: between rounds. burst: how long it can fire before it overheats. vent: how long it then stays locked. tight, wide: spread, cold and hot. kick: how it shakes the view.
  guns: {
    kestrel: { gap: .075, burst: 4.6, vent: 2, tight: .004, wide: .01, kick: .16 },
    heron: { gap: .1, burst: 6.5, vent: 1.8, tight: .003, wide: .008, kick: .13 },
    shrike: { gap: .062, burst: 3.2, vent: 2.3, tight: .005, wide: .012, kick: .26 },
    swift: { gap: .055, burst: 4, vent: 1.8, tight: .005, wide: .012, kick: .14 },
  },
  reload: { kestrel: [7, 12, 20, 9], heron: [5.5, 14, 18, 8], shrike: [9, 9, 20, 9], swift: [6.5, 14, 24, 7] }, // seconds for one missile, rocket salvo, bomb, flare pack
  // The two ways to play differ in how easy it is to hit, so each has its own numbers.
  flight: {
    racks: 1,                                                          // reload times are multiplied by this
    gun: { dmg: 1, heat: 1, people: 1.5, splash: 5, spread: 1, reach: 620, near: 3, help: [.012, .034], helpTouch: [.035, .105] },   // people: factor against them. splash: how far splinters reach. near: a round that passes a person this close goes off there. help: it bends fully onto a target this close to the crosshair, not at all beyond the second number
    mis: { drop: .16, climb: .5, loft: .16, speed: 300, push: 260, turn: 1.9, harder: 5, hop: 70 }, // falls off its rail, climbs a little, turns ever harder. hop: how far it looks for another target when its own is gone
    rock: { speed: 300, spread: .02 },
    sam: { speed: 165, push: 150, boost: .22, tip: .7, agile: 4, turn: .6, stiff: .5, fuse: 6, life: 7, read: .5, shake: .4 }, // read: this many seconds before impact it settles on the turn it sees. Changing that turn or the climb by more than shake (share of the hardest turn) after that makes it miss; turning earlier does not
  },
  top: {
    racks: 1.5,
    gun: { dmg: .46, heat: 1.35, people: 1.1, splash: 2.4, spread: 3.6, reach: 620, near: 0 },                                           // where it points is decided in aim.js
    mis: { drop: .12, climb: .3, loft: .3, speed: 190, push: 210, turn: 5, harder: 14, hop: 45 },
    rock: { speed: 210, spread: .09 },
    sam: { speed: 118, push: 120, boost: .2, tip: .7, agile: 6, turn: .5, stiff: .8, fuse: 5, life: 6 },
  },
  gun: { speed: 430, edge: .6, scare: 11, rear: 1.15, side: .75, front: .5 },  // edge: share of the damage at the end of the splash. Heavy armour is thin behind and on top, thick in front
  mis: { dmg: 260, splash: 32, r: 9, edge: .3, look: 13 },             // dmg is for the target, splash for whoever stands near it
  rock: { dmg: 46, r: 9, edge: .4, armour: .4 },                       // armour: share of the damage that gets through the thickest
  bomb: { dmg: 330, edge: .35, shock: .006, near: 1.7, sting: 30 },    // shock: seconds the blast takes per unit. near: in 'flight', closer than this many radii it also hurts the aircraft, by up to sting
  sam: { dmg: 33 },
  flare: { n: 10, burn: 3, fool: 1.1, late: .28 },                     // flares also catch missiles launched up to fool seconds later, but not one that arrives within late
  lock: { time: .5, cone: .36, touch: .42, reach: 950 },               // a missile locks on after this long
  soak: { small: 14, smallBack: 13, big: 60, bigBack: 25 },            // most hull the aircraft can lose at once and how fast that room returns: bullets, missiles
  boss: { mis: .5, rock: .4, bomb: .6, other: .6 },                    // the share of each blast that a siege tank feels
};

addState({
  // Loaded from the aircraft by armFrom(), changed by refits. Flags are 0 until fitted.
  gun: 12, cool: 1, gunAir: 0, gunCore: 0, gunVent: 0, gunSteady: 0,                  // cannon: damage per round, heating as a factor
  mis: 6, misMax: 6, misRate: 7, misT: 0, misTwin: 0, misChain: 0, misWide: 0,        // for each weapon: count, most, seconds to reload one, progress 0..1
  rock: 3, rockMax: 3, rockRate: 12, rockT: 0, rockN: 8, rockFire: 0, rockSeek: 0,
  bomb: 2, bombMax: 2, bombRate: 20, bombT: 0, bombR: 34, bombSplit: 0,
  fl: 4, flMax: 4, flRate: 9, flT: 0, flAuto: 0, flTurn: 0, flLong: 1,
  plating: 1, patch: 0, crew: 1, walls: 1,                                            // share of bullet damage taken, hull back per vehicle, speed of the ground crew, share of damage the trench line takes
  heat: 0, jam: false, gunT: 0,                                                       // cannon heat 0..1, overheated, time to the next round
  home: false,                                                                        // over the airfield: repairing and rearming
  fired: 0, hits: 0,                                                                  // cannon rounds, for the accuracy on the end screen
});

let gunMark = null;                                                   // the unit the cannon is helped toward
const bombPoint = V();                                                // where a bomb dropped now would land
const GUNV = LOADOUT.gun.speed, GUNR = LOADOUT.flight.gun.reach;     // speed and reach of a cannon round, used by aim.js and ui.js
const seeker = { u: null, t: 0 };                                     // what the missile seeker looks at in 'flight', and how far the lock has come, 0..1
const { ARMS, UPS, bombs, flares, armFrom, rearm, lockTarget, bombClose, launchSam, samInbound, samTime, stepWeapons, explode, hurt, shotHit, hitDrone, hitBase, pickRefits, fireMissile, dropBomb } = (() => {
const { gun: GUN, mis: MIS, rock: ROCK, bomb: BOMB, sam: SAM, flare: FLARE, lock: LOCK, soak: SOAK, guns } = LOADOUT, now = () => LOADOUT[mode] || LOADOUT.flight;

function armFrom(p) { // load the aircraft's own numbers into the mission
  const [a, b, c, d] = (LOADOUT.reload[p.id] || LOADOUT.reload.kestrel).map(t => t * now().racks); Object.assign(G, { hullMax: p.hull, gun: p.gun, misMax: p.mis, rockMax: p.rock, bombMax: p.bomb, flMax: p.fl, misRate: a, rockRate: b, bombRate: c, flRate: d }); rearm();
}
function rearm() { Object.assign(G, { hull: G.hullMax, mis: G.misMax, rock: G.rockMax, bomb: G.bombMax, fl: G.flMax, misT: 0, rockT: 0, bombT: 0, flT: 0, heat: 0, jam: false }); }
// The buttons on screen and their keys. ui.js builds itself from this list, in this order.
const ARMS = [
  { id: 'mis', name: 'Missile', key: 'Space', label: 'Space', count: () => G.mis, max: () => G.misMax, load: () => G.misT, fire: fireMissile },
  { id: 'rock', name: 'Rockets', key: 'KeyR', label: 'R', count: () => G.rock, max: () => G.rockMax, load: () => G.rockT, fire: fireRockets },
  { id: 'bomb', name: 'Bomb', key: 'KeyB', label: 'B', count: () => G.bomb, max: () => G.bombMax, load: () => G.bombT, fire: dropBomb },
  { id: 'fl', name: 'Flares', key: 'KeyF', label: 'F', count: () => G.fl, max: () => G.flMax, load: () => G.flT, fire: popFlares },
];
const RACKS = ARMS.map(a => ({ n: a.id, max: a.id + 'Max', rate: a.id + 'Rate', t: a.id + 'T' }));

// In flight or burning. onReset empties all of these.
const bombs = [], flares = [], fires = [], late = [];
const to = V(), side = V(), dir = V(), spot = V(), back = V(), w1 = V(), w2 = V(), w3 = V(), far = V();   // scratch vectors
const isPerson = u => !!KIND[u.k].man, mid = u => u.y + (KIND[u.k].man ? 1.6 : 2);                       // height of a unit's middle
const hard = a => w1.set(a[0], a[1], a[2]).applyQuaternion(D.q).add(D.p);                                // a point on the aircraft, in the world. w1 is reused: clone to keep it
function lead(u, speed, out) { const t = out.set(u.x, u.y, u.z).sub(D.p).length() / speed; return out.set(u.x + Math.sin(u.yaw) * u.v * t, mid(u), u.z + Math.cos(u.yaw) * u.v * t); } // where to shoot so that it meets a moving unit
// Seconds until something at `from` moving at `speed` can meet a target at p with velocity v.
function meet(from, speed, p, v) {
  const x = p.x - from.x, y = p.y - from.y, z = p.z - from.z, a = v.x * v.x + v.y * v.y + v.z * v.z - speed * speed, b = x * v.x + y * v.y + z * v.z, c = x * x + y * y + z * z;
  const q = b * b - a * c; return a > -1 || q < 0 ? Math.sqrt(c) / speed : (-b - Math.sqrt(q)) / a;
}
// Turns m.v toward a point by at most rate radians a second and sets its length to m.sp.
function bend(m, point, rate, dt) {
  side.copy(point).sub(m.p).normalize(); dir.copy(m.v).normalize(); const step = rate * dt;
  if (dir.angleTo(side) > step) {
    side.addScaledVector(dir, -dir.dot(side)); if (side.lengthSq() < 1e-6) side.set(dir.z || 1, 0, -dir.x); // dead astern: either way round will do
    dir.multiplyScalar(Math.cos(step)).addScaledVector(side.normalize(), Math.sin(step));
  } else dir.copy(side);
  m.v.copy(dir).multiplyScalar(m.sp);
}
const plume = (o, kind, size, dt) => trail((o.tail ??= V()).copy(o.v).setLength(-size).add(o.p), kind, dt); // smoke and flame leave from the tail, so the body stays visible. effects.js tells trails apart by this object
const doomed = u => !KIND[u.k].boss && u.inb > 0;                     // a missile is on its way, and one is enough

/* ---------- aiming ---------- */
// Seen from above, aim.js decides: it writes aim, gunMark, bombPoint and sight. In flight the crosshair is the nose of the aircraft.
function stepAim(dt) {
  if (mode === 'top' && state === 'play') topAim(dt); else { flightAim(); bombT = fallTime(bombStart(), D.v, bombPoint); } stepLock(dt);
}
// The unit nearest the nose within a cone, weighing vehicles above people. keep: the one chosen before, which gets a head start so that nothing flickers.
function ahead(reach, cone, men, keep, head) {
  let best = null, score = cone;
  for (const u of units) {
    if (u.veil > 0) continue; const d = w2.set(u.x, mid(u), u.z).sub(D.p).length(); if (d > reach) continue; const a = Math.acos(clamp(w2.dot(D.f) / d, -1, 1)); if (a > cone) continue;
    const s = a + (KIND[u.k].man ? men : 0) + d / reach * cone * .2 - (u === keep ? head : 0) + (men > .05 ? u.inb * .12 + (doomed(u) ? 2 : 0) : 0); if (s < score) { score = s; best = u; }
  }
  return best;
}
function flightAim() {
  const reach = now().gun.reach; let a = 0, b = 0; gunMark = ahead(reach, touch ? .12 : .09, .01, gunMark, .012);
  while (b < reach) { a = b; b += 14; aim.copy(D.p).addScaledVector(D.f, b); if (aim.y < groundY(aim.x, aim.z)) { for (let i = 0; i < 5; i++) { const m = (a + b) / 2; aim.copy(D.p).addScaledVector(D.f, m); if (aim.y < groundY(aim.x, aim.z)) b = m; else a = m; } break; } }
}
let told = null, toneT = 0;
function stepLock(dt) { // the seeker settles on the best target in front of the nose
  toneT -= dt; if (mode === 'top' || !ready()) { seeker.u = null; seeker.t = 0; return; }
  const u = ahead(LOCK.reach, touch ? LOCK.touch : LOCK.cone, .1, seeker.u, .06); if (u !== seeker.u) { seeker.t = seeker.u && !seeker.u.on || seeker.warm > 0 ? .4 : 0; seeker.u = u; } seeker.warm -= dt; if (!u) { if (toneT < -1) told = null; return; }
  seeker.t = Math.min(1, seeker.t + dt / LOCK.time); if (seeker.t >= 1 && u !== told && toneT <= 0 && G.mis >= 1) { told = u; toneT = .4; snd.lock(); }
}
const lockTarget = () => { const u = mode === 'top' ? sight.lock : seeker.t >= 1 ? seeker.u : null; return u && u.on ? u : null; }; // what a missile would go for

/* ---------- cannon ---------- */
let barrel = 0;                                                       // which muzzle fires next
const buzz = a => { const s = typeof shake === 'number' ? shake : a; if (s < a) addShake(a - s); };       // a steady rattle that never builds up
// The way a round should leave from `from`: at the crosshair, bent gently toward a unit close to it. Rounds from both sides of the nose meet there.
function gunLine(from, speed, out) {
  if (mode === 'top') return (speed === GUNV ? out.copy(aim) : aimFor(speed, out)).sub(from).normalize();
  out.copy(aim).sub(from).normalize(); if (!gunMark) return out; const [near, off] = touch ? now().gun.helpTouch : now().gun.help;
  lead(gunMark, speed, far).sub(from).normalize(); const a = out.angleTo(far), k = 1 - smooth((a - near) / (off - near)); return out.lerp(far, k).normalize();
}
function scatter(v, spread) { const a = R(6.283), r = spread * Math.sqrt(R()); side.set(-v.z, 0, v.x).normalize(); back.crossVectors(side, v); return v.addScaledVector(side, Math.cos(a) * r).addScaledVector(back, Math.sin(a) * r).normalize(); }
function fireRound(g, offset) { // offset: seconds of flight to add, so that rounds are evenly spaced at any frame rate
  const M = now().gun, p = hard(mount.guns[barrel = (barrel + 1) % mount.guns.length]).clone(), v = V(); scatter(gunLine(p, GUN.speed, v), lerp(g.tight, g.wide, G.gunSteady ? 0 : G.heat ** 1.5) * M.spread).multiplyScalar(GUN.speed);
  muzzle(p, D.h, 1 + G.heat * .4); snd.gun(); buzz(g.kick); G.fired++;
  addShot({ p: p.addScaledVector(v, offset), v, o: p.clone(), life: M.reach / GUN.speed, dmg: G.gun * M.dmg, side: 'me', kind: 'gun' });
  if ((G.heat += g.gap / g.burst * G.cool * M.heat) >= 1) { G.heat = 1; G.jam = true; snd.empty(); }
}
function stepGun(dt) {
  const g = guns[plane.id] || guns.kestrel; G.gunT -= dt;
  if (input.fire && !G.jam && !G.dead) { while (G.gunT <= 0 && !G.jam) { fireRound(g, clamp(-G.gunT - dt, 0, .05)); G.gunT += g.gap; } return; }
  G.gunT = Math.max(0, G.gunT); G.heat = Math.max(0, G.heat - dt / (G.jam ? g.vent : g.vent * .85));
  if (G.jam) { if (!G.heat) G.jam = false; else if (!G.dead && outside.visible) burn(hard(mount.guns[0]), .3, dt); } // smoke from the muzzle until it has cooled down
}

/* ---------- guided missile ---------- */
function fireMissile() {
  if (!ready() || G.mis < 1) return false;
  snd.whoosh(); buzz(.3);
  for (let i = 0; i < (G.misTwin ? 2 : 1); i++) {
    const rail = (Math.ceil(G.mis) - 1 + i) % mount.mis.length, t = !i ? lockTarget() : mode === 'top' ? null : ahead(LOCK.reach, LOCK.cone, .1), v = D.v.clone().addScaledVector(D.u, -7); if (t) t.inb++; mount.fired(rail);
    missiles.push({ side: 'me', p: hard(mount.mis[rail]).clone(), v, sp: Math.max(20, D.sp), t, aim: t ? V(t.x, mid(t), t.z) : aim.clone(), age: i * -.09, life: 8, blind: !t });
  }
  G.mis--; seeker.warm = .3; return true;                             // the next lock comes sooner
}
function retarget(m) { // no target, or it is gone: take one close to where this missile is going, if there is one that needs it
  if (m.t) { m.t.inb--; m.t = null; } let near = now().mis.hop;
  for (const u of units) { if (u.veil > 0 || doomed(u)) continue; const d = Math.hypot(u.x - m.aim.x, u.y - m.aim.y, u.z - m.aim.z) + (isPerson(u) ? 14 : 0); if (d < near) { near = d; m.t = u; } }
  if (m.t) m.t.inb++;
}
function flyMissile(m, dt) { // returns true once it has gone off
  const M = now().mis; if ((m.age += dt) < M.drop) { m.v.y -= 30 * dt; m.p.addScaledVector(m.v, dt); return false; } // off the rail, motor still cold
  if (m.t && !m.t.on || m.blind && m.age > .5) { retarget(m); m.blind = false; }
  const u = m.t, sees = u && !(u.veil > 0); if (sees) m.aim.set(u.x, mid(u), u.z);                // hidden by smoke: it flies on to where it last saw the target
  const gap = m.p.distanceTo(m.aim); m.sp = Math.min(M.speed, m.sp + M.push * dt); if (gap < m.sp * dt + 3) { m.p.copy(m.aim); return missileHit(m); }
  to.copy(m.aim); if (sees) { const t = gap / m.sp; to.x += Math.sin(u.yaw) * u.v * t; to.z += Math.cos(u.yaw) * u.v * t; }
  to.y += clamp(1 - (m.age - M.drop) / M.climb, 0, 1) * gap * M.loft;                             // climbs first, then tips over into the dive
  bend(m, to, M.turn + Math.max(0, m.age - .4) * M.harder, dt); m.p.addScaledVector(m.v, dt); plume(m, 'missile', 2, dt); // turns ever harder, so it can't end up circling
  const y = groundY(m.p.x, m.p.z) + 1.5; if (m.p.y < y) { if (!u && gap > 25) { m.p.y = y; return missileHit(m); } m.p.y = y; } // skims over a hill in its way
  return (m.life -= dt) <= 0 && missileHit(m);
}
function missileHit(m) {
  let u = m.t; if (u) { u.inb--; if (Math.hypot(u.x - m.p.x, u.y - m.p.y, u.z - m.p.z) > u.r + 8) u = null; }
  if (!u) u = units.find(o => dist(o, m.p) < o.r + 2 && Math.abs(o.y - m.p.y) < 8);               // flew blind, but someone is standing there
  if (u) hurt(u, KIND[u.k].boss ? MIS.dmg : Math.max(MIS.dmg, u.hp), 'blast', 'mis');
  explode(m.p, G.misWide ? 17 : MIS.r, MIS.splash, 'mis', G.misWide ? 17 : MIS.look); return true;
}

/* ---------- rockets ---------- */
const salvo = { n: 0, t: 0, of: 1, turn: 0 };                         // rockets still in the pods, time to the next, size of the salvo, how its pattern is turned
function fireRockets() {
  if (!ready() || G.rock < 1) return false;
  G.rock--; if (!salvo.n) salvo.t = 0; salvo.n += G.rockN; salvo.of = G.rockN; salvo.turn = R(6.283); return true;
}
function stepSalvo(dt) {
  if (!salvo.n) return; if (G.dead) { salvo.n = 0; return; }
  salvo.t -= dt; while (salvo.n && salvo.t <= 0) { salvo.t += .07; launchRocket(--salvo.n % salvo.of); }
}
function launchRocket(i) { // each one aims when it leaves, so sweeping the crosshair paints a line
  const M = now().rock, p = hard(mount.pods[i % mount.pods.length]).clone(), v = gunLine(p, M.speed, V()), a = i * 2.4 + salvo.turn, r = M.spread * Math.sqrt((i + .5) / salvo.of);
  side.set(-v.z, 0, v.x).normalize(); back.crossVectors(side, v); v.addScaledVector(side, Math.cos(a) * r).addScaledVector(back, Math.sin(a) * r * (mode === 'top' ? 1 : .5)).normalize();
  if (G.rockSeek) { let u = null, near = .07; for (const o of units) { const d = lead(o, M.speed, far).sub(p).normalize().angleTo(v); if (d < near) { near = d; u = o; } } if (u) v.copy(lead(u, M.speed, far).sub(p).normalize()); }
  addShot({ p, v: v.multiplyScalar(M.speed), life: 3, dmg: ROCK.dmg, side: 'me', kind: 'rocket', fire: G.rockFire && i % 2 }); muzzle(p, D.h, 1); snd.whoosh(.5); buzz(.22);
}
function stepFire(f, dt) { // a burning patch
  burn(f, 2, dt); if ((f.tick -= dt) <= 0) {
    f.tick += .25; for (let i = units.length; i--;) { const u = units[i]; if (u && Math.hypot(u.x - f.x, u.z - f.z) < f.r + u.r * .5 && Math.abs(u.y - f.y) < 5) { hurt(u, isPerson(u) ? 6 : 4, 'fire'); if (u.on && isPerson(u)) startle(u, f); } }
  }
  return (f.t -= dt) <= 0;
}

/* ---------- bomb ---------- */
// Falls with the aircraft's speed; seen from above, aim.js throws it into its ring. The path is known when it is dropped, so bombPoint is exact.
const fallTo = (p, v, t, out, g = GRAV) => out.set(p.x + v.x * t, p.y + v.y * t - g * t * t / 2, p.z + v.z * t);
const landed = q => { if (q.y > 75) return false; const y = groundY(q.x, q.z); if (q.y <= y) return true; if (q.y > y + 14) return false; const h = houseAt(q.x, q.z); return !!h && q.y < h.y + h.h; };
function fallTime(p, v, out) { let a = 0, b = 0; while (b < 14) { a = b; b += .06; if (landed(fallTo(p, v, b, out))) break; } for (let i = 0; i < 7; i++) { const m = (a + b) / 2; if (landed(fallTo(p, v, m, out))) b = m; else a = m; } fallTo(p, v, b, out); return b; }
let bombT = 0;
const bombStart = () => { hard(mount.bomb.length ? mount.bomb[Math.max(0, Math.ceil(G.bomb) - 1) % mount.bomb.length] : [0, -1.4, 0]); return w1; };
const danger = d => mode === 'top' ? 0 : clamp(1 - d / (G.bombR * (G.bombSplit ? .67 : 1) * BOMB.near), 0, 1); // how hard a bomb at distance d hits the aircraft itself
const bombClose = () => danger(to.copy(D.p).addScaledVector(D.v, bombT).distanceTo(bombPoint)); // 0: a bomb dropped now is safe .. 1: far too low
function dropBomb() {
  if (!ready() || G.bomb < 1) return false;
  const p = bombStart().clone(), above = mode === 'top', at = bombPoint.clone(), v = above ? throwBomb(p) : D.v.clone(), g = above ? FALL.g : GRAV, T = above ? (v.y + Math.sqrt(v.y * v.y + 2 * g * Math.max(1, p.y - at.y))) / g : fallTime(p, v, at); G.bomb--; snd.drop();
  bombs.push({ p: p.clone(), o: p, v0: v, v: v.clone(), g, t: 0, T, to: at, r: G.bombR, dmg: BOMB.dmg, size: 1.25, mark: 1, split: G.bombSplit }); return true;
}
function fallBomb(b, dt) {
  b.t += dt; back.copy(b.p); fallTo(b.o, b.v0, Math.min(b.t, b.T), b.p, b.g); b.v.copy(b.p).sub(back);
  if (b.split && b.T - b.t < .55) { // opens on the way down: nine smaller ones over a wide patch
    for (let i = 0; i < 9; i++) { const a = i * 2.4, r = b.r * .85 * Math.sqrt((i + .3) / 9), at = V(b.to.x + Math.cos(a) * r, 0, b.to.z + Math.sin(a) * r), T = Math.max(.2, b.T - b.t) + i * .04; at.y = groundY(at.x, at.z); const v0 = at.clone().sub(b.p).divideScalar(T); v0.y += b.g * T / 2; bombs.push({ p: b.p.clone(), o: b.p.clone(), v0, v: v0.clone(), g: b.g, t: 0, T, to: at, r: b.r * .3, dmg: 190, size: .6 }); }
    sparks(b.p, 5); return true;
  }
  if (b.t < b.T) return false;
  b.p.copy(b.to); explode(b.p, b.r, b.dmg, 'bomb'); if (ready()) { const k = danger(b.p.distanceTo(D.p)) * (b.mark ? 1 : .15); if (k > .02) hitDrone(Math.min(k * BOMB.sting, G.hull - 5), b.p); } return true;
}

/* ---------- flares and enemy missiles ---------- */
let fooling = 0;                                                      // seconds that the last flares still catch new missiles
function popFlares() {
  if (!ready() || G.fl < 1) return false;
  G.fl--; snd.flare(); fooling = FLARE.fool * G.flLong;
  for (let i = 0; i < FLARE.n; i++) { // a fan to both sides that keeps up with the aircraft for a moment, so that it is seen from behind too
    const s = i % 2 ? 1 : -1, k = (i >> 1) / (FLARE.n / 2 - 1); flares.push({ p: D.p.clone().addScaledVector(D.r, s * plane.span * .15).addScaledVector(D.u, -.8), v: D.v.clone().multiplyScalar(lerp(.95, .7, k)).addScaledVector(D.r, s * lerp(34, 12, k)).addScaledVector(D.u, lerp(4, -12, k) + R(-2, 2)), t: FLARE.burn * R(.8, 1) });
  }
  return true;
}
function launchSam(p, opt = {}) { // an enemy fires a homing missile at the player. opt may hold dmg, v (the way it leaves) and life
  missiles.push({ side: 'foe', p: V().copy(p), v: V(0, 40, 0), from: V().copy(p), sp: 40, dmg: SAM.dmg, life: now().sam.life, age: 0, ...opt }); snd.whoosh(loud(p));
}
// Seconds until the nearest enemy missile arrives, 9 if there is none. In 'flight' the moment to turn hard or roll is from about .7 to .2.
const samTime = () => { let t = 9; if (ready()) for (const m of missiles) if (m.side === 'foe' && !m.decoy) t = Math.min(t, m.eta ?? 9); return t; };
const samInbound = () => { if (ready()) for (const m of missiles) if (m.side === 'foe' && !m.decoy) return true; return false; };
// A missile with a decoy is harmless: it goes for that point instead of the aircraft.
let pullX = 0, pullY = 0; const wasV = V();                           // how hard the aircraft pulls to its right and upward, in units per second squared
function feel(dt) { const k = ease(18, dt); pullX = lerp(pullX, ((D.v.z - wasV.z) * Math.sin(D.h) - (D.v.x - wasV.x) * Math.cos(D.h)) / dt, k); pullY = lerp(pullY, (D.v.y - wasV.y) / dt, k); wasV.copy(D.v); }
function lose(m) { m.decoy = { p: m.p.clone().addScaledVector(m.v, 2) }; m.life = Math.min(m.life, .9); }
function fool(m) {
  let near = 1e9; for (const f of flares) { const d = f.p.distanceToSquared(m.p); if (d < near) { near = d; m.decoy = f; } }
  if (!m.decoy) return lose(m); m.life = Math.min(m.life, 1.6); if (!G.flTurn) return;
  let u = null; near = 420; for (const o of units) { const d = dist(o, m.p) + (isPerson(o) ? 80 : 0) + (doomed(o) ? 300 : 0); if (d < near) { near = d; u = o; } }
  if (u) { u.inb++; Object.assign(m, { side: 'me', t: u, aim: V(u.x, mid(u), u.z), age: 1, life: 6, decoy: null, blind: false }); }  // it is ours now
}
function flySam(m, dt) { // returns true once it is gone
  const M = now().sam; m.age += dt; m.life -= dt; const gap = m.p.distanceTo(D.p), eta = m.eta = gap / Math.max(1, side.copy(m.v).sub(D.v).length()); // seconds to impact, if nothing changes
  if (!m.decoy) {
    if (!ready() || D.rolling > .1 && eta < 1.1) lose(m); else if (fooling > 0 && eta > FLARE.late) { fool(m); if (m.side === 'me') return false; }
    else if (G.flAuto && G.fl >= 1 && eta < .9) popFlares();
  }
  if (M.read && !m.decoy && eta < M.read) {
    if (!m.set) { m.set = true; m.px = pullX; m.py = pullY; }
    else if (Math.hypot(pullX - m.px, pullY - m.py) > M.shake * Math.max(D.sp, plane.speed * .7) * plane.turn) { lose(m); seen.dodge = time; snd.whoosh(.7); }
  }
  m.sp = Math.min(M.speed, m.sp + M.push * dt);
  if (m.decoy) to.copy(m.decoy.p); else {
    const t = Math.min(2.5, meet(m.p, M.speed, D.p, D.v)); to.copy(D.p).addScaledVector(D.v, t);
    if (M.read) { const k = Math.min(t, .8) ** 2 / 2, x = (m.set ? m.px : pullX) * k; to.x -= Math.cos(D.h) * x; to.z += Math.sin(D.h) * x; to.y += (m.set ? m.py : pullY) * k; } // it leads a steady turn too
  }
  const free = Math.max((eta - M.stiff) / .35, (M.tip - m.age) * 4 + 1); // 1 or more: as agile as it gets
  if (m.age < M.boost) m.v.setLength(m.sp); else bend(m, to, lerp(M.turn * (M.read ? 1 : Math.min(1, plane.speed * plane.turn / 83)), M.agile, clamp(free, 0, 1)), dt); // a little lazier against the two slow aircraft
  m.p.addScaledVector(m.v, dt); plume(m, 'sam', 2.4, dt); const low = m.p.y < groundY(m.p.x, m.p.z) + .5;
  if (m.decoy) { if (m.life > 0 && !low && m.p.distanceToSquared(m.decoy.p) > 25) return false; blast(m.p, 5); return true; }
  // How close the two came during this step, looking back from where they are now.
  to.copy(D.p).sub(m.p); side.copy(D.v).sub(m.v); to.addScaledVector(side, -clamp(to.dot(side) / (side.lengthSq() || 1), 0, dt));
  if (to.length() < M.fuse) { blast(m.p, 7); hitDrone(m.dmg, m.from); return true; }
  if (low && m.age > M.boost) { blast(m.p, 7); return true; }           // flew into a hill
  if (m.life <= 0 || m.age > M.tip && to.copy(D.p).sub(m.p).dot(m.v) < 0) lose(m); // it has overshot: one good turn beats it
  return false;
}

/* ---------- every frame ---------- */
const soak = { small: SOAK.small, big: SOAK.big };
function stepRacks(dt) { // reload; faster over the airfield, which also repairs the aircraft
  G.home = dist(D.p, BASE) < BASE.r && D.alt < 160; const k = G.home ? 5 * G.crew : 1;
  if (G.home && !G.dead) G.hull = Math.min(G.hullMax, G.hull + 14 * G.crew * dt);
  for (const r of RACKS) {
    if (G[r.n] >= G[r.max]) G[r.t] = 0;
    else if ((G[r.t] += dt * k / G[r.rate]) >= 1) { G[r.t] -= 1; if (++G[r.n] === 1) snd.click(); } // a click says an empty weapon is ready again
  }
}
const run = (list, f, dt) => { for (let i = list.length; i--;) if (f(list[i], dt)) list.splice(i, 1); }; // f returns true when an entry is done
const fly = (m, dt) => m.side === 'foe' ? flySam(m, dt) : flyMissile(m, dt);
const glow = (f, dt) => { f.v.y -= 9 * dt; f.v.multiplyScalar(Math.exp(-.8 * dt)); f.p.addScaledVector(f.v, dt); trail(f.p, 'flare', dt); return (f.t -= dt) < 0; };
const strike = (h, dt) => { if ((h.t -= dt) > 0) return false; hurt(h.u, h.dmg, 'blast', 'bomb'); return true; };
function stepWeapons(dt) {
  feel(dt);
  stepAim(dt);
  soak.small = Math.min(SOAK.small, soak.small + SOAK.smallBack * dt); soak.big = Math.min(SOAK.big, soak.big + SOAK.bigBack * dt);
  if (state === 'play') { stepRacks(dt); stepGun(dt); stepSalvo(dt); }
  for (let i = shots.length; i--;) { const s = shots[i]; if (s.kind === 'rocket') plume(s, 'missile', 2, dt); else if (s.kind === 'gun' && s.side === 'me' && passes(s, now().gun.near, dt)) shots.splice(i, 1); }
  run(missiles, fly, dt); run(bombs, fallBomb, dt); run(flares, glow, dt); run(fires, stepFire, dt); run(late, strike, dt); fooling -= dt; if (samInbound()) snd.alarm(clamp(1.6 - samTime(), 0, 1)); drawAmmo(); // louder or faster toward the moment to act, if audio.js wants to
}

/* ---------- drawing what is in the air ---------- */
// One dart shape serves all missiles, one bomb shape bombs and bomblets: a draw call each, however many there are. effects.js draws bullets and rockets.
const many = (geo, mat, n, cast) => { const m = new T.InstancedMesh(geo, mat, n); m.frustumCulled = false; m.castShadow = cast; m.setColorAt(0, new T.Color(1, 1, 1)); m.count = 0; scene.add(m); return m; };
const darts = many(merge([[cyl(.15, .15, 2.1, 6), 0xe6e3d6, [0, 0, -.2], [H, 0, 0]], [new T.ConeGeometry(.15, .45, 6), 0x2a2a25, [0, 0, 1.07], [H, 0, 0]], [cyl(.16, .16, .2, 6), 0xe23a20, [0, 0, .5], [H, 0, 0]], [box(.84, .05, .5), 0x55524a, [0, 0, -.95]], [box(.05, .84, .5), 0x55524a, [0, 0, -.95]]]), mHot, 48, true);
const iron = many(merge([[cyl(.4, .4, 1.6), 0x5e6246, [0, 0, 0], [H, 0, 0]], [ball(.4), 0x5e6246, [0, 0, .8]], [cyl(.41, .41, .2), 0xe23a20, [0, 0, .5], [H, 0, 0]], [box(1.2, .08, .5), 0x24241f, [0, 0, -.9]], [box(.08, 1.2, .5), 0x24241f, [0, 0, -.9]]]), mCold, 24, true);
const marks = many(new T.RingGeometry(.955, 1, 48).rotateX(-H), ir(new T.MeshBasicMaterial({ color: 0xfff0c8, transparent: true, opacity: .6, depthWrite: false, depthTest: false }), 1), 8, false); // where falling bombs will land
const swarms = [darts, iron, marks], ob = new T.Object3D(), tint = new T.Color();
function draw(m, p, v, s, col = 0xffffff) {
  if (m.count >= m.instanceMatrix.count) return; ob.position.copy(p); ob.scale.setScalar(s);
  if (v) ob.lookAt(to.copy(p).add(v)); else { ob.position.y += 1; ob.quaternion.setFromUnitVectors(UP, groundN(p.x, p.z, to)); }
  ob.updateMatrix(); m.setMatrixAt(m.count, ob.matrix); m.setColorAt(m.count++, tint.set(col));
}
function drawAmmo() {
  for (const m of swarms) m.count = 0;
  for (const m of missiles) { const foe = m.side === 'foe'; draw(darts, m.p, m.v, foe ? 2.4 : lerp(1, 1.8, clamp(m.age * 2, 0, 1)), foe ? 0xff6a3c : 0xffffff); }
  for (const b of bombs) { draw(iron, b.p, b.v, b.size); if (b.mark) { draw(marks, b.to, null, b.r); draw(marks, b.to, null, b.r * Math.max(.02, 1 - b.t / b.T)); } } // the inner ring closes as it falls
  for (const m of swarms) if (m.count) m.instanceMatrix.needsUpdate = m.instanceColor.needsUpdate = true;
}

/* ---------- damage ---------- */
// A blast by the player at p (any {x, y, z}): radius r, damage dmg in the middle.
// arm: 'mis', 'rock' or 'bomb' when a weapon did it. look: size of the explosion on screen, if not r.
function explode(p, r, dmg, arm, look = r) {
  const edge = (LOADOUT[arm] || BOMB).edge; blast(p, look); if (p.y - groundY(p.x, p.z) < look * .5) scorch(p.x, p.z, look * .5);
  for (let i = units.length; i--;) {
    const u = units[i]; if (!u) continue; const d = Math.max(0, Math.hypot(u.x - p.x, u.y + 1.5 - p.y, u.z - p.z) - u.r); if (d >= r) continue; const share = dmg * lerp(1, edge, d / r);
    if (arm === 'bomb') late.push({ u, dmg: share, t: d * BOMB.shock }); else hurt(u, share, 'blast', arm); // a bomb's shock wave takes them one after another
  }
  pushBlast(p, look, arm === 'mis' ? 150 : dmg);
}
// Damage to a unit, the only place where hit points go down. by: 'gun' | 'blast' | 'fire' | 'ally'. For 'gun', armour is already taken off.
function hurt(u, dmg, by, arm) {
  if (!u.on) return; const k = KIND[u.k];
  if (by !== 'gun' && by !== 'ally') { if (k.boss) dmg *= LOADOUT.boss[arm] ?? LOADOUT.boss.other; else if (arm === 'rock') dmg *= lerp(ROCK.armour, 1, k.armor); }
  u.hp -= dmg; u.hitT = 1.6; if (by !== 'ally' && by !== 'fire') seen.hit = time; if (u.hp > 0) return;
  kill(u, by); if (by === 'ally') return;
  if (G.gunVent) G.heat = Math.max(0, G.heat - .2); if (G.misChain && arm === 'mis') G.misT += .4; if (G.patch && !k.man && ready()) G.hull = Math.min(G.hullMax, G.hull + G.patch);
}
function passes(s, near, dt) { // flown flat, most rounds would go over people's heads: does this one come closest to somebody during the coming step
  if (!near) return false; const v = s.v, l = v.lengthSq() * dt;
  for (const u of units) {
    if (!isPerson(u)) continue; const x = u.x - s.p.x, z = u.z - s.p.z; if (x > 40 || x < -40 || z > 40 || z < -40) continue; const y = mid(u) - s.p.y, t = (x * v.x + y * v.y + z * v.z) / l; if (t <= 0 || t > 1) continue;
    const k = t * dt, d = Math.hypot(x - v.x * k, y - v.y * k, z - v.z * k); if (d < u.r + near && d > u.r + .5) { s.p.addScaledVector(v, k); roundHit(s, 'air'); return true; }
  }
  return false;
}
const heavy = k => k.armor < .4;                                      // tanks: thick in front, thin behind and on top
function plate(u, k, v) { // the share of a cannon round flying along v that gets through
  if (k.man) return 1; if (G.gunCore) return Math.min(1, k.armor * 1.6); if (!heavy(k) || k.air) return k.armor; if (mode === 'top') return k.armor;
  const flat = Math.hypot(v.x, v.z) || 1, c = -(v.x * Math.sin(u.yaw) + v.z * Math.cos(u.yaw)) / flat, down = Math.atan2(-v.y, flat);    // c 1: it comes from ahead, -1: from behind
  return k.armor * lerp(c > 0 ? lerp(GUN.side, GUN.front, c) : lerp(GUN.side, GUN.rear, -c), GUN.rear, smooth((down - .3) / .5));         // from 17 degrees up it starts to reach the roof
}
function startle(u, p) { if (!(u.stun > .3)) scare(u, Math.atan2(u.x - p.x, u.z - p.z)); } // run from p, unless already running
function roundHit(s, what, target) { // a cannon round: what it touches, and splinters around it
  if (target) { const d = Math.hypot(target.x - s.p.x, target.z - s.p.z) - target.r; if (d > 1) s.p.addScaledVector(s.v, -Math.min(.05, d / GUN.speed)); } // it was moved on past the target
  else if (s.o && what !== 'air') { const v = s.v, y = t => s.o.y + v.y * t, T = Math.hypot(s.p.x - s.o.x, s.p.z - s.o.z) / (Math.hypot(v.x, v.z) || 1); let a = Math.max(0, T - .05), b = T; for (let i = 0; i < 5; i++) { const m = (a + b) / 2; if (y(m) < groundY(s.o.x + v.x * m, s.o.z + v.z * m)) b = m; else a = m; } s.p.set(s.o.x + v.x * b, y(b), s.o.z + v.z * b); } // or into the ground: back to where it went in
  const M = now().gun, reach = G.gunCore ? 0 : M.splash * (G.gunAir ? 1.8 : 1); let hit = !!target;
  if (target) { const k = KIND[target.k], through = plate(target, k, s.v); hurt(target, s.dmg * (k.man ? M.people : through), 'gun'); if (!k.man) { const thick = heavy(k) && through < k.armor * .7; sparks(s.p, thick ? 1 : 3); if (thick) snd.clank(loud(target)); } } // a clank says: wrong side
  for (let i = units.length; i--;) {
    const u = units[i]; if (!u || u === target || !isPerson(u) || Math.abs(u.x - s.p.x) > GUN.scare) continue; const d = Math.hypot(u.x - s.p.x, u.y - s.p.y, u.z - s.p.z) - u.r;
    if (d < reach && (what !== 'air' || !G.gunCore)) { hit = true; hurt(u, s.dmg * M.people * lerp(1, GUN.edge, Math.max(0, d) / reach), 'gun'); } if (d < GUN.scare && u.on) startle(u, s.p);
  }
  if (hit) G.hits++; if (G.gunAir) { sparks(s.p, 3); dirt(s.p.x, s.p.z, 1.8); } else if (what === 'air') sparks(s.p, 2); else if (!target || KIND[target.k].man) dirt(s.p.x, s.p.z);
}
// physics.js reports what a bullet or shell ran into: 'drone', 'unit' with the unit, 'house' with the house, or 'ground'.
function shotHit(s, what, target) {
  if (what === 'drone') return hitDrone(s.dmg, back.copy(s.p).addScaledVector(s.v, -1), true);
  if (s.kind === 'rocket') { explode(s.p, ROCK.r, s.dmg, 'rock'); if (s.fire) fires.push({ x: s.p.x, y: groundY(s.p.x, s.p.z) + .6, z: s.p.z, r: 6, t: 5, tick: 0 }); return; }
  if (s.kind === 'shell') { blast(s.p, 6); if (s.side === 'foe') { if (s.p.z > FRONT - 45) hitBase(s.dmg); } else for (let i = units.length; i--;) { const u = units[i]; if (u && dist(u, s.p) < u.r + 5) hurt(u, s.dmg, 'ally'); } return; }
  if (what === 'house') { sparks(s.p, 1); return hitHouse(target, s.dmg * .5); }
  if (s.side === 'me') return roundHit(s, what, target);
  if (target) hurt(target, s.dmg * KIND[target.k].armor, 'ally'); else dirt(s.p.x, s.p.z);
}
// from: any point back toward the attacker. small: bullets and flak, whose damage is capped per second, so a crowd can't bring the aircraft down in a blink.
function hitDrone(d, from, small) {
  if (!ready() || G.safe > 0 || !(d > 0)) return;
  const k = small ? 'small' : 'big'; if (small) d *= G.plating; d = Math.min(d, soak[k]); soak[k] -= d;
  seen.hurt = time; if (from) seen.from.copy(from); G.hull -= d; addShake(d * .03); snd.hit(); sparks(D.p, small ? 2 : 6); if (G.hull <= 0) droneDown();
}
function hitBase(d) { if (state !== 'play') return; G.base = Math.max(0, G.base - d * G.walls); if (G.base <= 0) finish(false, 'The line has fallen'); }

/* ---------- refits: one of three between waves of an endless mission ---------- */
// { kind, name, text, take(G), when(G) }: kind groups them for the player; when hides a refit that would be no use.
const once = (flag, kind, name, text, when) => ({ kind, name, text, take: g => { g[flag] = 1; }, when: g => !g[flag] && (!when || when(g)) }); // fitted once
const n1 = v => +v.toFixed(1), burnTime = c => n1((guns[plane.id] || guns.kestrel).burst / (c * now().gun.heat)), more = (kind, name, what, key, by, most) => ({ kind, name, get text() { return `Carry ${G[key] + by} ${what} instead of ${G[key]}`; }, take: g => { g[key] += by; }, when: g => g[key] < most });
const faster = (kind, name, what, key, by, least) => ({ kind, name, get text() { return `${what} in ${n1(G[key] * by)} s instead of ${n1(G[key])}`; }, take: g => { g[key] *= by; }, when: g => g[key] > least * now().racks });
const UPS = [
  { kind: 'Cannon', name: 'Heavier rounds', get text() { return `Cannon damage ${n1(G.gun * 1.25)} per round instead of ${n1(G.gun)}`; }, take: g => { g.gun *= 1.25; }, when: g => g.gun < plane.gun * 1.9 },
  { kind: 'Cannon', name: 'Cooling jacket', get text() { return `Cannon fires for ${burnTime(G.cool * .75)} s before it overheats, up from ${burnTime(G.cool)}`; }, take: g => { g.cool *= .75; }, when: g => g.cool > .5 },
  once('gunVent', 'Cannon', 'Venting barrel', 'Every kill takes a fifth off the cannon\'s heat'),
  once('gunAir', 'Cannon', 'Airburst rounds', 'Cannon splinters reach 80% further around each impact', g => !g.gunCore),
  once('gunCore', 'Cannon', 'Piercing core', 'Cannon hits armour 60% harder and equally from every side, but has no splinters', g => !g.gunAir),
  once('gunSteady', 'Cannon', 'Steady mount', 'Cannon stays as accurate hot as it is cold'),
  more('Missile', 'Extra rails', 'missiles', 'misMax', 2, 12), faster('Missile', 'Fast loader', 'A missile reloads', 'misRate', .75, 3),
  once('misChain', 'Missile', 'Quick rail', 'Each missile kill loads 40% of the next one'),
  once('misWide', 'Missile', 'Splinter warhead', 'Missile blast reaches 17 instead of 9, enough for a whole squad'),
  once('misTwin', 'Missile', 'Twin launch', 'Every missile you fire brings a second one for another target'),
  more('Rockets', 'Extra pod', 'rocket salvos', 'rockMax', 1, 7),
  { kind: 'Rockets', name: 'Long ripple', get text() { return `A salvo fires ${G.rockN + 4} rockets instead of ${G.rockN}`; }, take: g => { g.rockN += 4; }, when: g => g.rockN < 16 },
  once('rockFire', 'Rockets', 'Fire rockets', 'Every second rocket leaves a fire that burns for 5 s'),
  once('rockSeek', 'Rockets', 'Seeking rockets', 'Rockets steer onto a target near their path'),
  { kind: 'Bomb', name: 'Bigger bomb', get text() { return `Bomb blast reaches ${Math.round(G.bombR * 1.2)} instead of ${Math.round(G.bombR)}${mode === 'top' ? '' : '. Drop it from higher up'}`; }, take: g => { g.bombR *= 1.2; }, when: g => g.bombR < 48 && !g.bombSplit },
  more('Bomb', 'Extra bomb', 'bombs', 'bombMax', 1, 5), { kind: 'Bomb', name: 'Cluster bomb', get text() { return `The bomb opens into nine smaller ones and covers ${Math.round(G.bombR * 1.5)} instead of ${Math.round(G.bombR)}`; }, take: g => { g.bombSplit = 1; g.bombR *= 1.5; }, when: g => !g.bombSplit && g.bombR < 42 },
  more('Flares', 'Flare pack', 'flares', 'flMax', 2, 9), once('flAuto', 'Flares', 'Flare computer', 'Flares go off by themselves just before a missile hits'),
  once('flTurn', 'Flares', 'Turncoat flares', 'A missile that falls for your flares turns on the enemy'),
  { kind: 'Flares', name: 'Long burners', text: 'Flares also catch missiles launched up to 3 s later', take: g => { g.flLong = 2.75; }, when: g => g.flLong < 2 },
  { kind: 'Drone', name: 'Composite hull', get text() { return `Hull strength ${G.hullMax + 30} instead of ${G.hullMax}`; }, take: g => { g.hullMax += 30; }, when: g => g.hullMax < plane.hull + 90 },
  { kind: 'Drone', name: 'Bullet plating', text: 'Bullets and flak do 35% less damage', take: g => { g.plating = .65; }, when: g => g.plating > .9 },
  { kind: 'Drone', name: 'Field repairs', text: 'Every vehicle you destroy repairs 4 hull', take: g => { g.patch = 4; }, when: g => !g.patch },
  { kind: 'Drone', name: 'Spare aircraft', text: 'One more aircraft in reserve', take: g => { g.lives++; }, when: g => g.lives < 3 },
  { kind: 'Base', name: 'Engineers', get text() { return `Repair the trench line to ${Math.min(100, Math.round(G.base + 40))}%`; }, take: g => { g.base = Math.min(100, g.base + 40); }, when: g => g.base < 75 },
  { kind: 'Base', name: 'Deep trenches', text: 'The trench line takes 30% less damage', take: g => { g.walls *= .7; }, when: g => g.walls > .5 },
  { kind: 'Base', name: 'Ground crew', text: 'The airfield repairs and rearms you twice as fast', take: g => { g.crew = 2; }, when: g => g.crew < 2 },
];
// n refits of different kinds that are of use now, for the choice between waves.
function pickRefits(n = 3) {
  const left = UPS.filter(u => !u.when || u.when(G)).sort(() => Math.random() - .5), out = []; for (const u of left) if (out.length < n && !out.some(o => o.kind === u.kind)) out.push(u);
  for (const u of left) if (out.length < n && !out.includes(u)) out.push(u); return out;
}
onReset(() => {
  missiles.length = bombs.length = flares.length = fires.length = late.length = salvo.n = 0; fooling = 0; seeker.u = told = gunMark = null; seeker.t = 0; soak.small = SOAK.small; soak.big = SOAK.big; pullX = pullY = 0; wasV.copy(D.v); for (const m of swarms) m.count = 0;
});
return { ARMS, UPS, bombs, flares, armFrom, rearm, lockTarget, bombClose, launchSam, samInbound, samTime, stepWeapons, explode, hurt, shotHit, hitDrone, hitBase, pickRefits, fireMissile, dropBomb };
})();
