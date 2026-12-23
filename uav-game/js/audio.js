'use strict';
// Sound, all synthesised. Call snd.<name>() from anywhere; every call is safe before the first tap and when muted.

const snd = {
  on: store.get('sound', true), last: {},
  init() { // must run inside a tap or key press
    if (this.c) { this.c.resume?.(); return; }
    const A = window.AudioContext || window.webkitAudioContext; if (!A) return;
    const c = this.c = new A(), squash = c.createDynamicsCompressor();
    this.out = c.createGain(); this.out.gain.value = this.on ? .5 : 0;
    this.out.connect(squash); squash.connect(c.destination);
    const b = this.nb = c.createBuffer(1, c.sampleRate, c.sampleRate), d = b.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    const lp = c.createBiquadFilter(); lp.frequency.value = 240;
    this.engineGain = c.createGain(); this.engineGain.gain.value = 0;
    this.engine = [52, 78.5].map(f => { const o = c.createOscillator(); o.type = 'sawtooth'; o.frequency.value = f; o.connect(lp); o.start(); return o; });
    lp.connect(this.engineGain); this.engineGain.connect(this.out);
  },
  mute(on) { this.on = !on; store.set('sound', this.on); if (this.out) this.out.gain.value = this.on ? .5 : 0; },
  step() { // every frame: the drone's engine follows its speed
    if (!this.c) return;
    this.engineGain.gain.setTargetAtTime(ready() ? .13 : 0, this.c.currentTime, .2);
    this.engine.forEach((o, i) => o.frequency.setTargetAtTime([52, 78.5][i] * (.75 + D.sp / 50), this.c.currentTime, .1));
  },
  gate(k, ms) { const n = performance.now(); if (!this.c || !this.on || n - (this.last[k] || 0) < ms) return false; this.last[k] = n; return true; },
  noise(f0, f1, dur, vol, type = 'lowpass') {
    const c = this.c, t = c.currentTime, s = c.createBufferSource(), f = c.createBiquadFilter(), g = c.createGain();
    s.buffer = this.nb; s.loop = true; s.playbackRate.value = R(.8, 1.2);
    f.type = type; f.frequency.setValueAtTime(f0, t); f.frequency.exponentialRampToValueAtTime(f1, t + dur);
    g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(.001, t + dur);
    s.connect(f); f.connect(g); g.connect(this.out); s.start(t, R(.8)); s.stop(t + dur);
  },
  tone(f0, f1, dur, vol, type = 'square') {
    const c = this.c, t = c.currentTime, o = c.createOscillator(), g = c.createGain();
    o.type = type; o.frequency.setValueAtTime(f0, t); o.frequency.exponentialRampToValueAtTime(f1, t + dur);
    g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(.001, t + dur);
    o.connect(g); g.connect(this.out); o.start(t); o.stop(t + dur);
  },
  // vol is 0..1, see loud()
  boom(r, vol = 1) { const big = r > 3; if (!this.gate(big ? 'B' : 'b', big ? 50 : 70)) return; this.noise(big ? 1400 : 2200, 60, big ? .5 + r * .1 : .14, vol * (big ? 1 : .22)); if (big) this.tone(110, 28, .5, vol * .9, 'sine'); },
  gun() { if (this.gate('g', 60)) { this.noise(3200, 300, .09, .4); this.tone(190, 60, .07, .22); } },               // the player's cannon, once per round
  rifle(vol = 1) { if (this.gate('s', 90)) this.noise(2600, 900, .05, .1 * vol, 'bandpass'); },                       // enemy small arms
  flak(vol = 1) { if (this.gate('k', 70)) this.noise(1500, 300, .08, .22 * vol); },                                    // enemy anti-aircraft gun
  tankGun(vol = 1) { if (this.gate('t', 80)) { this.noise(1100, 80, .4, .6 * vol); this.tone(95, 34, .25, .5 * vol, 'sine'); } },
  whoosh(vol = 1) { if (this.gate('w', 60)) this.noise(700, 3200, .7, .45 * vol, 'bandpass'); },                       // a missile leaves the rail
  drop() { if (this.gate('d', 100)) this.tone(900, 240, 1, .08, 'sine'); },                                            // a bomb falls
  flare() { if (this.gate('f', 60)) this.noise(5000, 1500, .4, .3, 'highpass'); },
  alarm() { if (this.gate('a', 260)) this.tone(980, 940, .11, .16); },                                                 // call every frame while a missile is inbound
  lock() { if (this.gate('l', 200)) this.tone(1250, 1250, .05, .07); },                                                // a new target is locked
  hit() { if (this.gate('h', 90)) { this.noise(900, 200, .12, .5); this.tone(320, 120, .1, .2, 'triangle'); } },       // the drone is hit
  clank(vol = 1) { if (this.gate('c', 80)) this.tone(R(700, 1100), 300, .06, .08 * vol, 'triangle'); },                // a round bounces off armour
  empty() { if (this.gate('e', 120)) this.tone(200, 160, .06, .14); },                                                 // nothing left to fire
  crash(vol = 1) { if (this.gate('r', 150)) this.noise(600, 90, .9, .7 * vol); },                                      // a building comes down
  good() { if (this.gate('u', 100)) [440, 554, 660].forEach((f, i) => setTimeout(() => this.on && this.tone(f, f, .22, .13, 'triangle'), i * 90)); },
  bad() { if (this.gate('v', 100)) [330, 262, 196].forEach((f, i) => setTimeout(() => this.on && this.tone(f, f * .97, .35, .14, 'triangle'), i * 170)); },
  click() { if (this.gate('i', 40)) this.tone(520, 420, .04, .09, 'triangle'); },
};
// How loud something at this spot should be, 0..1.
const loud = p => clamp(1 - Math.hypot(p.x - D.p.x, (p.y || 0) - D.p.y, p.z - D.p.z) / 520, .06, 1);
