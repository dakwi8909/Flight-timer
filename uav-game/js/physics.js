'use strict';
// Motion: the player's aircraft, units on the ground and in the air, people thrown by blasts, bullets and shells, debris, falling trees and collapsing houses.
// Physics decides where things are and what touched what. What a hit does is up to weapons.js.
// Each part keeps its private names inside one function and returns what other files may use.

const GRAV = 26;                                                      // shells, bombs and debris fall this fast

/* ---------- the player's aircraft ---------- */
// It is always upright and never stalls: x turns it, y raises and lowers the nose, the bank follows the turn.
// All aircraft obey the same rules. How each one feels follows from its numbers in PLANES.
Object.assign(D, { rolling: 0, edge: 0, pull: 0 });                   // rolling: 1..0 during an evasive roll. edge: 0..1 while it is being turned back into the field. pull: 0..1 while the ground is close and help pulls the nose up

const { stepFlight, putAircraft, rockCraft } = (() => {
const TURN = Math.PI * 2, n = V(), way = V(), path = V(), slip = V(), stick = { x: 0, y: 0 }, roll = spring(), wob = spring(), nod = spring(), dodge = { t: 0, T: 1, dir: 1, wait: 0 };
let rise = 0, idle = 0, mark = 0, markT = 0, scrape = 0, felt = -9, hull = 0, spin = 0, fallen = null; // path: where it is going, a little behind the nose. slip: a push sideways that wears off. rise: how fast the nose comes up

const nimble = () => plane.turn * 14 / (7 + plane.span / 2);          // small and agile, about 1.6 for the fighter, or wide and calm, .7 for the heavy drone
const soft = v => v * (.78 + .22 * v * v);                            // small movements of the stick are finer than large ones

function pose() { // attitude angles to everything other files read
  craft.position.copy(D.p); craft.rotation.set(-D.pitch - nod.x, D.h, D.bank + spin + wob.x); D.q.copy(craft.quaternion);
  D.f.set(0, 0, 1).applyQuaternion(D.q); D.u.set(0, 1, 0).applyQuaternion(D.q); D.r.set(-1, 0, 0).applyQuaternion(D.q); D.alt = D.p.y - groundY(D.p.x, D.p.z);
}
function putAircraft(x, y, z, h) { // start of a mission, or a new aircraft after a loss
  D.p.set(x, y, z); D.h = h; D.pitch = D.bank = D.turn = D.rolling = D.edge = D.pull = rise = idle = mark = spin = 0; D.sp = plane.speed; fallen = null; hull = G.hull; felt = seen.hurt;
  Object.assign(dodge, { t: 0, wait: 0 }); stick.x = stick.y = 0; for (const s of [roll, wob, nod]) s.x = s.v = 0; slip.set(0, 0, 0);
  pose(); path.copy(D.f).multiplyScalar(D.sp); D.v.copy(path); tx = tz = 0; craft.visible = true; snap = true;
}

/* what shakes it */
function rockCraft(p, r) { // an explosion of radius r at p, close by
  if (G.dead) return; way.copy(D.p).sub(p); const d = way.length() || 1, q = 1 - d / (r * 2 + 10); if (q <= 0) return;
  const s = q * Math.min(2, r / 10), k = calm ? .3 : 1; way.divideScalar(d); slip.addScaledVector(way, s * 9); wob.v += way.dot(D.r) * s * 3 * k; nod.v += way.y * s * .5 * k;
}
function feel() { // a hit rocks it, harder the more it hurts
  if (seen.hurt !== felt) {
    felt = seen.hurt; const lost = clamp(hull - G.hull, 0, 35) * (calm ? .3 : 1); way.copy(seen.from).sub(D.p).normalize();
    wob.v -= way.dot(D.r) * lost * .13 + R(-.03, .03) * lost; nod.v -= way.y * lost * .012; slip.addScaledVector(way, -lost * .2);
  }
  hull = G.hull;
}

/* help */
let vh = 1, vy = 0, worst = 0, slack = 0;
function ask(t, y) { const up = y - D.p.y - vy * t; if (up > 0) { const e = Math.max(.12, t - slack); worst = Math.max(worst, 2 * up / e / e); } } // to be at height y in t seconds it must be pushed up this hard
// How fast the nose must come up, in radians per second, to stay m above the ground and clear of the roofs ahead. While that is well within what the aircraft can do, nobody interferes.
function needPull(m, lag) {
  vh = Math.hypot(path.x, path.z) || .1; const sp = Math.hypot(vh, path.y); worst = 0; slack = lag; vy = path.y + Math.min(0, rise) * lag * vh; // the nose may still be on its way down
  for (let t = .15; t < 3.4; t = t * 1.25 + .12) ask(t, groundY(D.p.x + path.x * t, D.p.z + path.z * t) + lerp(Math.min(m, 2), m, Math.min(1, t)));
  for (const h of houses) {
    if (h.down) continue; const dx = h.x - D.p.x, dz = h.z - D.p.z, f = (dx * path.x + dz * path.z) / vh; if (f < 0 || f > vh * 3 || Math.abs(dx * path.z - dz * path.x) / vh > h.r * .8) continue;
    ask(Math.max(.05, (f - h.r * .7) / vh), h.y + h.h + 6);
  }
  return worst / sp * 2 / (1 + vh / sp);
}
function look(dt) { // is there something to shoot at close to the nose? mark: 0 no .. 1 right on it. Ten times a second is enough
  if ((markT -= dt) > 0) return; markT = .1; mark = 0;
  for (const u of units) { const dx = u.x - D.p.x, dy = u.y + 2 - D.p.y, dz = u.z - D.p.z, d = Math.hypot(dx, dy, dz); if (d < 950 && d > 20) mark = Math.max(mark, smooth(((dx * D.f.x + dy * D.f.y + dz * D.f.z) / d - .985) / .013)); }
}

/* the evasive roll: once around, with a quick sidestep. It returns how far it moves to the right in this step. The aim stays where it was */
const ROLLWAY = 26, eased = k => k - Math.sin(k * TURN) / TURN;
function evade(dt, quick) {
  dodge.wait -= dt;
  if (Math.abs(input.roll) > .5 && dodge.wait <= 0 && state === 'play') { dodge.dir = Math.sign(input.roll); dodge.t = dodge.T = quick; dodge.wait = 2; snd.whoosh(.35); }
  if (!dodge.t) return 0; const was = 1 - dodge.t / dodge.T; dodge.t = Math.max(0, dodge.t - dt); D.rolling = dodge.t / dodge.T;
  spin = dodge.t ? dodge.dir * TURN * smooth(1 - D.rolling) : 0; return dodge.dir * ROLLWAY * (eased(1 - D.rolling) - eased(was));
}

function stepFlight(dt) {
  if (!(dt > 0)) return; if (G.dead) return fall(dt);
  feel(); swing(wob, 0, 10, .34, dt); swing(nod, 0, 11, .4, dt); slip.multiplyScalar(Math.exp(-3.2 * dt));
  if (mode === 'top' && state === 'play') return stepTop(dt);
  const P = plane, play = state === 'play', N = nimble(), answer = 4.5 + 6.5 * N, grip = 4 + 6 * N, thr = play ? input.thr : 0; let ix = input.x, iy = input.y;
  if (!play) { // nobody at the stick: wide, lazy circles over the village
    const dx = D.p.x - roadX(40), dz = D.p.z - 40, want = Math.atan2(dx, dz) + H + clamp((Math.hypot(dx, dz) - 290) * .006, -.8, .8);
    ix = clamp(wrap(D.h - want) * 1.5, -.55, .55); iy = clamp((72 - D.alt) / 70 - D.pitch * 1.4, -.45, .45);
  }
  // The stick moves at a finite speed, so a quick tap on a key is a small correction. Near a target it gets a little calmer.
  const s = 11 * dt; stick.x += clamp(ix - stick.x, -s, s); stick.y += clamp(iy - stick.y, -s, s); look(dt);
  const calmer = 1 - .15 * mark * smooth((.75 - Math.hypot(stick.x, stick.y)) / .4), wide = clamp(Math.sqrt(P.speed / D.sp), .72, 1.25); let x = soft(stick.x) * calmer; const y = soft(stick.y) * calmer; // fast means wide turns, slow means tight ones
  // The edge of the field: turned back, gently at first.
  const out = Math.max(Math.abs(D.p.x + D.v.x * .9), Math.abs(D.p.z + D.v.z * .9)) - HALF, home = wrap(Math.atan2(-D.p.x, -D.p.z) - D.h);
  D.edge = out > 0 ? smooth(out / 120) * smooth((Math.abs(home) - .5) / .5) : 0; x = lerp(x, home > 0 ? -1 : 1, D.edge);
  let was = D.turn; const want = -x * P.turn * wide; D.turn = lerp(was, want / Math.max(.5, Math.cos(D.pitch)), ease(answer, dt)); D.h = wrap(D.h + (was + D.turn) / 2 * dt);
  D.bank = swing(roll, Math.atan(-want * D.sp / 42), 5 + 6.5 * N, .74, dt);
  // Up and down. Hands off, it levels out after a moment, along the ground when low; not while the nose is on a target, or every aimed dive would drift upward.
  let up = y * P.climb * wide; idle = Math.abs(stick.y) > .1 || play && (mark > 0 || input.fire) ? 0 : idle + dt;
  if (idle > 0) { const near = smooth((80 - D.alt) / 50), ahead = (groundY(D.p.x + path.x * 1.2, D.p.z + path.z * 1.2) - D.p.y + D.alt) / 1.2 / D.sp; up += clamp((near * (ahead + clamp((12 - D.alt) * .02, 0, .15)) - D.pitch) * 1.2, -.45, .45) * smooth((idle - .2) / 1); }
  up = lerp(up, Math.min(up, (-.12 - D.pitch) * 1.5), smooth((D.p.y - 290) / 120)); up *= smooth(up > 0 ? (1.12 - D.pitch) / .3 : (D.pitch + 1.27) / .3); // the ceiling, and how steep it can go
  // The ground comes too close: help pulls up, at the last moment in a dive somebody wants, earlier when nobody seems to be looking. Pushing the stick well forward keeps it out until it is late: that ends in a scrape, or worse.
  const push = smooth((-stick.y - .2) / .6), most = P.climb * 1.6, need = needPull(lerp(7, 0, push), 1 / answer + 1 / grip) / most; D.pull = smooth((need - (idle > .3 ? .15 : lerp(.5, .8, push))) / .22);
  if (D.pull > 0) up = Math.max(up, Math.min(1, need * 1.1) * most * D.pull);
  was = rise; rise = lerp(rise, up, ease(Math.max(answer, D.pull * 14), dt)); D.pitch = clamp(D.pitch + (was + rise) / 2 * dt, -1.3, 1.2);
  // Speed: boost and brake bite at once, diving gains some and climbing costs some.
  D.sp += (P.speed * (thr > 0 ? lerp(1, P.boost, thr) : lerp(1, P.brake, -thr)) - D.sp) * ease(thr > .1 ? 1.9 : thr < -.1 ? 2.6 : .9, dt) - D.f.y * 24 * dt; D.sp = clamp(D.sp, 24, 155);
  const side = evade(dt, .76 / Math.sqrt(N)); pose(); path.lerp(way.copy(D.f).multiplyScalar(D.sp), ease(grip, dt)).setLength(D.sp);
  D.v.copy(path).add(slip); D.v.x -= Math.cos(D.h) * side / dt; D.v.z += Math.sin(D.h) * side / dt; D.p.addScaledVector(D.v, dt); craft.position.copy(D.p); D.alt = D.p.y - groundY(D.p.x, D.p.z);
  if (play) touch(dt); if (G.hull < G.hullMax * .35) trail(way.copy(D.p).addScaledVector(D.f, -P.len * .4), 'smoke', dt);
}

/* what it touches */
function touch(dt) {
  scrape -= dt; if (D.alt > 60) return;
  for (const s of solid) if (s.top && D.p.y < s.top && dist(s, D.p) < s.r) return crash('You flew into a tower'); // world.js may give tall things a top, the height where they end
  if (D.alt > 16) return; const h = houseAt(D.p.x, D.p.z); if (h && D.p.y < h.y + h.h + 3) { hitHouse(h, 400, way.copy(D.p).addScaledVector(D.v, -1)); return crash('You flew into a house'); }
  if (D.alt < 13 && scrape <= 0) for (const t of treesNear(D.p.x, D.p.z, 4)) { // a treetop
    if (t.down || Math.abs(t.x - D.p.x) > 3 || Math.abs(t.z - D.p.z) > 3 || D.p.y > t.y + 7.6 * t.s) continue;
    fell(t.x, t.z, .5, 1.5, Math.atan2(D.v.x, D.v.z)); scrape = .12; D.sp *= .95; rise += .12; wob.v += R(-1.5, 1.5); addShake(.25); dirt(t.x, t.z, 1.4); hitDrone(5, t); if (G.dead) return; break;
  }
  if (D.alt > 1.7) return; groundN(D.p.x, D.p.z, n);
  if (-D.v.dot(n) / D.v.length() > .3 || G.hull < 9) return crash('You flew into the ground');
  const into = path.dot(n), hard = clamp(-into, 0, 30); D.p.y += 1.7 - D.alt; path.addScaledVector(n, 4 + hard * .35 - into).setLength(D.sp); D.pitch = Math.max(D.pitch, Math.asin(clamp(path.y / D.sp, -1, 1))); rise = Math.max(rise, .25); // skids and bounces off
  if (scrape <= 0) { scrape = .35; D.sp *= .9; wob.v += R(-2, 2); addShake(.5); snd.crash(.4); sparks(D.p, 5); for (let i = 0; i < 4; i++) { dirt(D.p.x + R(-3, 3), D.p.z + R(-3, 3), 1.3); dust(D.p.x + R(-3, 3), D.p.z + R(-3, 3), 2); } hitDrone(7 + hard * .9, way.copy(D.p).addScaledVector(n, -4)); }
}
function shed(n, v, up) { // pieces of the aircraft come off
  for (let i = lite ? Math.ceil(n / 2) : n; i--;) { const a = R(TURN), k = R(.3, 1) * v; scrap(D.p.x + R(-2, 2), D.p.y + R(0, 1.5), D.p.z + R(-2, 2), [R(1.2, 3), R(.15, .35), R(.8, 1.8)], pick([0xe6e3d6, 0xb9b7a9, 0xe23a20, 0x2a2a25]), D.v.x * .5 + Math.sin(a) * k, up + R(.3, 1) * v, D.v.z * .5 + Math.cos(a) * k, { hot: true, smoke: i < 2 }); }
}
function crash(why) { // nothing is left of it
  if (!G.dead) droneDown(why); shed(14, 14, 3); craft.visible = false; D.rolling = D.edge = D.pull = 0; D.v.set(0, 0, 0); blast(D.p, 16); pushBlast(D.p, 13, 120); scorch(D.p.x, D.p.z, 9);
}
function fall(dt) { // shot down: it tumbles on with its momentum until it hits something. main.js launches the next one
  if (!craft.visible) return;
  if (!fallen) { fallen = { t: 0, g: Math.max(GRAV, D.alt / 2.6), dir: D.bank < 0 ? -1 : 1, spin: 0 }; D.rolling = D.edge = D.pull = 0; D.v.y = Math.min(D.v.y, 8); D.bank += spin; spin = 0; shed(5, 7, 4); }
  const f = fallen; f.t += dt; if (R() < dt * 2.5) shed(1, 5, 0); f.spin = lerp(f.spin, f.dir * 5.5, ease(1.6, dt)); D.v.x *= Math.exp(-.15 * dt); D.v.z *= Math.exp(-.15 * dt); D.p.addScaledVector(D.v, dt); D.p.y -= f.g / 2 * dt * dt; D.v.y -= f.g * dt; D.sp = D.v.length();
  D.pitch = lerp(D.pitch, Math.atan2(D.v.y, Math.hypot(D.v.x, D.v.z)) + Math.sin(f.t * 5) * .3, ease(2.4, dt)); D.h += Math.sin(f.t * 4) * f.dir * dt * .9; D.bank += f.spin * dt; pose();
  way.copy(D.p).addScaledVector(D.f, -plane.len * .3); trail(way, 'smoke', dt * 2); burn(way, .9, dt * 2);
  const h = houseAt(D.p.x, D.p.z), on = h && D.p.y < h.y + h.h + 1; if (on) hitHouse(h, 400, way.copy(D.p).addScaledVector(D.v, -1)); if (on || D.alt < 1.5) { D.p.y = Math.max(D.p.y, groundY(D.p.x, D.p.z) + 1); crash(); }
}

/* seen from above */
const TOPALT = 75;                                                    // height above the ground
// It hangs in the air and goes where the stick points: off at once, gliding a little when let go, leaning into every push. The nose turns to where it shoots, or to where it goes.
// input.roll is a dash to the right or left on the screen.
let tx = 0, tz = 0;                                                   // how it leans, as a push over the ground
function stepTop(dt) {
  const P = plane, N = nimble(), l = Math.max(1, Math.hypot(input.x, input.y)), sp = P.speed * 1.05; let gx = input.x / l * sp, gz = -input.y / l * sp; D.pull = 0;
  const edge = v => smooth((Math.abs(v) - HALF * .86) / (HALF * .12)), ex = gx * D.p.x > 0 ? edge(D.p.x) : 0, ez = gz * D.p.z > 0 ? edge(D.p.z) : 0; gx *= 1 - ex; gz *= 1 - ez; D.edge = Math.max(ex, ez); // slows down at the edge
  const faster = gx * path.x + gz * path.z > path.x * path.x + path.z * path.z - 1, e = ease((faster ? 5.5 : 3.6) * Math.sqrt(N), dt), ax = (gx - path.x) * e, az = (gz - path.z) * e, x0 = path.x, z0 = path.z;
  path.x += ax; path.z += az; const calmT = ease(9, dt); tx = lerp(tx, ax / dt * .0032 + path.x * .0016, calmT); tz = lerp(tz, az / dt * .0032 + path.z * .0016, calmT);
  path.y = lerp(path.y, clamp((Math.max(groundY(D.p.x, D.p.z), groundY(D.p.x + path.x * .7, D.p.z + path.z * .7)) + TOPALT - D.p.y) * 2, -45, 45), ease(5, dt));
  const face = input.fire ? Math.atan2(aim.x - D.p.x, aim.z - D.p.z) : Math.hypot(path.x, path.z) > 8 ? Math.atan2(path.x, path.z) : D.h, most = 3.2 + 2.6 * N, was = D.turn;
  D.turn = lerp(was, clamp(wrap(face - D.h) * 7, -most, most), ease(7 + 5 * N, dt)); D.h = wrap(D.h + (was + D.turn) / 2 * dt);
  const s = Math.sin(D.h), c = Math.cos(D.h), side = evade(dt, .6 / Math.sqrt(N));
  D.bank = clamp(swing(roll, clamp(tz * s - tx * c - D.turn * .05, -.8, .8), 9 + 5 * N, .6, dt), -1, 1); D.pitch = lerp(D.pitch, clamp(-(tx * s + tz * c), -.5, .5), ease(9, dt));
  D.v.copy(path).add(slip); D.v.x += side / dt; D.sp = Math.hypot(path.x, path.z); D.p.x += (x0 + path.x) / 2 * dt + slip.x * dt + side; D.p.z += (z0 + path.z) / 2 * dt + slip.z * dt; D.p.y += (path.y + slip.y) * dt; pose();
  if (G.hull < G.hullMax * .35) trail(way.copy(D.p).addScaledVector(D.f, -P.len * .4), 'smoke', dt);
}

return { stepFlight, putAircraft, rockCraft };
})();

