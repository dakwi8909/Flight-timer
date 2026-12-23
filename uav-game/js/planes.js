'use strict';
// The aircraft: what each can do, how it looks from outside, and what the pilot sees inside.

// speed cruise, boost and brake as factors of it, turn and climb in radians per second, hull strength, gun damage per round, then how many of each weapon it carries.
// len is its length, eye the pilot's eye (x left, y up, z forward), engine what it sounds like: 'jet' or 'prop'. How each gun fires and how fast it reloads is in LOADOUT in weapons.js.
const PLANES = [
  { id: 'kestrel', name: 'Kestrel', type: 'Strike drone', text: 'Quick, steady and good at everything.', drone: true, speed: 72, boost: 1.55, brake: .6, turn: 1.15, climb: 1, hull: 100, gun: 12, mis: 6, rock: 3, bomb: 2, fl: 4, len: 13, span: 15, eye: [0, .86, 4.5], engine: 'jet' },
  { id: 'heron', name: 'Heron', type: 'Heavy drone', text: 'Slow and calm, with the most missiles.', drone: true, speed: 54, boost: 1.4, brake: .6, turn: 1.05, climb: .85, hull: 120, gun: 9, mis: 10, rock: 2, bomb: 3, fl: 5, len: 14, span: 27, eye: [0, 1.75, 4.7], engine: 'prop' },
  { id: 'shrike', name: 'Shrike', type: 'Attack jet', text: 'Armoured, with a cannon that opens tanks.', speed: 66, boost: 1.45, brake: .6, turn: 1, climb: .95, hull: 170, gun: 22, mis: 4, rock: 4, bomb: 2, fl: 4, len: 16, span: 19, eye: [0, 1.45, 4], engine: 'jet' },
  { id: 'swift', name: 'Swift', type: 'Fighter jet', text: 'The fastest and most agile. Do not get hit.', speed: 92, boost: 1.6, brake: .55, turn: 1.4, climb: 1.25, hull: 80, gun: 11, mis: 5, rock: 2, bomb: 1, fl: 5, len: 16, span: 11, eye: [0, 1.3, 4.4], engine: 'jet' },
];
let plane = PLANES[0];
const craft = new T.Group(); let outside = new T.Group(), pit = new T.Group(); // the whole aircraft; its outside; its cockpit
craft.rotation.order = 'YXZ'; scene.add(craft);
// Where things are fixed on the aircraft flown now, in its own coordinates (x left, y up, z forward): lists of [x, y, z].
// guns: muzzles. mis, bomb: what hangs there, in the order it is used up from the last to the first. pods: rocket pods.
const mount = { guns: [], mis: [], bomb: [], pods: [], fired(i) { } };

