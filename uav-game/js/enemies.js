'use strict';
// Enemy and allied units: models, waves and how they think. physics.js moves them, weapons.js deals the damage.

addState({ queue: [], spawnT: 0 });

/* ---------- kinds ---------- */
// name, pts, man, air and boss are read by the display and scoring; turn, acc, r, air by physics.js; armor is the share of cannon damage that gets through.
const KIND = {
  man: { name: 'Rifleman', man: true, hp: 18, r: 1.3, sp: 6, turn: 7, acc: 8, pts: 50, armor: 1 },
  sam: { name: 'Missile team', man: true, hp: 18, r: 1.3, sp: 5.5, turn: 7, acc: 8, pts: 120, armor: 1 },
  tank: { name: 'Tank', hp: 130, r: 4.2, sp: 9, turn: .9, acc: 1.2, pts: 300, armor: .3 },
  truck: { name: 'Truck', hp: 60, r: 3.6, sp: 17, turn: 1.1, acc: 1.2, pts: 200, armor: .7 },
  aa: { name: 'Flak vehicle', hp: 90, r: 4, sp: 10, turn: .9, acc: 1.2, pts: 350, armor: .45 },
  boss: { name: 'Siege tank', boss: true, hp: 1100, r: 7, sp: 5.5, turn: .5, acc: .6, pts: 2000, armor: .25 },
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
// A unit: k kind, x y z position, yaw heading, ty turret angle relative to yaw, v speed, go gas alt what it wants (see physics.js), hp max, r radius,
// g model group with body and maybe tur (turret), on alive, inb missiles on their way to it, hitT > 0 shortly after a hit, stun flee fear,
// down > 0 knocked off its feet (physics.js owns its pose until then), veil > 0 hidden by smoke: missiles can't lock on.
// tx, stop: where it is heading, a place just short of the trench line; hold: true keeps it where it is.
function spawn(k, x, z, opt = {}) {
  const d = KIND[k], g = new T.Group();
  const u = { k, x, y: groundY(x, z), z, g, hp: d.hp, max: d.hp, r: d.r, sp: d.sp * R(.9, 1.1), yaw: 0, ty: 0, v: 0, go: 0, gas: 0, alt: 0, on: true, inb: 0, hitT: 0, stun: 0, flee: 0, down: 0, veil: 0, burst: 0, cd: R(1, 3), cd2: R(2, 5), ph: R(6), tx: clamp(x * .6 + R(-60, 60), -260, 260), stop: 0, hold: false };
  if (d.man) {
    g.add(u.body = mesh(gMan[k], mHot)); u.legs = [-1, 1].map(s => { const l = mesh(gLeg, mHot); l.position.set(s * .17, .85, 0); g.add(l); return l; });
    g.scale.setScalar(SIZE * 1.15); u.stop = FRONT - (k === 'sam' ? R(90, 190) : R(26, 60));
  } else {
    const [h, t] = k === 'truck' ? gTruck : k === 'aa' ? gAA : gTank;
    g.add(u.body = mesh(h, mHot)); if (t) { u.tur = mesh(t, mHot); u.tur.position.y = k === 'aa' ? 1.5 : 1.35; g.add(u.tur); }
    u.stop = FRONT - { tank: R(90, 170), boss: 120, aa: R(180, 280), truck: R(140, 240) }[k]; g.scale.setScalar(SIZE); if (d.boss) { g.scale.setScalar(SIZE * 1.7); u.tx = 0; }
  }
  Object.assign(u, opt); g.position.set(x, u.y, z); g.rotation.y = u.yaw; scene.add(g); units.push(u); return u;
}
function squad(x, z, n, sams = 0, opt = {}) {
  const tx = clamp(x * .6 + R(-60, 60), -260, 260);
  for (let i = 0; i < n; i++) spawn(i < sams ? 'sam' : 'man', x + (i % 4 - 1.5) * 4.4 + R(-1, 1), z - (i / 4 | 0) * 5 + R(-1, 1), { ...opt }).tx = tx + (i % 4 - 1.5) * 5;
}
function column(kinds, z, gap = 17) { kinds.forEach((k, i) => { const zz = z - i * gap; spawn(k, roadX(zz) + (i % 2 ? 2.4 : -2.4), zz, { road: true, go: 0, yaw: Math.atan2(roadX(zz + 10) - roadX(zz), 10) }); }); } // vehicles in file on the main road, the first one furthest south
function startWave(w) {
  const q = [], add = (k, n) => { for (let i = 0; i < n; i++) q.push(k); };
  add('squad', Math.min(8, 2 + w * .7 | 0)); add('tank', Math.min(10, 1 + w * .75 | 0)); if (w > 1) add('truck', Math.min(4, w / 2 | 0)); if (w > 2) add('aa', Math.min(5, (w - 1) / 2 | 0));
  q.sort(() => Math.random() - .5); if (w % 5 === 0) q.push('boss');
  G.queue = q; G.spawnT = .4; toast(w % 5 === 0 ? `Wave ${w}: siege tank coming` : `Wave ${w}`);
}
const enemiesLeft = () => units.length + G.queue.reduce((n, k) => n + (k === 'squad' ? 6 : 1), 0); // what is on the field and still to come
function spawnNext(dt) {
  if (!G.queue.length || (G.spawnT -= dt) > 0) return;
  if (units.filter(isMan).length > 48) { G.spawnT = 2; return; }
  const k = G.queue.shift(), w = G.wave, x = R() < .4 ? roadX(-330) + R(-8, 8) : R(-420, 420), z = -330 + R(-60, 60);
  if (k === 'squad') squad(x, z + 230, 6 + Math.min(6, w / 3 | 0), w > 1 ? 1 : 0); else spawn(k, x, z);
  G.spawnT = Math.max(1.3, 4.6 - w * .28);
}
// Behind the menus: a column on the move below the aircraft.
function attract() { column(['tank', 'tank', 'truck', 'aa', 'tank', 'truck'], 90); squad(-70, 30, 9, 1); squad(80, 0, 9); squad(-40, -90, 9); }

/* ---------- thinking ---------- */
function scare(u, away) { u.stun = R(1, 2); u.flee = away; }           // a blast nearby: run away along this heading
function shootAt(p, err, sp, dmg, kind) { // lead the aircraft, with some error
  const t = p.distanceTo(D.p) / sp, to = V(D.p.x + D.v.x * t + R(-err, err), D.p.y + D.v.y * t + R(-err, err), D.p.z + D.v.z * t + R(-err, err));
  addShot({ p, v: to.sub(p).setLength(sp), life: 3, dmg, side: 'foe', kind });
}
function stepEnemies(dt) {
  if (state === 'play') spawnNext(dt);
  const fight = ready();
  for (const u of units) {
    const man = isMan(u), dd = Math.hypot(D.p.x - u.x, D.p.y - u.y, D.p.z - u.z); u.cd -= dt; u.cd2 -= dt; u.hitT -= dt; u.veil -= dt;
    if (u.down > 0) { u.gas = 0; continue; }
    let going = !u.hold && u.z < u.stop; u.gas = u.sp;
    u.go = u.road ? Math.atan2(roadX(u.z + 26) - u.x, 26) : Math.atan2(clamp((u.tx - u.x) * .02, -.9, .9), 1);
    if (u.stun > 0) { u.stun -= dt; going = true; u.go = u.flee; u.gas *= 1.7; }
    else if (man && dd < 260 && fight && u.cd2 < 1.6) { going = false; if (u.cd2 < 0) u.cd2 = R(3.5, 6.5); u.yaw += wrap(Math.atan2(D.p.x - u.x, D.p.z - u.z) - u.yaw) * Math.min(1, dt * 9); }
    if (!going) u.gas = 0;
    const a = u.yaw + u.ty, k = man ? SIZE : u.g.scale.x, at = (y, f) => V(u.x + Math.sin(a) * f * k, u.y + y * k, u.z + Math.cos(a) * f * k), there = !u.hold && u.z >= u.stop - .5;
    let face = -u.yaw;                                                // where the turret should point, relative to the hull
    if (fight) {
      const toMe = Math.atan2(D.p.x - u.x, D.p.z - u.z) - u.yaw;
      if (u.k === 'man' && dd < 260 && u.cd < 0 && u.stun <= 0) { u.cd = ++u.burst % 4 ? .16 : R(1.6, 3); shootAt(at(1.4, .8), 15, 210, 2, 'mg'); snd.rifle(loud(u)); }
      if (u.k === 'sam' && dd < (mode === 'top' ? 260 : 480) && u.cd < 0 && u.stun <= 0) { u.cd = R(10, 15); const p = at(2.2, .5); launchSam(p); for (let i = 0; i < 6; i++) dust(p.x, p.z); }
      if ((u.k === 'tank' || u.k === 'truck' || u.k === 'boss') && dd < 300 && u.cd2 < 0) {
        u.cd2 = ++u.burst % 6 ? .12 : R(2, 3.4); shootAt(at(1.7, .5), 14, 230, u.k === 'boss' ? 4 : 2.5, 'mg'); snd.rifle(loud(u));
        if (u.k === 'boss' && u.burst % 12 === 0) launchSam(at(2.4, 0));
      }
      if (u.k === 'aa' && dd < 520) {
        face = toMe; if (u.cd < 0) { u.cd = ++u.burst % 10 ? .1 : R(1.5, 2.5); const p = at(2.6, 1.8), s = (u.burst % 2 ? 1.7 : -1.7); p.x += Math.cos(a) * s; p.z -= Math.sin(a) * s; shootAt(p, 13, 270, 5, 'flak'); muzzle(p, a, 1); snd.flak(loud(u)); }
      }
    }
    if (u.k === 'tank' || u.k === 'boss') { // shell the trench line from a standstill
      const bx = clamp(u.x + u.ph * 8 - 24, -300, 300); face = Math.atan2(bx - u.x, FRONT - u.z) - u.yaw;
      if (there && u.cd < 0 && state === 'play') { u.cd = R(3.4, 5); const p = at(1.8, 4.3), z = FRONT + R(-8, 20), x = bx + R(-14, 14); addShot({ p, v: lob(p, V(x, groundY(x, z), z), 170), life: 6, dmg: u.k === 'boss' ? 7 : 2, side: 'foe', kind: 'shell' }); muzzle(p, a, 2.4); kick(u, a, k / SIZE); snd.tankGun(loud(u)); }
    }
    if (u.k === 'man' && there && u.stun <= 0 && state === 'play' && R() < dt * .8) { muzzle(at(1.3, 1), u.yaw, .5); snd.rifle(loud(u) * .6); hitBase(.2); }
    if (u.k === 'truck' && there && !u.empty) { u.empty = true; squad(u.x + 8, u.z - 5, Math.min(9, 5 + (G.wave / 3 | 0)), G.wave > 2 ? 1 : 0); }
    if (u.tur) { u.ty += clamp(wrap(face - u.ty), -dt * 1.8, dt * 1.8); u.tur.rotation.y = u.ty; }
    if (man) { const w = u.v > .5; u.ph += dt * u.v * 1.5; const s = w ? Math.sin(u.ph) * .75 : 0; u.legs[0].rotation.x = s; u.legs[1].rotation.x = -s; u.body.position.y = w ? Math.abs(Math.cos(u.ph)) * .09 : 0; u.body.rotation.x = w ? .14 : -.25; }
  }
  stepAllies(dt);
}

/* ---------- friendly tanks dug in at the trench line ---------- */
const allies = [-190, -70, 90, 210].map(x => {
  const g = new T.Group(), t = mesh(gAlly[1], mCold), z = FRONT + 16; g.add(mesh(gAlly[0], mCold), t); t.position.y = 1.35; g.scale.setScalar(SIZE); g.rotation.y = Math.PI; scene.add(g);
  return { x, y: 0, z, g, tur: t, ty: 0, cd: R(1, 4) };
});
function stepAllies(dt) {
  for (const a of allies) {
    a.y = groundY(a.x, a.z); a.g.position.set(a.x, a.y, a.z);
    a.cd -= dt; let b = null, bd = 260; for (const u of units) if (!KIND[u.k].air) { const d = dist(u, a); if (d < bd) { bd = d; b = u; } }
    if (!b) continue;
    const f = Math.atan2(b.x - a.x, b.z - a.z) - Math.PI; a.ty += clamp(wrap(f - a.ty), -dt, dt); a.tur.rotation.y = a.ty;
    if (a.cd < 0 && state === 'play' && Math.abs(wrap(f - a.ty)) < .15) {
      a.cd = R(5, 8); const h = a.ty + Math.PI, p = V(a.x + Math.sin(h) * 7, a.y + 3.1, a.z + Math.cos(h) * 7);
      addShot({ p, v: lob(p, V(b.x + R(-6, 6), b.y, b.z + R(-6, 6)), 190), life: 5, dmg: 22, side: 'ally', kind: 'shell' }); muzzle(p, h, 2.4); snd.tankGun(loud(a) * .7);
    }
  }
}
onReset(() => { for (const u of units) scene.remove(u.g); units.length = 0; });
