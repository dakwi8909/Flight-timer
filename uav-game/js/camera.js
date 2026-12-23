'use strict';
// The camera: behind the aircraft, inside it, and the slow view behind the menus.

let shake = 0, snap = true;                                           // snap: jump to the new place instead of gliding there
const addShake = a => { if (!calm) shake = Math.min(1.5, shake + a); };
const camF = V(0, 0, -1), camU = V(0, 1, 0), c1 = V(), c2 = V(), camT = V(), sv = V(), about = new T.Quaternion().setFromAxisAngle(V(0, 1, 0), Math.PI);
function setView(v) { view = v; store.set('view', v); snap = true; }
// World point to screen pixels: [x, y, in front]. For things behind the camera x, y still point the right way for an edge arrow.
function scr(x, y, z) {
  sv.set(x, y, z).applyMatrix4(cam.matrixWorldInverse); const front = sv.z < -.5, k = front ? 1 : -1; if (Math.abs(sv.z) < .5) sv.z = -.5;
  sv.applyMatrix4(cam.projectionMatrix); return [(sv.x * k + 1) / 2 * W, (1 - sv.y * k) / 2 * HH, front];
}
function stepCam(dt) {
  const menu = state === 'title' || state === 'menu', top = mode === 'top' && !menu, inside = view === 'cockpit' && !top && !menu && !G.dead && state !== 'end';
  outside.visible = !inside; pit.visible = inside;
  let fov = 62 + 12 * clamp(D.sp / plane.speed - 1, 0, 1) + (W < HH ? 12 : 0);
  if (menu) {
    const a = D.h + 2.5 + Math.sin(time * .1) * .5; cam.position.set(D.p.x + Math.sin(a) * plane.len * 2.6, D.p.y + 7, D.p.z + Math.cos(a) * plane.len * 2.6); cam.up.copy(UP); cam.lookAt(c1.copy(D.p).addScaledVector(D.f, 10)); fov = 50;
  } else if (G.dead || state === 'end' && !craft.visible) { cam.up.copy(UP); cam.lookAt(D.p); } // stay put and watch it fall
  else if (top) { // from above, tilted a little toward the north, looking ahead of the aircraft
    const h = (W < HH ? 285 : 215); c1.set(D.p.x + D.v.x * .35, groundY(D.p.x, D.p.z), D.p.z + D.v.z * .35 - 12); if (sight.how === 'stick') { c1.x += (sight.p.x - D.p.x) * .12; c1.z += (sight.p.z - D.p.z) * .12; } // look a little toward where the thumb aims. Not with a mouse: the ground would slide away under the pointer
    if (snap) camT.copy(c1); else camT.lerp(c1, ease(4, dt));
    cam.position.set(camT.x, camT.y + h, camT.z + h * .42); cam.up.copy(UP); cam.lookAt(camT); fov = 48;
  }
  else if (inside) { cam.position.fromArray(plane.eye).applyQuaternion(D.q).add(D.p); cam.quaternion.copy(D.q).multiply(about); }
  else {
    camF.lerp(D.f, snap ? 1 : ease(7, dt)).normalize(); camU.lerp(c1.copy(UP).lerp(D.u, .4), snap ? 1 : ease(6, dt)).normalize();
    cam.position.copy(D.p).addScaledVector(camF, -plane.len * 2.1).addScaledVector(camU, plane.len * .62);
    cam.position.y = Math.max(cam.position.y, groundY(cam.position.x, cam.position.z) + 2); cam.up.copy(camU); cam.lookAt(c1.copy(cam.position).add(camF));
  }
  snap = false; shake = Math.max(0, shake - dt * 2.2);
  if (shake > 0) { const s = shake * shake; cam.position.x += R(-s, s) * .7; cam.position.y += R(-s, s) * .7; cam.rotateZ(R(-s, s) * .02); }
  cam.fov = lerp(cam.fov, fov, ease(4, dt)); cam.updateProjectionMatrix(); cam.updateMatrixWorld();
}