const { setPlane, stepPlane } = (() => {
  const A = 0xded8c4, B = 0xa9a591, C = 0xc4beaa, K = 0x2c2c27, L = 0x7d7969, M = 0xe23a20, O = 0x5e6246, G1 = 0x1d2b33, G2 = 0x3d5a68, G3 = 0x86a3ab, S1 = 0x4a4942;
  const cols = {}, rgb = h => cols[h] ??= new T.Color(h).toArray();

  /* ---------- the model kit ---------- */
  // Collects flat-shaded triangles. Each belongs to one moving part (a bone), so a whole aircraft is one draw call, plus one for what glows.
  // Models are described for the left side (+x); s = -1 mirrors what follows to the right.
  class Kit {
    constructor() { this.bones = [new T.Bone()]; this.b = 0; this.s = 1; this.parts = {}; this.lit = this.set = { P: [], N: [], C: [], B: [] }; this.glow = { P: [], N: [], C: [], B: [] }; }
    // col: a colour, or for glowing things [colour, alpha] or one such pair per corner. The face turns away from the point `inside`.
    tri(a, b, c, col, inside, inward) {
      let ux = b[0] - a[0], uy = b[1] - a[1], uz = b[2] - a[2], vx = c[0] - a[0], vy = c[1] - a[1], vz = c[2] - a[2], nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx; const l = Math.hypot(nx, ny, nz); if (l < 1e-6) return;
      let order = [0, 1, 2], flip = this.s < 0; nx /= l; ny /= l; nz /= l;
      if (inside && ((a[0] + b[0] + c[0]) / 3 - inside[0]) * nx + ((a[1] + b[1] + c[1]) / 3 - inside[1]) * ny + ((a[2] + b[2] + c[2]) / 3 - inside[2]) * nz < 0 !== !!inward) { flip = !flip; nx = -nx; ny = -ny; nz = -nz; }
      if (flip) order = [0, 2, 1]; const o = this.set, p = [a, b, c], each = col.length && col[0].length;
      for (const i of order) { o.P.push(p[i][0] * this.s, p[i][1], p[i][2]); o.N.push(nx * this.s, ny, nz); o.B.push(this.b, 0, 0, 0); if (o === this.glow) { const q = each ? col[i] : col; o.C.push(...rgb(q[0]), q[1]); } else o.C.push(...rgb(col).map((v, j) => v * (1 + Math.max(0, -ny) * [.7, 1, 1.9][j] + (this.fill ? Math.max(0, -nz) * this.fill : 0)))); }
    }
    quad(a, b, c, d, col, inside, inward) { this.tri(a, b, c, col, inside, inward); this.tri(a, c, d, col, inside, inward); }
    both(a, b, c, d, col) { this.quad(a, b, c, d, col); this.quad(a, d, c, b, col); } // a thin plate seen from both sides
    skin(p, q, col, inward) {
      const n = p.length, m = [0, 1, 2].map(i => (p.reduce((s, v) => s + v[i], 0) + q.reduce((s, v) => s + v[i], 0)) / 2 / n);
      for (let j = 0; j < n; j++) this.quad(p[j], q[j], q[(j + 1) % n], p[(j + 1) % n], typeof col === 'function' ? col(j) : col, m, inward);
    }
    cap(p, col, inside) { for (let j = 1; j < p.length - 1; j++) this.tri(p[0], p[j], p[j + 1], col, inside); }
    // A tapered body along z. rows: [z, half width, height up, height down, y, x] from front to back; marks: [z0, z1, colour] bands around it; ends: colours of the closed front and back.
    body(rows, shape, paint, marks = [], ends = []) {
      const at = z => { let i = 0; while (i < rows.length - 2 && z < rows[i + 1][0]) i++; const a = rows[i], b = rows[i + 1], t = clamp((a[0] - z) / (a[0] - b[0]), 0, 1); return [z, ...[1, 2, 3, 4, 5].map(k => lerp(a[k] || 0, b[k] || 0, t))]; };
      const ring = r => shape.map(([x, y]) => [r[5] + x * r[1], r[4] + y * (y > 0 ? r[2] : r[3]), r[0]]), top = rows[0][0], end = rows[rows.length - 1][0];
      const zs = [...new Set([...rows.map(r => r[0]), ...marks.flatMap(m => [m[0], m[1]]).filter(z => z < top && z > end)])].sort((a, b) => b - a), rings = zs.map(z => ring(at(z)));
      for (let i = 0; i < zs.length - 1; i++) { const z = (zs[i] + zs[i + 1]) / 2, m = marks.find(m => z < m[0] && z > m[1]); this.skin(rings[i], rings[i + 1], m ? (typeof m[2] === 'function' ? j => m[2](j) ?? paint(j, z) : m[2]) : j => paint(j, z)); }
      const mid = at((top + end) / 2), c = [mid[5], mid[4], mid[0]]; if (ends[0]) this.cap(rings[0], ends[0], c); if (ends[1]) this.cap(rings[rings.length - 1], ends[1], c); return rings;
    }
    // A wing, tail or fin. It starts at o [x, y] and goes along d [dx, dy]. st: stations [distance u, leading edge z, trailing edge z, thickness, lift].
    // moves: [u0, u1, name] control surfaces behind the hinge; bands: [u0, u1, colour].
    wing(o, d, st, { hinge = .74, moves = [], bands = [], top = A, low = B, move = C } = {}) {
      const l = Math.hypot(...d), dx = d[0] / l, dy = d[1] / l, F = .2, end = st[st.length - 1][0];
      const pt = (u, v, z) => [o[0] + dx * u - dy * v, o[1] + dy * u + dx * v, z];
      const at = u => { let i = 0; while (i < st.length - 2 && u > st[i + 1][0]) i++; const a = st[i], b = st[i + 1], t = clamp((u - a[0]) / (b[0] - a[0]), 0, 1); return [1, 2, 3, 4].map(k => lerp(a[k] || 0, b[k] || 0, t)); };
      const on = (u, f, side = 1, off = 0) => { const [z0, z1, t, y] = at(u), h = f < F ? f / F : f < hinge ? lerp(1, .6, (f - F) / (hinge - F)) : lerp(.6, .05, (f - hinge) / (1 - hinge)); return pt(u, y + side * (h * t * (side > 0 ? .55 : .4) + off), lerp(z0, z1, f)); };
      const us = [...new Set([...st.map(s => s[0]), ...moves.flatMap(m => [m[0], m[1]]), ...bands.flatMap(b => [b[0], b[1]])])].filter(u => u >= st[0][0] && u <= end).sort((a, b) => a - b);
      for (let i = 0; i < us.length - 1; i++) {
        const a = us[i], b = us[i + 1], m = (a + b) / 2, band = bands.find(q => m > q[0] && m < q[1]), mv = moves.find(q => m > q[0] && m < q[1]), up = band ? band[2] : top, lo = band && band[2] === M ? M : low, inn = pt(m, at(m)[3], lerp(at(m)[0], at(m)[1], .4));
        for (const [f, g] of [[0, F], [F, hinge]]) { this.quad(on(a, f), on(b, f), on(b, g), on(a, g), up, inn); this.quad(on(a, f, -1), on(b, f, -1), on(b, g, -1), on(a, g, -1), lo, inn); }
        this.quad(on(a, hinge), on(b, hinge), on(b, hinge, -1), on(a, hinge, -1), K, inn);
        const back = () => { const c = pt(m, at(m)[3], lerp(at(m)[0], at(m)[1], (hinge + 1) / 2)), g = mv ? hinge + .025 : hinge, e = mv ? .035 : 0, p = mv && a === mv[0] ? a + e : a, q = mv && b === mv[1] ? b - e : b; this.quad(on(p, g), on(q, g), on(q, 1), on(p, 1), band ? band[2] : mv ? move : top, c); this.quad(on(p, g, -1), on(q, g, -1), on(q, 1, -1), on(p, 1, -1), lo, c); for (const u of [p, q]) if (mv || u === end) this.quad(on(u, g), on(u, 1), on(u, 1, -1), on(u, g, -1), S1, c); };
        if (mv) { const h0 = on(mv[0], hinge, 1), h1 = on(mv[1], hinge, 1), ax = V(...h1).sub(V(...h0)).normalize(); if (this.parts[mv[2]]) { const was = this.b; this.b = this.parts[mv[2]].i; back(); this.b = was; } else this.part(mv[2], h0, back, ax.toArray()); } else back();
      }
      const e = [0, F, hinge, 1], c = pt(end - .1, at(end)[3], lerp(at(end)[0], at(end)[1], .5)), tipCol = bands.length ? bands[bands.length - 1][2] : low; for (let i = 0; i < 3; i++) this.quad(on(end, e[i]), on(end, e[i + 1]), on(end, e[i + 1], -1), on(end, e[i], -1), tipCol, c);
      // paint on the upper surface: from u0 to u1 along the span and f0 to f1 along the chord
      const patch = (u0, u1, f0, f1, col, side = 1) => { const a = [u0, ...st.map(s => s[0]).filter(u => u > u0 && u < u1), u1], b = [f0, ...[F, hinge].filter(f => f > f0 && f < f1), f1]; for (let i = 0; i < a.length - 1; i++) for (let j = 0; j < b.length - 1; j++) this.quad(on(a[i], b[j], side, .025), on(a[i + 1], b[j], side, .025), on(a[i + 1], b[j + 1], side, .025), on(a[i], b[j + 1], side, .025), col, pt((a[i] + a[i + 1]) / 2, at(u0)[3] - side * 9, on((a[i] + a[i + 1]) / 2, .5)[2])); };
      return { on, patch, at, seam: (u, f0 = .06, f1 = .7) => patch(u - .035, u + .035, f0, f1, L), rib: (f, u0, u1) => patch(u0, u1, f - .012, f + .012, L), map: (u, z, side) => on(u, (at(u)[0] - z) / (at(u)[0] - at(u)[1]), side, .03) };
    }
    block(x, y, z, w, h, d, col, t = 1) { // a box, its top narrowed to t
      const p = s => [[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([i, j]) => [x + i * w / 2 * (s > 0 ? t : 1), y + s * h / 2, z + j * d / 2 * (s > 0 ? t : 1)]), a = p(1), b = p(-1), c = [x, y, z]; this.skin(a, b, col); this.cap(a, col, c); this.cap(b, col, c);
    }
    // Things added inside fn turn around the point `at` and the axis.
    part(name, at, fn, axis = [1, 0, 0]) {
      const b = new T.Bone(), was = this.b; b.position.set(at[0] * this.s, at[1], at[2]); b.axis = this.s > 0 ? V(...axis) : V(axis[0], -axis[1], -axis[2]); b.home = b.position.clone(); this.b = b.i = this.bones.length; this.bones.push(b); this.parts[name] = b; fn(); this.b = was; return b;
    }
    shine(fn) { this.set = this.glow; fn(); this.set = this.lit; }
    // Numbers of simple strokes; map(a, b) places a point of the text, a to the right and b up, each digit 1 wide and 1.7 high.
    digits(text, map, col, inside) {
      const seg = { a: [0, 1.44, 1, 1.7], b: [.72, .85, 1, 1.7], c: [.72, 0, 1, .85], d: [0, 0, 1, .26], e: [0, 0, .28, .85], f: [0, .85, .28, 1.7], g: [0, .72, 1, .98] }, on = ['abcdef', 'bc', 'abged', 'abgcd', 'fgbc', 'afgcd', 'afgedc', 'abc', 'abcdefg', 'abcdfg'], s = this.s; this.s = 1;
      [...text].forEach((c, i) => { for (const k of on[c]) { const [x0, y0, x1, y1] = seg[k], x = i * 1.35; this.quad(map(x + x0, y0), map(x + x1, y0), map(x + x1, y1), map(x + x0, y1), col, inside); } }); this.s = s;
    }
    lamp(name, p, r, col) { this.shine(() => this.part(name, p, () => { for (const [q, a] of [[r, 1], [r * 2.6, .28]]) for (const i of [-1, 1]) for (const j of [-1, 1]) for (const k of [-1, 1]) this.tri([p[0] + i * q, p[1], p[2]], [p[0], p[1] + j * q, p[2]], [p[0], p[1], p[2] + k * q], [a === 1 ? 0xffffff : col, a], p); })); }
    // Fire behind a nozzle. It is drawn one unit long and stretched in stepPlane.
    flame(name, x, y, z, w, h, len) {
      const ring = (r, q) => ROUND.map(([a, b]) => [x + a * w * r, y + b * h * r, z - q * len]), cone = (r0, r1, q1, c0, c1, c2) => { const a = ring(r0, 0), b = ring(r1, q1), tip = ring(0, 1 * c2); for (let j = 0; j < 8; j++) { const i = (j + 1) % 8, m = [x, y, z - q1 * len / 2]; this.tri(a[j], b[j], b[i], [c0, c1, c1], m); this.tri(a[j], b[i], a[i], [c0, c1, c0], m); this.tri(b[j], tip[j], b[i], [c1, [c1[0], 0], c1], m); } };
      this.shine(() => { this.quad(...[[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([i, j]) => [x + i * w * .62, y + j * h * .62, z + .5]), [0xffa24a, 1], [x, y, z + 2]); this.part(name, [x, y, z], () => { cone(.92, .7, .4, [0xff7a22, .8], [0xff5a1a, .42], 1); cone(.62, .4, .25, [0xfff6d8, 1], [0xffc25a, .8], .62); }); });
    }
    nozzle(x, y, z, w, h, len, petals = true) { // an exhaust: its outer petals, its lip and the dark inside. z is where it starts
      const r = (q, zz) => ROUND.map(([a, b]) => [x + a * w * q, y + b * h * q, zz]), a = r(1.02, z), b = r(.86, z - len), c = r(.74, z - len), d = r(.68, z - len + .55);
      this.skin(a, b, petals ? j => j % 2 ? S1 : 0x3a3a34 : S1); this.quad; for (let j = 0; j < 8; j++) { const i = (j + 1) % 8; this.quad(b[j], c[j], c[i], b[i], 0x6a675c, [x, y, z]); } this.skin(c, d, 0x5a2c1c, true); this.cap(d, K, [x, y, z + 3]);
    }
    /* what hangs under the wings */
    missile(x, y, z, k = 1, pylon = .3) {
      if (pylon) this.block(x, y + .16 * k + pylon / 2, z - .1, .12, pylon + .1, 1.1 * k, B);
      const b = this.part('mis' + (this.mis ??= []).length, [x, y, z], () => { const r = .15 * k; this.body([[z + 1.3 * k, 0, 0, 0, y, x], [z + .85 * k, r, r, r, y, x], [z - 1.25 * k, r, r, r, y, x]], HEX, () => 0xd9d4c2, [[z + .55 * k, z + .38 * k, M], [z + 1.3 * k, z + .85 * k, K]], [0, K]); for (const [q, w, h] of [[-.95, .42, .5], [.1, .3, .3]]) { this.both([x - w * k, y, z + (q - h / 2) * k], [x + w * k, y, z + (q - h / 2) * k], [x + .1, y, z + (q + h / 2) * k], [x - .1, y, z + (q + h / 2) * k], S1); this.both([x, y - w * k, z + (q - h / 2) * k], [x, y + w * k, z + (q - h / 2) * k], [x, y + .1, z + (q + h / 2) * k], [x, y - .1, z + (q + h / 2) * k], S1); } }); this.mis.push(b);
    }
    bomb(x, y, z, k = 1) {
      const b = this.part('bomb' + (this.bombs ??= []).length, [x, y, z], () => { const r = .36 * k; this.body([[z + 1.4 * k, 0, 0, 0, y, x], [z + .8 * k, r, r, r, y, x], [z - .3 * k, r, r, r, y, x], [z - 1.2 * k, .12 * k, .12 * k, .12 * k, y, x]], HEX, () => O, [[z + .7 * k, z + .52 * k, M]], [0, K]); this.both([x - r, y, z - 1.35 * k], [x + r, y, z - 1.35 * k], [x + .1, y, z - .75 * k], [x - .1, y, z - .75 * k], K); this.both([x, y - r, z - 1.35 * k], [x, y + r, z - 1.35 * k], [x, y + .1, z - .75 * k], [x, y - .1, z - .75 * k], K); }); this.bombs.push(b);
    }
    pod(x, y, z, k = 1, pylon = .3) {
      if (pylon) this.block(x, y + .36 * k + pylon / 2 - .04, z - .1, .14, pylon + .1, 1.3 * k, B);
      const r = .4 * k; this.body([[z + 1.1 * k, r, r, r, y, x], [z - .7 * k, r, r, r, y, x], [z - 1.15 * k, r * .7, r * .7, r * .7, y, x]], HEX, () => 0x8d8a72, [[z + .9 * k, z + .75 * k, M]], [K, K]); (this.pods ??= []).push([x * this.s, y, z + 1.1 * k]);
      this.part('tips' + this.pods.length, [x, y, z + 1.1 * k], () => { for (const [i, j] of [[0, 0], [.52, .34], [-.52, .34], [.52, -.34], [-.52, -.34]]) { const q = [x + i * r, y + j * r, z + 1.32 * k], e = .1 * k, w = z + 1.1 * k, o = [q[0], q[1], w - .1]; const c = [[q[0] - e, q[1] - e, w], [q[0] + e, q[1] - e, w], [q[0], q[1] + e, w]]; for (let n = 0; n < 3; n++) this.tri(q, c[n], c[(n + 1) % 3], M, o); } });
    }
    build() {
      const g = new T.Group(); g.add(...this.bones); g.updateMatrixWorld(true); const sk = new T.Skeleton(this.bones);
      for (const [o, mat] of [[this.lit, mPlane], [this.glow, this.fill ? mDials : mGlow]]) {
        if (!o.P.length) continue; const n = o.P.length / 3, e = new T.BufferGeometry(), w = new Uint8Array(n * 4); for (let i = 0; i < n; i++) w[i * 4] = 255;
        e.setAttribute('position', new T.Float32BufferAttribute(o.P, 3)); e.setAttribute('normal', new T.Float32BufferAttribute(o.N, 3)); e.setAttribute('color', new T.Float32BufferAttribute(o.C, o === this.glow ? 4 : 3)); e.setAttribute('skinIndex', new T.Uint8BufferAttribute(o.B, 4)); e.setAttribute('skinWeight', new T.BufferAttribute(w, 4, true));
        const m = new T.SkinnedMesh(e, mat); m.bind(sk, new T.Matrix4()); m.frustumCulled = false; m.castShadow = o === this.lit; if (o === this.glow) m.renderOrder = 2; g.add(m);
      }
      g.kit = this; return g;
    }
  }
  const mPlane = lam(), glow = hot => ir(new T.MeshBasicMaterial({ vertexColors: true, transparent: true, depthWrite: false }), hot), mGlow = glow(1), mDials = glow(0);
  // cross-sections, points round the unit circle starting at the left side
  const round = (n, turn = 0) => Array.from({ length: n }, (_, i) => { const a = (i + turn) / n * 2 * Math.PI; return [Math.cos(a), Math.sin(a)]; });
  const HEX = round(6), ROUND = round(8, .5), TEN = round(10, .5), CHINE = [[1, 0], [.76, .62], [.34, 1], [-.34, 1], [-.76, .62], [-1, 0], [-.6, -1], [.6, -1]];
  const SLAB = [[1, -.35], [1, .4], [.74, .88], [.3, 1], [-.3, 1], [-.74, .88], [-1, .4], [-1, -.35], [-.62, -1], [.62, -1]], DOME = [[1, 0], [.86, .6], [.42, .96], [-.42, .96], [-.86, .6], [-1, 0]];
  const upper = (top, side, low, n) => j => { const y = n[j][1] + n[(j + 1) % n.length][1]; return y > .9 ? top : y > -.3 ? side : low; };
  const glass = j => [G1, G2, G3, G2, G1, G1][j];
  const each = (k, fn) => { for (const s of [1, -1]) { k.s = s; fn(s > 0 ? 'L' : 'R'); } k.s = 1; };

  /* ---------- the four aircraft ---------- */
  const KESTREL = [[6.7, 0, 0, 0, -.08], [5.7, .52, .3, .2, -.06], [4.3, .95, .55, .38], [2.2, 1.25, .72, .52], [0, 1.45, .8, .58], [-2.6, 1.42, .74, .56], [-4.6, 1.2, .6, .46], [-5.6, 1.02, .5, .4]];
  const HERON = [[7.1, 0, 0, 0, .1], [6.9, .42, .4, .4, .1], [6.2, .85, .85, .72, .1], [5, 1.05, 1.08, .85, .05], [3.4, .98, .95, .85], [.6, .88, .78, .78], [-1.8, .78, .72, .72], [-3, .5, .5, .5]];
  const MODELS = {
    kestrel(k) {
      const P = upper(A, A, B, CHINE); k.body(KESTREL, CHINE, P, [[5.55, 5.5, L], [3.5, 3.45, L], [-2.9, -2.95, L], [-4.35, -4.75, j => j < 5 ? M : null]]);
      k.body([[5.3, .12, .1, .1, .42], [4.7, .34, .24, .1, .42], [3.7, .4, .22, .1, .5], [3.1, .2, .06, .1, .62]], DOME, glass); // the camera window
      // the intake on its back, running down to the nozzle
      const hump = [[2.35, .66, .62, .1, .62], [1.2, .74, .72, .1, .66], [-1.6, .72, .6, .1, .66], [-4, .6, .34, .1, .55], [-5.5, .5, .1, .1, .42]]; k.body(hump, DOME, j => j === 2 ? 0xe8e2cf : A, [[1.75, 1.7, L], [1.2, .55, j => j < 5 ? M : null], [-.4, -.45, L], [-2.4, -2.45, L]], [K]);
      k.skin(DOME.map(([x, y]) => [x * .66, .62 + y * (y > 0 ? .62 : .1), 2.35]), DOME.map(([x, y]) => [x * .78, .6 + y * (y > 0 ? .76 : .1), 2.05]), B);
      each(k, d => {
        const w = k.wing([1, .02], [1, .035], [[0, 3.9, -2.9, .3], [.7, 2, -2.8, .42], [1.7, 1, -2.7, .36], [6.5, -2.4, -4.1, .13]], { moves: [[1, 3, 'flap' + d], [3.2, 5.7, 'ail' + d]], bands: [[5.75, 5.85, K], [5.85, 6.5, M]] });
        w.seam(1.7, .1); w.seam(3.1); w.seam(4.6); w.rib(.24, 1.8, 5.7); w.patch(.55, .95, .34, .72, L); w.patch(4.85, 5.1, .06, .97, M); if (d === 'L') k.digits('07', (a, b) => w.map(3.95 - a * .36, -1.75 + b * .42 - .32 * (3.95 - a * .36 - 3.5)), K, [4, -9, -1]); // on the left wing
        const t = k.wing([.62, .4], [.74, .78], [[0, -3.3, -5.7, .2], [3, -5, -6.6, .1]], { hinge: .66, moves: [[.4, 2.45, 'tail' + d]], bands: [[2.5, 2.58, K], [2.58, 3, M]] }); t.seam(1.3, .1, .6);
        k.missile(3.5, -.45, -.2); k.missile(4.7, -.42, -1); k.missile(5.8, -.38, -1.75, .92); k.pod(2.4, -.68, .1); k.lamp('lamp' + d, [7.5, .28, -2.9], .09, d === 'L' ? 0xff3018 : 0x38ff70);
        k.part('brake' + d, [.62, .62, -2.7], () => k.quad([.6, .66, -2.7], [1.15, .45, -2.7], [1.02, .4, -3.9], [.55, .55, -3.9], C, [.7, -5, -3]), [-1, 0, 0]);
      });
      k.bomb(0, -.98, 1.2, .95); k.bomb(0, -.92, -1.9, .95); k.block(0, -.6, 1.2, .3, .3, 1.4, B); k.block(0, -.6, -1.9, .3, .3, 1.4, B);
      k.body([[5, .3, .3, .5, -.35], [4.4, .42, .3, .58, -.35], [3.8, .28, .2, .4, -.35]], ROUND, j => j > 3 ? G1 : S1, [], [G2, S1]); k.block(0, 1.55, .1, .06, .5, .5, S1, .5);
      k.nozzle(0, .06, -5.5, 1.02, .5, .85); k.flame('flame', 0, .06, -6.3, .82, .4, 3.2); k.lamp('lampT', [0, 1.42, -1.2], .08, 0xffe9c0); k.guns = [[.62, -.2, 5.3], [-.62, -.2, 5.3]];
      for (const s of [1, -1]) { k.s = s; k.body([[5.5, .07, .07, .07, -.2, .62], [4, .1, .1, .1, -.18, .84]], HEX, () => K, [], [K]); } k.s = 1;
    },
    heron(k) {
      k.body(HERON, TEN, upper(A, A, B, TEN), [[6.05, 5.98, L], [4.2, 4.13, L], [2.2, 2.13, L], [-1.1, -1.5, M]]);
      k.body([[5.8, .05, .05, .1, 1], [5.2, .42, .24, .1, 1.02], [4, .5, .3, .1, .95], [2, .3, .05, .1, .85]], DOME, j => j === 2 ? 0xe8e2cf : A); // satellite dish cover
      k.body([[5.9, .34, .2, .52, -.95], [5.4, .5, .3, .62, -.95], [4.8, .34, .2, .5, -.95]], ROUND, j => j > 3 ? G1 : S1, [], [G2, S1]); k.block(0, -.7, 5.3, .4, .5, .8, B);
      k.body([[1.6, .3, .32, .1, .62], [1.3, .36, .4, .1, .62], [-1.6, .2, .1, .1, .6]], DOME, () => A, [], [K]); // cooling intake
      each(k, d => {
        const w = k.wing([.7, .5], [1, .03], [[0, 1, -1.5, .4], [2.2, .95, -1.42, .36], [8, .72, -1.05, .24], [12.8, .4, -.62, .12]], { moves: [[2.6, 6.3, 'flap' + d], [6.6, 11.4, 'ail' + d]], bands: [[11.7, 11.8, K], [11.8, 12.8, M]] });
        w.seam(2.5); w.seam(5); w.seam(7.6); w.seam(10); w.rib(.25, .2, 11.6); w.patch(9, 9.35, .05, .97, M); w.patch(.3, .7, .2, .72, L); if (d === 'L') k.digits('12', (a, b) => w.map(5.75 - a * .42, -.62 + b * .42), K, [6, -9, 0]);
        k.body([[2.4, 0, 0, 0, .35, 3], [2, .22, .22, .22, .35, 3], [.8, .32, .34, .34, .35, 3], [-3, .24, .24, .24, .35, 3], [-7.1, .16, .16, .16, .35, 3]], HEX, upper(A, A, B, HEX), [[2.4, 2, K], [-3, -3.05, L], [-5.4, -5.7, M]], [0, K]); // boom
        const t = k.wing([3, .4], [-3, 2.75], [[0, -5.5, -7.1, .2], [3.95, -5.8, -7.1, .15]], { hinge: .62, moves: [[.6, 3.6, 'tail' + d]], bands: [[3.7, 3.95, M]] }); t.seam(2, .1, .6);
        for (let i = 0; i < 5; i++) k.missile(4.7 + i * 1.3, .08 + i * .04, .3, .95, .26); k.pod(1.85, -.3, .1, .85, .35); k.lamp('lamp' + d, [13.5, .88, -.05], .1, d === 'L' ? 0xff3018 : 0x38ff70);
      });
      for (const x of [0, 1.05, -1.05]) k.bomb(x, x ? -.72 : -1.18, x ? 1.9 : 1.2, .85);
      k.block(0, 3.2, -6.4, .3, .2, 1.5, M); k.lamp('lampT', [0, 3.42, -6.7], .09, 0xffe9c0); k.body([[-3, .5, .5, .5], [-3.3, .52, .52, .52]], TEN, () => K, []);
      k.part('prop', [0, 0, -3.45], () => { k.body([[-3.3, .4, .4, .4], [-3.9, .22, .22, .22], [-4.1, 0, 0, 0]], HEX, () => M); for (let i = 0; i < 3; i++) { const a = i / 3 * Math.PI * 2, c = Math.cos(a), s = Math.sin(a), q = (r, w, z) => [c * r - s * w, s * r + c * w, z]; k.both(q(.3, -.14, -3.45), q(1.3, -.2, -3.42), q(1.3, .16, -3.6), q(.3, .14, -3.6), S1); k.both(q(1.3, -.2, -3.42), q(2.05, -.1, -3.48), q(2.05, .1, -3.54), q(1.3, .16, -3.6), i ? S1 : K); k.both(q(1.75, -.15, -3.44), q(2.06, -.1, -3.47), q(2.06, .1, -3.53), q(1.75, .13, -3.56), M); } }, [0, 0, 1]);
      k.shine(() => { const p = round(16); for (let j = 0; j < 16; j++) { const a = p[j], b = p[(j + 1) % 16], q = (v, r) => [v[0] * r, v[1] * r, -3.5]; for (const i of [2, 0]) k.quad(q(a, .4), q(b, .4), q(b, 2.05), q(a, 2.05), [[0xf0ead6, .05], [0xf0ead6, .05], [0xf0ead6, .24], [0xf0ead6, .24]].slice(0, 3), [0, 0, i ? 9 : -9]); } });
      k.guns = [[3, .1, 2.2], [-3, .1, 2.2]]; for (const s of [1, -1]) { k.s = s; k.body([[2.5, .07, .07, .07, .05, 3], [.8, .09, .09, .09, .05, 3]], HEX, () => K, [], [K]); } k.s = 1;
    },
    shrike(k) {
      const A2 = 0xd2c8ac, hull = [[7.4, .35, .3, .42, -.1], [6.9, .74, .58, .74, -.08], [5.6, 1.02, .88, .98], [3.6, 1.15, 1, 1.05], [0, 1.18, 1.02, 1.05], [-2.6, 1.05, .95, .9], [-5.4, .72, .72, .5, .12], [-7.5, .34, .4, .22, .25]];
      const P = upper(A2, A2, B, SLAB); k.body(hull, SLAB, P, [[6.85, 6.55, j => j > 6 || j < 1 ? M : null], [1.9, 1.83, L], [-3.1, -3.17, L], [-4.5, -4.95, M]], [S1, K]);
      for (const s of [1, -1]) { k.s = s; for (let i = 0; i < 4; i++) k.tri([.82 + i * .055, -.22 - i * .02, 6.6 - i * .34], [.9 + i * .05, -.24 - i * .02, 6.3 - i * .34], [.92 + i * .05, -.52, 6.44 - i * .34], 0xf3ecd8, [0, 0, 5]); k.quad([1.05, .12, 5.95], [1.05, .3, 5.95], [1.09, .3, 5.65], [1.09, .12, 5.65], K, [0, 0, 5.8]); } k.s = 1; // teeth and eyes
      k.quad([-.3, .95, 5.35], [.3, .95, 5.35], [.2, .62, 6.85], [-.2, .62, 6.85], S1, [0, 0, 6]); // dark paint against glare
      // canopy with its frame
      k.body([[5.5, .3, .1, .1, .85], [4.7, .72, .78, .1, .9], [3.5, .8, 1.05, .1, .95], [2.4, .68, .85, .1, .95], [1.4, .4, .2, .1, .95]], DOME, glass, [[4.76, 4.64, A2], [3.1, 2.98, A2], [2.45, 1.4, A2]]);
      k.part('barrel', [0, -.62, 7], () => { k.body([[8.5, .27, .27, .27, -.62], [6.6, .27, .27, .27, -.62]], HEX, j => j % 2 ? K : S1, [[8.35, 8.15, 0x6a675c]], [K]); }, [0, 0, 1]); k.body([[7.5, .36, .36, .36, -.62], [6.4, .42, .42, .42, -.62]], ROUND, () => S1, [], [K]);
      each(k, d => {
        const w = k.wing([1, -.5], [1, .05], [[0, 2.1, -1.7, .62], [3, 2, -1.7, .58], [7.4, 1.2, -1.4, .36], [8.5, .6, -1.3, .16]], { moves: [[.4, 3.4, 'flap' + d], [3.7, 7.3, 'ail' + d]], bands: [[7.45, 7.55, K], [7.55, 8.5, M]], top: A2 });
        w.seam(1.6); w.seam(3.1); w.seam(5); w.rib(.24, .2, 7.3); w.patch(.25, .7, .22, .7, L); w.patch(6.4, 6.7, .05, .97, M); if (d === 'L') k.digits('23', (a, b) => w.map(4.75 - a * .5, -.75 + b * .52), K, [4, -9, 0]);
        k.body([[2.9, .1, .1, .1, -.72, 3.6], [2.3, .4, .36, .4, -.75, 3.6], [-.6, .42, .4, .42, -.75, 3.6], [-2.2, .08, .08, .08, -.65, 3.6]], ROUND, upper(A2, A2, B, ROUND), [[2.9, 2.3, K]]); // wheel housings
        // engines high on the back
        k.block(1.35, 1.05, -2.6, 1, .5, 2.4, B, .8); k.body([[-.5, .86, .86, .86, 1.5, 2.15], [-1.2, .98, .98, .98, 1.5, 2.15], [-3, .96, .96, .96, 1.5, 2.15], [-4.4, .74, .74, .74, 1.55, 2.15]], TEN, upper(A2, A2, B, TEN), [[-2.1, -2.5, M]]);
        const f = TEN.map(([x, y]) => [2.15 + x * .86, 1.5 + y * .86, -.5]), g = TEN.map(([x, y]) => [2.15 + x * .7, 1.5 + y * .7, -.95]); k.skin(f, g, 0x5b584d, true); k.cap(g, K, [2.15, 1.5, -5]); k.body([[-.55, 0, 0, 0, 1.5, 2.15], [-.95, .26, .26, .26, 1.5, 2.15]], HEX, () => 0x9a9684);
        k.nozzle(2.15, 1.55, -4.35, .74, .74, .6); k.flame('flame' + d, 2.15, 1.55, -4.9, .56, .56, 2.4);
        const t = k.wing([.3, .25], [1, .02], [[0, -5.5, -7.7, .24], [3.3, -5.7, -7.6, .16]], { hinge: .62, moves: [[.4, 3.1, 'tail' + d]], top: A2 }); t.seam(1.8, .1, .6);
        const v = k.wing([3.65, -.35], [.06, 1], [[0, -5.9, -7.7, .2], [.6, -5.4, -7.9, .24], [2.6, -5.8, -7.9, .18], [3, -6.4, -7.9, .1]], { hinge: .62, moves: [[.7, 2.2, 'rud' + d]], bands: [[2.25, 2.35, K], [2.35, 3, M]], top: A2, low: A2 }); v.seam(1.4, .1, .6);
        k.pod(2.5, -1.12, .5, 1); k.pod(4.9, -.98, .3, .95); k.missile(6, -.72, .1); k.missile(7, -.66, -.05); k.lamp('lamp' + d, [9.5, -.08, -.2], .1, d === 'L' ? 0xff3018 : 0x38ff70);
        k.part('brake' + d, [5.6, .05, -.95], () => k.quad([4.75, .14, -.95], [8, .16, -.75], [8, .05, -1.35], [4.75, .02, -1.6], C, [6, -9, -1]), [-1, 0, 0]);
      });
      k.bomb(.55, -1.45, .4); k.bomb(-.55, -1.45, .4); k.block(0, -1.12, .4, 1.4, .24, 1.6, B); k.block(0, 1.3, .3, .06, .55, .5, S1, .5); k.lamp('lampT', [0, .72, -7.6], .09, 0xffe9c0); k.guns = [[0, -.62, 8.7]];
    },
    swift(k) {
      const hull = [[8.2, 0, 0, 0, -.12], [7, .34, .3, .28, -.1], [5.4, .66, .6, .52, -.04], [3.4, .86, .8, .66], [1, 1.02, .9, .74], [-2.4, 1.05, .92, .78], [-5, .98, .88, .82], [-6.2, .86, .84, .84]];
      const P = upper(0xe8e3d2, 0xe8e3d2, B, TEN); k.body(hull, TEN, P, [[8.2, 7, S1], [5.95, 5.9, L], [.7, .63, L], [-1.5, -1.57, L], [-3.9, -3.97, L], [-5.1, -5.5, M]]); k.body([[9.1, .03, .03, .03, -.12], [8.05, .05, .05, .05, -.12]], HEX, () => K);
      k.body([[5.9, .2, .1, .1, .5], [5, .55, .62, .1, .6], [3.8, .6, .86, .1, .68], [2.6, .5, .66, .1, .76], [1.2, .2, .1, .1, .84]], DOME, glass, [[5.06, 4.95, A], [2.7, 2.6, A], [2, 1.2, A]]);
      k.body([[2.2, .4, .26, .1, .72], [-1, .42, .34, .1, .78], [-4.8, .3, .16, .1, .74]], DOME, j => j === 2 ? M : A); // spine with a red line
      each(k, d => {
        // side intakes
        const q = z => [z, .42, .5, .5]; k.body([[2.5, .4, .5, .5, -.05, 1.12], [1.4, .46, .56, .56, -.05, 1.12], [-1.4, .4, .5, .5, -.05, 1], [-3.6, .1, .2, .2, 0, .95]], SLAB, upper(A, A, B, SLAB), [[1.9, 1.84, L], [1.3, .95, j => j > 7 || j < 2 ? M : null]]); const f = SLAB.map(([x, y]) => [1.12 + x * .4, -.05 + y * .5, 2.5]), g = SLAB.map(([x, y]) => [1.12 + x * .33, -.05 + y * .42, 2]); k.skin(f, g, 0x5b584d, true); k.cap(g, K, [1.12, 0, -4]);
        const w = k.wing([.8, -.05], [1, -.02], [[0, 1.7, -5.7, .3], [.6, .8, -5.6, .34], [4.3, -3.75, -5.4, .14], [4.7, -4.4, -5.4, .08]], { hinge: .8, moves: [[.5, 2.3, 'flap' + d], [2.45, 4.25, 'ail' + d]], bands: [[3.75, 3.84, K], [3.84, 4.7, M]], top: 0xe2dcc9 });
        w.seam(.9, .08, .78); w.seam(2.35, .08, .78); w.rib(.42, .5, 3.6); w.patch(2.95, 3.2, .04, .98, M); if (d === 'L') k.digits('41', (a, b) => w.map(2.15 - a * .4, -3.9 + b * .5), K, [2, -9, -3]);
        k.part('can' + d, [.8, .32, 3], () => { k.wing([.78, .3], [1, .06], [[0, 3.7, 2.3, .14], [2.1, 2.2, 1.6, .06]], { bands: [[1.65, 2.1, M]] }); }, [1, .06, 0]);
        k.missile(5.55, -.12, -4.1, 1, 0); k.missile(3.7, -.52, -2.9, 1, .26); k.pod(2.4, -.72, -1.8, .88, .3); k.lamp('lamp' + d, [5.45, .12, -5.45], .08, d === 'L' ? 0xff3018 : 0x38ff70);
        k.part('brake' + d, [.6, .8, -3.2], () => k.quad([.36, .92, -3.2], [.98, .52, -3.2], [.94, .5, -4.4], [.34, .88, -4.4], C, [.5, -5, -3]), [-1, 0, 0]);
        k.body([[3.6, .06, .06, .06, .3, .92], [2.4, .08, .08, .08, .3, 1]], HEX, () => K, [], [K]);
      });
      const v = k.wing([0, .75], [0, 1], [[0, -1.9, -6.3, .22], [.7, -3, -6.4, .2], [3, -5.3, -7, .12], [3.5, -5.9, -7.05, .08]], { hinge: .72, moves: [[.75, 2.6, 'rud']], bands: [[2.62, 2.7, K], [2.7, 3.5, M]], top: A, low: A }); for (const s of [1, -1]) k.digits('41', (a, b) => { const p = v.on(1.35 + b * .32, .5, s > 0 ? -1 : 1, .03); return [p[0], p[1], -4.75 + (s > 0 ? -a : a - 2.35) * .34 - b * .14]; }, K, [s > 0 ? -9 : 9, 2, -5]);
      k.bomb(0, -1.2, .2, .85); k.missile(0, -1.12, -3.3, 1, .2); k.nozzle(0, 0, -6.15, .86, .84, 1.05); k.flame('flame', 0, 0, -7.1, .7, .7, 5); k.lamp('lampT', [0, 4.2, -7.1], .08, 0xffe9c0); k.guns = [[.92, .3, 3.7], [-.92, .3, 3.7]];
    },
  };

  /* ---------- inside: built around the pilot's eye, twice as large so nothing comes too close to it ---------- */
  function noseOf(p) { // a drone shows its nose camera: the nose tip below
    const k = new Kit(), [, y, z] = p.eye, rows = (p.id === 'heron' ? HERON : KESTREL).filter(r => r[0] > z - 1.5), shape = p.id === 'heron' ? TEN : CHINE;
    k.body(rows.map(r => [r[0] - z, r[1], r[2], r[3], (r[4] || 0) - y]), shape, upper(A, A, B, shape), p.id === 'heron' ? [[1.5, 1.43, L]] : [[1.05, 1, L], [.95, .8, M]]);
    if (p.id === 'kestrel') { k.body([[3.1, .025, .025, .025, -.95], [2.1, .035, .035, .035, -.94]], HEX, () => K, [[2.75, 2.6, M]]); } else k.body([[3.4, .03, .03, .03, -1.62], [2.3, .045, .045, .045, -1.62]], HEX, () => K, [[3.1, 2.95, M]]);
    return k.build();
  }
  function cockpitOf(p) {
    const k = new Kit(); k.fill = 1.1; const Q = 2, sw = p.id === 'swift', D1 = sw ? 0x484c4a : 0x57523f, D2 = sw ? 0x6a6f6b : 0x7d755c, D3 = 0x2b2c28, F = sw ? 0x4a4e4a : 0x7a725c, z = v => v.map(n => n * Q), box = (x, y, d, w, h, e, col, t) => k.block(x * Q, y * Q, d * Q, w * Q, h * Q, e * Q, col, t);
    const bar = (a, b, w, col) => { const u = V(...a), v = V(...b), n = v.clone().sub(u), r = n.clone().cross(u.clone().add(v)).setLength(w / 2), f = u.clone().add(v).setLength(w / 2), q = (o, i, j) => o.clone().addScaledVector(r, i).addScaledVector(f, j).multiplyScalar(Q).toArray(), ring = o => [[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([i, j]) => q(o, i, j)); k.skin(ring(u), ring(v), col); }; // a slim beam
    // the hood over the instruments, then the panel under it
    const edge = [[-.78, -.52], [-.6, -.375], [-.3, -.3], [.3, -.3], [.6, -.375], [.78, -.52]], far = edge.map(([x, y]) => z([x * .92, y + (sw ? .01 : -.005), 1.26])), nearE = edge.map(([x, y]) => z([x, y - .012, .98])), lip = edge.map(([x, y]) => z([x * .99, y - .04, .975]));
    for (let i = 0; i < 5; i++) { k.quad(far[i], far[i + 1], nearE[i + 1], nearE[i], i === 2 ? D1 : D3, [0, -9, 2]); k.quad(nearE[i], nearE[i + 1], lip[i + 1], lip[i], D2, [0, -1, 9]); }
    k.quad(z([-.8, -.33, 1.05]), z([.8, -.33, 1.05]), z([.8, -.95, .92]), z([-.8, -.95, .92]), D1, [0, -1, 9]);
    const at = y => 1.05 - (-.33 - y) * .21 - .012, face = [0, -1, 9];
    const screen = (x, y, w, h, col) => { box(x, y, at(y) + .01, w + .035, h + .035, .03, D3); k.shine(() => k.quad(...[[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([i, j]) => z([x + i * w / 2, y + j * h / 2, at(y) - .012])), [col, 1], face)); };
    const flat = (x, y, x1, y1, col, lift = .02) => k.quad(...[[x, y], [x1, y], [x1, y1], [x, y1]].map(([i, j]) => z([i, j, at((y + y1) / 2) - lift])), col, face);
    const dial = (name, x, y, r) => { const c = round(12), p3 = (q, l) => c.map(([i, j]) => z([x + i * r * q, y + j * r * q, at(y) - l])); k.cap(p3(1.14, .008), D2, face); k.cap(p3(1, .011), 0x15161a, face); k.shine(() => { for (let i = 0; i < 7; i++) { const a = -.7 + i / 6 * (Math.PI + 1.4), u = Math.cos(a), v = Math.sin(a), g = (q, w) => z([x + (u * q - v * w) * r, y + (v * q + u * w) * r, at(y) - .014]); k.quad(g(.72, -.05), g(.94, -.05), g(.94, .05), g(.72, .05), [i > 4 ? 0xff5a32 : 0xe9dfc4, 1], face); } k.part(name, z([x, y, at(y) - .018]), () => { const g = (q, w) => z([x + q * r, y + w * r, at(y) - .018]); k.quad(g(-.2, -.07), g(.82, -.025), g(.82, .025), g(-.2, .07), [0xfff3d0, 1], face); }, [0, 0, 1]); }); };
    dial('nSpeed', .175, -.405, .042); dial('nAlt', -.175, -.405, .042); dial('nHeat', .175, -.505, .042); dial('nHull', -.175, -.505, .042);
    screen(.37, -.455, .2, .15, 0x10241f); screen(-.37, -.455, .2, .15, 0x10241f);
    // attitude ball in the middle
    k.cap(round(14).map(([i, j]) => z([i * .098, -.445 + j * .098, at(-.445) - .006])), D3, face);
    k.shine(() => { k.part('ball', z([0, -.445, at(-.445) - .016]), () => { const c = round(16), w = i => z([c[i % 16][0] * .085, -.445 + c[i % 16][1] * .085, at(-.445) - .016]), m = z([0, -.445, at(-.445) - .016]); for (let i = 0; i < 16; i++) k.tri(m, w(i), w(i + 1), [i < 8 ? 0x4f86a8 : 0x8a6238, 1], face); flat3([-.085, -.448], [.085, -.442], 0xf6ecd2, .02); flat3([-.03, -.42], [.03, -.416], 0xf6ecd2, .02); flat3([-.03, -.474], [.03, -.47], 0xf6ecd2, .02); }, [0, 0, 1]); flat3([-.05, -.449], [-.02, -.441], 0xff8a3a, .026); flat3([.02, -.449], [.05, -.441], 0xff8a3a, .026); });
    function flat3([x, y], [x1, y1], col, lift) { flat(x, y, x1, y1, [col, 1], lift); }
    k.shine(() => { // left screen: a sweep; right screen: the missiles left
      for (const r of [.03, .06]) { const c = round(12); for (let i = 0; i < 12; i++) { const a = c[i], b = c[(i + 1) % 12], q = (v, e) => z([.37 + v[0] * e, -.455 + v[1] * e, at(-.455) - .016]); k.quad(q(a, r), q(b, r), q(b, r + .003), q(a, r + .003), [0x3f9a72, .9], face); } }
      k.part('sweep', z([.37, -.455, at(-.455) - .018]), () => flat3([.37, -.457], [.43, -.453], 0x7dffb0, .018), [0, 0, 1]);
      for (let i = 0; i < 6; i++) { const x = -.3 - i * .028; k.part('bar' + i, z([x, -.455, at(-.455) - .018]), () => { flat3([x - .008, -.5], [x + .008, -.425], 0xffb45a, .018); }, [0, 0, 1]); }
    });
    // sight glass over the hood
    box(0, -.285, 1.13, .2, .05, .14, D2, .8); const g = (x, y) => z([x, y, 1.1 + (y + .27) * .28]); k.shine(() => { for (const f of [face, [0, 0, -9]]) k.quad(g(-.15, -.26), g(.15, -.26), g(.135, .1), g(-.135, .1), [0xbfe8d8, .035], f); });
    for (const s of [1, -1]) { bar([s * .152, -.27, 1.1], [s * .136, .1, 1.2], .007, D3); } bar([.136, .1, 1.2], [-.136, .1, 1.2], .005, D3);
    each(k, d => {
      const sill = [[.8, -.5, 1.24], [.93, -.4, .8], [.97, -.38, .3], [.97, -.38, -.6]]; for (let i = 0; i < 3; i++) { const a = sill[i], b = sill[i + 1]; k.quad(z(a), z(b), z([b[0] - .12, b[1] - .05, b[2]]), z([a[0] - .1, a[1] - .05, a[2]]), D2, [0, -9, 0]); k.quad(z([a[0] - .1, a[1] - .05, a[2]]), z([b[0] - .12, b[1] - .05, b[2]]), z([b[0] - .12, -1.2, b[2]]), z([a[0] - .1, -1.2, a[2]]), D1, [9, 0, 0]); k.quad(z(a), z(b), z([b[0], -1.2, b[2]]), z([a[0], -1.2, a[2]]), D1, [9, 0, 0]); }
      box(.68, -.66, .6, .26, .12, .8, D2); for (let i = 0; i < 6; i++) box(.63 + i % 2 * .09, -.59, .86 - (i / 2 | 0) * .09, .035, .03, .035, i === 1 ? M : 0x8a8775); // side console
      if (sw) { const a = [[.8, -.48, 1.24], [.74, -.05, 1.12], [.55, .42, .96], [.25, .7, .84], [0, .76, .81]]; for (let i = 0; i < 4; i++) bar(a[i], a[i + 1], .026, F); }
      else { const a = [[.8, -.48, 1.2], [.78, .1, 1.1], [.56, .6, 1], [0, .78, .95]]; for (let i = 0; i < 3; i++) bar(a[i], a[i + 1], .034, F); bar([.5, -.32, 1.3], [.4, .74, 1], .024, F); } // flat armoured windscreen
    });
    k.part('stick', z([0, -.95, .72]), () => { bar([0, -.95, .72], [0, -.52, .77], .035, D3); bar([0, -.53, .77], [0, -.42, .765], .052, D2); box(0, -.408, .755, .062, .035, .05, D3, .8); box(.016, -.386, .75, .016, .014, .016, M); });
    k.part('lever', z([.62, -.62, .66]), () => { bar([.62, -.62, .66], [.62, -.5, .66], .022, D3); box(.62, -.49, .66, .07, .045, .05, D2, .8); }); return k.build();
  }

  /* ---------- flying it ---------- */
  const built = {}, turnBy = (b, a) => { if (b) b.quaternion.setFromAxisAngle(b.axis, a); }, size = (b, s) => { if (b) b.scale.setScalar(Math.max(.001, s)); };
  let parts = {}, inner = {}, roll = 0, pull = 0, yaw = 0, burnt = 0, brake = 0, spin = 0, lastBank = 0, lastPitch = 0, blink = 0, shown = [], held = [];
  mount.fired = i => { shown[i] = 0; held[i] = .5; };                 // a missile just left this rail
  function stepPlane(dt) { // every step while the game runs, in the menus too
    const top = mode === 'top' && state === 'play', play = state === 'play', P = parts, turn = clamp(-D.turn / plane.turn, -1, 1), e = ease(9, dt);
    roll = lerp(roll, clamp(clamp(wrap(D.bank - lastBank) / dt, -4, 4) * .45 + turn * .35, -1, 1), e); pull = lerp(pull, clamp((play && !top ? input.y * .6 : 0) + (D.pitch - lastPitch) / dt * .55, -1, 1), e); yaw = lerp(yaw, turn, e); lastBank = D.bank; lastPitch = D.pitch;
    const thr = G.dead ? -1 : top ? clamp(D.sp / plane.speed, 0, 1) * .5 : play ? input.thr : 0; burnt = lerp(burnt, Math.max(0, thr), ease(6, dt)); brake = lerp(brake, top ? 0 : Math.max(0, -thr), ease(5, dt));
    turnBy(P.ailL, -roll * .42); turnBy(P.ailR, roll * .42); const flap = -brake * .6; turnBy(P.flapL, flap); turnBy(P.flapR, flap);
    const vee = plane.id === 'kestrel' || plane.id === 'heron', lift = pull * .42, y = yaw * .38; turnBy(P.tailL, lift + (vee ? y : 0)); turnBy(P.tailR, lift - (vee ? y : 0)); if (plane.id === 'heron') { turnBy(P.tailL, -lift + y); turnBy(P.tailR, -lift - y); }
    turnBy(P.rudL, y); turnBy(P.rudR, -y); turnBy(P.rud, y); turnBy(P.canL, -pull * .35); turnBy(P.canR, -pull * .35); if (plane.id === 'swift') { turnBy(P.flapL, flap * .5 + lift * .7 - roll * .2); turnBy(P.flapR, flap * .5 + lift * .7 + roll * .2); }
    turnBy(P.brakeL, brake * .95); turnBy(P.brakeR, brake * .95);
    const on = G.dead ? 0 : .22 + burnt * 1.25, f = on * (calm ? 1 : R(.9, 1.08)); for (const n of ['flame', 'flameL', 'flameR']) if (P[n]) { P[n].scale.set(.85 + burnt * .22, .85 + burnt * .22, Math.max(.001, f)); }
    spin += dt * (30 + D.sp * .25); if (P.prop) turnBy(P.prop, spin); if (P.barrel) turnBy(P.barrel, P.barrel.a = (P.barrel.a || 0) + dt * (P.barrel.v = lerp(P.barrel.v || 0, play && input.fire && !G.jam ? 26 : 0, ease(4, dt))));
    blink += dt; const lit = calm || blink % 1.1 < .16 ? 1 : .35; size(P.lampL, lit); size(P.lampR, lit); size(P.lampT, calm || (blink + .5) % 1.1 < .12 ? 1 : .001);
    const all = state === 'title' || state === 'menu', K2 = outside.kit;
    for (let i = 0; i < K2.mis.length; i++) { if (held[i] > 0) held[i] -= dt; const want = all || i < G.mis && !(held[i] > 0) ? 1 : 0; shown[i] = want ? Math.min(1, (shown[i] ?? 1) + dt * 3) : 0; size(K2.mis[i], shown[i]); }
    for (let i = 0; i < K2.bombs.length; i++) size(K2.bombs[i], all || i < G.bomb ? 1 : 0); for (let i = 1; i <= K2.pods.length; i++) size(P['tips' + i], all || G.rock > 0 ? 1 : 0);
    if (!pit.visible || plane.drone) return; const I = inner, sweep = v => Math.PI + .7 - clamp(v, 0, 1) * (Math.PI + 1.4), n = (b, v) => { b.v = lerp(b.v ?? 0, v, ease(8, dt)); turnBy(b, Math.PI - sweep(b.v)); };
    n(I.nSpeed, D.sp / (plane.speed * 1.7)); n(I.nAlt, D.alt / 320); n(I.nHeat, G.heat); n(I.nHull, 1 - G.hull / G.hullMax); turnBy(I.ball, -D.bank); I.ball.position.y = I.ball.home.y - clamp(D.pitch, -1, 1) * .05;
    if (!calm) turnBy(I.sweep, -blink * 2.4); for (let i = 0; i < 6; i++) size(I['bar' + i], i < G.mis ? 1 : 0);
    I.stick.rotation.set(-input.y * .22, 0, (input.x + (input.roll || 0) * .5) * .3); I.lever.rotation.x = clamp(thr, -1, 1) * .45;
  }
  function setPlane(id) { // models are built once and kept
    plane = PLANES.find(p => p.id === id) || PLANES[0]; craft.remove(outside, pit); let m = built[plane.id];
    if (!m) { const k = new Kit(); MODELS[plane.id](k); m = built[plane.id] = { out: k.build(), pit: plane.drone ? noseOf(plane) : cockpitOf(plane) }; m.pit.position.fromArray(plane.eye); m.pit.traverse(o => { o.castShadow = false; }); }
    outside = m.out; pit = m.pit; pit.visible = false; craft.add(outside, pit); parts = outside.kit.parts; inner = pit.kit.parts; shown = []; held = []; const k = outside.kit, at = b => b.home.toArray(); Object.assign(mount, { guns: k.guns, mis: k.mis.map(at), bomb: k.bombs.map(at), pods: k.pods }); snap = true; stepPlane(.001);
  }
  return { setPlane, stepPlane };
})();
setPlane(store.get('plane', 'kestrel'));
