'use strict';
// The battlefield: ground, village, trees, base, sunlight and the camera.
// The ground is flat at y = 0 for everything that moves; anything taller than a kerb belongs in solid.

const solid = [];      // {x, z, r}: circles that ground units go around
const houses = [];     // {x, z, r, w, d, h, a, hp, mesh, rubble, down}: physics.js brings them down
const fuel = [];       // {x, z, r, mesh, live}: drums that blow up when hit, see physics.js
const trees = [];      // {x, z, s, a, f, dir, down}: f 0 standing .. 1 fallen toward heading dir; call placeTree(t) after changing f
const roadX = z => Math.sin(z * .028) * 13 + Math.sin(z * .07) * 3;   // the main road's x at a given z
const laneZ = x => -22 + Math.sin(x * .03) * 8;                       // the cross road's z at a given x

/* ---------- light ---------- */
scene.background = new T.Color(0x8a7a45);
const sky = new T.HemisphereLight(0xcfe0ff, 0x8a6a3a, 1.5);
const sun = new T.DirectionalLight(0xffdca6, 3.6);
sun.castShadow = true;
sun.shadow.mapSize.set(lite ? 1024 : 2048, lite ? 1024 : 2048);
Object.assign(sun.shadow.camera, { left: -62, right: 62, top: 62, bottom: -62, near: 10, far: 190 });
sun.shadow.bias = -.0006; sun.shadow.normalBias = .06;
scene.add(sky, sun, sun.target);
function setMood(wave) { }                                            // called at the start of every wave
function stepWorld(dt) { }                                            // called every frame while the game is not paused: anything that moves by itself

/* ---------- ground ---------- */
function tex(draw) {
  const c = document.createElement('canvas'); c.width = c.height = 256;
  const x = c.getContext('2d'); x.fillStyle = '#e4e4e4'; x.fillRect(0, 0, 256, 256); draw(x);
  const t = new T.CanvasTexture(c); t.wrapS = t.wrapT = T.RepeatWrapping; t.anisotropy = 4; t.colorSpace = T.SRGBColorSpace; return t;
}
const speck = (x, n, a, w, h) => { for (let i = 0; i < n; i++) { const v = S() > .5 ? 255 : 90; x.fillStyle = `rgba(${v},${v},${v},${S(0, a)})`; x.fillRect(S(0, 256), S(0, 256), S(1, w), S(1, h)); } };
const texes = [
  tex(x => { for (let i = 0; i < 256; i += 32) { x.fillStyle = 'rgba(40,30,20,.42)'; x.fillRect(i, 0, 13, 256); x.fillStyle = 'rgba(255,255,255,.25)'; x.fillRect(i + 15, 0, 6, 256); } speck(x, 1500, .3, 5, 6); }), // plough
  tex(x => { speck(x, 5200, .42, 2, 12); for (let i = 0; i < 256; i += 64) { x.fillStyle = 'rgba(60,40,10,.13)'; x.fillRect(i, 0, 5, 256); } }), // straw
  tex(x => speck(x, 3600, .34, 6, 6))]; // grass and dirt
