'use strict';
// The missions: what stands on the field, what must be done, and when it is won or lost.

addState({ mission: 'dawn', t: 0 });                                  // which mission, and seconds since it began
const count = (...kinds) => units.filter(u => kinds.includes(u.k)).length;
// Each: id, chapter, name, text (the briefing), map and mood for world.js, lives (aircraft), begin() places the units, step(dt) is optional,
// goals: { text, left() } where left() is what remains (0 means done). Every mission is lost when the trench line falls or no aircraft are left.
// endless: waves that keep coming, with a refit after each one. The first mission of a chapter is open from the start; each win opens the next.
const MISSIONS = [
  { id: 'dawn', chapter: 'Harvest', name: 'Dawn column', text: 'Six tanks are rolling down the main road at first light. Stop them before they reach the trenches.', map: 'farm', mood: 'morning', lives: 2,
    begin() { column(['tank', 'tank', 'tank', 'tank', 'tank', 'tank'], -120); squad(-60, 40, 8); squad(70, 20, 8); },
    goals: [{ text: 'Destroy the tanks', left: () => count('tank') }] },
  { id: 'push', chapter: 'Harvest', name: 'Across the fields', text: 'Infantry is crossing the open fields in the west, with trucks bringing more. Break the attack.', map: 'farm', mood: 'noon', lives: 2,
    begin() { for (let i = 0; i < 5; i++) squad(-330 + i * 90, -40 - i % 2 * 50, 9, i % 2); for (const x of [-250, -140, 0]) spawn('truck', x, -260); },
    goals: [{ text: 'Destroy the trucks', left: () => count('truck') }, { text: 'Stop the infantry', left: () => count('man', 'sam') }] },
  { id: 'nest', chapter: 'Harvest', name: 'Flak nest', text: 'Flak vehicles hold the village. Come in low, use your flares, and clear it.', map: 'farm', mood: 'evening', lives: 2,
    begin() { for (const [x, z] of [[-40, -70], [60, -30], [20, 60], [-80, 30]]) spawn('aa', x, z, { hold: true }); squad(0, 0, 8, 3, { hold: true }); squad(60, 80, 8, 2, { hold: true }); spawn('tank', 40, 20, { hold: true }); },
    goals: [{ text: 'Destroy the flak vehicles', left: () => count('aa') }, { text: 'Clear the missile teams', left: () => count('sam') }] },
  { id: 'line', chapter: 'Endless', name: 'Hold the line', text: 'They will keep coming. Last as many waves as you can, with a refit after each one.', map: 'farm', mood: 'noon', lives: 3, endless: true, begin() { }, goals: [{ text: 'Enemies left', left: () => enemiesLeft() }] },
];
let mission = MISSIONS[0];
function stepMission(dt) { // called every step of play
  G.t += dt; mission.step?.(dt);
  if (G.dead || !mission.goals.every(g => !g.left())) { won = 0; return; }
  if ((won += dt) > 1.6) { won = 0; if (mission.endless) waveDone(); else finish(true, 'Mission complete'); }
}
let won = 0;
