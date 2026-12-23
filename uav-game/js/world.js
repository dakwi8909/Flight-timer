'use strict';
// The battlefield: hills, fields, village, trees, airfield, sky and light.

const solid = [];      // {x, z, r}: circles that ground units go around
const houses = [];     // {x, y, z, r, w, d, h, a, hp, full, mesh, rubble, ruin, down}: physics.js brings them down
const fuel = [];       // {x, y, z, r, mesh, live}: drums that blow up when hit, see physics.js
const trees = [];      // {x, y, z, s, a, f, dir, down}: f 0 standing .. 1 fallen toward heading dir; call placeTree(t) after changing f
const roadX = z => Math.sin(z * .0045) * 70 + Math.sin(z * .011) * 18;   // the main road's x at a given z, north to south
const laneZ = x => -20 + Math.sin(x * .005) * 40;                         // the cross road's z at a given x

/* ---------- height of the ground ---------- */
// groundY reads the same grid that is drawn, triangle by triangle, so nothing floats or sinks.
const CELLS = 224, CELL = 14, EDGE = CELLS * CELL / 2, hgt = new Float32Array((CELLS + 1) * (CELLS + 1));
const groundY = (x, z) => {
  const gx = clamp((x + EDGE) / CELL, 0, CELLS - .001), gz = clamp((z + EDGE) / CELL, 0, CELLS - .001), i = gx | 0, j = gz | 0, fx = gx - i, fz = gz - j, o = j * (CELLS + 1) + i;
  const a = hgt[o], b = hgt[o + CELLS + 1], c = hgt[o + CELLS + 2], d = hgt[o + 1];
  return fx + fz < 1 ? a + (d - a) * fx + (b - a) * fz : c + (b - c) * (1 - fx) + (d - c) * (1 - fz);
};
const groundN = (x, z, out) => { const y = groundY(x, z), e = 3; return out.set(y - groundY(x + e, z), e, y - groundY(x, z + e)).normalize(); }; // which way is up from the ground here
const UP = V(0, 1, 0);
const hash = (i, j) => { const n = Math.sin(i * 127.1 + j * 311.7) * 43758.5453; return n - Math.floor(n); };
const noise = (x, z) => { const i = Math.floor(x), j = Math.floor(z), u = smooth(x - i), v = smooth(z - j); return lerp(lerp(hash(i, j), hash(i + 1, j), u), lerp(hash(i, j + 1), hash(i + 1, j + 1), u), v); };
const pads = [[roadX(-20), -20, 130, 8], [BASE.x, BASE.z, 200, 6]];       // level places: x, z, radius, height
function shape(x, z) {
  let h = (noise(x / 330, z / 330) - .3) * 48 + (noise(x / 130 + 9, z / 130) - .5) * 15 + (noise(x / 55, z / 55 + 5) - .5) * 4;
  h += smooth((Math.hypot(x, z) - 860) / 650) * (70 + noise(x / 240 + 3, z / 240) * 230);                                              // hills close the horizon
  h = lerp(h, 6 + (noise(.5, z / 380) - .5) * 16, smooth((60 - Math.abs(x - roadX(z))) / 45) * smooth((900 - Math.abs(z)) / 100));       // the road runs level
  for (const [px, pz, r, y] of pads) h = lerp(h, y, smooth((r * 1.6 - Math.hypot(x - px, z - pz)) / (r * .6)));
  return h;
}