/* ---------- everything else that moves ---------- */
const { moveUnits, kick, jolt, addShot, lob, stepShots, pushBlast, hitHouse, houseAt, ignite, fell, treesNear, wreck, wrecks, stepDebris, scrap } = (() => {
const TURN = Math.PI * 2, p1 = V(), up = V(), ax = V(), sz = V(), dq = new T.Quaternion(), qa = new T.Quaternion(), qb = new T.Quaternion(), qc = new T.Quaternion(), mx = new T.Matrix4(), col = new T.Color();
const few = n => lite ? Math.ceil(n / 2) : n;                         // how many pieces to throw: fewer on a phone

/* ---------- debris ---------- */
// One pool of chunks in two shapes: rough boxes (plates, beams, bricks) and drums (wheels, barrels).
// They fly, bounce, slide or roll, settle on a flat side, lie for a while and sink into the ground. When the pool is full the oldest go first.
const mBits = lam();
{ // each chunk has its own warmth, so fresh wreckage glows in the thermal view and masonry doesn't
  const cold = mBits.onBeforeCompile;
  mBits.onBeforeCompile = s => {
    cold(s);
    s.vertexShader = 'attribute float warm;\nvarying float vWarm;\n' + s.vertexShader.replace('#include <begin_vertex>', '#include <begin_vertex>\n  vWarm = warm;');
    s.fragmentShader = 'varying float vWarm;\n' + s.fragmentShader.replace('vec3(g * .42 + .03)', 'vec3(mix(g * .42 + .03, .72 + g * .4, vWarm))');
  };
  mBits.customProgramCacheKey = () => 'bits';
}
const kit = [0, 1].map(k => {
  let g;
  if (k) g = merge([[cyl(.5, .5, 1, 9), 0xb4b4b4], [cyl(.24, .24, 1.06, 7), 0xffffff]]);
  else {
    const b = box(1, 1, 1).toNonIndexed(), a = b.attributes.position; // knock the corners about, so it reads as broken off something
    for (let i = 0; i < a.count; i++) { const x = a.getX(i), y = a.getY(i), z = a.getZ(i), n = (x > 0) + 2 * (y > 0) + 4 * (z > 0); a.setXYZ(i, x * (.8 + n * 5 % 4 * .1), y * (.85 + n * 3 % 4 * .1), z * (.78 + n * 7 % 5 * .09)); }
    g = merge([[b, 0xffffff]]);
  }
  const n = (lite ? [64, 14] : [124, 28])[k], m = new T.InstancedMesh(g, mBits, n), white = new T.Color(1, 1, 1);
  g.setAttribute('warm', new T.InstancedBufferAttribute(new Float32Array(n), 1));
  m.castShadow = !lite; m.receiveShadow = true; m.frustumCulled = m.visible = false; m.instanceMatrix.array.fill(0);
  for (let i = 0; i < n; i++) m.setColorAt(i, white);
  scene.add(m);
  return {
    m, warm: g.attributes.warm, next: 0, live: 0,
    list: Array.from({ length: n }, (_, i) => ({ i, on: false, rest: false, round: !!k, smoke: false, x: 0, y: 0, z: 0, vx: 0, vy: 0, vz: 0, wx: 0, wy: 0, wz: 0, q: new T.Quaternion(), hx: 1, hy: 1, hz: 1, e: .3, t: 0, keep: 9 })),
  };
});

// Throw one chunk from x, y, z. size [x, y, z] with y the thin way (a wheel: [diameter, width, diameter]), then colour and velocity.
// round: a wheel or barrel. hot: glows in the thermal view. smoke: leaves a trail while it flies. e: bounce 0..1. spin: rad/s.
function scrap(x, y, z, size, colour, vx, vy, vz, { round = false, hot = false, smoke = false, e = .28, spin = 9 } = {}) {
  const s = kit[round ? 1 : 0], n = s.list.length; let b = s.list[s.next];
  for (let i = 0; i < 12 && b.on; i++) { s.next = (s.next + 1) % n; b = s.list[s.next]; }
  s.next = (s.next + 1) % n; if (!b.on) s.live++;
  Object.assign(b, { on: true, rest: false, smoke, x, y, z, vx, vy, vz, wx: R(-spin, spin), wy: R(-spin, spin) * .5, wz: R(-spin, spin), hx: size[0] / 2, hy: size[1] / 2, hz: size[2] / 2, e, t: 0, keep: R(8, 13) });
  if (round) b.q.setFromUnitVectors(UP, ax.set(vz, R(-.4, .4), -vx + .001).normalize()); else b.q.set(R(-1, 1), R(-1, 1), R(-1, 1), R(-1, 1)).normalize(); // a wheel leaves with its axle across the way it flies
  s.m.setColorAt(b.i, col.set(colour)); s.m.instanceColor.needsUpdate = true; s.warm.array[b.i] = hot ? 1 : 0; s.warm.needsUpdate = true;
  return b;
}

// One step for a loose body b, a chunk or a turret. Returns how hard it struck the ground, 0 if it didn't.
function tumble(b, dt) {
  b.y += b.vy * dt - GRAV / 2 * dt * dt; b.vy -= GRAV * dt; b.x += b.vx * dt; b.z += b.vz * dt;
  const w = Math.hypot(b.wx, b.wy, b.wz), gy = groundY(b.x, b.z);
  if (w > .01) b.q.premultiply(dq.setFromAxisAngle(ax.set(b.wx / w, b.wy / w, b.wz / w), w * dt)).normalize();
  if (b.y > gy + b.hx + b.hy + b.hz) return 0;
  const { x: nx, y: ny, z: nz } = groundN(b.x, b.z, up), { x, y, z, w: s } = b.q;                    // which way is up from the ground here, and how it is turned
  const Xx = 1 - 2 * (y * y + z * z), Xy = 2 * (x * y + s * z), Xz = 2 * (x * z - s * y), Yx = 2 * (x * y - s * z), Yy = 1 - 2 * (x * x + z * z), Yz = 2 * (y * z + s * x), Zx = 2 * (x * z + s * y), Zy = 2 * (y * z - s * x), Zz = 1 - 2 * (x * x + y * y); // its own three axes
  const ux = Xx * nx + Xy * ny + Xz * nz, uy = Yx * nx + Yy * ny + Yz * nz, uz = Zx * nx + Zy * ny + Zz * nz; // how much each of them points up
  const low = b.round ? Math.sqrt(Math.max(0, 1 - uy * uy)) * b.hx + Math.abs(uy) * b.hy : Math.abs(ux) * b.hx + Math.abs(uy) * b.hy + Math.abs(uz) * b.hz;
  if (b.y > gy + low) return 0;                                       // its lowest corner is still off the ground
  b.y = gy + low; const vn = b.vx * nx + b.vy * ny + b.vz * nz; let tx = b.vx - vn * nx, tz = b.vz - vn * nz;
  if (vn < -2.6) { // bounce: lose speed, and start to roll the way it is going
    const k = R(.35, .75), out = -vn * b.e; b.vy = (b.vy - vn * ny) * .7 + ny * out; b.vx = tx * .7 + nx * out; b.vz = tz * .7 + nz * out;
    b.wx = b.wx * k + tz / low * .4; b.wz = b.wz * k - tx / low * .4; b.wy *= k; return -vn;
  }
  tx += GRAV * nx * ny * dt; tz += GRAV * nz * ny * dt; const sp = Math.hypot(tx, tz);                // downhill
  if (b.round && Math.abs(uy) < .5 && sp > 1.6) { // a wheel on its rim rolls on along its own line
    const n = Math.hypot(Yx, Yz) || 1, a = Yx / n, c = Yz / n, along = tx * c - tz * a, k = ease(8, dt), keep = Math.exp(-.5 * dt);
    b.vx = lerp(tx, c * along, k) * keep; b.vz = lerp(tz, -a * along, k) * keep; b.vy = -(nx * b.vx + nz * b.vz) / ny; b.wx = b.vz / b.hx; b.wz = -b.vx / b.hx; b.wy *= keep; return 0;
  }
  const slow = Math.max(0, 1 - 13 * dt / Math.max(sp, .01)); b.vx = tx * slow; b.vz = tz * slow; b.vy = -(nx * b.vx + nz * b.vz) / ny; // sliding
  // Topple onto a flat side. Thin things prefer their broad face, so a plate doesn't stay on its edge, nor a wheel on its rim.
  const ka = Math.abs(ux) / b.hx, kb = Math.abs(uy) / b.hy, kc = Math.abs(uz) / b.hz; let Nx, Ny, Nz, f;
  if (b.round || kb >= ka && kb >= kc) { Nx = Yx; Ny = Yy; Nz = Yz; f = uy; } else if (ka >= kc) { Nx = Xx; Ny = Xy; Nz = Xz; f = ux; } else { Nx = Zx; Ny = Zy; Nz = Zz; f = uz; }
  if (f < 0) { Nx = -Nx; Ny = -Ny; Nz = -Nz; }
  const cx = Ny * nz - Nz * ny, cy = Nz * nx - Nx * nz, cz = Nx * ny - Ny * nx, off = Math.hypot(cx, cy, cz), k = ease(12, dt), go = off > .002 ? Math.min(7, off * 11 + .4) / off : 0;
  b.wx = lerp(b.wx, cx * go, k); b.wy = lerp(b.wy, cy * go, k); b.wz = lerp(b.wz, cz * go, k);
  if (off < .06 && sp < .6) { b.rest = true; b.vx = b.vy = b.vz = 0; }
  return 0;
}
function stepBits(dt) {
  for (const s of kit) {
    if (!s.live) continue; let moved = false;
    for (const b of s.list) {
      if (!b.on) continue; b.t += dt;
      if (!b.rest && b.t < b.keep + 4) {
        const hit = tumble(b, dt); if (hit > 9 && b.hx > .7 && R() < .5) dust(b.x, b.z, 1.4);
        if (b.smoke) { if (hit) b.smoke = false; else trail(p1.set(b.x, b.y, b.z), 'smoke', dt); }
      } else if (b.t > b.keep) { b.rest = true; b.y -= dt * .6; if (b.y < groundY(b.x, b.z) - Math.max(b.hx, b.hy, b.hz)) { b.on = false; s.live--; } }
      else continue;                                                  // lying still: nothing to redraw
      moved = true; if (b.on) mx.compose(ax.set(b.x, b.y, b.z), b.q, sz.set(b.hx * 2, b.hy * 2, b.hz * 2)); else mx.makeScale(0, 0, 0);
      s.m.setMatrixAt(b.i, mx);
    }
    if (moved) s.m.instanceMatrix.needsUpdate = true;
    s.m.visible = s.live > 0;
  }
}

/* ---------- thrown bodies ---------- */
// A person knocked off their feet, or a wreck sent hopping. The whole path follows from these start values, so it is the same at any frame rate.
// o: who, with x y z. old: the toss it is already in, if any. dx, dz: direction. sp: speed over the ground. rise: speed upward. a: how far it tips by landing, top first along dx, dz.
function toss(o, old, dx, dz, sp, rise, a) {
  const y = o.y + (old ? old.h : 0), j = { t: 0, T: .42, dx, dz, sp, rise, y, land: 0, h: y - o.y, a: 0, a0: 0, a1: a, tx: dx, tz: dz };
  while (j.T < 5 && y + rise * j.T - GRAV / 2 * j.T * j.T > groundY(o.x + dx * sp * j.T, o.z + dz * sp * j.T)) j.T += .04; // where it comes down again, over whatever hill
  j.land = Math.max(0, GRAV * j.T - rise);
  if (old) { j.a = j.a0 = old.a; j.a1 = old.a1 + Math.round(a / TURN) * TURN; j.tx = old.tx; j.tz = old.tz; } // already tipping: keep the axis, or it would jump
  return j;
}
const reach = (j, t) => t < j.T ? j.sp * t : j.sp * (j.T + (1 - Math.exp(-(t - j.T) * 5)) * .13);    // how far it has come after t seconds: it slides a little after landing
function flight(o, j, dt) { // one step along the toss; returns the distance covered
  const was = reach(j, j.t); j.t += dt; const t = j.t, b = t - j.T, s = Math.min(1, t / j.T), d = reach(j, t) - was; o.x += j.dx * d; o.z += j.dz * d; o.y = groundY(o.x, o.z);
  j.h = Math.max(0, b < 0 ? j.y + j.rise * t - GRAV / 2 * t * t - o.y : j.land > 5 ? j.land * .2 * b - GRAV / 2 * b * b : 0); // a small second hop
  j.a = lerp(j.a0, j.a1, j.rise > 3 ? s : s * s); return d;           // someone who just falls over goes down faster and faster
}
function lay(g, x, y, z, yaw, j, tall, flat, tilt) { // put a model where its toss says. tall, flat: height of its middle when upright and when lying. tilt: how much it follows the slope
  const s = Math.sin(j.a), c = Math.cos(j.a), m = Math.abs(c) * tall + Math.abs(s) * flat; groundN(x, z, up); up.lerp(UP, 1 - tilt).normalize();
  qc.setFromUnitVectors(UP, up); g.quaternion.copy(qc).multiply(qa.setFromAxisAngle(ax.set(j.tz, 0, -j.tx), j.a)).multiply(qb.setFromAxisAngle(UP, yaw));
  g.position.set(-tall * j.tx * s, m - c * tall, -tall * j.tz * s).applyQuaternion(qc); g.position.x += x; g.position.y += y + j.h; g.position.z += z;
}
const tallMan = g => 1.08 * g.scale.y, flatMan = g => .28 * g.scale.y;
function blown(o, old, p, r) { // the toss a blast of radius r at p gives the person o
  const dx = o.x - p.x, dz = o.z - p.z, d = Math.hypot(dx, dz), a = d < .5 ? R(TURN) : Math.atan2(dx, dz) + R(-.25, .25);
  const near = clamp(1.3 - d / r, .12, 1), big = clamp(r / 16, .8, 1.4), rise = (7.5 + 10 * near) * big * R(.85, 1.15);
  return toss(o, old, Math.sin(a), Math.cos(a), (5 + 10 * near) * big * R(.8, 1.2), rise, (H + (rise > 15 ? TURN : 0)) * (R() < .7 ? 1 : -1));
}
function flail(u, j) { // arms and legs belong to enemies.js, but it leaves a person alone while they are down
  if (!u.legs) return; const s = j.t < j.T ? Math.sin(j.t * 17) * .8 : .16;
  for (let i = 0; i < u.legs.length; i++) if (u.legs[i].rotation) u.legs[i].rotation.x = i ? -s : s;
}

/* ---------- trees ---------- */
// A grid over the field, so that nobody has to look at all the trees. Built anew when world.js has planted others.
const CELL = 24, SIDE = Math.ceil((HALF + 60) * 2 / CELL), first = new Int32Array(SIDE * SIDE + 1), found = []; let planted = null, rows = [];
const cellOf = v => clamp(Math.floor((v + HALF + 60) / CELL), 0, SIDE - 1);
function treesNear(x, z, r) { // the trees around a place and a few more. The list is reused: don't keep it
  if (planted !== trees[0] || rows.length !== trees.length) {
    planted = trees[0]; first.fill(0); for (const t of trees) first[cellOf(t.z) * SIDE + cellOf(t.x) + 1]++; for (let i = 1; i < first.length; i++) first[i] += first[i - 1];
    const at = first.slice(); rows = new Array(trees.length); for (const t of trees) rows[at[cellOf(t.z) * SIDE + cellOf(t.x)]++] = t;
  }
  found.length = 0; for (let j = cellOf(z - r); j <= cellOf(z + r); j++) for (let i = first[j * SIDE + cellOf(x - r)], e = first[j * SIDE + cellOf(x + r) + 1]; i < e; i++) found.push(rows[i]); return found;
}
const falling = [];
function fell(x, z, r, push = 1, dir) { // knock down trees within r of a point, away from it or toward heading dir. push: 1 a vehicle, 2 or more a blast
  let n = 0; for (const t of treesNear(x, z, r)) { if (t.down) continue; const dx = t.x - x, dz = t.z - z; if (dx * dx + dz * dz < r * r) tip(t, dir ?? Math.atan2(dx, dz), push, n++ < 5); }
}
function tip(t, dir, push, chips) { // one tree starts to fall toward dir
  t.down = true; t.f = .01; t.dir = dir; t.spin = R(.28, .45) * push; falling.push(t);
  if (chips) for (let i = few(2); i--;) scrap(t.x, t.y + R(1, 3) * t.s, t.z, [R(.9, 2.2), .2, .26], 0x8a6a44, Math.sin(dir) * R(2, 5) * push + R(-3, 3), R(5, 11), Math.cos(dir) * R(2, 5) * push + R(-3, 3), { spin: 14 });
}
function stepTrees(dt) {
  for (let i = falling.length; i--;) {
    const t = falling[i]; t.spin += Math.sin(t.f * 1.45) * 5 * dt; t.f += t.spin * dt; // tips like a pole: slowly at first, then faster and faster
    if (t.f >= 1) {
      t.f = 1; if (t.spin > 1.2) for (let k = 0; k < few(3); k++) dust(t.x + Math.sin(t.dir) * R(2, 7) * t.s, t.z + Math.cos(t.dir) * R(2, 7) * t.s, 1.5);
      if (t.spin > .5) t.spin *= -.34; else falling.splice(i, 1);     // a bounce or two, each smaller
    }
    placeTree(t);
  }
}

/* ---------- houses ---------- */
// A damaged house leans away from the blow, sags, trembles and drops bits. When its strength is gone it comes down in a little over half a second.
// h.fx holds this while it matters: lean (springs), where the lean is heading, sag, and t: seconds since it began to fall, -1 before.
const shaky = [];
function houseAt(x, z) { // the standing house over this spot, if any
  for (const h of houses) { const dx = x - h.x, dz = z - h.z; if (h.down || dx > h.r || dx < -h.r || dz > h.r || dz < -h.r) continue; const c = Math.cos(h.a), n = Math.sin(h.a); if (Math.abs(dx * c - dz * n) < h.w / 2 && Math.abs(dx * n + dz * c) < h.d / 2) return h; }
  return null;
}
function tint(o) { // one of the colours a model is painted with, so that pieces of it match
  let a = null; o.traverse(m => { a = a || m.geometry && m.geometry.attributes.color; });
  if (!a) return col.set(0xc9b48c); const i = Math.random() * a.count | 0; return col.setRGB(a.getX(i), a.getY(i), a.getZ(i));
}
function crumble(h, n, y, out, rise) { // n pieces break off around height y above its floor and fly outward
  const c = Math.cos(h.a), s = Math.sin(h.a);
  for (let i = few(n); i--;) {
    const a = R(-.5, .5) * h.w, b = R(-.5, .5) * h.d, x = a * c + b * s, z = b * c - a * s, l = Math.hypot(x, z) || 1, v = R(.35, 1) * out;
    scrap(h.x + x, h.y + y * R(.7, 1.1), h.z + z, R() < .6 ? [R(1.3, 3.2), R(.25, .42), R(1, 2)] : [R(.7, 1.3), R(.5, .8), R(.7, 1.3)], tint(h.mesh), x / l * v + R(-2, 2), R(.4, 1) * rise, z / l * v + R(-2, 2), { e: .14, spin: 5 });
  }
}
const houseDust = (h, size) => dust(h.x + R(-.6, .6) * h.w, h.z + R(-.6, .6) * h.d, size);
function hitHouse(h, dmg, p) { // p: where the blow came from, if known
  if (h.down || !(dmg > 0)) return;
  if (!h.fx) { h.fx = { lx: spring(), lz: spring(), gx: 0, gz: 0, sag: 0, t: -1, part: 0 }; shaky.push(h); }
  const f = h.fx, full = h.full || 260, from = p || D.p, dx = h.x - from.x, dz = h.z - from.z, d = Math.hypot(dx, dz) || 1, k = Math.min(1, dmg / full), was = h.hp / full;
  h.hp -= dmg; const left = h.hp / full;
  f.gx += dx / d * k * .15; f.gz += dz / d * k * .15; f.lx.v += dx / d * Math.min(1, k * 4); f.lz.v += dz / d * Math.min(1, k * 4);
  if (was > .7 && left <= .7 || was > .38 && left <= .38) { crumble(h, 6, h.h + 1, 6, 6); for (let i = 0; i < 5; i++) houseDust(h, 2.6); }
  if (left <= 0) { h.down = true; f.t = 0; snd.crash(loud(h)); }
}
function poseHouse(h, high, wide) { // lean over its foundation, squashed to a share of its height
  const f = h.fx, a = Math.hypot(f.lx.x, f.lz.x) || 1e-4;
  h.mesh.quaternion.copy(qa.setFromAxisAngle(ax.set(f.lz.x / a, 0, -f.lx.x / a), a)).multiply(qb.setFromAxisAngle(UP, h.a)); h.mesh.scale.set(wide, high, wide);
}
function resetHouse(h) { h.fx = null; h.mesh.rotation.set(0, h.a, 0); h.mesh.scale.setScalar(1); h.rubble.scale.setScalar(1); }
function stepHouses(dt) {
  for (let i = shaky.length; i--;) {
    const h = shaky[i], f = h.fx, hurt = clamp(1 - h.hp / (h.full || 260), 0, 1);
    if (f.t < 0) {
      swing(f.lx, f.gx, 17, .14, dt); swing(f.lz, f.gz, 17, .14, dt); f.sag = lerp(f.sag, hurt * .13, ease(5, dt)); poseHouse(h, 1 - f.sag, 1);
      if (hurt > .3 && R() < dt * hurt * 2.5) houseDust(h, 2.2); if (hurt > .5) trail(p1.set(h.x + h.w * .2, h.y + h.h + 1.4, h.z), 'smoke', dt * .4); // about to go
      continue;
    }
    f.t += dt; const k = Math.min(1, f.t / .62), g = Math.hypot(f.gx, f.gz) || 1, lean = .1 + k * .3;
    swing(f.lx, f.gx / g * lean, 11, .5, dt); swing(f.lz, f.gz / g * lean, 11, .5, dt); poseHouse(h, (1 - f.sag) * (1 - .88 * k * k), 1 + .14 * k);
    if (R() < dt * 60) houseDust(h, R(2.8, 4.2));
    if (f.part < 1) { f.part = 1; crumble(h, 7, h.h + 1.4, 8, 9); }
    if (f.part < 2 && k > .4) { f.part = 2; h.rubble.visible = true; crumble(h, 8, h.h * .6, 11, 6); }
    h.rubble.scale.y = clamp((k - .4) / .6, .1, 1);                   // the heap builds up as the walls come down
    if (k < 1) continue;
    h.mesh.visible = false; shaky.splice(i, 1); resetHouse(h); addShake(.35 * loud(h), h); crumble(h, 3, 1, 9, 8);
    for (let n = few(14); n--;) { const a = R(TURN); dust(h.x + Math.sin(a) * h.r, h.z + Math.cos(a) * h.r, R(3, 4)); }
  }
}

/* ---------- blasts ---------- */
const last = { x: 0, y: 0, z: 0, r: 0, at: -1 };                      // the latest blast on the ground, for someone who dies of it a moment after the push
// Called by explode() in weapons.js: everything loose near p reacts. Damage to units is dealt separately.
function pushBlast(p, r, dmg) {
  jolt(p, r); const high = Math.max(0, p.y - groundY(p.x, p.z)) / r; if (high >= 1) return; // up in the air it only rocks what is close
  r *= Math.sqrt(1 - high * high); last.x = p.x; last.y = p.y; last.z = p.z; last.r = r; last.at = time;
  fell(p.x, p.z, r * .8, 2.4); pushPeople(p, r);
  for (const w of wrecks) if (w.t === 0 && w.by === 'blast' && !w.blown && !w.air) blowWreck(w, p, r); // killed by this same blast an instant ago
  for (const h of houses) { const d = dist(h, p) - h.r * .7; if (d < r) hitHouse(h, dmg * (d < 0 ? 1 : 1 - d / r), p); }
  for (const f of fuel) if (dist(f, p) < r + f.r) ignite(f);
  for (const s of kit) if (s.live) for (const b of s.list) if (b.on && b.rest && b.t < b.keep) { // debris lying about is kicked up again
    const dx = b.x - p.x, dz = b.z - p.z, d = Math.hypot(dx, dz) || .1; if (d > r) continue;
    const k = 1.2 - d / r; b.rest = false; b.vx = dx / d * 13 * k; b.vz = dz / d * 13 * k; b.vy = R(7, 15) * k; b.wx = R(-8, 8); b.wz = R(-8, 8);
  }
}
function pushPeople(p, r) { // throw those close by, scare those a little farther off
  for (const u of units) {
    if (!KIND[u.k].man) continue; const d = dist(u, p);
    if (d < r * 1.3) { const m = u.phys || (u.phys = motion(u)); m.fly = blown(u, m.fly, p, r); m.lie = R(.7, 1.6); u.down = m.fly.T + m.lie + UPTIME; scare(u, Math.atan2(u.x - p.x, u.z - p.z)); }
    else if (d < r * 2.2) scare(u, Math.atan2(u.x - p.x, u.z - p.z));
  }
}
function shove(m, rel, s) { m.pit.v += Math.cos(rel) * s; m.rol.v -= Math.sin(rel) * s; } // rock a hull: pushed toward rel (0 = forward), the far side dips
// An explosion of radius r at p rocks the player's aircraft, vehicles and aircraft around it. No damage. pushBlast calls it; call it yourself for explosions that only use blast().
function jolt(p, r) {
  rockCraft(p, r); const far = r * 1.7 + 5;
  for (const u of units) {
    const m = u.phys; if (!m || KIND[u.k].man) continue;
    const dx = u.x - p.x, dz = u.z - p.z, d = Math.hypot(dx, dz) || .1, q = 1 - Math.hypot(d, u.y + 2 - p.y) / far; if (q <= 0) continue;
    const s = q * clamp(r / 14, .4, 1.6) * 2 / Math.sqrt(m.mass);
    shove(m, Math.atan2(dx, dz) - u.yaw, s * 1.5); m.hop.v += s * 2.4; m.px += dx / d * s * 5; m.pz += dz / d * s * 5;
  }
}
const lit = [], later = [];                                           // burning fuses, and things due to happen a moment from now: {t, f}
function ignite(f) { if (f.live) { f.live = false; lit.push({ f, t: .18 }); } } // the short fuse makes dumps go off one after another
function burst(f) {
  f.mesh.visible = false; explode(V(f.x, f.y + 1.5, f.z), 18, 190);
  for (let i = few(5); i--;) { const a = R(TURN), v = R(4, 11); scrap(f.x, f.y + 2, f.z, [2, 2.6, 2], 0xc2482f, Math.sin(a) * v, R(16, 28), Math.cos(a) * v, { round: true, hot: true, smoke: i < 2, spin: 12 }); }
}

/* ---------- wrecks ---------- */
// What is left of a unit: {u, g, x, y, z, yaw, r, t (seconds since it died), man, by, j (its toss)}. A vehicle's wreck is an obstacle until it starts to sink. air: it is still falling.
const wrecks = [], LIE = 4.2, STAND = 26, HULL = [0x3a4540, 0x2c3431, 0x46544f, 0x24241f];           // seconds before a body and a wrecked vehicle sink into the ground
function scatter(w, n, big, vx = 0, vz = 0) { // plates and one red piece fly off a vehicle
  for (let i = few(n); i--;) { const a = R(TURN), v = R(4, 14); scrap(w.x + Math.sin(a) * w.r * .5, w.y + 2.2 * big, w.z + Math.cos(a) * w.r * .5, [R(1.1, 2.8) * big, .2 * big, R(.8, 1.9) * big], i ? pick(HULL) : 0xe23a20, Math.sin(a) * v + vx, R(8, 22), Math.cos(a) * v + vz, { hot: true, smoke: i < 2 }); }
}
function wreck(u, by) { // a unit has just died: take over its model
  const k = KIND[u.k], m = u.phys || (u.phys = motion(u)), g = u.g, s = g.scale.y, big = u.r / 4.2;
  const w = { u, g, x: u.x, y: u.y, z: u.z, yaw: u.yaw, r: u.r * .8, mass: m.mass, t: 0, man: !!k.man, by, air: null, blown: false, flat: false, press: 1, sink: 0, tall: k.man ? tallMan(g) : 1.1 * s, low: k.man ? flatMan(g) : s, j: null, tur: null, tb: null };
  wrecks.push(w); let n = 0;
  for (let i = wrecks.length; i--;) { const o = wrecks[i]; if (o.man === w.man && ++n > (w.man ? lite ? 8 : 18 : lite ? 7 : 12)) o.t = Math.max(o.t, w.man ? LIE : STAND); } // too many: the oldest go now
  const hitNow = by === 'blast' && last.at === time && dist(u, last) < last.r * 1.4;
  if (k.man) {
    const a = (by === 'ally' ? Math.PI : Math.atan2(u.x - D.p.x, u.z - D.p.z)) + R(-.7, .7);
    w.j = by === 'ally' ? toss(w, m.fly, Math.sin(a), Math.cos(a), 6, 9, H) : toss(w, m.fly, Math.sin(a), Math.cos(a), 2.6, 0, R() < .75 ? H : -H); // just falls over, unless a blast claims him
    if (hitNow) blowWreck(w, last, last.r); return;
  }
  g.traverse(o => { if (o.isMesh) o.material = mChar; });
  if (k.air) { w.air = { vx: m.vx, vy: Math.min(4, m.vy), vz: m.vz, hover: !!k.hover, spin: 0, dir: R() < .5 ? -1 : 1, rx: g.rotation.x, rz: g.rotation.z }; scatter(w, 5, big, m.vx, m.vz); return; }
  scorch(u.x, u.z, u.r * 1.5); w.j = toss(w, null, Math.sin(u.yaw), Math.cos(u.yaw), u.v * .8, m.mass < 1.6 ? 8 : 5.5, R(.05, .1)); { const a = R(TURN); w.j.tx = Math.sin(a); w.j.tz = Math.cos(a); }
  if (u.tur && (by !== 'gun' || k.boss || R() < .65)) { // the turret flies off
    const t = u.tur; scene.attach(t); const q = t.scale.y, a = R(TURN), v = R(3, 8); p1.set(0, .4 * q, 0).applyQuaternion(t.quaternion).add(t.position); w.tur = t;
    w.tb = { x: p1.x, y: p1.y, z: p1.z, vx: Math.sin(a) * v, vy: R(19, 28), vz: Math.cos(a) * v, wx: R(-6, 6), wy: R(-3, 3), wz: R(-6, 6), q: t.quaternion, hx: .95 * q, hy: .4 * q, hz: 1.05 * q, e: .22, round: false, rest: false };
  }
  scatter(w, k.boss ? 14 : 8, big);
  for (let i = few(m.wheels ? 4 : 3); i--;) { const a = u.yaw + (i % 2 ? H : -H) + R(-.8, .8), v = R(5, 12), d = m.wheels ? 1.8 : 1.4 * big; scrap(u.x + Math.sin(a) * u.r * .7, u.y + d, u.z + Math.cos(a) * u.r * .7, [d, d * .36, d], 0x38382f, Math.sin(a) * v, R(6, 14), Math.cos(a) * v, { round: true, hot: true, e: .45, spin: 4 }); }
  pushPeople(u, 10 * Math.sqrt(big)); jolt(u, 10 * big);
  if (hitNow) blowWreck(w, last, last.r);
  if (k.boss) for (const t of [.4, .85, 1.5]) later.push({ t, f: () => blast(V(w.x + R(-6, 6), w.y + 3, w.z + R(-6, 6)), 12) }); // its ammunition goes up
}
function blowWreck(w, p, r) { // the blast that killed it also throws it
  w.blown = true;
  if (w.man) {
    w.j = blown(w, null, p, r); const j = w.j;
    if (R() < .5) scrap(w.x, w.y + 3, w.z, [.22, .18, 2.8], 0x24241f, j.dx * j.sp * .7 + R(-3, 3), j.rise * R(.7, 1.1), j.dz * j.sp * .7 + R(-3, 3), { spin: 13 }); // his rifle
    return;
  }
  const dx = w.x - p.x, dz = w.z - p.z, d = Math.hypot(dx, dz), a = d < 1 ? R(TURN) : Math.atan2(dx, dz), sx = Math.sin(a), cz = Math.cos(a), hard = clamp(1.4 - d / r, .3, 1) * clamp(r / 16, .6, 1.4);
  if (w.mass < 1.6 && hard > .55) w.j = toss(w, null, sx, cz, R(5, 9) * hard, R(13, 17) * Math.sqrt(hard), R() < .5 ? H : Math.PI); // a light one goes over onto its side or roof
  else { const j = w.j = toss(w, null, sx, cz, R(2.5, 5) * hard, 5 + 3 * hard, R(.05, .1)); j.tx = sx; j.tz = cz; }
  if (w.tb) { w.tb.vx += sx * 7 * hard; w.tb.vz += cz * 7 * hard; w.tb.vy += 4 * hard; }
}
function flatten(w) { // rolled over by something far heavier
  if (w.flat) return; w.flat = true; snd.crash(loud(w) * .5);
  for (let i = few(5); i--;) { const a = R(TURN), v = R(3, 10); scrap(w.x, w.y + 1.4, w.z, [R(1, 2), .2, R(.7, 1.4)], 0x33302b, Math.sin(a) * v, R(4, 10), Math.cos(a) * v, { hot: true }); dust(w.x, w.z, 2); }
}
function plunge(w, dt) { // an aircraft that was shot down: a helicopter spins around itself, the others roll over and dive in
  const a = w.air, g = w.g; a.vy -= GRAV * (a.hover ? .7 : .85) * dt; const k = Math.exp(-.25 * dt); a.vx *= k; a.vz *= k; w.x += a.vx * dt; w.z += a.vz * dt; w.y += a.vy * dt; a.spin = lerp(a.spin, a.dir * (a.hover ? 6.5 : 5), ease(1.4, dt));
  if (a.hover) { w.yaw += a.spin * dt; a.rx = lerp(a.rx, .5, ease(.9, dt)); a.rz = lerp(a.rz, a.dir * .55, ease(.9, dt)); } else { a.rz += a.spin * dt; a.rx = lerp(a.rx, -Math.atan2(a.vy, Math.hypot(a.vx, a.vz)), ease(2.4, dt)); }
  g.rotation.set(a.rx, w.yaw, a.rz, 'YXZ'); g.position.set(w.x, w.y, w.z); p1.set(w.x, w.y + 2, w.z); trail(p1, 'smoke', dt * 2); burn(p1, 1, dt * 2);
  const h = houseAt(w.x, w.z), y = groundY(w.x, w.z), on = h && w.y < h.y + h.h + 1; if (w.y > y + .5 && !on) return;
  if (on) hitHouse(h, 400, w); w.air = null; w.t = 0; w.y = y; p1.set(w.x, y + 2, w.z); blast(p1, 15); scorch(w.x, w.z, 8); pushBlast(V(w.x, y + 2, w.z), 13, 90); scatter(w, a.hover ? 7 : 14, w.u.r / 4.2, a.vx * .4, a.vz * .4);
  const l = Math.hypot(a.vx, a.vz) || 1; w.j = toss(w, null, a.vx / l, a.vz / l || .01, Math.min(7, l * .2), 5, a.dir * .3); if (!a.hover) { g.visible = false; w.t = STAND; w.sink = 99; } // a jet leaves nothing but pieces
}
const gone = w => { scene.remove(w.g); if (w.tur) scene.remove(w.tur); };
function stepWrecks(dt) {
  for (let i = wrecks.length; i--;) {
    const w = wrecks[i]; w.t += dt; if (w.air) { plunge(w, dt); continue; }
    const j = w.j, flew = j.t < j.T, d = flight(w, j, dt); if (d > 0 && j.h < 1.5) outOfSolids(w, w.man ? .8 : w.r);
    if (flew && j.t >= j.T) { // back on the ground
      if (w.man) { w.g.traverse(o => { o.castShadow = false; }); if (j.land > 5) dust(w.x, w.z, 1.4); }
      else if (j.land > 5) { for (let n = few(6); n--;) { const a = R(TURN); dust(w.x + Math.sin(a) * w.r, w.z + Math.cos(a) * w.r, 2.2); } if (j.land > 9) snd.crash(loud(w) * .4); }
    }
    if (w.man) { if (w.t < 2) flail(w.u, j); }
    else {
      if (w.flat) w.g.scale.y = w.g.scale.x * (w.press = lerp(w.press, .42, ease(6, dt)));
      if (w.t < 20) burn(p1.set(w.x, w.y + 3, w.z), 1.5, dt * (w.t < 7 ? 1 : .5));
      const b = w.tb; if (b && !b.rest) {
        const hit = tumble(b, dt); w.tur.position.set(0, -b.hy, 0).applyQuaternion(b.q).add(p1.set(b.x, b.y, b.z));
        if (hit > 8) { for (let n = few(5); n--;) dust(b.x + R(-2, 2), b.z + R(-2, 2), 2.2); snd.clank(loud(b)); snd.crash(loud(b) * .35); fell(b.x, b.z, 2.6); }
        else if (b.vy > -20 && b.y > w.y + 3) trail(p1, 'smoke', dt);
      }
    }
    if (w.t > (w.man ? LIE : STAND)) { const s = dt * (w.man ? .6 : .9); w.sink += s; if (w.tur) w.tur.position.y -= s; }
    lay(w.g, w.x, w.y - w.sink, w.z, w.yaw, j, w.tall, w.low, w.man ? Math.abs(Math.sin(j.a)) : 1);
    if (w.sink > (w.man ? 1.4 : 2.8 * w.tall)) { gone(w); wrecks.splice(i, 1); }
  }
}

/* ---------- units on the ground: finding a way ---------- */
// enemies.js only says where a unit would like to go (u.go). Here that wish is bent around whatever stands in the way.
//
// Obstacles are circles. The first one on the straight line counts together with every circle joined to it by a gap this unit can't fit through: seen
// from the unit they cover one range of angles, and it heads for the end of that range that makes the shorter detour. If something else is in the way
// to that end, it is rounded first in the same manner. A unit remembers which side it took, so it can't dither in the corner between two houses.
const MOST = 1024, FIXED = 0, WRECK = 1, CAR = 2;
const ox = new Float32Array(MOST), oz = new Float32Array(MOST), or = new Float32Array(MOST), osp = new Float32Array(MOST), kind = new Uint8Array(MOST), who = []; // the obstacles of this step
const mark = new Uint8Array(MOST), seenAt = new Float32Array(MOST), stack = new Uint16Array(MOST);
let count = 0;
function put(x, z, r, k, sp, o) { if (count >= MOST) return; ox[count] = x; oz[count] = z; or[count] = r; kind[count] = k; osp[count] = sp; who[count++] = o; }
const cars = [];
function survey() {
  count = 0; for (const s of solid) put(s.x, s.z, s.r, FIXED, 0, s);
  for (const f of fuel) if (f.live) put(f.x, f.z, f.r, FIXED, 0, f);
  for (const w of wrecks) if (!w.man && !w.flat && !w.air && w.t < STAND) put(w.x, w.z, w.r, WRECK, 0, w);
  for (const u of cars) put(u.x, u.z, u.r * .9, CAR, u.v, u);
}
let X = 0, Z = 0, PAD = 0, lo = 0, hi = 0, loFar = 0, hiFar = 0, key = 0, group = 2; // the unit being looked at; the range of blocked angles and how far away its ends are; its first member; its mark
function ahead(h, far) { // the first obstacle on a straight line along heading h that isn't marked 1 (ignore) or part of the latest group; -1 if there is none
  const s = Math.sin(h), c = Math.cos(h); let best = -1;
  for (let i = 0; i < count; i++) {
    if (mark[i] === 1 || mark[i] === group) continue; const dx = ox[i] - X, dz = oz[i] - Z, f = dx * s + dz * c, r = or[i] + PAD; if (f <= 0 || f - r > far) continue;
    const side = dx * c - dz * s; if (side >= r || side <= -r) continue;
    const d = f - Math.sqrt(r * r - side * side); if (d < far) { far = d; best = i; }
  }
  return best;
}
function join(i, a) { // widen the blocked range by obstacle i, seen at angle a from the wish, and by everything joined to it
  let top = 0; stack[top++] = i; mark[i] = group; seenAt[i] = a;
  while (top) {
    const n = stack[--top], dx = ox[n] - X, dz = oz[n] - Z, d = Math.hypot(dx, dz) || .01, r = or[n] + PAD, at = seenAt[n], h = Math.atan2(dx, dz);
    const w = d > r ? Math.asin(r / d) : H + Math.min(.4, (r - d) * .3), far = Math.sqrt(Math.max(1, d * d - r * r)); // too close already: steer a little outward
    if (at - w < lo) { lo = at - w; loFar = far; }
    if (at + w > hi) { hi = at + w; hiFar = far; }
    if (n < key) key = n;
    for (let j = 0; j < count; j++) {
      if (mark[j] === 1 || mark[j] === group) continue; const ex = ox[j] - ox[n], ez = oz[j] - oz[n], q = or[j] + r + PAD; if (ex * ex + ez * ez >= q * q) continue;
      mark[j] = group; seenAt[j] = at + wrap(Math.atan2(ox[j] - X, oz[j] - Z) - h); stack[top++] = j;
    }
  }
}
const detour = (a, far) => far * (1 - Math.cos(Math.min(a, Math.PI)) + (a < H ? .6 * Math.sin(a) : .6)); // roughly what it costs to pass an end that is far away at angle a from the wish
function findWay(u, k, m, pad) { // the heading to take now, keeping pad clear on both sides; null when hemmed in all around
  X = u.x; Z = u.z; PAD = pad;
  for (let i = 0; i < count; i++) mark[i] = kind[i] === CAR && (who[i] === u || osp[i] > u.gas * .7 || m.mass > who[i].phys.mass * 2.5) || kind[i] === WRECK && m.mass > 9 ? 1 : 0; // the heaviest push the rest aside
  let h = u.go, far = k.man ? 15 : 21 + 2 * u.r; group = 2;
  for (let n = 0; n < 7; n++) {
    const i = ahead(h, far); if (i < 0) return h;
    if (n < 5) { group++; lo = hi = 0; key = MOST; }                  // still going back and forth after that: treat the last two as one
    join(i, wrap(Math.atan2(ox[i] - X, oz[i] - Z) - h)); if (hi - lo > 6.1) return null;
    let old = m.sides.find(s => s.key === key && s.till > time); const side = old ? old.side : detour(hi, hiFar) < detour(-lo, loFar) ? 1 : -1;
    if (!old) { old = m.sides[m.at = (m.at + 1) % 4]; old.key = key; old.side = side; } old.till = time + 2;
    const a = side > 0 ? hi : lo; far = Math.min(far, Math.max(3, side > 0 ? hiFar : loFar)); h += a; if (n >= 4) { lo -= a; hi -= a; }
  }
  return h;
}
const width = m => m.thin > 0 ? m.body * Math.max(0, .5 - m.tight * .25) : m.body;
function steer(u, k, m, dt) {
  if ((m.look -= dt) < 0 || Math.abs(wrap(u.go - m.go)) > .35) {
    m.look = k.man ? .2 : .13; m.go = u.go; let way = m.thin > 0 ? null : findWay(u, k, m, m.body + (k.man ? .5 : .8));
    if (way === null) way = findWay(u, k, m, m.body * .3);            // hemmed in: pull in the elbows and look again
    m.way = way === null ? u.go : way;
  }
  // Nobody hangs for good. A unit that gets nowhere first tries the other way round, then squeezes through what holds it, more and more.
  if ((m.clock += dt) > 3) {
    const stuck = Math.hypot(u.x - m.ox, u.z - m.oz) < m.clock * u.gas * .12; m.clock = 0; m.ox = u.x; m.oz = u.z;
    if (!stuck) m.jam = m.tight = 0; else if (++m.jam === 1) for (const s of m.sides) { s.side = -s.side; s.till = time + 3; } else { m.thin = 3; m.tight++; }
  }
  return m.way;
}

/* ---------- units: moving ---------- */
// enemies.js sets u.go (wanted heading), u.gas (wanted speed) and for aircraft u.alt (wanted height above the ground), and may set u.face (where the nose of a helicopter points).
// This turns it into movement: u.x, u.y, u.z, u.yaw, u.v, u.vx u.vy u.vz (the true velocity, for whoever wants to lead a shot) and the model's place and tilt.
const UPTIME = .6;                                                    // seconds it takes to get back on one's feet
function motion(u) { // what physics remembers about a unit, kept in one field, u.phys, so that it can't clash with what enemies.js stores
  const k = KIND[u.k], big = u.r / 4.2; if (!k.man) u.g.rotation.order = 'YXZ';
  if (k.air && !k.hover && u.y < groundY(u.x, u.z) + 10) u.y = groundY(u.x, u.z) + u.alt; // a jet doesn't start from a field
  return {
    mass: k.man ? .1 : big * big * (k.armor < .5 ? 4 : 1.6), wheels: k.wheels ?? u.k === 'truck', air: !!k.air, body: u.r * .7, room: k.man ? 1.25 : k.air ? u.r * 1.8 : u.r * .95,
    w: 0, a: 0, px: 0, pz: 0,                                         // turn rate, acceleration, and a shove that is wearing off
    rock: 8.5 / Math.sqrt(big), pit: spring(), rol: spring(), hop: spring(), rec: spring(), rx: 0, rz: 0, bump: 0, climb: 0, fresh: true, // the hull on its suspension, and its recoil
    vx: Math.sin(u.yaw) * u.v, vy: 0, vz: Math.cos(u.yaw) * u.v, ax: 0, az: 0, // aircraft
    go: 9, way: 0, look: R(.2), sides: [0, 1, 2, 3].map(() => ({ key: -1, side: 1, till: 0 })), at: 0, clock: 0, ox: u.x, oz: u.z, jam: 0, thin: 0, tight: 0, // finding a way: which side of what it took
    fly: null, lie: 0, x0: u.x, y0: u.y, z0: u.z,                     // a person who is thrown, see toss(); and where it was a step ago
  };
}
let beat = 0;
function moveUnits(dt) {
  if (!(dt > 0)) return;
  cars.length = 0; for (const u of units) { if (!u.phys) u.phys = motion(u); if (!KIND[u.k].man && !KIND[u.k].air) cars.push(u); }
  survey(); beat += dt; const tick = beat > .15; if (tick) beat = 0;
  for (const u of units) {
    const k = KIND[u.k], m = u.phys, x = m.x0 = u.x, z = m.z0 = u.z; m.y0 = u.y; m.thin -= dt;
    if (k.air) { if (k.hover) hover(u, k, m, dt); else soar(u, k, m, dt); continue; }
    if (u.down > 0 && !m.fly) { const a = R(TURN); m.fly = toss(u, null, Math.sin(a), Math.cos(a), 1.7, 0, H); m.lie = Math.max(0, u.down - m.fly.T - UPTIME); } // knocked down by another file
    if (m.fly) getUp(u, m, dt);
    else if (k.man) walk(u, k, m, dt);
    else drive(u, k, m, dt, tick);
    if (!m.fly || m.fly.h < 1.5) bumpInto(u, m, dt);
    if (u.v > .5) { const got = Math.hypot(u.x - x, u.z - z) / dt; if (got < u.v * .6) u.v = lerp(u.v, got, ease(5, dt)); } // held up: the legs and tracks slow down too
  }
  keepApart(dt); const e = ease(12, dt);
  for (const u of units) {
    const k = KIND[u.k], m = u.phys, g = u.g; if (!k.air) u.y = groundY(u.x, u.z);
    if (m.fly) lay(g, u.x, u.y, u.z, u.yaw, m.fly, tallMan(g), flatMan(g), Math.abs(Math.sin(m.fly.a)));
    else if (k.man) { g.position.set(u.x, u.y, u.z); g.rotation.set(0, u.yaw, 0); }
    else if (k.air) { g.position.set(u.x, u.y, u.z); g.rotation.set(m.pit.x, u.yaw, m.rol.x); }
    else stand(u, m, u.yaw, u.v, u.r, dt);
    u.vx = lerp(u.vx || 0, (u.x - m.x0) / dt, e); u.vy = lerp(u.vy || 0, (u.y - m.y0) / dt, e); u.vz = lerp(u.vz || 0, (u.z - m.z0) / dt, e);
  }
  for (const a of allies) if (a.g) stand(a, a.phys || (a.phys = motion({ k: 'tank', r: 4.2, x: a.x, y: a.y, z: a.z, yaw: Math.PI, v: 0, g: a.g })), Math.PI, 0, 4.2, dt);
}
function walk(u, k, m, dt) {
  u.v = lerp(u.v, u.gas, ease(k.acc, dt));
  if (u.gas > .05) { const t = k.turn * dt; u.yaw += clamp(wrap(steer(u, k, m, dt) - u.yaw) * ease(10, dt), -t, t); } else { m.clock = 0; m.ox = u.x; m.oz = u.z; }
  u.x += Math.sin(u.yaw) * u.v * dt; u.z += Math.cos(u.yaw) * u.v * dt;
  for (const c of cars) { // step aside for a vehicle coming up from behind
    if (c.v < 2.5) continue; const s = Math.sin(c.yaw), q = Math.cos(c.yaw), dx = u.x - c.x, dz = u.z - c.z, f = dx * s + dz * q, side = dx * q - dz * s, wide = c.r + 1.5;
    if (f > 0 && f < c.r + 3 + c.v && Math.abs(side) < wide) { const p = (side < 0 ? -1 : 1) * 6 * dt; u.x += q * p; u.z -= s * p; }
  }
}
function getUp(u, m, dt) { // thrown, lying, then back on his feet; u.down tells enemies.js to leave him alone until then
  const j = m.fly, flew = j.t < j.T; flight(u, j, dt); const left = j.T + m.lie + UPTIME - j.t; u.v = 0; u.gas = 0;
  if (flew && j.t >= j.T && j.land > 5) dust(u.x, u.z, 1.5);
  if (left < UPTIME) j.a = lerp(j.a1, Math.round(j.a1 / TURN) * TURN, smooth(1 - Math.max(0, left) / UPTIME));
  flail(u, j); u.down = Math.max(0, left); if (left <= 0) m.fly = null;
}
function drive(u, k, m, dt, tick) {
  const go = u.gas > .05, err = go ? wrap(steer(u, k, m, dt) - u.yaw) : 0; if (!go) { m.clock = 0; m.ox = u.x; m.oz = u.z; }
  // The hull has to be swung around: its turn builds up and dies down. Wheels only turn it while they roll, tracks can turn it on the spot.
  const was = m.w; m.w = lerp(was, clamp(err * 2.6, -k.turn, k.turn) * (m.wheels ? clamp(u.v / 4, .3, 1) : 1), ease(5, dt)); u.yaw += (was + m.w) / 2 * dt;
  const push = k.acc * u.sp * .45, brake = push * 2.2, s = Math.sin(u.yaw), c = Math.cos(u.yaw); let want = u.gas * clamp(1.15 - Math.abs(err) * .8, .12, 1) * clamp(1 - m.climb * 1.2, .5, 1.25); // slow down for a sharp turn and uphill
  if (go && m.thin <= 0) for (const o of cars) { // and for whoever drives in front
    if (o === u || m.mass > o.phys.mass * 2.5) continue; const dx = o.x - u.x, dz = o.z - u.z, f = dx * s + dz * c; if (f <= 0 || f > 27 || Math.abs(dx * c - dz * s) > (u.r + o.r) * .8) continue;
    want = Math.min(want, Math.max(1.5, Math.max(0, o.v * Math.cos(o.yaw - u.yaw)) + Math.sqrt(Math.max(0, Math.hypot(dx, dz) - (u.r + o.r) * 1.05) * brake)));
  }
  const v = u.v; m.a = clamp((want - v) * 3.5, -brake, push); u.v = Math.max(0, v + m.a * dt); if (u.v === 0 && m.a < 0) m.a = 0;
  const fade = Math.exp(-4 * dt); u.x += (s * (v + u.v) / 2 + m.px) * dt; u.z += (c * (v + u.v) / 2 + m.pz) * dt; m.px *= fade; m.pz *= fade;
  if (u.v > 1.4) {
    if (R() < dt * u.v * .5) { const q = u.v * R(.02, .05); m.pit.v += R(-q, q); m.rol.v += R(-q, q); m.hop.v += R(q); }   // uneven ground
    if (R() < dt * (2 + u.v * .5) * (lite ? .5 : 1)) dust(u.x - s * u.r, u.z - c * u.r, 1.7); if (m.a < -4 && R() < dt * 18) dust(u.x + s * u.r + R(-2, 2), u.z + c * u.r, 1.7);
    if (tick) crush(u, m, s, c);
  }
}
function jog(m, q) { m.bump = time + .45; m.pit.v -= q * R(.7, 1.2); m.rol.v += R(-q, q); m.hop.v += q * 2.7; } // the front climbs over something
function crush(u, m, s, c) { // knock down trees in the way, and rattle over whatever lies on the ground
  const r = u.r * .95, light = m.mass < 1.6 ? 1.3 : m.mass > 9 ? .4 : .8;
  for (const t of treesNear(u.x, u.z, u.r + 9)) {
    const dx = t.x - u.x, dz = t.z - u.z;
    if (!t.down) { // the nose touches it: it goes over forward, no slower than the vehicle comes on
      const f = dx * s + dz * c, side = dx * c - dz * s; if (f < -r || f > u.r * 1.25 + u.v * .15 || Math.abs(side) > u.r * .85) continue;
      tip(t, Math.atan2(s + side * c * .15, c - side * s * .15), .5 + u.v * .22, true); jog(m, .5 * light); u.v *= 1 - .22 * light;
    }
    else if (time > m.bump) { // a fallen trunk: how close does the hull come to it?
      const a = Math.sin(t.dir), b = Math.cos(t.dir), l = clamp(-(dx * a + dz * b), 0, 6.2 * t.s); if (Math.hypot(dx + a * l, dz + b * l) < 2.2) jog(m, .55 * light);
    }
  }
  if (time > m.bump) for (const h of houses) if (h.down && dist(u, h) < h.r + u.r) { if (R() < .3) jog(m, .4 * light); break; } // the edge of a heap of rubble
  for (const k of kit) if (k.live) for (const b of k.list) {
    if (!b.on || !b.rest) continue; const dx = b.x - u.x, dz = b.z - u.z; if (dx * dx + dz * dz > r * r) continue;
    b.rest = false; b.vx = s * u.v * .8 + R(-3, 3); b.vz = c * u.v * .8 + R(-3, 3); b.vy = R(2, 5); b.wx = R(-5, 5); b.wz = R(-5, 5); if (b.hx > .7 && time > m.bump) jog(m, .3 * light);
  }
}
// A vehicle on its four corners. It follows the slope on its suspension: nose up when it speeds up, down when it brakes, leaning out of a turn, and back again with a swing or two.
function stand(o, m, yaw, v, r, dt) {
  const s = Math.sin(yaw), c = Math.cos(yaw), L = r * .95, B = r * .6, w = m.rock, g = o.g; // half its length and width
  const fl = groundY(o.x + s * L + c * B, o.z + c * L - s * B), fr = groundY(o.x + s * L - c * B, o.z + c * L + s * B), bl = groundY(o.x - s * L + c * B, o.z - c * L - s * B), br = groundY(o.x - s * L - c * B, o.z - c * L + s * B);
  m.climb = (fl + fr - bl - br) / 4 / L; const pit = -Math.atan(m.climb), rol = Math.atan((fl + bl - fr - br) / 4 / B); if (m.fresh) { m.fresh = false; m.pit.x = pit; m.rol.x = rol; }
  swing(m.pit, pit - m.a * .008, w, .3, dt); swing(m.rol, rol + v * m.w * .007, w * 1.1, .3, dt); swing(m.hop, 0, w * 1.4, .28, dt); swing(m.rec, 0, 9, .55, dt);
  m.pit.x = clamp(m.pit.x, pit - .3, pit + .3); m.rol.x = clamp(m.rol.x, rol - .3, rol + .3);
  g.position.set(o.x + m.rx * m.rec.x, Math.max(groundY(o.x, o.z), (fl + fr + bl + br) / 4) + Math.max(-.2, m.hop.x), o.z + m.rz * m.rec.x); g.rotation.set(m.pit.x, yaw, m.rol.x);
}
function kick(u, yaw, force = 1) { // recoil: a unit fired its gun along yaw. force 1 is a tank, 1.7 the siege tank
  const m = u.phys || (u.phys = motion(u.k ? u : { k: 'tank', r: 4.2, x: u.x, y: u.y, z: u.z, yaw: Math.PI, v: 0, g: u.g || new T.Object3D() })), hull = u.yaw ?? Math.PI;
  shove(m, yaw + Math.PI - hull, .13 * m.rock * Math.sqrt(force)); m.rec.v -= 6 * Math.sqrt(force); m.rx = Math.sin(yaw); m.rz = Math.cos(yaw);
  const r = u.r || 4.2; for (let i = few(4); i--;) dust(u.x + Math.sin(yaw) * r * 1.5 + R(-2, 2), u.z + Math.cos(yaw) * r * 1.5 + R(-2, 2), 1.9 * force);
}

/* ---------- units in the air ---------- */
const clearOf = (u, m) => Math.max(groundY(u.x, u.z), groundY(u.x + m.vx, u.z + m.vz), groundY(u.x + m.vx * 2.2, u.z + m.vz * 2.2)) + u.alt; // the height it should have, seeing the hills ahead
function hover(u, k, m, dt) { // a helicopter tips toward where it wants to go, slides, and hangs in the air
  const most = Math.min(24, k.acc * u.sp * .6), x = (Math.sin(u.go) * u.gas - m.vx) * 1.5, z = (Math.cos(u.go) * u.gas - m.vz) * 1.5, l = Math.hypot(x, z), q = l > most ? most / l : 1, e = ease(3.2, dt), vx = m.vx, vz = m.vz, fade = Math.exp(-3 * dt);
  m.ax = lerp(m.ax, x * q, e); m.az = lerp(m.az, z * q, e); m.vx += m.ax * dt; m.vz += m.az * dt; u.x += ((vx + m.vx) / 2 + m.px) * dt; u.z += ((vz + m.vz) / 2 + m.pz) * dt; m.px *= fade; m.pz *= fade;
  const face = u.face ?? (u.gas > 2 ? u.go : u.yaw); m.w = lerp(m.w, clamp(wrap(face - u.yaw) * 2, -k.turn, k.turn), ease(4, dt)); u.yaw = wrap(u.yaw + m.w * dt);
  m.vy = lerp(m.vy, clamp((clearOf(u, m) + Math.sin(time * 1.1 + u.ph) * 1.2 - u.y) * .9, -14, 14), ease(2, dt)); u.y = Math.max(u.y + m.vy * dt, groundY(u.x, u.z)); // may start from the ground
  const s = Math.sin(u.yaw), c = Math.cos(u.yaw), f = m.ax * s + m.az * c, side = m.ax * c - m.az * s, vf = m.vx * s + m.vz * c, vs = m.vx * c - m.vz * s; u.v = vf; // forward, and toward its left
  swing(m.pit, clamp(f * .022 + vf * .006, -.5, .5), 6, .5, dt); swing(m.rol, clamp(-side * .022 - vs * .006, -.5, .5), 6, .5, dt); m.hop.v = 0;
}
function soar(u, k, m, dt) { // a jet or drone is always moving: banks into its turns, climbs and dives toward the height it wants
  m.w = lerp(m.w, clamp(wrap(u.go - u.yaw) * 1.4, -k.turn, k.turn), ease(2.2, dt)); u.yaw = wrap(u.yaw + m.w * dt); u.v = lerp(u.v, Math.max(u.gas, u.sp * .55), ease(k.acc, dt));
  const v = Math.max(1, u.v), low = groundY(u.x, u.z) + 4, fade = Math.exp(-3 * dt); m.climb = lerp(m.climb, clamp((clearOf(u, m) - u.y) * .5 / v, -.55, .5), ease(1.6, dt));
  m.vx = Math.sin(u.yaw) * v * Math.cos(m.climb); m.vz = Math.cos(u.yaw) * v * Math.cos(m.climb); m.vy = Math.sin(m.climb) * v; u.x += (m.vx + m.px) * dt; u.z += (m.vz + m.pz) * dt; m.px *= fade; m.pz *= fade; u.y += m.vy * dt; if (u.y < low) { u.y = low; m.climb = Math.max(m.climb, .15); }
  swing(m.pit, -m.climb, 6, .8, dt); swing(m.rol, -Math.atan(m.w * v / 38), 5, .8, dt);
}

/* ---------- units bumping into things ---------- */
function outOfSolids(o, r) { // keep a loose thing out of houses and the like
  for (const s of solid) { const dx = o.x - s.x, dz = o.z - s.z, q = s.r + r; if (dx * dx + dz * dz >= q * q) continue; const d = Math.hypot(dx, dz) || .01; o.x = s.x + dx / d * q; o.z = s.z + dz / d * q; }
}
function bumpInto(u, m, dt) {
  const body = width(m); if (body <= 0) return;
  for (let i = 0; i < count; i++) {
    if (kind[i] === CAR) continue; const dx = u.x - ox[i], dz = u.z - oz[i], q = or[i] + body, dd = dx * dx + dz * dz; if (dd >= q * q) continue;
    const d = Math.sqrt(dd) || .01, nx = dx / d, nz = dz / d, deep = Math.min(q - d, 20 * dt);
    if (kind[i] === FIXED) { u.x += nx * deep; u.z += nz * deep; continue; }
    const w = who[i], give = m.mass > w.mass * .6 ? m.mass / (m.mass + w.mass) : 0; // a wreck: heavy vehicles shove it along, light ones go around
    u.x += nx * deep * (1 - give); u.z += nz * deep * (1 - give); if (!give) continue;
    w.x -= nx * deep * give; w.z -= nz * deep * give; outOfSolids(w, w.r * .8); ox[i] = w.x; oz[i] = w.z; u.v *= Math.exp(-(1 - give) * 3 * dt);
    if (R() < dt * 14) dust(w.x, w.z, 2); if (m.mass > w.mass * 2.2 && q - d > .8) flatten(w);
  }
}
function keepApart(dt) { // units give way to each other, the lighter one more
  const near = ease(9, dt), high = ease(2, dt), n = units.length;
  for (let i = 0; i < n; i++) {
    const a = units[i], A = a.phys; if (A.fly && A.fly.h > 1.5 || A.thin > 0) continue;
    for (let j = i + 1; j < n; j++) {
      const b = units[j], B = b.phys, q = A.room + B.room, dx = b.x - a.x; if (dx >= q || dx <= -q || A.air !== B.air) continue;
      const dz = b.z - a.z, dd = dx * dx + dz * dz; if (dd >= q * q || B.fly && B.fly.h > 1.5 || B.thin > 0 || A.air && Math.abs(a.y - b.y) > 10) continue;
      const d = Math.sqrt(dd) || .01, ma = A.mass * (a.gas > .05 ? 1 : 2.5), mb = B.mass * (b.gas > .05 ? 1 : 2.5), p = (q - d) * (A.air ? high : near) / d, sa = p * mb / (ma + mb), sb = p * ma / (ma + mb); // someone who stands still is harder to move
      a.x -= dx * sa; a.z -= dz * sa; b.x += dx * sb; b.z += dz * sb;
    }
  }
}

/* ---------- bullets and shells ---------- */
// addShot({ p, v, life, dmg, side: 'me' | 'foe' | 'ally', kind: 'gun' | 'mg' | 'flak' | 'shell' | 'rocket' }). Shells fall; use lob() to aim them.
// Each step tests the whole path covered, not just where it ends, so a fast round can't skip through anything at a low frame rate.
// Impacts go to shotHit(s, what, target) in weapons.js: 'drone', 'unit' with the unit, 'house' with the house, or 'ground'. dud marks a spark that is only there to be seen.
const addShot = s => { if (s.kind === 'shell') s.life = Math.max(s.life, 15); shots.push(s); return s; };
function clears(p, to, t) { // does a shell that takes t seconds get over the hills?
  const rise = (to.y - p.y) / t + GRAV * t / 2, far = Math.hypot(to.x - p.x, to.z - p.z), n = clamp(Math.ceil(far / 7), 8, 60);
  for (let i = 1; i < n; i++) { const k = i / n, q = k * t; if (p.y + rise * q - GRAV / 2 * q * q < groundY(lerp(p.x, to.x, k), lerp(p.z, to.z, k)) + Math.min(1.5, (1 - k) * far * .06)) return false; }
  return true;
}
function lob(p, to, speed) { // the velocity that lands a shell from p on to: at this speed over the ground, or slower in a higher arc when a hill is in the way
  let t = Math.max(.2, p.distanceTo(to) / speed), n = 0; while (n++ < 8 && !clears(p, to, t)) t *= 1.18;
  return V((to.x - p.x) / t, (to.y - p.y) / t + GRAV * t / 2, (to.z - p.z) / t);
}
const from = V(), way = V(), was = V(), THICK = 1.3;                  // the path of the shot in this step; where the aircraft was a step ago, and how near its fuselage a bullet must pass. The wings don't count
function hitsDrone(s) {
  const n = D.f, half = plane.len * .4, ax = from.x - was.x, ay = from.y - was.y, az = from.z - was.z, dx = way.x - D.p.x + was.x, dy = way.y - D.p.y + was.y, dz = way.z - D.p.z + was.z; // the bullet's path as seen from the aircraft
  const dd = dx * dx + dy * dy + dz * dz || 1e-9, far = half + THICK + Math.sqrt(dd); if (ax * ax + ay * ay + az * az > far * far) return false;
  const df = dx * n.x + dy * n.y + dz * n.z, ad = ax * dx + ay * dy + az * dz, af = ax * n.x + ay * n.y + az * n.z;
  let t = clamp((df * af - ad) / Math.max(1e-9, dd - df * df), 0, 1); const q = clamp(af + t * df, -half, half); t = clamp((q * df - ad) / dd, 0, 1); // closest approach to the line of the fuselage
  if (Math.hypot(ax + t * dx - q * n.x, ay + t * dy - q * n.y, az + t * dz - q * n.z) > THICK) return false;
  s.p.copy(from).addScaledVector(way, t); shotHit(s, 'drone'); return true;
}
// Where the path enters something, as a fraction 0..1 of it, or 2 for a miss.
function intoPost(x, z, r, top) { // an upright post
  const ex = from.x - x, ez = from.z - z, dd = way.x * way.x + way.z * way.z, b = ex * way.x + ez * way.z, c = ex * ex + ez * ez - r * r; let a = 0, e = 1;
  if (dd > 1e-9) { const q = b * b - dd * c; if (q <= 0) return 2; const s = Math.sqrt(q); a = Math.max(0, (-b - s) / dd); e = Math.min(1, (s - b) / dd); if (a > e) return 2; } else if (c > 0) return 2;
  if (from.y + way.y * a <= top) return a;
  const t = way.y < 0 ? (top - from.y) / way.y : 2; return t <= e ? t : 2; // comes in over the edge and lands on top
}
function intoBall(x, y, z, r) {
  const ex = from.x - x, ey = from.y - y, ez = from.z - z, dd = way.lengthSq() || 1e-9, b = ex * way.x + ey * way.y + ez * way.z, c = ex * ex + ey * ey + ez * ez - r * r; if (c <= 0) return 0;
  const q = b * b - dd * c; if (q <= 0) return 2; const t = (-b - Math.sqrt(q)) / dd; return t >= 0 && t <= 1 ? t : 2;
}
let tIn = 0, tOut = 1;
function between(p, v, a, b) { if (Math.abs(v) < 1e-9) { if (p < a || p > b) tOut = -1; return; } const s = (a - p) / v, t = (b - p) / v; tIn = Math.max(tIn, Math.min(s, t)); tOut = Math.min(tOut, Math.max(s, t)); }
function intoHouse(h) { // a box, in the house's own frame
  const c = Math.cos(h.a), n = Math.sin(h.a), ex = from.x - h.x, ez = from.z - h.z; tIn = 0; tOut = 1;
  between(ex * c - ez * n, way.x * c - way.z * n, -h.w / 2, h.w / 2); between(ex * n + ez * c, way.x * n + way.z * c, -h.d / 2, h.d / 2); between(from.y, way.y, h.y - 2, h.y + h.h + 1);
  return tIn <= tOut ? tIn : 2;
}
let skin = .3;                                                        // a round counts as down this far above the ground, a shell only when it is there
const under = k => from.y + way.y * k <= groundY(from.x + way.x * k, from.z + way.z * k) + skin;
function intoGround(len) { // the ground is made of flat pieces: look at a few points, then close in
  let a = 0, b = 2; const n = Math.max(1, Math.ceil(len / 7)); for (let i = 1; i <= n; i++) { if (under(i / n)) { b = i / n; break; } a = i / n; }
  if (b > 1) return 2; for (let i = 0; i < 6; i++) { const k = (a + b) / 2; if (under(k)) b = k; else a = k; } return b;
}
function hitsField(s) { // everything but the player's aircraft
  const foe = s.side === 'foe', len = way.length(), low = Math.min(from.y - groundY(from.x, from.z), s.p.y - groundY(s.p.x, s.p.z)); let t = 2, what = 'ground', it = null, dump = null;
  const off = (o, r) => { const q = r + len, dx = o.x - from.x, dz = o.z - from.z; return dx > q || dx < -q || dz > q || dz < -q; };
  if (!foe) for (const u of units) {
    if (off(u, u.r + 1)) continue; const k = KIND[u.k], q = k.air ? intoBall(u.x, u.y + 2, u.z, u.r + .6) : intoPost(u.x, u.z, k.man ? 1.7 : u.r + .3, u.y + (k.man ? 4.2 : 1.15 * u.r));
    if (q < t) { t = q; it = u; what = 'unit'; }
  }
  if (low < 20 && !(foe && s.kind === 'shell')) { // enemy bullets stop at a house, so houses are cover. Enemy shells are meant for the line and fly on
    for (const h of houses) if (!h.down && !off(h, h.r)) { const q = intoHouse(h); if (q < t) { t = q; it = h; what = 'house'; } }
    if (!foe) for (const f of fuel) if (f.live && !off(f, f.r)) { const q = intoPost(f.x, f.z, f.r + .3, f.y + 4.4); if (q < t) { t = q; it = null; dump = f; what = 'ground'; } }
  }
  if (low < 14) { skin = s.kind === 'shell' ? .02 : .3; const q = intoGround(len); if (q < t) { t = q; it = dump = null; what = 'ground'; } }
  if (t > 1) return false; s.p.copy(from).addScaledVector(way, t);
  if (s.side === 'me' && s.kind === 'gun' && what === 'unit' && KIND[it.k].armor < .5 && R() < .35) glance(s);
  shotHit(s, what, it || undefined);
  if (dump) ignite(dump); else if (!foe && what === 'ground') for (const f of fuel) if (f.live && dist(f, s.p) < f.r + 1.5) ignite(f);
  return true;
}
function glance(s) { // a round skips off thick steel: a spark that spins away
  const a = Math.atan2(s.v.x, s.v.z) + R(-1.2, 1.2), v = R(30, 55);
  shots.push({ p: s.p.clone(), v: V(0, 1, 0), fly: V(Math.sin(a) * v, R(14, 34), Math.cos(a) * v), a, turn: R(TURN), life: R(.3, .5), dmg: 0, side: s.side, kind: 'mg', dud: true }); snd.clank(loud(s.p));
}
function stepShots(dt) {
  if (!(dt > 0)) return; if (was.distanceToSquared(D.p) > 400) was.copy(D.p); // it was put somewhere else, it didn't fly there
  for (let i = shots.length; i--;) {
    const s = shots[i]; let end = false; s.life -= dt;
    if (s.dud) { s.fly.y -= GRAV * dt; s.p.addScaledVector(s.fly, dt); s.turn += 46 * dt; const c = Math.cos(s.turn) * 60; s.v.set(Math.sin(s.a) * c, Math.sin(s.turn) * 60, Math.cos(s.a) * c); end = s.p.y < groundY(s.p.x, s.p.z); }
    else {
      from.copy(s.p); way.copy(s.v).multiplyScalar(dt); if (s.kind === 'shell') { way.y -= GRAV / 2 * dt * dt; s.v.y -= GRAV * dt; } s.p.add(way);
      end = s.side === 'foe' && s.kind !== 'shell' && !G.dead && hitsDrone(s) || hitsField(s);
    }
    if (end || s.life <= 0) { const z = shots.pop(); if (i < shots.length) shots[i] = z; } // order doesn't matter, so the last one takes its place
  }
  was.copy(D.p);
}

/* ---------- every step, after the shots ---------- */
function stepDebris(dt) {
  for (let i = lit.length; i--;) if ((lit[i].t -= dt) <= 0) burst(lit.splice(i, 1)[0].f);
  for (let i = later.length; i--;) if ((later[i].t -= dt) <= 0) later.splice(i, 1)[0].f();
  if (!(dt > 0)) return; stepWrecks(dt); stepTrees(dt); stepHouses(dt); stepBits(dt);
}
onReset(() => {
  wrecks.forEach(gone); wrecks.length = falling.length = shots.length = lit.length = later.length = shaky.length = 0; last.at = -1;
  for (const h of houses) if (h.fx) resetHouse(h);
  for (const s of kit) { for (const b of s.list) b.on = false; s.live = 0; s.m.visible = false; s.m.instanceMatrix.array.fill(0); s.m.instanceMatrix.needsUpdate = true; }
});
return { moveUnits, kick, jolt, addShot, lob, stepShots, pushBlast, hitHouse, houseAt, ignite, fell, treesNear, wreck, wrecks, stepDebris, scrap };
})();
