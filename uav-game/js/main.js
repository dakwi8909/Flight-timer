'use strict';
// The flow of the game and the frame loop.
// title -> menu (pick a mission and an aircraft) -> play -> end. An endless mission also stops at 'ups' between waves.

function begin(id, saved) { // fly a mission from the start, or restored after the page was updated
  mission = MISSIONS.find(m => m.id === id) || MISSIONS[0];
  setMap(mission.map); G = fresh(); for (const f of resets) f();
  Object.assign(G, { mission: mission.id, lives: mission.lives }); armFrom(plane); Object.assign(G, saved);
  setMood(mission.mood); putAircraft(0, 85, 470, Math.PI); setIR(false); state = 'play'; show();
  if (mission.endless) nextWave(); else { mission.begin(); toast(mission.name); save(); }
}
function nextWave() { G.wave++; state = 'play'; show(); startWave(G.wave); save(); }
function waveDone() {
  const bonus = 250 * G.wave + Math.round(G.base) * 5; G.score += bonus; G.base = Math.min(100, G.base + 8); input.fire = false; state = 'ups'; snd.good();
  showRefits(bonus, UPS.filter(u => !u.when || u.when(G)).sort(() => Math.random() - .5).slice(0, 3)); show();
}
function takeRefit(u) { if (state !== 'ups') return; u.take(G); rearm(); for (let i = missiles.length; i--;) if (missiles[i].side === 'foe') missiles.splice(i, 1); nextWave(); }
function kill(u, by) { // a unit's hit points ran out
  u.on = false; units.splice(units.indexOf(u), 1); if (by !== 'ally') seen.kill = time;
  const k = KIND[u.k];
  if (state === 'play') {
    if (by !== 'ally') { G.comboT = 4; G.combo = Math.min(5, G.combo + (k.man ? .25 : 1)); }
    const pts = k.pts * (by === 'ally' ? 1 : Math.max(1, Math.floor(G.combo))); G.score += pts; G.kills[k.man ? 'man' : u.k === 'tank' || k.boss ? 'tank' : 'other']++;
    popup(u.x, u.y + 3, u.z, '+' + pts, !k.man); if (!k.man) toast(k.name + ' destroyed', true);
  }
  if (!k.man) blast(V(u.x, u.y + 2, u.z), k.boss ? 26 : 13);
  wreck(u, by);
}
function droneDown(why) {
  if (G.dead) return;
  G.hull = 0; G.lives--; G.dead = 3.4; G.combo = 0; input.fire = false; toast((why ? why + '. ' : '') + (G.lives ? 'Launching another aircraft' : 'That was the last aircraft')); snd.bad();
}
function relaunch() { if (G.lives <= 0) return finish(false, 'All aircraft lost'); G.dead = 0; G.safe = 3; rearm(); putAircraft(0, 85, 560, Math.PI); }
function finish(won, why) {
  if (state !== 'play') return;
  state = 'end'; input.fire = false; setIR(false); const key = bestKey(mission.id), best = store.get(key, 0), record = G.score > best; if (record) store.set(key, G.score);
  if (won) { const done = store.get('done', []); if (!done.includes(mission.id)) store.set('done', [...done, mission.id]); snd.good(); } else snd.bad();
  showEnd({ won, why, record, best }); show();
}
function pause(on) { if (on && state === 'play') state = 'pause'; else if (!on && state === 'pause') state = 'play'; else return; Object.assign(input, { x: 0, y: 0, thr: 0, roll: 0, fire: false, ax: 0, ay: 0 }); show(); }
function toMenu() { // back to the missions and the hangar, with a quiet battlefield behind
  setMap('farm'); setMood('morning'); G = fresh(); for (const f of resets) f(); setIR(false); state = 'menu'; attract(); putAircraft(roadX(150) + 60, 60, 190, 2.6); show();
}

// When the page is republished while someone is playing, they come back to the start of their mission or wave.
const hot = window.claude?.hot;
function save() { try { hot?.snapshot(() => state === 'title' || state === 'menu' || state === 'end' ? null : { plane: plane.id, G: mission.endless ? { ...G, wave: G.wave - (state === 'ups' ? 0 : 1), queue: [], dead: 0 } : { mission: mission.id } }); } catch { } }
const restore = d => { if (d && d.G) { setPlane(d.plane); begin(d.G.mission, d.G); pause(true); } };

function sim(dt) {
  time += dt;
  if (state === 'play') {
    G.safe -= dt; if ((G.comboT -= dt) < 0) G.combo = 0;
    if (G.dead && (G.dead -= dt) <= 0) relaunch();
  }
  stepFlight(dt); stepEnemies(dt); moveUnits(dt); stepWeapons(dt); stepShots(dt); stepDebris(dt); stepPlane(dt); stepFx(dt); if (state === 'play') stepMission(dt);
}
let last = 0, slow = 0;
function frame(t) {
  requestAnimationFrame(frame);
  const raw = (t - last) / 1000 || 0, dt = Math.min(.045, raw); last = t;
  if (state !== 'pause' && state !== 'ups') sim(dt);
  stepCam(dt); stepWorld(dt); stepUi(dt); snd.step(dt);
  // On a slow device, drop resolution rather than frame rate.
  if (raw < .2 && raw > .03) { if (++slow > 90 && renderer.getPixelRatio() > .8) { renderer.setPixelRatio(renderer.getPixelRatio() * .75); slow = 0; } } else slow = Math.max(0, slow - 1);
  renderer.render(scene, cam);
}
function size() {
  W = innerWidth; HH = innerHeight; const dpr = devicePixelRatio || 1;
  renderer.setPixelRatio(Math.min(touch ? 1.75 : 2, dpr)); renderer.setSize(W, HH); cam.aspect = W / HH; cam.updateProjectionMatrix(); sizeUi(Math.min(2, dpr));
}
addEventListener('resize', size); size(); toMenu(); state = 'title'; show();
requestAnimationFrame(frame);
if (hot?.ready) hot.ready(restore); else restore(hot?.data);
