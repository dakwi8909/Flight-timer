'use strict';
// The aircraft: what each can do, how it looks from outside, and what the pilot sees inside.

// speed cruise, boost and brake as factors of it, turn and climb in radians per second, hull strength, gun damage per round, then how many of each weapon it carries.
// len is its length, eye the pilot's eye (x left, y up, z forward), engine what it sounds like: 'jet' or 'prop'.
const PLANES = [
  { id: 'kestrel', name: 'Kestrel', type: 'Strike drone', text: 'Quick, steady and good at everything.', drone: true, speed: 72, boost: 1.55, brake: .6, turn: 1.15, climb: 1, hull: 100, gun: 12, mis: 6, rock: 3, bomb: 2, fl: 4, len: 13, span: 15, eye: [0, .1, 6.2], engine: 'jet' },
  { id: 'heron', name: 'Heron', type: 'Heavy drone', text: 'Slow and calm, with the most missiles.', drone: true, speed: 54, boost: 1.4, brake: .6, turn: 1.05, climb: .85, hull: 120, gun: 9, mis: 10, rock: 2, bomb: 3, fl: 5, len: 14, span: 27, eye: [0, -.2, 6.6], engine: 'prop' },
  { id: 'shrike', name: 'Shrike', type: 'Attack jet', text: 'Armoured, with a cannon that opens tanks.', speed: 66, boost: 1.45, brake: .6, turn: 1, climb: .95, hull: 170, gun: 22, mis: 4, rock: 4, bomb: 2, fl: 4, len: 16, span: 19, eye: [0, 1.45, 4], engine: 'jet' },
  { id: 'swift', name: 'Swift', type: 'Fighter jet', text: 'The fastest and most agile. Do not get hit.', speed: 92, boost: 1.6, brake: .55, turn: 1.4, climb: 1.25, hull: 80, gun: 11, mis: 5, rock: 2, bomb: 1, fl: 5, len: 16, span: 11, eye: [0, 1.3, 4.4], engine: 'jet' },
];
let plane = PLANES[0];
const craft = new T.Group(); let outside = new T.Group(), pit = new T.Group(); // the whole aircraft; its outside; its cockpit
craft.rotation.order = 'YXZ'; scene.add(craft);