/* ---------- light and sky ---------- */
const HAZE = new T.Color(0xe2cfa4);
scene.background = HAZE; scene.fog = new T.Fog(HAZE, 420, 2100);
const sky = new T.HemisphereLight(0xcfe0ff, 0x8a6a3a, 1.6);
const sun = new T.DirectionalLight(0xffdca6, 3.4);
sun.castShadow = true; sun.shadow.mapSize.set(lite ? 1024 : 2048, lite ? 1024 : 2048);
Object.assign(sun.shadow.camera, { left: -170, right: 170, top: 170, bottom: -170, near: 10, far: 700 });
sun.shadow.bias = -.0008; sun.shadow.normalBias = .25;
scene.add(sky, sun, sun.target);
const dome = (() => {
  const g = new T.SphereGeometry(3400, 24, 14), n = g.attributes.position, c = [], lo = HAZE, hi = new T.Color(0x5c8dbd), k = new T.Color();
  for (let i = 0; i < n.count; i++) { k.copy(lo).lerp(hi, smooth(n.getY(i) / 3400 * 1.7)); c.push(k.r, k.g, k.b); }
  g.setAttribute('color', new T.Float32BufferAttribute(c, 3));
  const m = new T.Mesh(g, ir(new T.MeshBasicMaterial({ vertexColors: true, side: T.BackSide, fog: false, depthWrite: false }))); m.renderOrder = -1; scene.add(m); return m;
})();
function setMood(name) { }                                            // 'morning' and so on, called when a mission starts
function stepWorld(dt) {                                              // every frame, menus included: light and sky follow the aircraft
  dome.position.copy(cam.position);
  const x = Math.round((D.p.x + D.f.x * 110) / 8) * 8, z = Math.round((D.p.z + D.f.z * 110) / 8) * 8, y = groundY(x, z);
  sun.target.position.set(x, y, z); sun.position.set(x - 180, y + 230, z - 110);
}

