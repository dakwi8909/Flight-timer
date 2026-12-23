'use strict';
// The flow of a mission and the frame loop.

function start(saved) { // a new mission, or one restored after the page was updated
  G = fresh(); Object.assign(G, saved); for (const f of resets) f();
  D.p.set(0, ALT, 70); D.v.set(0, 0, 0); D.h = Math.PI; D.orbit = null; drone.visible = true; focus.x = 0; focus.z = 60; setIR(false); nextWave();
}
function nextWave() {
  G.wave++; state = 'play'; show(); setMood(G.wave); startWave(G.wave); save();
}
function kill(u, by) { // a unit's hit points ran out
  u.on = false; units.splice(units.indexOf(u), 1); if (by !== 'ally') seen.kill = time;
  const k = KIND[u.k];
  if (state === 'play') {
    G.comboT = 3.2; G.combo = Math.min(5, G.combo + (k.man ? .25 : 1)); const pts = k.pts * Math.max(1, Math.floor(G.combo));
    G.score += pts; G.kills[k.man ? 'man' : u.k === 'tank' || k.boss ? 'tank' : 'other']++;
    popup(u.x, u.z, '+' + pts, !k.man); if (!k.man) toast(k.name + ' destroyed', true);
  }
  if (!k.man) blast(V(u.x, 1.2, u.z), k.boss ? 13 : 6.5);
  wreck(u, by);
}
function droneDown() {
  G.hull = 0; G.lives--; G.dead = 2.6; G.combo = 0; input.fire = false; toast(G.lives ? 'Drone down. Launching another' : 'Last drone lost'); snd.bad();
}
function relaunch() {
  if (G.lives <= 0) return finish('All drones lost');
  G.dead = 0; G.safe = 3; rearm(); D.p.set(0, ALT, 88); D.h = Math.PI; D.orbit = null; drone.visible = true;
}
let clearT = 0;
function waveDone() {
  const bonus = 250 * G.wave + Math.round(G.base) * 5; G.score += bonus; G.base = Math.min(100, G.base + 8); input.fire = false; state = 'ups'; snd.good();
  showRefits(bonus, UPS.filter(u => !u.when || u.when(G)).sort(() => Math.random() - .5).slice(0, 3)); show();
}
function takeRefit(u) { if (state !== 'ups') return; u.take(G); rearm(); for (let i = missiles.length; i--;) if (missiles[i].side === 'foe') missiles.splice(i, 1); nextWave(); }
function finish(why) {
  if (state !== 'play') return;
  state = 'end'; input.fire = false; setIR(false); const best = store.get('best', 0), record = G.score > best; if (record) store.set('best', G.score);
  if (G.base <= 0) for (let i = 0; i < 5; i++) setTimeout(() => state === 'end' && blast(V(R(-20, 20), 1, R(70, 90)), 8), i * 260);
  showEnd(why, record, best); show(); snd.bad();
}
function pause(on) { if (on && state === 'play') state = 'pause'; else if (!on && state === 'pause') state = 'play'; else return; input.x = input.y = 0; input.fire = input.boost = false; show(); }

// When the page is republished while someone is playing, they come back at the start of their wave.
const hot = window.claude?.hot;
function save() { try { hot?.snapshot(() => state === 'title' || state === 'end' ? null : { ...G, wave: G.wave - (state === 'ups' ? 0 : 1), queue: [], dead: 0 }); } catch { } }
const restore = g => { if (g && g.kills) { start(g); pause(true); } };

function sim(dt) {
  time += dt;
  if (state === 'play') {
    G.safe -= dt; if ((G.comboT -= dt) < 0) G.combo = 0;
    if (G.dead && (G.dead -= dt) <= 0) relaunch();
  }
  stepDrone(dt); stepEnemies(dt); moveUnits(dt); stepWeapons(dt); stepShots(dt); stepDebris(dt); stepFx(dt); stepWorld(dt);
  if (state === 'play' && !G.dead && !enemiesLeft()) { if ((clearT += dt) > 1.3) { clearT = 0; waveDone(); } } else clearT = 0;
}
let last = 0, slow = 0;
function frame(t) {
  requestAnimationFrame(frame);
  const raw = (t - last) / 1000 || 0, dt = Math.min(.045, raw); last = t;
  if (state !== 'pause' && state !== 'ups') sim(dt);
  stepCam(dt); stepUi(dt); snd.step(dt);
  // On a slow device, drop resolution rather than frame rate.
  if (raw < .2 && raw > .03) { if (++slow > 90 && renderer.getPixelRatio() > .8) { renderer.setPixelRatio(renderer.getPixelRatio() * .75); slow = 0; } } else slow = Math.max(0, slow - 1);
  renderer.render(scene, cam);
}
function size() {
  W = innerWidth; HH = innerHeight; const dpr = devicePixelRatio || 1;
  renderer.setPixelRatio(Math.min(touch ? 1.75 : 2, dpr)); renderer.setSize(W, HH); cam.aspect = W / HH; cam.updateProjectionMatrix(); sizeUi(Math.min(2, dpr));
}
addEventListener('resize', size); size();
D.p.set(2, ALT, -8); D.orbit = V(-6, 0, -14); focus.x = -6; focus.z = -14; attract(); show();
requestAnimationFrame(frame);
if (hot?.ready) hot.ready(restore); else restore(hot?.data);
