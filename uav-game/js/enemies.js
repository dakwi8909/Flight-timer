'use strict';
// Enemy and allied units: models, waves and how they think. physics.js moves them, weapons.js deals the damage.

addState({ queue: [], spawnT: 0 });

/* ---------- kinds ---------- */
// name, pts and man are read by the HUD and scoring; turn, acc, r by physics.js; armor is the share of cannon damage that gets through.
const KIND = {
  man: { name: 'Rifleman', man: true, hp: 18, r: .8, sp: 3.4, turn: 7, acc: 8, pts: 50, armor: 1 },
  sam: { name: 'Missile team', man: true, hp: 18, r: .8, sp: 3.1, turn: 7, acc: 8, pts: 120, armor: 1 },
  tank: { name: 'Tank', hp: 130, r: 2.5, sp: 4.6, turn: 1.3, acc: 1.5, pts: 300, armor: .3 },
  truck: { name: 'Truck', hp: 60, r: 2.1, sp: 8, turn: 1.6, acc: 1.5, pts: 200, armor: .7 },
  aa: { name: 'Flak vehicle', hp: 90, r: 2.3, sp: 5, turn: 1.3, acc: 1.5, pts: 350, armor: .45 },
  boss: { name: 'Siege tank', boss: true, hp: 900, r: 4, sp: 2.6, turn: .8, acc: .8, pts: 2000, armor: .25 },
};
const isMan = u => !!KIND[u.k].man;

/* ---------- models (all face +z) ---------- */
const EN = 0x46544f, EN2 = 0x394541, DK = 0x24241f, RED = 0xe23a20;
function tankGeo(a, b, mark) {
  const h = [], t = [];
  for (const s of [-1, 1]) {
    h.push([box(.85, .8, 5.2), DK, [s * 1.4, .5, 0]], [box(.95, .5, 4.6), b, [s * 1.42, .98, -.1]]);
    for (let i = 0; i < 9; i++) h.push([box(.88, .08, .22), 0x4a4840, [s * 1.4, .92, -2.3 + i * .57]]);
  }
  h.push([box(2.1, .8, 4.8), a, [0, .95, 0]], [box(2.1, .1, 1.4), b, [0, 1.12, 2.1], [.5, 0, 0]], [box(1.9, .12, 1.3), b, [0, 1.4, -1.7]]);
  for (let i = 0; i < 4; i++) h.push([box(1.6, .06, .12), DK, [0, 1.48, -1.3 - i * .25]]);
  t.push([cyl(.95, 1.3, .75, 8), a, [0, .4, 0], [0, .4, 0], [1, 1, 1.15]], [box(1.7, .5, .7), b, [0, .4, -1.35]], [cyl(.13, .15, 3.3, 7), b, [0, .42, 2.6], [H, 0, 0]], [cyl(.21, .21, .4, 7), DK, [0, .42, 4.1], [H, 0, 0]],
    [cyl(.36, .36, .2, 8), b, [.4, .85, -.2]], [box(.1, .1, 1), DK, [.4, 1.05, .2]], [box(.8, .05, .8), mark, [-.35, .81, -.3]]);
  return [merge(h), merge(t)];
}
const gTank = tankGeo(EN, EN2, RED), gAlly = tankGeo(0xa3925f, 0x8b7b4d, 0xf6ecd2);
const gTruck = [merge([[box(1.9, .3, 5), DK, [0, .75, 0]], [box(1.95, 1.2, 1.4), EN, [0, 1.4, 1.75]], [box(1.6, .5, .1), 0x9fb0ac, [0, 1.65, 2.47]], [box(2.1, 1.5, 3.1), 0x59645a, [0, 1.6, -.75]], [box(1.6, .1, 2.6), 0x67725f, [0, 2.38, -.75]], [box(.9, .06, .9), RED, [0, 2.45, -.75]],
  ...[-1, 1].flatMap(s => [1.6, -.6, -1.8].map(z => [cyl(.5, .5, .35, 9), DK, [s * .95, .5, z], [0, 0, H]]))])];