/* ---------- the land: one group, rebuilt when a mission uses another map ---------- */
let land = new T.Group(), mapId = '';
const o3 = new T.Object3D();                                          // scratch object for building matrices
function placeTree(t) {
  o3.position.set(t.x, t.y, t.z); o3.rotation.set(t.f * 1.45, t.f ? t.dir : t.a, 0, 'YXZ'); o3.scale.setScalar(t.s); o3.updateMatrix();
  t.m.setMatrixAt(t.i, o3.matrix); t.m.instanceMatrix.needsUpdate = true;
}
function paintGround(hedges) { // the whole field as one picture, north at the top
  const size = lite ? 2048 : 4096, c = document.createElement('canvas'), k = size / 2 / HALF; c.width = c.height = size;
  const g = c.getContext('2d'); g.scale(k, k); g.translate(HALF, HALF); g.lineCap = g.lineJoin = 'round';
  g.fillStyle = '#7f7d3d'; g.fillRect(-HALF, -HALF, HALF * 2, HALF * 2);
  const n = 17, step = HALF * 2 / n, P = Array.from({ length: n + 1 }, (_, i) => Array.from({ length: n + 1 }, (_, j) => [i * step - HALF + (i % n ? S(-24, 24) : 0), j * step - HALF + (j % n ? S(-24, 24) : 0)]));
  const kinds = ['#d9b45c', '#c7993f', '#8a6240', '#73513a', '#9a9447', '#e2c67c', '#b3914b', '#7f8a42', '#cfa550', '#a39a4f'];
  let last = -1;
  for (let i = 0; i < n; i++) for (let j = 0; j < n; j++) {
    let q; do q = S(0, kinds.length) | 0; while (q === last); last = q;
    const corners = [P[i][j], P[i + 1][j], P[i + 1][j + 1], P[i][j + 1]], mx = (corners[0][0] + corners[2][0]) / 2, mz = (corners[0][1] + corners[2][1]) / 2;
    g.save(); g.beginPath(); for (const [x, z] of corners) g.lineTo(lerp(x, mx, .035), lerp(z, mz, .035)); g.closePath(); g.fillStyle = kinds[q]; g.fill(); g.clip();
    g.translate(mx, mz); g.rotate(S() < .5 ? S(-.2, .2) : H + S(-.2, .2)); g.lineWidth = q === 2 || q === 3 ? 1.5 : .8; g.strokeStyle = q === 2 || q === 3 ? 'rgba(40,25,15,.34)' : 'rgba(70,45,10,.17)';
    g.beginPath(); for (let x = -90; x < 90; x += 3.4) { g.moveTo(x, -95); g.lineTo(x, 95); } g.stroke(); g.restore();
    if (S() < .5) hedges.push([P[i][j], P[i + 1][j]]); if (S() < .4) hedges.push([P[i][j], P[i][j + 1]]);
  }
  for (let i = 0; i < 9000; i++) { g.fillStyle = S() > .5 ? 'rgba(255,240,200,.10)' : 'rgba(40,35,10,.12)'; const r = S(.6, 5); g.beginPath(); g.ellipse(S(-HALF, HALF), S(-HALF, HALF), r, r * S(.4, 1), S(0, 3), 0, 7); g.fill(); }
  const way = (pts, w, col) => { g.strokeStyle = col; g.lineWidth = w; g.beginPath(); for (const [x, z] of pts) g.lineTo(x, z); g.stroke(); }, main = [], cross = [];
  for (let t = -HALF; t <= HALF; t += 8) { if (t < 440) main.push([roadX(t), t]); cross.push([t, laneZ(t)]); }
  way(cross, 7, '#9c8157'); way(main, 11, '#a88c60'); way(main, 8, '#b89d70'); for (const s of [-1.8, 1.8]) way(main.map(([x, z]) => [x + s, z]), 1, '#8a7047');
  way([[roadX(436), 436], [30, 470], [40, 520]], 8, '#b89d70');
  g.fillStyle = '#a08c62'; g.beginPath(); g.ellipse(BASE.x, BASE.z, 120, 165, 0, 0, 7); g.fill();
  g.fillStyle = '#5f5d56'; g.fillRect(-13, 460, 26, 290); g.fillStyle = '#6d6a60'; g.fillRect(13, 560, 46, 60); g.fillStyle = '#f6ecd2'; for (let z = 474; z < 740; z += 24) g.fillRect(-.7, z, 1.4, 12); for (let i = -9; i <= 9; i += 3) g.fillRect(i - .8, 463, 1.6, 9);
  for (let x = -330; x < 330; x += 22) way([[x, FRONT + (x / 22 & 1) * 9], [x + 22, FRONT + (x / 22 + 1 & 1) * 9]], 4.4, '#4d3a28');
  const t = new T.CanvasTexture(c); t.wrapS = t.wrapT = T.MirroredRepeatWrapping; t.colorSpace = T.SRGBColorSpace; t.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy()); return t;
}
function setMap(id) {
  if (id === mapId) return; mapId = id; seed = 7;
  scene.remove(land); land.traverse(o => { if (o.isMesh) { o.geometry.dispose(); if (o.material.map) { o.material.map.dispose(); o.material.dispose(); } } });
  land = new T.Group(); scene.add(land); for (const l of [solid, houses, fuel, trees]) l.length = 0;
  for (let j = 0, o = 0; j <= CELLS; j++) for (let i = 0; i <= CELLS; i++) hgt[o++] = shape(i * CELL - EDGE, j * CELL - EDGE);
  const hedges = [], ground = lam({ map: paintGround(hedges), flatShading: true, vertexColors: false }), chunk = 28;
  for (let cj = 0; cj < CELLS; cj += chunk) for (let ci = 0; ci < CELLS; ci += chunk) {
    const P = [], U = [], I = [];
    for (let j = 0; j <= chunk; j++) for (let i = 0; i <= chunk; i++) { const x = (ci + i) * CELL - EDGE, z = (cj + j) * CELL - EDGE; P.push(x, hgt[(cj + j) * (CELLS + 1) + ci + i], z); U.push((x + HALF) / 2 / HALF, 1 - (z + HALF) / 2 / HALF); if (i < chunk && j < chunk) { const a = j * (chunk + 1) + i, b = a + chunk + 1; I.push(a, b, a + 1, b, b + 1, a + 1); } }
    const g = new T.BufferGeometry(); g.setAttribute('position', new T.Float32BufferAttribute(P, 3)); g.setAttribute('uv', new T.Float32BufferAttribute(U, 2)); g.setIndex(I); g.computeVertexNormals(); land.add(mesh(g, ground, false));
  }
  // houses
  const walls = [0xd8c9a8, 0xc9b48c, 0xb7a88c, 0xe0d4b8], roofs = [0xa5492f, 0x8a4431, 0x6f5a4c, 0xb35a38];
  const house = (x, z, a, w, d, ruin) => {
    if (Math.abs(x - roadX(z)) < w * .5 + 9 || Math.abs(z - laneZ(x)) < d * .5 + 7 || solid.some(s => Math.hypot(s.x - x, s.z - z) < s.r + d * .6 + 6)) return;
    const y = groundY(x, z) - .3, h = S(5, 6.6), wall = walls[S(0, 4) | 0], roof = roofs[S(0, 4) | 0], whole = [], bits = [], rise = w * .3, slope = Math.hypot(w / 2 + .7, rise), an = Math.atan2(rise, w / 2 + .7);
    for (const s of [-1, 1]) bits.push([box(.6, h * S(.35, 1), d), wall, [s * w / 2, h * .3, 0]], [box(w * S(.4, 1), h * S(.4, .9), .6), wall, [S(-1, 1), h * .3, s * d / 2]]);
    for (let i = 0; i < 14; i++) bits.push([box(S(.7, 2.2), S(.5, 1.3), S(.7, 2.2)), [wall, 0x5b5148, 0x8b4a36][i % 3], [S(-w, w) * .5, .4, S(-d, d) * .5], [S(), S(0, 3), S()]]);
    whole.push([box(w, h, d), wall, [0, h / 2, 0]], [box(1.2, 2.6, 1.2), 0x7c6a58, [w * .22, h + rise * .7, d * .22]]);
    for (const s of [-1, 1]) { const g = box(slope, .4, d + 1.6); g.rotateZ(-s * an); whole.push([g, roof, [s * (w / 4 + .15), h + rise / 2, 0]]); for (let k = 0; k < 3; k++) whole.push([box(w - (k + .5) * w / 3, rise / 3, .4), wall, [0, h + (k + .5) * rise / 3, s * (d / 2 - .2)]]); }
    for (let i = -1; i <= 1; i++) for (const s of [-1, 1]) whole.push([box(.15, 1.7, 1.4), 0x3d4a4c, [s * (w / 2 + .05), h * .55, i * d * .28]]);
    const m = mesh(merge(whole), mCold), rubble = mesh(merge(bits), mCold);
    for (const o of [m, rubble]) { o.position.set(x, y, z); o.rotation.y = a; land.add(o); }
    const o = { x, y, z, r: Math.hypot(w, d) / 2 + 1, w, d, h, a, hp: 260, full: 260, mesh: m, rubble, ruin: !!ruin, down: !!ruin }; m.visible = !ruin; rubble.visible = !!ruin; houses.push(o); solid.push(o);
  };
  for (let i = 0; i < 46; i++) { const z = S(-150, 110), s = i % 2 ? 1 : -1; house(roadX(z) + s * S(17, 85), z, S(-.25, .25), S(9, 13), S(12, 17), S() < .22); }
  for (const [x, z] of [[-430, 150], [420, -120], [-380, -330], [330, 210], [470, -420]]) for (let i = 0; i < 4; i++) house(x + S(-45, 45), z + S(-45, 45), S(0, 3), S(10, 14), S(14, 20), S() < .2);
  // the airfield and the trench line
  const parts = [], add = (geo, col, x, y, z, r, s) => parts.push([geo, col, [x, groundY(x, z) + y, z], r, s]);
  for (const [x, z] of [[78, 540], [78, 590], [78, 640]]) add(new T.CylinderGeometry(15, 15, 34, 12, 1, false, 0, Math.PI), 0x77805a, x, 0, z, [H, 0, H], [1, 1, .9]);
  for (const [x, z] of [[-50, 520], [-75, 520], [-50, 555], [-75, 555], [-60, 690]]) add(new T.CylinderGeometry(6, 6, 16, 3, 1), 0x6c7552, x, 2.6, z, [H, 0, 0], [1, 1, .85]);
  add(box(9, 22, 9), 0xc9bb94, -45, 11, 620); add(box(13, 6, 13), 0x4b5652, -45, 25, 620); add(box(14, 1, 14), 0xd8c9a8, -45, 28.5, 620); add(cyl(.2, .3, 14, 5), 0x4c4a40, -45, 36, 620);
  for (let x = -330; x < 330; x += 5) if (Math.abs(x - roadX(FRONT)) > 12) for (let k = 0; k < 2; k++) add(box(4.6, 1.2, 1.9), k ? 0xcdb789 : 0xb9a172, x + k * 2, .5 + k * 1.1, FRONT - 6 + Math.abs(((x + 330) / 22) % 2 - 1) * 9, [0, S(-.12, .12), 0]);
  land.add(mesh(merge(parts), mCold));
  const drums = merge([[-1.2, -1], [1.2, -.8], [0, 1.2], [2.2, 1.3], [-2, 1]].flatMap(([x, z]) => [[cyl(1, 1, 2.6, 9), 0xb8402a, [x, 1.3, z]], [cyl(1.05, 1.05, .2, 9), 0xe8dcc0, [x, 1.9, z]]]));
  for (const z of [-560, -470, -380, -240, -120, 60, 170, 250]) { const x = roadX(z) + (S() < .5 ? -1 : 1) * S(16, 24); if (solid.some(s => Math.hypot(s.x - x, s.z - z) < s.r + 4)) continue; const y = groundY(x, z), m = mesh(drums, mCold); m.position.set(x, y, z); land.add(m); fuel.push({ x, y, z, r: 3, mesh: m, live: true }); }
  // trees, in blocks so the camera can skip the ones behind it
  const leaf = merge([[cyl(.3, .45, 3, 5), 0x5a4530, [0, 1.5, 0]], [ball(2.6, 1), 0x6f7d35, [0, 4.6, 0]], [ball(1.8, 0), 0x84903f, [1.2, 6, .6]]]), pine = merge([[cyl(.25, .36, 2.6, 5), 0x4d3b2a, [0, 1.2, 0]], [new T.ConeGeometry(2.4, 4.4, 7), 0x3f5a36, [0, 3.8, 0]], [new T.ConeGeometry(1.7, 3.8, 7), 0x4b6a3f, [0, 6.2, 0]]]), blocks = {};
  const plant = (x, z, k) => { if (Math.abs(x - roadX(z)) < 13 || Math.abs(z - laneZ(x)) < 9 || Math.hypot(x - BASE.x, z - BASE.z) < 190 || Math.abs(z - FRONT) < 20 || solid.some(s => Math.hypot(x - s.x, z - s.z) < s.r + 2)) return; const t = { x, y: groundY(x, z) - .2, z, s: S(.75, 1.35), a: S(0, 6), f: 0, dir: 0, down: false }; (blocks[k + ',' + Math.floor(x / 400) + ',' + Math.floor(z / 400)] ??= []).push(t); trees.push(t); };
  for (const [[ax, az], [bx, bz]] of hedges) { const n = Math.hypot(bx - ax, bz - az) / 9; for (let i = 0; i < n; i++) if (S() < .8) plant(lerp(ax, bx, i / n) + S(-2, 2), lerp(az, bz, i / n) + S(-2, 2), S() < .8 ? 0 : 1); }
  for (const [x, z, r] of [[-300, 20, 60], [290, -270, 75], [-560, -140, 80], [560, 120, 80], [-220, -480, 55], [600, -560, 90], [-600, 400, 80]]) for (let i = 0; i < r * 1.1; i++) { const a = S(0, 6.3), d = Math.sqrt(S()) * r; plant(x + Math.cos(a) * d, z + Math.sin(a) * d, 1); }
  for (const k in blocks) { const list = blocks[k], m = new T.InstancedMesh(k[0] === '1' ? pine : leaf, mCold, list.length); m.castShadow = m.receiveShadow = true; land.add(m); list.forEach((t, i) => { t.m = m; t.i = i; placeTree(t); }); m.computeBoundingSphere(); }
}
setMap('farm');
onReset(() => {
  for (const t of trees) if (t.down) { t.down = false; t.f = 0; placeTree(t); }
  for (const f of fuel) f.live = f.mesh.visible = true;
  for (const h of houses) { h.hp = h.full; h.down = h.ruin; h.mesh.visible = !h.down; h.rubble.visible = h.down; }
});