function plate(outline, t, y = 0) { // a flat panel: outline is [x, z] corners, t its thickness
  let area = 0; outline.forEach(([x, z], i) => { const [a, b] = outline[(i + 1) % outline.length]; area += z * a - b * x; });
  const o = area > 0 ? outline : [...outline].reverse(), P = [], tri = (...v) => v.forEach(([x, h, z]) => P.push(x, h, z)), up = y + t / 2, lo = y - t / 2;
  for (let i = 1; i < o.length - 1; i++) { const [a, b, c] = [o[0], o[i], o[i + 1]]; tri([a[0], up, a[1]], [b[0], up, b[1]], [c[0], up, c[1]]); tri([a[0], lo, a[1]], [c[0], lo, c[1]], [b[0], lo, b[1]]); }
  o.forEach((a, i) => { const b = o[(i + 1) % o.length]; tri([a[0], up, a[1]], [a[0], lo, a[1]], [b[0], lo, b[1]]); tri([a[0], up, a[1]], [b[0], lo, b[1]], [b[0], up, b[1]]); });
  const g = new T.BufferGeometry(); g.setAttribute('position', new T.Float32BufferAttribute(P, 3)); return g;
}
function outsideOf(p) {
  const A = 0xe6e3d6, B = 0xb9b7a9, K = 0x2a2a25, M = 0xe23a20, L = p.len, w = p.span / 2, parts = [], fast = p.id === 'swift', prop = p.id === 'heron';
  parts.push([cyl(.85, .75, L * .55, 10), A, [0, 0, 0], [H, 0, 0]], [new T.ConeGeometry(.85, L * .26, 10), A, [0, 0, L * .4], [H, 0, 0]], [cyl(.62, .85, L * .22, 10), B, [0, 0, -L * .37], [H, 0, 0]], [ball(.75, 1), K, [0, .6, L * .2], [0, 0, 0], [.75, .8, 2.1]]);
  for (const s of [-1, 1]) {
    const root = fast ? 6.4 : prop ? 1.9 : 3.6, tip = fast ? 1.6 : prop ? .9 : 1.7, back = fast ? 4.4 : prop ? .3 : 1.6;
    parts.push([plate([[s * .6, root * .5], [s * w, root * .5 - back], [s * w, root * .5 - back - tip], [s * .6, -root * .5]], .22), A], [plate([[s * w, root * .5 - back + .05], [s * (w - .9), root * .5 - back + .4], [s * (w - .9), root * .5 - back - tip - .1], [s * w, root * .5 - back - tip - .05]], .26), M],
      [plate([[0, 0], [s * 3, -1.3], [s * 3, -2.4], [0, -2]], .16), B, [s * .5, .1, -L * .36]], [plate([[0, 0], [2.6, -1.5], [2.6, -2.7], [0, -2.6]], .16), B, [s * .55, .4, -L * .3], [0, 0, H - s * .35]], [box(.7, .9, L * .28), B, [s * .95, -.1, L * .06]]);
    for (const k of prop ? [.3, .5, .7] : [.45, .75]) parts.push([cyl(.16, .16, 2.4, 6), 0x5e6246, [s * w * k, -.42, .2 - (fast ? 2 : .4) * k], [H, 0, 0]], [new T.ConeGeometry(.16, .5, 6), K, [s * w * k, -.42, 1.65 - (fast ? 2 : .4) * k], [H, 0, 0]]);
  }
  if (p.id === 'shrike') for (const s of [-1, 1]) parts.push([cyl(.9, .75, 3.6, 10), B, [s * 1.7, 1.1, -L * .2], [H, 0, 0]], [cyl(.7, .7, .1, 10), K, [s * 1.7, 1.1, -L * .2 + 1.85], [H, 0, 0]]);
  if (prop) parts.push([box(4.4, .3, .12), K, [0, 0, -L * .5]]);
  if (p.drone) parts.push([ball(.6), K, [0, -.75, L * .26]]); else parts.push([cyl(.12, .12, 1.4, 6), K, [0, -.75, L * .42], [H, 0, 0]]);
  const g = new T.Group(); g.add(mesh(merge(parts), mCold, true, false)); return g;
}
function insideOf(p) { // built around the eye, so it is centred on what the pilot sees
  const g = new T.Group(), K = 0x2b2c28, F = 0x3c3e37, parts = []; g.position.fromArray(p.eye); if (p.drone) return g; // a drone shows its nose camera
  parts.push([box(2.6, .7, .5), K, [0, -.95, 1.25], [.35, 0, 0]], [box(1.1, .5, .3), F, [0, -.62, 1.28], [.35, 0, 0]], [box(.7, .04, .5), F, [0, -.42, 1.3]]);
  for (const s of [-1, 1]) parts.push([box(.5, .5, 2.4), K, [s * 1.15, -.85, .3]], [box(.06, 1.3, .06), F, [s * .98, .1, 1.35], [-.5, 0, s * .28]], [box(.04, .5, .04), F, [s * .3, -.2, 1.3]]);
  parts.push([box(1.7, .07, .07), F, [0, .72, 1.02]]);
  g.add(mesh(merge(parts), mCold, false, false)); return g;
}
function stepPlane(dt) { }                                            // every frame while the game runs: propeller, flaps, afterburner, needles in the cockpit
function setPlane(id) {
  plane = PLANES.find(p => p.id === id) || PLANES[0]; craft.remove(outside, pit); for (const g of [outside, pit]) g.traverse(o => o.isMesh && o.geometry.dispose());
  outside = outsideOf(plane); pit = insideOf(plane); craft.add(outside, pit); snap = true;
}
setPlane(store.get('plane', 'kestrel'));