const gAA = [merge([[box(2.4, .9, 4.6), EN, [0, 1.05, 0]], [box(2.4, .1, 1.1), EN2, [0, 1.3, 2.3], [.7, 0, 0]], ...[-1, 1].map(s => [box(.5, .8, 4.8), DK, [s * 1.35, .5, 0]])]),
  merge([[box(1.7, .9, 1.9), EN2, [0, .45, 0]], [cyl(.7, .5, .15, 10), 0xc9c7b2, [0, 1.35, -.7], [1.1, 0, 0]], [box(.7, .05, .7), RED, [0, .93, .1]], ...[-1, 1].flatMap(s => [[box(.35, .5, 1.3), EN, [s * 1.1, .55, 0]], [cyl(.09, .09, 2.8, 6), DK, [s * 1.1, 1.3, 1.7], [H - .55, 0, 0]]])])];
const manGeo = tube => merge([[box(.62, .8, .4), 0x4d5a4e, [0, 1.2, 0]], [box(.5, .55, .28), 0x353f38, [0, 1.25, -.3]], [ball(.24), 0xc79a76, [0, 1.8, .04]], [cyl(.2, .32, .26, 8), 0x2f3a35, [0, 1.96, 0]],
  [box(.16, .16, .7), 0x4d5a4e, [.34, 1.35, .3]], [box(.16, .16, .6), 0x4d5a4e, [-.26, 1.3, .32], [0, .5, 0]],
  ...(tube ? [[cyl(.14, .14, 2, 7), 0x6a6f4a, [.36, 1.75, .1], [H, 0, 0]], [cyl(.22, .14, .3, 7), RED, [.36, 1.75, -.95], [H, 0, 0]]] : [[box(.1, .16, 1.3), DK, [.22, 1.38, .75]]])]);
const gMan = { man: manGeo(false), sam: manGeo(true) }, gLeg = merge([[box(.24, .8, .28), 0x3b463d, [0, -.4, 0]], [box(.26, .16, .42), DK, [0, -.78, .06]]]);

/* ---------- spawning ---------- */
// A unit: k kind, x z position, yaw heading, ty turret angle relative to yaw, v speed, go gas what it wants (see physics.js), hp max, r radius,
// g model group with body and maybe tur (turret), on alive, inb missiles on their way to it, hitT > 0 shortly after a hit, stun flee fear,
// down > 0 knocked off its feet (physics.js owns its pose until then), veil > 0 hidden by smoke: missiles can't lock on.
function spawn(k, x, z) {
  const d = KIND[k], g = new T.Group();
  const u = { k, x, z, g, hp: d.hp, max: d.hp, r: d.r, sp: d.sp * R(.9, 1.1), yaw: 0, ty: 0, v: 0, go: 0, gas: 0, on: true, inb: 0, hitT: 0, stun: 0, flee: 0, down: 0, veil: 0, burst: 0, cd: R(1, 3), cd2: R(2, 5), ph: R(6), tx: clamp(x * .55 + R(-14, 14), -36, 36), stop: 0 };
  if (d.man) {
    g.add(u.body = mesh(gMan[k], mHot)); u.legs = [-1, 1].map(s => { const l = mesh(gLeg, mHot); l.position.set(s * .17, .85, 0); g.add(l); return l; });
    g.scale.setScalar(1.25); u.stop = k === 'sam' ? R(20, 40) : R(56, 63);
  } else {
    const [h, t] = k === 'truck' ? gTruck : k === 'aa' ? gAA : gTank;
    g.add(u.body = mesh(h, mHot)); if (t) { u.tur = mesh(t, mHot); u.tur.position.y = k === 'aa' ? 1.5 : 1.35; g.add(u.tur); }
    u.stop = { tank: R(32, 46), boss: 34, aa: R(5, 25), truck: R(4, 24) }[k]; if (d.boss) { g.scale.setScalar(1.7); u.tx = 0; }
  }
  g.position.set(x, 0, z); scene.add(g); units.push(u); return u;
}
function squad(x, z, n, sams) {
  const tx = clamp(x * .55 + R(-14, 14), -36, 36);
  for (let i = 0; i < n; i++) spawn(i < sams ? 'sam' : 'man', x + (i % 3 - 1) * 2.4 + R(-.6, .6), z - (i / 3 | 0) * 2.8 + R(-.6, .6)).tx = tx + (i % 3 - 1) * 2.6;
}
function startWave(w) {
  const q = [], add = (k, n) => { for (let i = 0; i < n; i++) q.push(k); };
  add('squad', Math.min(8, 2 + w * .7 | 0)); add('tank', Math.min(10, 1 + w * .75 | 0)); if (w > 1) add('truck', Math.min(4, w / 2 | 0)); if (w > 3) add('aa', Math.min(5, (w - 2) / 2 | 0));
  q.sort(() => Math.random() - .5); if (w % 5 === 0) q.push('boss');
  G.queue = q; G.spawnT = .4; toast(w % 5 === 0 ? `Wave ${w}: siege tank coming` : `Wave ${w}`);
}
const enemiesLeft = () => units.length + G.queue.reduce((n, k) => n + (k === 'squad' ? 5 : 1), 0); // shown on the HUD; the wave ends when it is 0
function spawnNext(dt) {
  if (!G.queue.length || (G.spawnT -= dt) > 0) return;
  if (units.filter(isMan).length > 40) { G.spawnT = 2; return; }
  const k = G.queue.shift(), w = G.wave, x = R() < .4 ? roadX(NORTH) + R(-5, 5) : R(-58, 58);
  if (k === 'squad') squad(x, -78 - R(12), Math.min(9, 5 + (w / 3 | 0)), w > 2 ? 1 + (w > 7 ? 1 : 0) : 0); else spawn(k, x, NORTH + R(18));
  G.spawnT = Math.max(1.3, 4.6 - w * .28);
}
// Behind the title: a column on the move through the village.
function attract() {
  for (const [k, x, z] of [['tank', -4, -30], ['tank', 2, -44], ['truck', 0, -58], ['tank', 28, -24], ['aa', -32, -44]]) spawn(k, x, z);
  squad(-8, -20, 6, 1); squad(16, -22, 6, 0); squad(-30, -18, 5, 0);
}