// Flat things on the ground are stacked by layer number, so they never flicker against each other.
const layer = (n, map) => lam({ map, polygonOffset: true, polygonOffsetFactor: -n, polygonOffsetUnits: -n * 6, side: T.DoubleSide });
function quads(list, y, mat, scale = 9) { // each: [four [x, z] corners clockwise from north-west, colour, texture angle]
  const P = [], C = [], U = [], c = new T.Color();
  for (const [q, col, a = 0] of list) {
    c.set(col);
    for (const i of [0, 3, 2, 0, 2, 1]) {
      const [x, z] = q[i]; P.push(x, y, z); C.push(c.r, c.g, c.b);
      U.push((x * Math.cos(a) - z * Math.sin(a)) / scale, (x * Math.sin(a) + z * Math.cos(a)) / scale);
    }
  }
  const g = new T.BufferGeometry();
  g.setAttribute('position', new T.Float32BufferAttribute(P, 3)); g.setAttribute('color', new T.Float32BufferAttribute(C, 3));
  g.setAttribute('uv', new T.Float32BufferAttribute(U, 2)); g.computeVertexNormals();
  const m = mesh(g, mat, false, true); scene.add(m); return m;
}
quads([[[[-260, -300], [260, -300], [260, 260], [-260, 260]], 0x85823f]], 0, lam({ map: texes[2] }));
const hedges = [];
{
  const xs = [-190, -140, -98, -60, -27, 8, 40, 76, 118, 170], zs = [-230, -180, -138, -104, -74, -42, -12, 22, 52, 96, 140, 190];
  const kinds = [[0xd9b45c, 1], [0xc7993f, 1], [0x8a6240, 0], [0x73513a, 0], [0x9a9447, 2], [0xe2c67c, 1], [0xb3914b, 0], [0x7f8a42, 2], [0xcfa550, 1]];
  const out = [[], [], []], P = xs.map(x => zs.map(z => [x + S(-6, 6), z + S(-5, 5)]));
  let last = -1;
  for (let i = 0; i < xs.length - 1; i++) for (let j = 0; j < zs.length - 1; j++) {
    let k; do k = S(0, kinds.length) | 0; while (k === last); last = k;
    const g = 1.1, q = [[P[i][j][0] + g, P[i][j][1] + g], [P[i + 1][j][0] - g, P[i + 1][j][1] + g], [P[i + 1][j + 1][0] - g, P[i + 1][j + 1][1] - g], [P[i][j + 1][0] + g, P[i][j + 1][1] - g]];
    out[kinds[k][1]].push([q, kinds[k][0], S() > .5 ? S(-.1, .1) : H + S(-.1, .1)]);
    if (S() < .5) hedges.push([P[i][j], P[i + 1][j]]);
    if (S() < .32) hedges.push([P[i][j], P[i][j + 1]]);
  }
  out.forEach((l, i) => quads(l, .01, layer(1, texes[i])));
  const strip = (pts, w, col) => pts.slice(1).map((b, i) => {
    const a = pts[i], n = (p, q) => { const dx = q[0] - p[0], dz = q[1] - p[1], l = Math.hypot(dx, dz) || 1; return [dz / l * w, -dx / l * w]; };
    const na = n(pts[Math.max(0, i - 1)], b), nb = n(a, pts[Math.min(pts.length - 1, i + 2)]);
    return [[[a[0] + na[0], a[1] + na[1]], [a[0] - na[0], a[1] - na[1]], [b[0] - nb[0], b[1] - nb[1]], [b[0] + nb[0], b[1] + nb[1]]], col];
  });
  const main = [], cross = [];
  for (let z = 72; z >= -240; z -= 5) main.push([roadX(z), z]);
  for (let x = 200; x >= -200; x -= 6) cross.push([x, laneZ(x)]);
  quads([...strip(cross, 1.9, 0xa98f63), ...strip(main, 2.8, 0xb89d70)], .03, layer(2, texes[2]));
  quads([-1, 1].flatMap(s => strip(main.map(([x, z]) => [x + s * 1.1, z]), .3, 0x8a7047)), .04, layer(3, texes[2]));
  quads([[[[-27, 68], [27, 68], [27, 104], [-27, 104]], 0xa89468], [[[-5, 71], [5, 71], [5, 103], [-5, 103]], 0x6d6a60]], .05, layer(4, texes[2]));
  quads([74, 80, 86, 92, 98].map(z => [[[-.35, z], [.35, z], [.35, z + 3], [-.35, z + 3]], 0xf6ecd2]), .06, layer(5, texes[2]));
}

