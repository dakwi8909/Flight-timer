'use strict';
// The camera: behind the aircraft, inside it, above it, watching it go down, and circling it behind the menus.

// A spring that swings around a goal and settles, solved exactly so that it looks the same at any frame rate. s is made with spring().
// w: how fast it swings, rad/s. z: damping; near 0 it swings on and on, near 1 it just settles. Also used by physics.js.
const spring = () => ({ x: 0, v: 0 });
function swing(s, goal, w, z, dt) {
  const q = w * Math.sqrt(1 - z * z), e = Math.exp(-z * w * dt), c = Math.cos(q * dt), n = Math.sin(q * dt), x = s.x - goal, b = (s.v + z * w * x) / q;
  s.x = goal + e * (x * c + b * n); s.v = e * ((b * q - z * w * x) * c - (x * q + z * w * b) * n); return s.x;
}

let snap = true;                                                      // set it to jump to the new place instead of gliding there
const menuFrame = { x: .36, y: -.02, px: 0, py: .2 };                 // where the aircraft stands on the screen in the menus, -1..1 from the middle, y up. px, py: the same in portrait. ui.js may change it

const { stepCam, setView, addShake, scr } = (() => {
const RAD = Math.PI / 180, about = new T.Quaternion().setFromAxisAngle(V(0, 1, 0), Math.PI), qt = new T.Quaternion(), eu = new T.Euler(0, 0, 0, 'YXZ');
const eye = V(), dir = V(0, 0, -1), up = V(0, 1, 0), c = V(), sv = V(), offs = V(), dirs = V(0, 0, -1), offWas = V(), dirWas = V(0, 0, -1), jarX = spring(), jarY = spring(), headX = spring(), headY = spring(), headZ = spring();
const tail = () => ({ at: V(), was: V() }), nose = tail(), seat = tail(), over = tail(), frontX = spring(), frontZ = spring(); // things that trail behind a goal
let kind = '', blend = 0, lean = 0, raise = 0, surge = 0, spWas = 0, pitchWas = 0, swirl = 0, turnA = 0, pace = 9;

// o.at follows a goal that keeps moving. Solved exactly for a steady motion, so an uneven frame rate doesn't make it tremble.
function follow(o, goal, rate, dt) {
  if (snap || !(dt > 0)) { if (snap) o.at.copy(goal); o.was.copy(goal); return o.at; }
  const e = Math.exp(-rate * dt), k = (1 - e) / rate / dt; o.at.sub(o.was).multiplyScalar(e).add(goal).addScaledVector(goal, -k).addScaledVector(o.was, k); o.was.copy(goal); return o.at;
}
function setView(v) { view = v; store.set('view', v); snap = true; }
// A short knock. a: .1 a hit, 1 a big blast close by. p: where it came from, if known, so that the view is pushed away from it.
function addShake(a, p) {
  if (calm) return; p = p || (seen.hurt === time ? seen.from : null); a = Math.min(1.2, a) * .75; let x = R(-1, 1), y = R(-1, 1);
  if (p) { c.set(p.x, p.y, p.z).applyMatrix4(cam.matrixWorldInverse); const l = Math.hypot(c.x, c.y) || 1; x = -c.x / l + R(-.3, .3); y = -c.y / l + R(-.3, .3); }
  jarX.v = clamp(jarX.v + x * a, -1.2, 1.2); jarY.v = clamp(jarY.v + y * a, -1.2, 1.2);
}
// World point to screen pixels: [x, y, in front]. For things behind the camera x, y still point the right way for an edge arrow.
function scr(x, y, z) {
  sv.set(x, y, z).applyMatrix4(cam.matrixWorldInverse); const front = sv.z < -.5, k = front ? 1 : -1; if (Math.abs(sv.z) < .5) sv.z = -.5;
  sv.applyMatrix4(cam.projectionMatrix); return [(sv.x * k + 1) / 2 * W, (1 - sv.y * k) / 2 * HH, front];
}
function clearView(dt) { // lift the eye until neither ground nor roofs are in it or between it and the aircraft
  let need = 0;
  for (let i = 1; i < 6; i++) { const k = i / 5, x = lerp(D.p.x, eye.x, k), z = lerp(D.p.z, eye.z, k), h = houseAt(x, z); need = Math.max(need, ((h ? h.y + h.h + 3 : groundY(x, z)) + 1 + 1.6 * k - lerp(D.p.y, eye.y, k)) / Math.max(.4, k)); }
  raise = snap ? need : lerp(raise, need, ease(need > raise ? 12 : 3, dt)); eye.y = Math.max(eye.y + raise, groundY(eye.x, eye.z) + 1.5);
}

/* Each view sets eye, dir and up, and returns its field of view. */
function chase(dt) {
  // Two things trail behind the nose: the view, closely, and the seat behind the aircraft, loosely. So the aircraft swings outward in a turn and the way ahead opens up.
  const P = plane, tall = W < HH, base = tall ? 74 : 62, t = Math.tan(base * RAD / 2), far = Math.max(P.len * 2.05, P.span * .5 / (t * Math.min(1, W / HH) * .62)) * (1 + surge * .002);
  follow(nose, D.f, 13, dt); follow(seat, c.copy(D.v).normalize().lerp(D.f, .5), 6.5, dt).normalize(); lean = snap ? D.bank * .36 : lerp(lean, D.bank * (calm ? .15 : .36), ease(6, dt));
  up.set(-Math.cos(D.h) * Math.sin(lean), Math.cos(lean), Math.sin(D.h) * Math.sin(lean)); c.copy(up).addScaledVector(seat.at, -up.dot(seat.at)).normalize(); // straight up from the line of flight, or the aircraft would climb into the crosshair in a dive
  eye.copy(D.p).addScaledVector(seat.at, -far).addScaledVector(c, far * (tall ? .34 : .3)); clearView(dt); dir.copy(D.p).addScaledVector(nose.at, 500).sub(eye).normalize();
  return base + (calm ? 6 : 13) * clamp(D.sp / P.speed - 1, -.35, .75) + (calm ? 0 : surge * .05);
}
function inside(dt) {
  // The head sways a little: outward in a turn, back when it speeds up, down when the nose comes up.
  const k = calm ? .3 : 1; swing(headX, -D.turn * .06 * k, 9, .6, dt); swing(headZ, -surge * .0012 * k, 9, .6, dt); swing(headY, clamp(-swirl * .05, -.08, .06) * k, 9, .6, dt);
  qt.copy(D.q); if (calm && D.rolling) qt.setFromEuler(eu.set(-D.pitch, D.h, D.bank));
  eye.fromArray(plane.eye); eye.x += headX.x; eye.y += headY.x; eye.z += headZ.x; eye.applyQuaternion(qt).add(D.p); cam.quaternion.copy(qt).multiply(about); return 64 + (calm ? 4 : 9) * clamp(D.sp / plane.speed - 1, -.3, .75) + (W < HH ? 12 : 0);
}
function above(dt) {
  // From above, tilted toward the north. The aircraft stands off the middle, away from where it is going, by a share of what the screen shows.
  // With the mouse that share is small and slow, or the ground would slide away under the pointer. Never look toward the pointer, for the same reason.
  const tall = W < HH, fov = 48, high = tall ? 245 : lite ? 155 : 172, half = high * 1.085 * Math.tan(fov * RAD / 2), sp = plane.speed * 1.05, alive = G.dead ? 0 : 1, mouse = sight.how === 'pointer', share = (mouse ? .2 : .4) * alive;
  let x = clamp(D.v.x / sp, -1, 1) * half * Math.min(1.4, W / HH) * share, z = clamp(D.v.z / sp, -1, 1) * half * share + half * .17; // a little above the middle: the tilt hides much of what lies south, and the buttons are below
  if (alive && sight.how === 'stick') { x += (sight.p.x - D.p.x) * .12; z += (sight.p.z - D.p.z) * .12; } // a little toward where the thumb aims
  if (snap) { frontX.x = x; frontZ.x = z; frontX.v = frontZ.v = 0; pace = 9; } else { swing(frontX, x, mouse ? 2.2 : 3.2, .98, dt); swing(frontZ, z, mouse ? 2.2 : 3.2, .98, dt); pace = lerp(pace, D.rolling ? 4 : 9, ease(8, dt)); } // a sidestep moves the aircraft, not so much the view
  c.copy(D.p); if (!snap && kind === 'above') c.y = over.was.y + clamp(c.y - over.was.y, -60 * dt, 60 * dt); follow(over, c, pace, dt);
  eye.copy(over.at); eye.x += frontX.x; eye.y += high; eye.z += frontZ.x + high * .42; dir.set(0, -1, -.42).normalize(); up.copy(UP); return fov;
}
function watch(dt) { // shot down: hang back to one side of its smoke, keep it in sight until it hits, then drift around the place
  const down = !craft.visible;
  if (kind !== 'watch') {
    if (kind === 'inside') eye.copy(D.p).addScaledVector(D.f, -plane.len * 1.7).addScaledVector(UP, 6); else eye.copy(cam.position);
    dir.copy(D.p).sub(eye).normalize(); turnA = down ? Math.atan2(eye.x - D.p.x, eye.z - D.p.z) : Math.atan2(-D.v.x, -D.v.z) + (D.bank < 0 ? -1 : 1) * 1.05; raise = 0;
  }
  turnA += (down ? .22 : .05) * dt; c.set(D.p.x + Math.sin(turnA) * 50, D.p.y + (down ? 27 : 13), D.p.z + Math.cos(turnA) * 50); eye.lerp(c, ease(down ? 1.1 : 2, dt)); clearView(dt);
  dir.lerp(c.copy(D.p).setY(D.p.y + (down ? 5 : 0)).sub(eye).normalize(), ease(9, dt)).normalize(); up.copy(UP); return 54;
}
function circle(dt) { // a slow look around the aircraft
  const P = plane, tall = W < HH, fov = 42, t = Math.tan(fov * RAD / 2), far = Math.max(P.len * 1.9, P.span * .5 / (t * Math.min(1, W / HH) * (tall ? .8 : .66))), a = D.h + 1.95 + Math.sin(time * .07 + .5) * 1.15;
  eye.set(D.p.x + Math.sin(a) * far, D.p.y + far * (.24 + Math.sin(time * .05) * .08), D.p.z + Math.cos(a) * far); clearView(dt); dir.copy(D.p).sub(eye).normalize(); up.copy(UP); return fov;
}

function stepCam(dt) {
  const menu = state === 'title' || state === 'menu' || state === 'end' && craft.visible && !G.dead;
  const now = menu ? 'circle' : mode === 'top' ? 'above' : G.dead || !craft.visible ? 'watch' : view === 'cockpit' ? 'inside' : 'chase';
  if (dt > 0) { surge = lerp(surge, clamp((D.sp - spWas) / dt, -80, 80), ease(5, dt)); swirl = lerp(swirl, clamp((D.pitch - pitchWas) / dt, -2, 2), ease(8, dt)); } spWas = D.sp; pitchWas = D.pitch;
  if (now !== kind) { if (kind === 'inside' && now !== 'watch' || now === 'inside') snap = true; else if (!snap && now !== 'watch') { blend = 1; offs.copy(offWas); dirs.copy(dirWas); } }
  if (snap) blend = 0; pit.visible = now === 'inside'; outside.visible = now !== 'inside' && !(state === 'play' && G.safe > 0 && !calm && time * 8 % 1 > .6); // it blinks while nothing can hurt it
  let fov = ({ chase, inside, above, watch, circle })[now](dt); kind = now;
  if (now !== 'inside') {
    if (blend > 0) { const k = smooth(blend); blend = Math.max(0, blend - dt / 1.5); eye.lerp(c.copy(D.p).add(offs), k); dir.lerp(dirs, k).normalize(); } // from one view to the next
    offWas.copy(eye).sub(D.p); dirWas.copy(dir); cam.position.copy(eye); cam.up.copy(up); cam.lookAt(c.copy(eye).add(dir));
    const t = Math.tan(fov * RAD / 2);
    if (now === 'circle') { const tall = W < HH; cam.rotateY(Math.atan((tall ? menuFrame.px : menuFrame.x) * t * W / HH)); cam.rotateX(-Math.atan((tall ? menuFrame.py : menuFrame.y) * t)); }
    else if (now === 'chase' && W < HH) cam.rotateX(-Math.atan(.17 * t)); // portrait: the buttons need the lower part, so everything moves up
  } else cam.position.copy(eye);
  // knocks, and the light rumble of a fast run
  if (dt > 0) { swing(jarX, 0, 34, .2, dt); swing(jarY, 0, 34, .2, dt); } let x = jarX.x, y = jarY.x;
  if (!calm && !menu && now !== 'above' && !G.dead) { const k = smooth((D.sp / plane.speed - 1.12) / .3) * .0011 + smooth((22 - D.alt) / 18) * smooth(D.sp / plane.speed - .5) * .0007; x += (Math.sin(time * 61) + Math.sin(time * 83 + 1)) * k; y += (Math.sin(time * 71 + 2) + Math.sin(time * 97)) * k; }
  if (now === 'above') { x *= .5; y *= .5; } cam.rotateY(-x); cam.rotateX(y);
  cam.fov = snap ? fov : lerp(cam.fov, fov, ease(5, dt)); cam.updateProjectionMatrix(); cam.updateMatrixWorld(); snap = false;
}
return { stepCam, setView, addShake, scr };
})();
