'use strict';
// Everything that flashes, burns, smokes or kicks up dirt. Other files only call the functions under "for other files".

class Puffs { // a pool of low-poly balls that grow, drift, change colour and shrink away
  constructor(n, mat) {
    this.n = n; this.i = 0; this.p = Array.from({ length: n }, () => ({ t: 1, life: 0 }));
    this.m = new T.InstancedMesh(ball(1, 1), mat, n); this.m.frustumCulled = false; this.m.setColorAt(0, new T.Color());
    this.m.instanceMatrix.array.fill(0); scene.add(this.m);
  }
  add(x, y, z, vx, vy, vz, s0, s1, life, c0, c1, grav = 0) { Object.assign(this.p[this.i = (this.i + 1) % this.n], { x, y, z, vx, vy, vz, s0, s1, life, t: 0, c0, c1, grav, floor: y < 60 ? groundY(x, z) + .1 : -99 }); }
  step(dt) {
    const a = this.m.instanceMatrix.array, c = this.m.instanceColor.array;
    this.p.forEach((q, i) => {
      const o = i * 16; let s = 0;
      if (q.t < q.life) {
        q.t += dt; const k = Math.min(1, q.t / q.life), d = Math.exp(-1.6 * dt);
        q.vx *= d; q.vz *= d; q.vy = q.vy * d - q.grav * dt; q.x += q.vx * dt; q.y += q.vy * dt; if (q.y < q.floor) q.y = q.floor; q.z += q.vz * dt;
        s = lerp(q.s0, q.s1, 1 - (1 - k) ** 3) * (k > .55 ? (1 - k) / .45 : 1);
        for (let j = 0; j < 3; j++) c[i * 3 + j] = lerp(q.c0[j], q.c1[j], k);
        a[o + 12] = q.x; a[o + 13] = q.y; a[o + 14] = q.z; a[o + 15] = 1;
      }
      a[o] = a[o + 5] = a[o + 10] = s;
    });
    this.m.instanceMatrix.needsUpdate = this.m.instanceColor.needsUpdate = true;
  }
}
const rgb = h => new T.Color(h).toArray();
const YEL = rgb(0xfff0a8), ORG = rgb(0xff6a1a), SMK = rgb(0x4a443e), SM2 = rgb(0x9a9184), DUST = rgb(0xc4a672), DUS2 = rgb(0xa58b5c), WHT = rgb(0xfffdf2);
const fire = new Puffs(500, ir(new T.MeshBasicMaterial(), 1)), smoke = new Puffs(700, ir(new T.MeshLambertMaterial(), 0));
const flash = new T.PointLight(0xffa040, 0, 160, 1.4); scene.add(flash);

const scorches = new T.InstancedMesh(new T.CircleGeometry(1, 11).rotateX(-H), ir(new T.MeshLambertMaterial({ color: 0x2f261d, transparent: true, opacity: .62, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -4, polygonOffsetUnits: -20 })), 150);
scorches.receiveShadow = true; scorches.frustumCulled = false; scorches.instanceMatrix.array.fill(0); scene.add(scorches);
let scorchI = 0;
const rings = Array.from({ length: 6 }, () => { const m = new T.Mesh(new T.RingGeometry(.86, 1, 40).rotateX(-H), ir(new T.MeshBasicMaterial({ color: 0xfff0c8, transparent: true, depthWrite: false }), 1)); m.visible = false; scene.add(m); return m; });
let ringI = 0;

const MAXT = 260, tracers = new T.InstancedMesh(box(1, 1, 1), ir(new T.MeshBasicMaterial(), 1), MAXT);
tracers.frustumCulled = false; tracers.setColorAt(0, new T.Color()); scene.add(tracers);
const tc = new T.Color(), tv = V();
function drawTracers() {
  let k = 0;
  for (const s of shots) {
    if (k >= MAXT) break;
    o3.position.copy(s.p); o3.up.set(0, 1, .01); o3.lookAt(tv.copy(s.p).add(s.v));
    const w = (s.kind === 'shell' ? .7 : .34) * clamp(cam.position.distanceTo(s.p) / 70, .06, 1); o3.scale.set(w, w, s.dud ? 3 : s.kind === 'gun' ? 13 : 7); o3.updateMatrix();
    tracers.setMatrixAt(k, o3.matrix); tracers.setColorAt(k++, tc.set(s.side === 'foe' ? 0xff3a1c : 0xfff2b0));
  }
  tracers.count = k; tracers.instanceMatrix.needsUpdate = tracers.instanceColor.needsUpdate = true;
}

