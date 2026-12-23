'use strict';
// Kestrel: shared helpers, renderer, materials and mission state.
//
// The game is a set of plain scripts that share one scope. index.html loads them in this order:
//   core, audio, world, effects, physics, weapons, enemies, ui, main
// so code that runs at load time may only use what came before it. Functions that run during the game may call anything.
//
// Axes: x right, y up, z toward the player's base (south). The ground is flat at y = 0.
// Angles: a heading h points along (sin h, cos h) in (x, z). Every model faces +z at heading 0. A growing heading turns left.

const T = THREE, $ = id => document.getElementById(id);
const V = (x = 0, y = 0, z = 0) => new T.Vector3(x, y, z);
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const ease = (rate, dt) => 1 - Math.exp(-rate * dt);          // x = lerp(x, goal, ease(3, dt)) looks the same at any frame rate
const R = (a = 1, b) => b === undefined ? Math.random() * a : a + Math.random() * (b - a);
const pick = a => a[Math.random() * a.length | 0];
const wrap = a => Math.atan2(Math.sin(a), Math.cos(a));       // angle into -PI..PI
const dist = (a, b) => Math.hypot(a.x - b.x, a.z - b.z);      // distance over the ground
const H = Math.PI / 2;
let seed = 7;                                                 // S() is seeded: the battlefield is the same every time
const S = (a = 0, b = 1) => { seed = (seed * 16807) % 2147483647; return a + (seed / 2147483647) * (b - a); };

const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
let touch = matchMedia('(pointer: coarse)').matches;          // ui.js updates this when the player switches input
const lite = touch && Math.min(screen.width, screen.height) < 600; // a phone: spend less on extras

const ALT = 20;        // the drone's flying height
const MAPX = 78;       // the drone stays within +-MAPX
const NORTH = -118;    // enemies enter around this z
const BASEZ = 82;      // middle of the player's base; its front wall is at z = 66, x -28..28

const store = {
  get(k, d) { try { return JSON.parse(localStorage.getItem('kestrel.' + k)) ?? d; } catch { return d; } },
  set(k, v) { try { localStorage.setItem('kestrel.' + k, JSON.stringify(v)); } catch { } },
};

/* ---------- renderer ---------- */
const renderer = new T.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = T.PCFSoftShadowMap;
$('stage').append(renderer.domElement);
const scene = new T.Scene();
const cam = new T.PerspectiveCamera(42, 1, 8, 320);
let W = 1, HH = 1;                                            // screen size in CSS pixels

/* ---------- materials ---------- */
// Every material goes through ir(), so the thermal camera (heat.value 0..1) can turn cold things dark grey and hot ones white.
const heat = { value: 0 };
function ir(mat, hot) {
  mat.onBeforeCompile = s => {
    s.uniforms.uT = heat;
    s.fragmentShader = 'uniform float uT;\n' + s.fragmentShader.replace('#include <dithering_fragment>', `#include <dithering_fragment>
      float g = dot(gl_FragColor.rgb, vec3(.3, .6, .1));
      gl_FragColor.rgb = mix(gl_FragColor.rgb, vec3(${hot ? '.72 + g * .4' : 'g * .42 + .03'}), uT);`);
  };
  mat.customProgramCacheKey = () => 'ir' + !!hot;
  return mat;
}
const lam = (o = {}, hot) => ir(new T.MeshLambertMaterial({ vertexColors: true, ...o }), hot);
const mCold = lam(), mHot = lam({}, 1), mChar = lam({ color: 0x4a4440 }, 1); // scenery and friends, enemies, burnt wrecks

/* ---------- models ---------- */
const box = (w, h, d) => new T.BoxGeometry(w, h, d);
const cyl = (top, bottom, h, n = 8) => new T.CylinderGeometry(top, bottom, h, n);
const ball = (r, detail = 1) => new T.IcosahedronGeometry(r, detail);
// Joins parts into one flat-shaded, vertex-coloured geometry, so a model costs one draw call.
// Each part: [geometry, colour, [x, y, z], [rx, ry, rz], [sx, sy, sz]]
function merge(parts) {
  const P = [], N = [], C = [], c = new T.Color(), m = new T.Matrix4(), q = new T.Quaternion();
  for (const [g0, col, p = [0, 0, 0], r = [0, 0, 0], s = [1, 1, 1]] of parts) {
    const g = g0.index ? g0.toNonIndexed() : g0.clone();
    g.applyMatrix4(m.compose(V(...p), q.setFromEuler(new T.Euler(...r)), V(...s)));
    g.computeVertexNormals();
    c.set(col);
    for (const v of g.attributes.position.array) P.push(v);
    for (const v of g.attributes.normal.array) N.push(v);
    for (let i = 0; i < g.attributes.position.count; i++) C.push(c.r, c.g, c.b);
  }
  const o = new T.BufferGeometry();
  o.setAttribute('position', new T.Float32BufferAttribute(P, 3));
  o.setAttribute('normal', new T.Float32BufferAttribute(N, 3));
  o.setAttribute('color', new T.Float32BufferAttribute(C, 3));
  return o;
}
function mesh(geo, mat, cast = true, receive = true) {
  const o = new T.Mesh(geo, mat); o.castShadow = cast; o.receiveShadow = receive; return o;
}

/* ---------- mission state ---------- */
let state = 'title';   // 'title' | 'play' | 'ups' (choosing a refit) | 'pause' | 'end'
let time = 0;          // seconds of simulated time since the page opened
// G holds everything about the current mission. Each file declares its own fields with addState({...}) at load time;
// values must be plain JSON, because a mission can be saved and restored. onReset(fn) runs whenever the field is cleared.
const DEFAULTS = {}, resets = [];
const addState = o => { Object.assign(DEFAULTS, o); Object.assign(G, JSON.parse(JSON.stringify(o))); };
const onReset = f => resets.push(f);
const fresh = () => JSON.parse(JSON.stringify(DEFAULTS));
let G = {};
addState({ wave: 0, score: 0, lives: 3, hull: 100, hullMax: 100, base: 100, dead: 0, safe: 0, combo: 0, comboT: 0, kills: { tank: 0, man: 0, other: 0 } });
const ready = () => state === 'play' && !G.dead;              // the player can act

// These arrays are never replaced, only emptied, so any file may keep a reference to them.
const units = [];      // living enemies, see enemies.js
const shots = [];      // bullets and shells in flight, see physics.js
const missiles = [];   // guided missiles of both sides, see weapons.js
const D = { p: V(0, ALT, 20), v: V(), h: Math.PI, sp: 14, turn: 0, orbit: null }; // the drone: position, velocity, heading, speed, turn rate, orbit centre when loitering
const aim = V();       // the point on the ground under the crosshair
const aimPx = { x: innerWidth / 2, y: innerHeight * .4 };     // the crosshair on screen
const input = { x: 0, y: 0, fire: false, boost: false };      // x, y in -1..1 (y down the screen = south), written by ui.js
const seen = { hit: -9, kill: -9, hurt: -9, from: V() };       // for the display, in seconds of time: when the player last hit something, killed something, and was hit (and from where)
