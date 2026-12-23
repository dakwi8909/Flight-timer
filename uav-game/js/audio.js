'use strict';
// Sound, all synthesised. The samples are worked out once, in small slices while the title is showing; in a fight they are only mixed,
// so a busy moment costs a phone very little.
// Call snd.<name>() from anywhere, every frame if you like: each one paces itself and is safe before the first tap, when muted and while paused.
// vol is 0..1, see loud(). Sounds that come from a place take it as an optional last argument p ({x, z}) and are panned to where it is on screen;
// in snd.tankGun(loud(p)) the place is already known from loud(p) and need not be repeated.
const snd = (() => {

/* ---------- the workshop: samples made from noise and tones ---------- */
const HI = 32000, LO = 22050, TAU = Math.PI * 2;             // sample rates: crisp sounds and rumbles
const nz = () => Math.random() * 2 - 1, fall = (t, tau) => Math.exp(-t / tau), rise = (t, a) => t < a ? t / a : 1;
const warm = (x, k) => Math.tanh(x * k) / Math.tanh(k);      // rounds off the peaks: thicker, and audible on a small speaker
const low = rate => { let y = 0, z = 0; return (x, f) => { const w = TAU * f / rate, a = w / (1 + w); y += a * (x - y); return z += a * (y - z); }; }; // low-pass, f may move
const hiss = rate => { const l = low(rate); return f => l(nz(), f) * Math.sqrt(rate / f) * .62; };   // noise below f, equally loud for every f
const osc = rate => { let p = 0; return f => Math.sin(p += TAU * f / rate); };
const make = (sec, rate, f) => { const n = sec * rate | 0, d = new Float32Array(n); for (let i = 0; i < n; i++) d[i] = f(i / rate); return d; };
const add = (d, rate, t0, sec, f) => { const o = t0 * rate | 0, n = Math.min(d.length - o, sec * rate | 0); for (let i = 0; i < n; i++) d[o + i] += f(i / rate); };
const level = (d, peak) => { let m = 0; for (const v of d) m = Math.max(m, Math.abs(v)); const k = peak / (m || 1), e = Math.min(400, d.length >> 2); for (let i = 0; i < d.length; i++) d[i] *= k * Math.min(1, (d.length - i) / e); return d; };
const loop = (d, rate, sec) => { // makes the end run into the start without a seam
  const n = sec * rate | 0, x = d.length - n, o = d.slice(0, n); for (let i = 0; i < x; i++) { const k = i / x; o[i] = d[i] * Math.sqrt(k) + d[n + i] * Math.sqrt(1 - k); } return o;
};

// A blast is mixed from four layers: crack, body, tail and falling dirt.
const body = (size, sec) => () => { // size 0 a shell .. 2 a bomb
  const n = hiss(HI), o = osc(HI), top = [5200, 6000, 5200][size], end = [520, 400, 290][size], a = [.05, .11, .17][size], tn = [.055, .18, .33][size], f1 = [78, 54, 40][size], f2 = [150, 130, 105][size], b = [.025, .045, .08][size], ts = [.05, .14, .3][size];
  return level(make(sec, HI, t => warm(rise(t, .0015) * (1.5 * n(end + top * fall(t, a)) * fall(t, tn) + .72 * o(f1 + f2 * fall(t, b)) * fall(t, ts)), 1.7 + size * .4)), .95);
};
const horn = (d, f, t0, len, g) => { // a soft brass note
  const l = low(LO), p = [R(), R(), R()]; add(d, LO, t0, len + .4, t => {
    let s = 0; for (let i = 0; i < 3; i++) { p[i] += f * (1 + (i - 1) * .0042) / LO; s += 2 * (p[i] - Math.floor(p[i] + .5)); }
    return g * .3 * l(s, f * (2.4 + 11 * rise(t, .05) * (.4 + .6 * fall(t, .2)))) * rise(t, .02) * (t > len ? fall(t - len, .08) : 1 - .25 * t / len);
  });
};
const drum = (d, f, t0, g) => { const o = osc(LO), q = osc(LO), n = hiss(LO); add(d, LO, t0, 1.2, t => g * (o(f * (1 + .12 * fall(t, .02))) * fall(t, .36) + .45 * q(f * 1.504) * fall(t, .2) + .3 * n(1100) * fall(t, .009))); };
const snare = (d, t0, g) => { const l = low(LO), o = osc(LO); add(d, LO, t0, .25, t => { const x = nz(); return g * ((x - l(x, 1300)) * .5 * fall(t, .05) + .5 * o(185) * fall(t, .03)); }); };
// A tune is a list of [what, frequency, start, length, loudness]. It is made note by note: the recipe pauses at every yield.
const tune = (sec, notes) => function* () { const d = new Float32Array(sec * LO | 0); for (const [what, ...a] of notes) { what(d, ...a); yield; } return level(d, .9); };
const ping = (d, f, t0, tau, g, bend = 0) => { const o = osc(HI); add(d, HI, t0, tau * 7, t => g * o(f * (1 - bend * (1 - fall(t, .09)))) * fall(t, tau) * rise(t, .0006)); };
const both = f => function* () { const a = f(); yield; return [a, f()]; };          // left and right each on their own, which sounds wide
const roll = (t0, gap, n) => Array.from({ length: n }, (_, i) => [snare, t0 + i * gap, .1 + i * .05]);
const D2 = 73.4, D3 = 146.8, F3 = 174.6, A3 = 220, Bb3 = 233.1, C4 = 261.6, D4 = 293.7, Fs4 = 370, A4 = 440, D5 = 587.3;

// name: [how many different ones, sample rate, recipe]. A recipe returns one array, or two for stereo. Made in this order.
const RECIPES = {
  click: [2, HI, () => { const o = osc(HI), n = hiss(HI); return level(make(.05, HI, t => o(520 + 620 * fall(t, .006)) * fall(t, .009) + .3 * n(3000) * fall(t, .002)), .8); }],
  wave: [1, LO, tune(1.7, [[drum, D2, 0, .5], [drum, D2, .19, .35], [drum, 110, .38, .55], [horn, D4, 0, .12, .8], [horn, D3, 0, .12, .5], [horn, D4, .19, .1, .7], [horn, A4, .38, .62, 1], [horn, D4, .39, .6, .7], [horn, A3, .39, .6, .6], [horn, D3, .4, .6, .4], ...roll(.1, .07, 5)])],
  gun: [5, HI, () => { // a flat punch in the low middle, little above 4 kHz, each one a bit different
    const n = hiss(HI), o = osc(HI), k = R(.93, 1.07), c = R(1500, 2100), q = osc(HI); return level(make(.17, HI, t => warm(rise(t, .0008) * (1.7 * n(850 + 4400 * fall(t, .013)) * fall(t, .017) + .8 * o(k * (98 + 190 * fall(t, .015))) * fall(t, .03) + .16 * q(c) * fall(t, .005)), 1.9)), .9);
  }],
  engine: [1, HI, () => { // two blades pushing air: a 47 Hz buzz, every other beat a little stronger. Two beats are 1360 samples, so whole beats loop cleanly
    const N = 1360, two = new Float32Array(N), n = hiss(HI), gust = loop(make(N * 26 / HI, HI, () => n(900)), HI, N * 20 / HI + 1e-6), ph = Array.from({ length: 32 }, () => R(TAU));
    for (let k = 1; k < 32; k++) for (let i = 0, a = (k % 2 ? .22 : 1) / (k / 2) ** 1.05; i < N; i++) two[i] += a * Math.sin(TAU * k * i / N + ph[k]);
    return level(gust.map((g, i) => { const w = .5 + .5 * Math.sin(TAU * 2 * i / N); return warm(two[i % N] * .48 + g * .5 * w * w, 1.4); }), 1);
  }],
  jet: [1, HI, () => { const n = hiss(HI), m = hiss(HI), s = hiss(HI); return level(loop(make(2.4, HI, () => (n(420) + .45 * m(2600)) * (.8 + .25 * clamp(s(24), -1, 1))), HI, 2), .85); }],                          // a jet: a broad roar
  whine: [1, LO, () => make(1, LO, t => .16 * (Math.sin(TAU * 740 * t) + .6 * Math.sin(TAU * 1113 * t) + .4 * Math.sin(TAU * 1481 * t)) * (.8 + .2 * Math.sin(TAU * 7 * t)))], // and its turbine; whole beats per second loop cleanly
  wind: [1, LO, both(() => { const n = hiss(LO), s = hiss(LO); return level(loop(make(4.6, LO, () => n(760) * (.65 + .3 * clamp(s(.5) * 1.6, -1, 1))), LO, 4), .8); })],
  roar: [1, HI, () => { const n = hiss(HI), l = low(HI), s = hiss(HI); return level(loop(make(1.8, HI, () => { const x = n(2400); return (x - l(x, 380)) * (.6 + .5 * Math.abs(s(38))); }), HI, 1.5), .8); }],          // a rocket motor
  crack: [3, HI, () => { const n = hiss(HI), l = low(HI); return level(make(.11, HI, t => { const x = n(7500 * fall(t, .03) + 900); return warm((x - l(x, 420)) * fall(t, .011) * rise(t, .0004) + .25 * n(1800) * fall(t, .03), 2.4); }), .9); }],
  small: [3, HI, body(0, .4)],
  mid: [3, HI, body(1, 1.05)],
  rifle: [5, HI, () => { const n = hiss(HI), l = low(HI), e = R(.028, .05), a = R(.2, .4), c = R(2600, 4600); return level(make(.13, HI, t => { const x = n(c), y = x - l(x, 800); return y * (fall(t, .0065) + (t > e ? a * fall(t - e, .014) : 0)); }), .9); }],
  tail: [2, LO, both(() => { // thunder rolling off over the fields
    const n = hiss(LO), s = hiss(LO), e = [R(.14, .22), R(.36, .5), R(.7, .9), R(1.1, 1.4)];
    return level(make(2.7, LO, t => { let k = fall(t, .5); for (const x of e) if (t > x) k += .34 * fall(t - x, .24) * fall(x, 1.1); return n(230 + 1500 * fall(t, .4)) * k * rise(t, .05) * (.72 + .28 * clamp(s(9), -1, 1)); }), .9);
  })],
  dirt: [2, HI, () => { const d = new Float32Array(1.5 * HI | 0); for (let i = 0; i < 42; i++) { const n = hiss(HI), t0 = .12 + R() ** 1.6 * 1.15, f = R() < .4 ? R(160, 420) : R(900, 3200), g = (1.2 - t0) * R(.25, 1), tau = f < 500 ? .016 : R(.003, .008); add(d, HI, t0, tau * 6, t => g * n(f) * fall(t, tau) * rise(t, .0008)); } return level(d, .8); }],
  big: [2, HI, body(2, 1.9)],
  tank: [3, HI, () => { const n = hiss(HI), o = osc(HI), m = hiss(HI), k = R(.92, 1.08); return level(make(1.3, HI, t => warm(rise(t, .001) * (1.35 * n(330 + 4200 * fall(t, .03)) * fall(t, .1) + .8 * o(k * (48 + 95 * fall(t, .04))) * fall(t, .13)), 2) + .24 * m(240 + 700 * fall(t, .3)) * fall(t, .34) * rise(t, .06)), .9); }],
  flak: [4, HI, () => { const n = hiss(HI), o = osc(HI), k = R(.9, 1.12); return level(make(.26, HI, t => warm(rise(t, .001) * (1.2 * n(620 + 2600 * fall(t, .014)) * fall(t, .026) + .85 * o(k * (105 + 150 * fall(t, .013))) * fall(t, .042)), 1.8)), .9); }],
  launch: [2, HI, () => { // the kick out of the rail, then the motor catches and tears away
    const n = hiss(HI), l = low(HI), o = osc(HI), s = hiss(HI); return level(make(1.25, HI, t => { const f = 500 + 3300 * rise(t, .2) * fall(Math.max(0, t - .2), .55), x = n(f * 1.5); return .8 * (x - l(x, f * .45)) * rise(t, .03) * fall(Math.max(0, t - .1), .27) * (.75 + .5 * Math.abs(s(45))) + .9 * o(60 + 120 * fall(t, .03)) * fall(t, .055); }), .9);
  }],
  drop: [1, HI, () => { const o = osc(HI), n = hiss(HI), l = low(HI); return level(make(1.15, HI, t => { const f = 1450 * Math.pow(.36, t / 1.15), x = n(f * 1.6); return (o(f * (1 + .006 * Math.sin(TAU * 6.5 * t))) * .7 + (x - l(x, f * .7)) * .3) * rise(t, .16) * rise(1.15 - t, .05); }), .8); }],
  flare: [2, HI, () => { const d = new Float32Array(1.1 * HI | 0), l = low(HI), s = hiss(HI); add(d, HI, 0, 1.1, t => { const x = nz(); return .8 * (x - l(x, 2600)) * rise(t, .05) * fall(t, .34) * (.5 + .7 * Math.abs(s(60))); }); for (let i = 0; i < 8; i++) { const n = hiss(HI), o = osc(HI), g = R(.5, 1); add(d, HI, i * .034 + R(.012), .12, t => g * (.6 * n(2600) * fall(t, .008) + .7 * o(170 + 260 * fall(t, .01)) * fall(t, .022))); } return level(d, .9); }],
  hit: [3, HI, () => { const d = new Float32Array(.5 * HI | 0), n = hiss(HI), k = R(.9, 1.12); for (const [f, tau, g] of [[312, .08, .5], [527, .06, .42], [843, .045, .3], [1290, .03, .22], [1970, .02, .12]]) ping(d, f * k * R(.98, 1.02), 0, tau, g); add(d, HI, 0, .4, t => 1.1 * n(700 + 4200 * fall(t, .012)) * fall(t, .03)); ping(d, 96 * k, 0, .07, .7, -.8); return level(d.map(x => warm(x, 1.6)), .9); }],
  clank: [6, HI, () => { const d = new Float32Array(.36 * HI | 0), f = R(820, 1500); for (const [m, tau, g] of [[1, .035, 1], [1.59, .028, .7], [2.31, .02, .5], [3.27, .012, .3]]) ping(d, f * m, 0, tau, g); if (R() < .5) ping(d, R(2100, 3000), .004, .07, .35, R(.4, .65)); return level(d, .8); }], // some whine off as ricochets
  empty: [2, HI, () => { const d = new Float32Array(.16 * HI | 0), a = hiss(HI), b = hiss(HI); add(d, HI, 0, .05, t => a(2400) * fall(t, .003)); add(d, HI, .052, .06, t => .7 * b(1500) * fall(t, .005)); ping(d, 210, 0, .018, .8); ping(d, 165, .052, .022, .8); return level(d, .8); }],
  crash: [2, HI, () => { const n = hiss(HI), s = hiss(HI), d = make(2, HI, t => .7 * n(260 + 900 * fall(t, .3)) * rise(t, .09) * fall(t, .5) * (.7 + .4 * clamp(s(14), -1, 1))); for (let i = 0; i < 48; i++) { const t0 = R() ** 1.4 * 1.4, f = R(140, 900), g = (1.6 - t0) * R(.15, .55), m = hiss(HI); add(d, HI, t0, .09, t => g * m(f * 2) * fall(t, .013)); ping(d, f, t0, R(.01, .03), g * .8); } return level(d, .9); }],
  lock: [1, HI, () => { const d = new Float32Array(.16 * HI | 0); for (const [f, t0, len] of [[1480, 0, .028], [1980, .052, .05]]) { const o = osc(HI); add(d, HI, t0, len + .02, t => o(f) * rise(t, .003) * (t > len ? fall(t - len, .005) : 1)); } return level(d, .7); }],
  beep: [2, HI, i => { const f = [1180, 940][i], o = osc(HI), q = osc(HI); return level(make(.12, HI, t => (o(f) + .3 * q(f * 2) + .12 * Math.sin(TAU * f * 3 * t)) * rise(t, .004) * (t > .085 ? fall(t - .085, .008) : 1)), .7); }],
  ready: [2, HI, () => { const d = new Float32Array(.16 * HI | 0), n = hiss(HI); ping(d, 640, 0, .012, .7); ping(d, 1730, 0, .008, .4); ping(d, 480, .048, .02, 1); ping(d, 1210, .048, .012, .5); add(d, HI, .048, .03, t => .5 * n(3000) * fall(t, .003)); return level(d, .7); }],
  fit: [1, HI, () => { const d = new Float32Array(.62 * HI | 0); for (let i = 0; i < 5; i++) { const n = hiss(HI); ping(d, 1500 + i * 60, i * .042, .006, .5); add(d, HI, i * .042, .03, t => .45 * n(3400) * fall(t, .003)); } const n = hiss(HI); ping(d, 415, .27, .05, .8); ping(d, 689, .27, .035, .5); ping(d, 92, .27, .07, 1.1, -.5); add(d, HI, .27, .08, t => .7 * n(1900) * fall(t, .008)); return level(d, .85); }],
  won: [1, LO, tune(2.2, [...[[D4, 0], [Fs4, .15], [A4, .3]].flatMap(([f, t]) => [[horn, f, t, .11, .8], [horn, f / 2, t, .11, .4]]), ...[[D5, .9], [A4, .7], [Fs4, .6], [D4, .5], [D3, .6]].map(([f, g]) => [horn, f, .46, .95, g]), [drum, D2, 0, .3], [drum, D2, .46, .6], ...roll(.3, .027, 6)])],
  down: [1, LO, tune(1.5, [...[[A4, 0, .16], [F3 * 2, .2, .16], [D4, .4, .6]].flatMap(([f, t, l]) => [[horn, f, t, l, .8], [horn, f / 2, t, l, .7]]), [drum, D2, .4, .6]])],
  lost: [1, LO, tune(3.6, [...[[D4, 0, .42], [C4, .48, .42], [Bb3, .96, .42], [A3, 1.44, 1.5]].flatMap(([f, t, l]) => [[horn, f, t, l, .9], [horn, f / 2, t, l, .55]]), [horn, F3 * 2, 1.44, 1.5, .5], [horn, D3, 1.44, 1.5, .5], [drum, D2, 0, .4], [drum, D2, .96, .4], [drum, D2, 1.44, .5], [drum, D2 * .75, 2.2, .4]])],
};
const bank = {}, todo = [];                                  // bank[name]: list of samples, ready ones only
for (const name in RECIPES) { bank[name] = []; for (let i = 0; i < RECIPES[name][0]; i++) todo.push([name, i]); }
let pot = null;                                              // a recipe that is not finished yet
function cook(ms) { // works off the list for about this long
  const t = performance.now();
  while (todo.length && performance.now() - t < ms) {
    const [name, i] = todo[0]; let d = pot || RECIPES[name][2](i);
    if (d.next) { const r = d.next(); pot = r.done ? null : d; if (pot) continue; d = r.value; }
    todo.shift(); bank[name].push({ ch: Array.isArray(d) ? d : [d], rate: RECIPES[name][1] });
  }
  return todo.length;
}
(function simmer() { if (cook(6)) setTimeout(simmer, 24); })();

/* ---------- the mixer ---------- */
// fx, loops and music go through world, which closes on pause; ui does not. Loops duck under big blasts. A compressor and a soft clipper at the end keep it clean.
let c = null, out, world, fx, loops, music, ui, scene = 'title', spot = null, wokeAt = -9999;
const voices = [], last = {}, MAX = lite ? 20 : 30, hum = {};
const gain = (to, v = 1) => { const g = c.createGain(); g.gain.value = v; g.connect(to); return g; };
const glide = (param, v, tau = .08) => param.setTargetAtTime(v, c.currentTime, tau);
function buffer(s) { if (!s.buf) { s.buf = c.createBuffer(s.ch.length, s.ch[0].length, s.rate); s.ch.forEach((d, i) => s.buf.getChannelData(i).set(d)); } return s.buf; }
function build(ctx) {
  c = ctx; voices.length = 0; for (const o of [hum, last]) for (const k in o) delete o[k]; const clip = c.createWaveShaper(), squash = c.createDynamicsCompressor(), curve = new Float32Array(2049);
  for (let i = 0; i < 2049; i++) { const x = (i / 1024 - 1) * 2, a = Math.abs(x); curve[i] = Math.sign(x) * (a < .7 ? a : .7 + .27 * Math.tanh((a - .7) / .27)); }
  clip.curve = curve; clip.connect(c.destination); const half = gain(clip, .5);              // the curve covers -2..2
  squash.threshold.value = -14; squash.knee.value = 10; squash.ratio.value = 7; squash.attack.value = .003; squash.release.value = .17; squash.connect(half);
  out = gain(squash, 0); world = gain(out, 0); ui = gain(out, .5); fx = gain(world); loops = gain(world); music = gain(world, .5);
  setVolume(); setScene();
}
const setVolume = () => { if (c) glide(out.gain, snd.on ? snd.vol ** 1.6 * .8 : 0, .02); };
const setScene = () => { if (c) glide(world.gain, scene === 'pause' || scene === 'title' ? 0 : scene === 'end' || scene === 'ups' ? .7 : 1, .02); };

function play(name, { vol = 1, p = null, rate = 1, cut = 0, at = 0, bus = fx, pri = 1 } = {}) {
  const set = bank[name]; if (!set.length || vol < .004) return;
  const now = c.currentTime; for (let i = voices.length; i--;) if (voices[i].end < now) voices.splice(i, 1);
  if (voices.length >= MAX) { // full: the least important voice makes room, or this one stays silent
    let k = 0; voices.forEach((v, i) => { if (v.pri < voices[k].pri) k = i; }); if (voices[k].pri > pri) return;
    const v = voices.splice(k, 1)[0]; v.g.gain.setTargetAtTime(0, now, .008); v.s.stop(now + .05);
  }
  let i = Math.random() * set.length | 0; if (i === set.was) i = (i + 1) % set.length; set.was = i;   // never the same one twice in a row
  const s = c.createBufferSource(), g = c.createGain(); s.buffer = buffer(set[i]); s.playbackRate.value = rate; g.gain.value = vol; let n = s;
  if (cut && cut < 9000) { const f = c.createBiquadFilter(); f.type = 'lowpass'; f.frequency.value = cut; f.Q.value = .2; n.connect(f); n = f; }
  n.connect(g); n = g; const side = p ? pan(p) : 0;
  if (side && c.createStereoPanner) { const q = c.createStereoPanner(); q.pan.value = side; n.connect(q); n = q; }
  n.connect(bus); s.start(now + at); voices.push({ s, g, pri, end: now + at + s.buffer.duration / rate });
}
// Where a place is on screen, -1 left .. 1 right, whatever way the camera looks.
function pan(p) { const e = cam.matrixWorld.elements, x = p.x - cam.position.x, z = p.z - cam.position.z; return clamp((x * e[0] + z * e[2]) / (Math.hypot(x, z) + 10) * 1.2, -1, 1) * .75; }
const running = () => c && (c.state === 'running' || !!c.startRendering);     // an offline context, for tests, counts as running
const place = p => { const q = p || spot; spot = null; return q; };
function gate(k, ms) { // true if this sound may play now and has not played in the last ms
  // A context that was just woken takes a moment to run; what is asked for meanwhile starts with it.
  if (!running() && performance.now() - wokeAt > 800 || !c || !snd.on || snd.vol <= 0 || scene === 'pause' && k !== 'ui') { spot = null; return false; }
  const t = c.currentTime * 1000; if (t - (last[k] ?? -1e9) < ms) { spot = null; return false; } last[k] = t; return true;
}
function duck(depth, hold) { const g = loops.gain, t = c.currentTime; g.cancelScheduledValues(t); g.setTargetAtTime(1 - depth, t, .012); g.setTargetAtTime(1, t + hold, .45); }
const air = v => 350 + 9500 * v ** 1.7;                      // far away sounds lose their highs

/* ---------- sounds that go on: engine, wind, battle in the distance, missiles in flight ---------- */
function startLoops() {
  for (const [k, name, type, f] of [['engine', 'engine', 'lowpass', 500], ['jet', 'jet', 'lowpass', 700], ['whine', 'whine', 'lowpass', 1800], ['wind', 'wind', 'bandpass', 500], ['bed', 'wind', 'lowpass', 150], ['mine', 'roar', 'bandpass', 900], ['foe', 'roar', 'bandpass', 1700]]) {
    if (hum[k] || !bank[name].length) continue;
    const s = c.createBufferSource(), b = c.createBiquadFilter(), g = c.createGain(), q = c.createStereoPanner ? c.createStereoPanner() : null;
    s.buffer = buffer(bank[name][0]); s.loop = true; b.type = type; b.frequency.value = f; b.Q.value = type === 'lowpass' ? .3 : .5; g.gain.value = 0;
    s.connect(b); b.connect(g); if (q) { g.connect(q); q.connect(loops); } else g.connect(loops); s.start(0, R(.5)); hum[k] = { s, b, g, q };
  }
}
const set = (k, vol, rate, cut, side) => { const h = hum[k]; if (!h) return; glide(h.g.gain, vol, .12); if (rate) glide(h.s.playbackRate, rate, .1); if (cut) glide(h.b.frequency, cut, .1); if (h.q && side !== undefined) glide(h.q.pan, side, .1); };
const past = new WeakSet(); let beat = 0, far = 1, burst = 0, lastShot = -9, volley = 0;
function run(dt) {
  if (todo.length) cook(4); if ((beat += dt) < .05) return; const t = c.currentTime, step = beat; beat = 0; startLoops();
  const calmly = scene === 'menu', flying = ready() || calmly, s = clamp(D.sp / plane.speed, 0, 1.8), turn = Math.min(1.5, Math.abs(D.turn)), climb = clamp(D.f.y, -1, 1), n = state === 'play' ? enemiesLeft() : state === 'end' ? units.length : 0;
  const prop = plane.engine === 'prop', pit = view === 'cockpit' && mode !== 'top' && state === 'play', dull = pit ? .5 : 1, push = flying ? (calmly ? .3 : pit ? .8 : 1) * (1 + .5 * Math.max(0, input.thr)) : 0, side = flying ? pan(D.p) * .4 : 0; // push: how hard the engine works. In the cockpit everything is duller
  set('engine', prop ? push * (.07 + .035 * s) : 0, .78 + .4 * s - turn * .06 + climb * -.08, (300 + 620 * s + turn * 160) * dull, side);
  set('jet', prop ? 0 : push * (.09 + .07 * s + turn * .02), .72 + .32 * s, (380 + 900 * s * s + turn * 220) * dull, side); set('whine', prop ? 0 : push * (.012 + .014 * s), .62 + .5 * s, 2600 * dull, side);
  set('wind', flying ? (calmly ? .3 : 1) * (.02 + .085 * s * s + turn * .03) : state === 'end' ? .03 : 0, 1, (330 + 520 * s) * (pit ? .7 : 1));
  set('bed', n ? .08 + Math.min(.24, n * .008) : 0);
  if (state === 'play') for (const b of shots) if (b.side === 'foe' && b.kind !== 'shell' && !past.has(b) && b.p.distanceTo(D.p) < 17) { past.add(b); if (gate('z', 70)) play('crack', { vol: R(.1, .2), rate: R(1.1, 1.5), p: b.p, pri: 0 }); } // a round snaps past
  let mine = 0, foe = 0, pm = 0, pf = 0;                                  // the nearest missile of each side leads its roar
  for (const m of missiles) { const d = m.p.distanceTo(D.p), v = 1 / (1 + d * .018); if (m.side === 'foe') { if (!m.decoy && v > foe) { foe = v; pf = pan(m.p); } } else if (v > mine) { mine = v; pm = pan(m.p); } }
  set('mine', mine * .26, .85 + mine * .4, 700 + mine * 900, pm); set('foe', foe * .34, .9 + foe * .7, 1100 + foe * 1900, pf);
  if (n && (far -= step * (.3 + Math.min(1.5, n * .055))) < 0) { // now and then something goes off beyond the horizon
    far = R(.5, 1.5); const p = { x: D.p.x + R(-400, 400), z: D.p.z - 260 }, k = R();
    if (k < .45) play(pick(['mid', 'big']), { vol: R(.05, .12), rate: R(.6, .85), cut: R(170, 300), p, bus: loops, pri: 0 });
    else if (k < .7) play('tail', { vol: R(.05, .11), rate: R(.7, .95), cut: 420, p, bus: loops, pri: 0 });
    else for (let i = 0, m = R(4, 10) | 0, v = R(.02, .045), gap = R(.075, .12); i < m; i++) play('rifle', { vol: v, rate: R(.55, .65), cut: 1100, p, at: i * gap, bus: loops, pri: 0 });
  }
  if (volley > 4 && t - lastShot > .13) { play('tail', { vol: .07 + Math.min(.08, volley * .003), rate: 1.7, cut: 1500, pri: 1 }); volley = 0; } // the echo when the cannon stops
  else if (t - lastShot > .13) volley = 0;
  burst = Math.max(0, burst - step * .6);
}

/* ---------- the calls ---------- */
const api = {
  on: store.get('sound', true), vol: store.get('vol', .8),
  init(ctx) { // must run inside a tap or key press; ctx is for tests
    if (c && !ctx) return api.wake(); const A = window.AudioContext || window.webkitAudioContext; if (!ctx && !A) return;
    try { build(ctx || new A({ latencyHint: 'interactive' })); } catch { c = null; return; } api.wake();
  },
  wake() { if (c && !running() && !document.hidden) { wokeAt = performance.now(); c.resume?.().catch(() => { }); } }, // call it from any tap: a phone stops the sound for a call or a lock
  mute(on) { api.on = !on; store.set('sound', api.on); setVolume(); },
  volume(v) { api.vol = clamp(v, 0, 1); store.set('vol', api.vol); setVolume(); },
  scene(s) { scene = s; setScene(); },                                   // ui.js tells what is on screen; 'pause' silences the battlefield at once
  step(dt) { spot = null; if (running() && scene !== 'pause') run(dt); },
  near(p) { spot = p; return p; },

  // p is optional everywhere: a place {x, z} to pan to
  boom(r, vol = 1, p) { // r is the radius of the blast: 6 a shell, 13 a missile or a vehicle, 34 a bomb. Far away it arrives later
    const small = r < 8; if (!gate(small ? 'b' : 'B', small ? 55 : 45)) return; const q = place(p), v = clamp(vol, 0, 1), k = R(.92, 1.08), late = Math.min(.42, (q ? Math.hypot(q.x - D.p.x, (q.y || 0) - D.p.y, q.z - D.p.z) : 520 * (1 - v)) / 1100);
    if (small) { play('small', { vol: .42 * v, rate: k * (r < 6.5 ? 1.12 : 1), cut: air(v), p: q, at: late, pri: 1 }); if (v > .5) play('crack', { vol: .14 * v * v, rate: k, p: q, at: late, pri: 0 }); return; }
    const huge = r > 16; play(huge ? 'big' : 'mid', { vol: (huge ? .95 : .74) * v, rate: k * (r > 11 && !huge ? .88 : 1), cut: air(v), p: q, at: late, pri: 4 });
    play('crack', { vol: (huge ? .5 : .36) * v ** 2.2, rate: k * (huge ? .75 : .95), cut: air(v), p: q, at: late, pri: 2 });
    play('tail', { vol: (huge ? .5 : .27) * (.35 + .65 * v), rate: huge ? .8 : 1.1, cut: 300 + 1500 * v, p: q && { x: lerp(q.x, cam.position.x, .5), z: q.z }, at: late + .02, pri: 2 });
    if (v > .45) play('dirt', { vol: (huge ? .3 : .17) * v * v, rate: R(.85, 1.1), p: q, at: late + (huge ? .2 : .08), pri: 1 });
    duck(huge ? .75 : .45 * v, huge ? .45 : .2);
  },
  gun() { // the player's cannon, once per round. A long burst settles down a little, so it does not wear the ear out
    if (!gate('g', 55)) return; const t = c.currentTime; volley = t - lastShot < .2 ? volley + 1 : 1; lastShot = t; burst = Math.min(1, burst + .035);
    play('gun', { vol: (.32 - .11 * burst) * R(.86, 1.08) * (volley === 1 ? 1.15 : 1), rate: R(.95, 1.05), pri: 3 });
  },
  rifle(vol = 1, p) { if (gate('s', R(45, 85))) play('rifle', { vol: .36 * vol * R(.7, 1.1), rate: R(.82, 1.18), cut: air(vol), p: place(p), pri: 0 }); },                    // enemy small arms
  flak(vol = 1, p) { if (gate('k', 60)) play('flak', { vol: .3 * vol, rate: R(.93, 1.07), cut: air(vol), p: place(p), pri: 1 }); },                                            // enemy anti-aircraft gun
  tankGun(vol = 1, p) { if (!gate('t', 70)) return; const q = place(p); play('tank', { vol: .62 * vol, rate: R(.92, 1.08), cut: air(vol), p: q, pri: 2 }); if (vol > .5) play('crack', { vol: .16 * vol * vol, rate: .8, p: q, pri: 0 }); if (vol > .6) duck(.25, .1); },
  whoosh(vol = 1, p) { if (gate('w', 55)) play('launch', { vol: .62 * vol, rate: R(.93, 1.08), cut: air(vol), p: place(p), pri: 3 }); },                                          // a missile leaves the rail
  drop() { if (gate('d', 100)) play('drop', { vol: .13, rate: R(.97, 1.03), pri: 2 }); },                                                                                       // a bomb falls
  flare() { if (gate('f', 60)) play('flare', { vol: .42, rate: R(.95, 1.05), pri: 3 }); },
  alarm() { // call every frame while a missile is inbound: two tones that come faster as it gets nearer
    if (!c) return; let d = 320; for (const m of missiles) if (m.side === 'foe' && !m.decoy) d = Math.min(d, m.p.distanceTo(D.p));
    if (gate('a', clamp(70 + d * 1.15, 95, 380))) { const set = bank.beep; if (set.length > 1) set.was = 1 - (api.tone ^= 1); play('beep', { vol: .3, bus: fx, pri: 5 }); }
  },
  tone: 0,
  pull() { if (gate('pu', 300)) play('beep', { vol: .26, rate: .55, pri: 5 }); },                                                                                                    // call every frame while the ground is too close
  lock() { if (gate('l', 220)) play('lock', { vol: .13, pri: 2 }); },                                                                                                           // a new target is locked
  hit() { if (gate('h', 85)) { play('hit', { vol: .55, rate: R(.93, 1.08), pri: 4 }); duck(.35, .12); } },                                                                       // the drone is hit
  clank(vol = 1, p) { if (gate('c', 65)) play('clank', { vol: .24 * vol, rate: R(.9, 1.15), cut: air(vol), p: place(p), pri: 0 }); },                                           // a round bounces off armour
  empty() { if (gate('e', 120)) play('empty', { vol: .3, bus: ui, pri: 3 }); },                                                                                                 // nothing left to fire
  crash(vol = 1, p) { if (gate('r', 140)) { play('crash', { vol: .6 * vol, rate: R(.9, 1.1), cut: air(vol), p: place(p), pri: 2 }); duck(.3, .3); } },                          // a building comes down
  ready() { if (gate('y', 150)) play('ready', { vol: .17, bus: ui, pri: 1 }); },                                                                                               // an empty weapon is loaded again
  click() { if (gate('ui', 40)) play('click', { vol: .32, bus: ui, pri: 5 }); },
  fit() { if (gate('ui', 40)) play('fit', { vol: .6, bus: ui, pri: 5 }); },                                                                                                      // a refit is chosen
  wave() { if (gate('v', 400)) play('wave', { vol: .72, bus: music, pri: 6 }); },                                                                                                // a wave begins
  good() { if (gate('v', 100)) play('won', { vol: .74, bus: music, at: .12, pri: 6 }); },                                                                                       // a wave is won
  bad() { if (state === 'end') { if (gate('v', 100) && !quitting) play('lost', { vol: .78, bus: music, at: .25, pri: 6 }); quitting = false; } else if (gate('v', 100)) play('down', { vol: .7, bus: music, pri: 6 }); }, // the mission or only a drone is lost
  quit() { quitting = true; },                                                                                                                                                   // the player ends the mission: no lament
};
let quitting = false;
document.addEventListener('visibilitychange', () => { if (!c) return; if (document.hidden) c.suspend?.(); else api.wake(); });
return api;
})();
// How loud something at this spot should be, 0..1. It also remembers the spot for the sound that follows.
const loud = p => snd.near(p) && clamp(1 - Math.hypot(p.x - D.p.x, (p.y || 0) - D.p.y, p.z - D.p.z) / 620, .06, 1);