/* ---------- village and base ---------- */
{
  const walls = [0xd8c9a8, 0xc9b48c, 0xb7a88c, 0xe0d4b8], roofs = [0xa5492f, 0x8a4431, 0x6f5a4c, 0xb35a38];
  const house = (x, z, a, w, d, ruin) => {
    const h = S(2.8, 3.8), wall = walls[S(0, 4) | 0], roof = roofs[S(0, 4) | 0], whole = [], bits = [];
    for (const s of [-1, 1]) bits.push([box(.35, h * S(.35, 1), d), wall, [s * w / 2, h * .3, 0]], [box(w * S(.4, 1), h * S(.4, .9), .35), wall, [S(-1, 1), h * .3, s * d / 2]]);
    for (let i = 0; i < 12; i++) bits.push([box(S(.4, 1.3), S(.3, .8), S(.4, 1.3)), [wall, 0x5b5148, 0x8b4a36][i % 3], [S(-w, w) * .5, .25, S(-d, d) * .5], [S(), S(0, 3), S()]]);
    const slope = Math.hypot(w / 2 + .4, 1.9), an = Math.atan2(1.9, w / 2 + .4), gable = new T.CylinderGeometry(.01, w / 2, 1.8, 4, 1);
    gable.rotateY(Math.PI / 4); gable.scale(1.3, 1, d / w * 1.3);
    whole.push([box(w, h, d), wall, [0, h / 2, 0]], [gable, wall, [0, h + .8, 0]], [box(.7, 1.6, .7), 0x7c6a58, [w * .22, h + 1.6, d * .22]]);
    for (const s of [-1, 1]) { const g = box(slope, .22, d + .9); g.rotateZ(-s * an); whole.push([g, roof, [s * (w / 4 + .1), h + .9, 0]]); }
    const m = mesh(merge(whole), mCold), rubble = mesh(merge(bits), mCold);
    for (const o of [m, rubble]) { o.position.set(x, 0, z); o.rotation.y = a; scene.add(o); }
    const o = { x, z, r: Math.hypot(w, d) / 2 + .6, w, d, h, a, hp: 260, mesh: m, rubble, ruin: !!ruin, down: !!ruin };
    m.visible = !ruin; rubble.visible = !!ruin; houses.push(o); solid.push(o);
  };
  for (const h of [[-14, -36, .1, 6, 8], [-24, -31, .2, 5, 7, 1], [-13, -8, -.1, 6, 9], [-26, -10, 0, 5, 6], [4, -40, .3, 6, 7, 1], [12, -34, .1, 5, 8], [9, -6, .15, 7, 8, 1], [21, -12, -.2, 5, 7], [25, -33, 0, 6, 8, 1],
    [-38, -29, .4, 5, 7], [36, -8, .3, 6, 9], [-58, 18, .5, 7, 10], [-50, 28, .5, 5, 7, 1], [55, 30, -.3, 7, 11], [62, -70, .2, 6, 9, 1], [-62, -82, .1, 7, 9], [-92, -30, 0, 7, 9], [96, 10, .3, 7, 9]]) house(...h);
  const parts = [];
  for (const [x, z] of [[-44, 2], [48, -50], [-70, -50], [60, 5], [-35, -66], [30, -92], [-80, 50], [86, -30]]) // hay bales
    for (let i = 0; i < 7; i++) parts.push([cyl(.85, .85, 1.3, 9), 0xe3bf62, [x + S(-10, 10), .85, z + S(-9, 9)], [0, S(0, 3), H]]);
  for (let z = 52; z > -170; z -= 16) { const x = roadX(z) + 5.5; parts.push([cyl(.12, .16, 6.5, 5), 0x5f4a35, [x, 3.2, z]], [box(2, .16, .16), 0x5f4a35, [x, 6, z]]); }
  const bags = (x0, z0, x1, z1) => {
    const n = Math.round(Math.hypot(x1 - x0, z1 - z0) / 1.25), a = Math.atan2(x1 - x0, z1 - z0);
    for (let i = 0; i <= n; i++) for (let k = 0; k < 2; k++) parts.push([box(.8, .5, 1.2), k ? 0xcdb789 : 0xb9a172, [lerp(x0, x1, (i + k * .4) / n), .25 + k * .48, lerp(z0, z1, (i + k * .4) / n)], [0, a + S(-.1, .1), 0]]);
  };
  bags(-28, 67, -6, 66); bags(6, 66, 28, 67); bags(-28, 67, -29, 90); bags(28, 67, 29, 90);
  for (let i = 0; i < 9; i++) { const o = i > 4 ? -6 : 6; bags(-44 + i * 10 - o, 54 + (i % 2) * 2.5, -38 + i * 10 - o, 56 - (i % 2) * 2.5); }
  const tent = (x, z, c) => parts.push([new T.CylinderGeometry(2.6, 2.6, 7, 3, 1), c, [x, 1.3, z], [H, 0, 0], [1, 1, .85]]);
  tent(-19, 76, 0x77805a); tent(-12.5, 76, 0x6c7552); tent(-19, 87, 0x77805a); tent(15, 88, 0x6c7552); tent(22, 88, 0x77805a);
  parts.push([box(9, 3, 5), 0xb5a67e, [17, 1.5, 76]], [box(9.4, .3, 5.4), 0x5d6248, [17, 3.1, 76]], [cyl(.08, .12, 9, 5), 0x4c4a40, [20, 6, 76]], [cyl(1.5, .4, .6, 10), 0xe9e3d0, [14.5, 4.1, 76], [.6, 0, .3]]);
  for (let i = 0; i < 9; i++) parts.push([box(1.4, 1, 1), [0x5f6b45, 0x7a6a42][i % 2], [9 + (i % 3) * 1.6, .5 + (i > 5 ? 1 : 0), 82 + (i / 3 | 0) % 2 * 1.3]]);
  scene.add(mesh(merge(parts), mCold));
}

/* ---------- fuel dumps ---------- */
{
  const g = merge([[-.5, -.4], [.5, -.3], [0, .5], [.95, .55]].flatMap(([x, z]) => [[cyl(.42, .42, 1.1, 9), 0xb8402a, [x, .55, z]], [cyl(.44, .44, .08, 9), 0xe8dcc0, [x, .8, z]]]));
  for (const [x, z] of [[-6, -27], [17, -24], [-30, -18], [30, 6], [-20, 30], [14, 40], [-46, -56], [44, -70]]) { const m = mesh(g, mCold); m.position.set(x, 0, z); scene.add(m); fuel.push({ x, z, r: 1.4, mesh: m, live: true }); }
}