/* ---------- for other files (p is a Vector3 or any {x, y, z}) ---------- */
// An explosion: look, sound, light and shake, no damage. r is its radius: 2 a shell, 5 a missile, 11 a bomb.
function blast(p, r) {
  const gy = groundY(p.x, p.z), low = p.y - gy < r, n = Math.round(6 + r * 1.6), y = Math.max(gy + .5, p.y);
  for (let i = 0; i < n; i++) { const a = R(6.3), s = R(r * 1.7); fire.add(p.x + R(-.5, .5), y, p.z + R(-.5, .5), Math.cos(a) * s, R(low ? 2 : -r, r * 1.8), Math.sin(a) * s, r * .12, r * R(.2, .38), R(.35, .75), YEL, ORG); }
  for (let i = 0; i < n; i++) { const a = R(6.3), s = R(r * 1.1); smoke.add(p.x, y, p.z, Math.cos(a) * s, R(1.5, r * 1.1), Math.sin(a) * s, r * .15, r * R(.25, .45), R(1, 2.4), SMK, SM2); }
  if (low) for (let i = 0; i < n; i++) { const a = R(6.3), s = R(r, r * 3); smoke.add(p.x, gy + .5, p.z, Math.cos(a) * s, R(1, 3.4) * r, Math.sin(a) * s, .06 * r, .04 * r, R(.6, 1.3), DUS2, SMK, 26); }
  if (r > 3) flash.position.set(p.x, y + 5, p.z), flash.intensity = r * 400;
  if (r > 3 && low) {
    const g = rings[ringI = (ringI + 1) % 6]; g.position.set(p.x, gy + .8, p.z); g.t = 0; g.r = r * 1.35; g.visible = true;
  }
  const near = clamp(1 - D.p.distanceTo(tv.set(p.x, y, p.z)) / 420, 0, 1);
  addShake(r * .05 * near * near, p); snd.boom(r, .2 + near * .8, p);
}
// A gun fires at p along heading yaw. size: .5 rifle, 1 cannon, 2 tank gun. yaw is a heading.
function muzzle(p, yaw, size = 1) {
  fire.add(p.x, p.y, p.z, Math.sin(yaw) * 14 * size, 0, Math.cos(yaw) * 14 * size, .9 * size, .12, .06 + size * .03, WHT, YEL);
  if (size > 1.5) for (let i = 0; i < 4; i++) smoke.add(p.x, p.y, p.z, Math.sin(yaw) * 6 + R(-1, 1), 1, Math.cos(yaw) * 6 + R(-1, 1), .8, 2, 1, SM2, DUST);
}
function sparks(p, n = 3) { for (let i = 0; i < n; i++) fire.add(p.x, p.y, p.z, R(-12, 12), R(2, 14), R(-12, 12), .5, .15, .28, YEL, ORG); }                          // metal is hit
function dirt(x, z, size = 1) { for (let k = 0; k < 3; k++) smoke.add(x, groundY(x, z) + .4, z, R(-3, 3), R(5, 11), R(-3, 3), .5 * size, R(.9, 1.6) * size, .7, DUST, DUS2, 9); } // a round hits the ground
function dust(x, z, size = 1) { smoke.add(x + R(-1, 1), groundY(x, z) + .6, z + R(-1, 1), R(-1, 1), R(.8, 2.2), R(-1, 1), .6 * size, R(1.2, 2.2) * size, 1.8, DUST, DUS2); }      // one slow puff: wheels, collapses
// Call these every frame while the thing moves or burns; they pace themselves.
function trail(p, kind, dt) { // 'missile' | 'sam' | 'flare' | 'smoke' (a damaged aircraft)
  if (kind !== 'smoke') fire.add(p.x, p.y, p.z, 0, 0, 0, kind === 'flare' ? 1.5 : .9, .3, .16, WHT, kind === 'flare' ? YEL : ORG);
  if (kind === 'missile' || kind === 'sam' || R() < dt * 14) smoke.add(p.x, p.y, p.z, R(-.5, .5), R(-.5, .5), R(-.5, .5), .5, kind === 'smoke' ? 2.6 : 1.5, kind === 'sam' ? 1.5 : 1, kind === 'smoke' ? SMK : WHT, SM2);
}
function burn(p, size, dt) {
  if (R() < dt * 9) { smoke.add(p.x + R(-.8, .8) * size, p.y, p.z + R(-.8, .8) * size, R(.5, 2), R(5, 9), R(-1, 0), .9, R(2, 3.6) * size, R(2.4, 4.4), SMK, SM2); fire.add(p.x + R(-.9, .9) * size, p.y - .3, p.z + R(-1, 1) * size, 0, 4, 0, .9, .3, .5, YEL, ORG); }
}
function veil(x, z) { // one burst of a smoke screen: thick, pale, hangs for several seconds
  for (let i = 0; i < 9; i++) smoke.add(x + R(-4, 4), groundY(x, z) + R(1, 4), z + R(-4, 4), R(-3, 3), R(.5, 2), R(-3, 3), 1, R(3.4, 5), R(4, 6), WHT, SM2);
}
function scorch(x, z, r) { // a burnt patch that stays
  o3.position.set(x, groundY(x, z) + .35, z); o3.quaternion.setFromUnitVectors(UP, groundN(x, z, tv)); o3.rotateY(R(6)); o3.scale.set(r * R(.85, 1.1), 1, r * R(.85, 1.1)); o3.updateMatrix();
  scorches.setMatrixAt(scorchI, o3.matrix); scorchI = (scorchI + 1) % 150; scorches.instanceMatrix.needsUpdate = true;
}
function stepFx(dt) {
  fire.step(dt); smoke.step(dt); drawTracers(); flash.intensity *= Math.exp(-9 * dt);
  for (const g of rings) if (g.visible) { g.t += dt * 2.4; g.scale.setScalar(.1 + g.r * (1 - (1 - Math.min(1, g.t)) ** 2)); g.material.opacity = .7 * (1 - g.t); if (g.t >= 1) g.visible = false; }
}
onReset(() => { scorches.instanceMatrix.array.fill(0); scorches.instanceMatrix.needsUpdate = true; });