/* ---------- thinking ---------- */
function scare(u, away) { u.stun = R(1, 2); u.flee = away; }           // a blast nearby: run away along this heading
function shootAt(p, err, sp, dmg, kind) { // lead the drone, with some error
  const t = p.distanceTo(D.p) / sp * .85, to = V(D.p.x + D.v.x * t + R(-err, err), D.p.y + R(-1, 1), D.p.z + D.v.z * t + R(-err, err));
  addShot({ p, v: to.sub(p).setLength(sp), life: 1.7, dmg, side: 'foe', kind });
}
function stepEnemies(dt) {
  if (state === 'play') spawnNext(dt);
  const fight = ready();
  for (const u of units) {
    const man = isMan(u), dd = dist(D.p, u); u.cd -= dt; u.cd2 -= dt; u.hitT -= dt; u.veil -= dt;
    if (u.down > 0) { u.gas = 0; continue; }
    let going = u.z < u.stop; u.go = Math.atan2(clamp((u.tx - u.x) * .05, -.9, .9), 1); u.gas = u.sp;
    if (u.stun > 0) { u.stun -= dt; going = true; u.go = u.flee; u.gas *= 1.7; }
    else if (man && dd < 27 && fight && u.cd2 < 1.6) { going = false; if (u.cd2 < 0) u.cd2 = R(3.5, 6.5); u.yaw += wrap(Math.atan2(D.p.x - u.x, D.p.z - u.z) - u.yaw) * Math.min(1, dt * 9); }
    else if (man && !going) u.yaw += wrap(-u.yaw) * dt * 4;
    if (!going) u.gas = 0;
    const a = u.yaw + u.ty, at = (y, f = u.r) => V(u.x + Math.sin(a) * f, y, u.z + Math.cos(a) * f), there = u.z >= u.stop - .5;
    let face = -u.yaw;                                                // where the turret should point, relative to the hull
    if (fight) {
      if (u.k === 'man' && dd < 25 && u.cd < 0 && u.stun <= 0) { u.cd = ++u.burst % 4 ? .16 : R(1.6, 3); shootAt(at(1.8), 3.6, 42, 2, 'mg'); snd.rifle(loud(u)); }
      if (u.k === 'sam' && dd < 42 && u.cd < 0 && u.stun <= 0) { u.cd = R(9, 13); const p = at(2.4); launchSam(p); for (let i = 0; i < 6; i++) dust(p.x, p.z); }
      if ((u.k === 'tank' || u.k === 'truck' || u.k === 'boss') && dd < 27 && u.cd2 < 0) {
        u.cd2 = ++u.burst % 6 ? .12 : R(2, 3.4); shootAt(at(2.8), 3.4, 46, u.k === 'boss' ? 4 : 2.5, 'mg'); snd.rifle(loud(u));
        if (u.k === 'boss' && u.burst % 12 === 0) launchSam(at(4));
      }
      if (u.k === 'aa' && dd < 38) {
        face = Math.atan2(D.p.x - u.x, D.p.z - u.z) - u.yaw;
        if (u.cd < 0) { u.cd = ++u.burst % 10 ? .1 : R(1.5, 2.5); const p = at(3.2), s = u.burst % 2 ? 1 : -1; p.x += Math.cos(a) * s; p.z -= Math.sin(a) * s; shootAt(p, 3.2, 58, 4.5, 'flak'); muzzle(p, a, .8); snd.flak(loud(u)); }
      }
    }
    if (u.k === 'tank' || u.k === 'boss') { // shell the base from a standstill
      const bx = clamp(u.x * .4, -16, 16), s = u.k === 'boss' ? 1.7 : 1; face = Math.atan2(bx - u.x, 74 - u.z) - u.yaw;
      if (there && u.cd < 0 && state === 'play') { u.cd = R(3.4, 5); const p = at(1.8 * s, 4.3 * s); addShot({ p, v: V(bx + R(-7, 7), 0, R(66, 82)).sub(p).setLength(62), life: 3, dmg: u.k === 'boss' ? 7 : 2.4, side: 'foe', kind: 'shell' }); muzzle(p, a, 2); kick(u, a, s); snd.tankGun(loud(u)); }
    }
    if (u.k === 'man' && there && u.stun <= 0 && state === 'play' && R() < dt * .8) { muzzle(at(1.7), u.yaw, .5); snd.rifle(loud(u) * .6); hitBase(.22); }
    if (u.k === 'truck' && there && !u.empty) { u.empty = true; squad(u.x + 3, u.z - 2, Math.min(7, 4 + (G.wave / 3 | 0)), G.wave > 3 ? 1 : 0); }
    if (u.tur) { u.ty += clamp(wrap(face - u.ty), -dt * 1.8, dt * 1.8); u.tur.rotation.y = u.ty; }
    if (man) { const w = u.v > .5; u.ph += dt * u.v * 2.7; const s = w ? Math.sin(u.ph) * .75 : 0; u.legs[0].rotation.x = s; u.legs[1].rotation.x = -s; u.body.position.y = w ? Math.abs(Math.cos(u.ph)) * .09 : 0; u.body.rotation.x = w ? .14 : -.25; }
  }
  stepAllies(dt);
}