/* ---------- trees ---------- */
const o3 = new T.Object3D();                                          // scratch object for building matrices
function placeTree(t) {
  o3.position.set(t.x, 0, t.z); o3.rotation.set(t.f * 1.45, t.f ? t.dir : t.a, 0, 'YXZ'); o3.scale.setScalar(t.s); o3.updateMatrix();
  t.m.setMatrixAt(t.i, o3.matrix); t.m.instanceMatrix.needsUpdate = true;
}
{
  const kinds = [[], []];
  for (const [[ax, az], [bx, bz]] of hedges) {
    const n = Math.hypot(bx - ax, bz - az) / 2.9;
    for (let i = 0; i < n; i++) {
      const x = lerp(ax, bx, i / n) + S(-.9, .9), z = lerp(az, bz, i / n) + S(-.9, .9);
      if (Math.abs(x - roadX(z)) < 5 || Math.abs(x) < 34 && z > 48 || Math.abs(z - laneZ(x)) < 3.5 || S() < .18 || solid.some(s => Math.hypot(x - s.x, z - s.z) < s.r + 1)) continue;
      const t = { x, z, s: S(.75, 1.3), a: S(0, 6), f: 0, dir: 0, down: false }; kinds[S() < .72 ? 0 : 1].push(t); trees.push(t);
    }
  }
  const leaf = merge([[cyl(.16, .25, 1.8, 5), 0x5a4530, [0, .9, 0]], [ball(1.45), 0x6f7d35, [0, 2.5, 0]], [ball(1), 0x84903f, [.7, 3.2, .35]], [ball(.95), 0x5d6b2f, [-.75, 2.1, -.4]]]);
  const pine = merge([[cyl(.14, .2, 1.5, 5), 0x4d3b2a, [0, .7, 0]], [new T.ConeGeometry(1.35, 2.4, 7), 0x3f5a36, [0, 2.1, 0]], [new T.ConeGeometry(1, 2, 7), 0x4b6a3f, [0, 3.4, 0]]]);
  kinds.forEach((list, k) => {
    const m = new T.InstancedMesh(k ? pine : leaf, mCold, list.length); m.castShadow = m.receiveShadow = true; m.frustumCulled = false; scene.add(m);
    list.forEach((t, i) => { t.m = m; t.i = i; placeTree(t); });
  });
}
onReset(() => {
  for (const t of trees) if (t.down) { t.down = false; t.f = 0; placeTree(t); }
  for (const f of fuel) f.live = f.mesh.visible = true;
  for (const h of houses) { h.hp = 260; h.down = h.ruin; h.mesh.visible = !h.down; h.rubble.visible = h.down; }
});

/* ---------- camera ---------- */
const focus = V(0, 8, -10);                                           // the point the camera looks at
let zoom = 1, shake = 0;                                              // zoom is set by ui.js, .7 (close) .. 1.35 (far)
const addShake = a => { if (!calm) shake = Math.min(1.6, shake + a); };
const ray = new T.Raycaster(), aimPlane = new T.Plane(V(0, 1, 0), -.5), ndc = new T.Vector2(), sv = V();
function scr(x, y, z) { sv.set(x, y, z).project(cam); return [(sv.x + 1) / 2 * W, (1 - sv.y) / 2 * HH, sv.z < 1]; } // world point to screen pixels
function stepCam(dt) {
  const title = state === 'title', tall = W / HH < 1 ? Math.min(1.35, (HH / W) ** .4) : 1, h = 60 * zoom * tall * (title ? .72 : 1), o = D.orbit, k = ease(2.6, dt);
  focus.x = lerp(focus.x, o ? o.x : D.p.x + Math.sin(D.h) * 5, k); focus.z = lerp(focus.z, o ? o.z : D.p.z + Math.cos(D.h) * 5, k);
  shake = Math.max(0, shake - dt * 2.6); const s = shake * shake * .9;
  cam.position.set(focus.x + R(-s, s), focus.y + h, focus.z + h * (title ? .75 : .42) + R(-s, s)); cam.lookAt(focus.x + R(-s, s) * .5, focus.y, focus.z);
  const sx = Math.round(focus.x), sz = Math.round(focus.z - 4); sun.target.position.set(sx, 0, sz); sun.position.set(sx - 52, 74, sz - 34);
  cam.updateMatrixWorld();
  ndc.set(aimPx.x / W * 2 - 1, 1 - aimPx.y / HH * 2); ray.setFromCamera(ndc, cam); ray.ray.intersectPlane(aimPlane, aim);
}