/* ---------- two tanks dug in at the base ---------- */
const allies = [-20, 20].map(x => {
  const g = new T.Group(), t = mesh(gAlly[1], mCold); g.add(mesh(gAlly[0], mCold), t); t.position.y = 1.35; g.position.set(x, 0, 62); g.rotation.y = Math.PI; scene.add(g);
  return { x, z: 62, tur: t, ty: 0, cd: 2 };
});
function stepAllies(dt) {
  for (const a of allies) {
    a.cd -= dt; let b = null, bd = 46; for (const u of units) { const d = dist(u, a); if (d < bd) { bd = d; b = u; } }
    if (!b) continue;
    const f = Math.atan2(b.x - a.x, b.z - a.z) - Math.PI; a.ty += clamp(wrap(f - a.ty), -dt, dt); a.tur.rotation.y = a.ty;
    if (a.cd < 0 && state === 'play' && Math.abs(wrap(f - a.ty)) < .15) {
      a.cd = R(3.6, 5); const h = a.ty + Math.PI, p = V(a.x + Math.sin(h) * 4, 1.8, a.z + Math.cos(h) * 4);
      addShot({ p, v: V(b.x, .5, b.z).sub(p).setLength(70), life: 2, dmg: 22, side: 'ally', kind: 'shell' }); muzzle(p, h, 2); snd.tankGun(loud(a) * .7);
    }
  }
}
onReset(() => { for (const u of units) scene.remove(u.g); units.length = 0; });
