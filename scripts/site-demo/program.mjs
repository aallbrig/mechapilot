// The demo's fixed program (scripts/site-demo): the input a player gives from
// the first frame of Level 1, and what the recording becomes. Change it here,
// rerun `task site:demo`, and compare the contact sheet.
//
// Keys are Playwright key names: W A S D move; the arrows aim and fire (a held
// arrow keeps the guns going, and shots arc under gravity, so the program aims
// a little high); Shift is Evade.

export const VIEWPORT = { width: 1280, height: 720 };

// Circle the arena while sweeping fire around it: a dogfight in every
// direction, with an Evade now and then. Long enough to reach the boss.
export const FLIGHT = [
  { keys: ["KeyD", "ArrowRight"], ms: 2_500 },
  { keys: ["KeyD", "KeyW", "ArrowRight", "ArrowUp"], ms: 2_000 },
  { keys: ["KeyW", "ArrowUp"], ms: 2_000 },
  { keys: ["KeyA", "KeyW", "ArrowLeft", "ArrowUp"], ms: 2_000 },
  { keys: ["KeyA", "ArrowLeft"], ms: 2_500 },
  { keys: ["KeyA", "ShiftLeft", "ArrowLeft"], ms: 300 },
  { keys: ["KeyA", "KeyS", "ArrowLeft"], ms: 2_000 },
  { keys: ["KeyS", "ArrowRight", "ArrowUp"], ms: 2_000 },
  { keys: ["KeyD", "KeyS", "ArrowRight"], ms: 2_000 },
  { keys: ["KeyD", "ArrowLeft", "ArrowUp"], ms: 2_500 },
  { keys: ["KeyD", "ShiftLeft", "ArrowRight"], ms: 300 },
  { keys: ["KeyW", "ArrowLeft"], ms: 2_000 },
  { keys: ["KeyA", "KeyW", "ArrowRight", "ArrowUp"], ms: 2_500 },
  { keys: ["KeyA", "ArrowRight"], ms: 2_500 },
  { keys: ["KeyS", "ArrowUp"], ms: 2_000 },
  { keys: ["KeyD", "KeyS", "ArrowLeft", "ArrowUp"], ms: 2_500 },
  { keys: ["KeyD", "ArrowRight"], ms: 2_500 },
  { keys: ["KeyW", "ArrowRight", "ArrowUp"], ms: 2_500 },
  { keys: ["KeyA", "ArrowLeft", "ArrowUp"], ms: 2_500 },
  { keys: ["KeyS", "KeyA", "ArrowRight", "ArrowUp"], ms: 2_500 },
  { keys: ["KeyD", "ShiftLeft", "ArrowLeft"], ms: 300 },
  { keys: ["KeyD", "KeyW", "ArrowLeft", "ArrowUp"], ms: 2_500 },
];

// What the recording becomes. scripts/site-demo/pick chooses where: the
// liveliest stretch of CLIP_SECONDS with no lost life in it is the site's
// looping clip, and the STILL_COUNT liveliest moments outside it are stills.
export const CLIP_SECONDS = 10;
export const STILL_COUNT = 3;

const KEY = /^(Key[A-Z]|Arrow(Up|Down|Left|Right)|ShiftLeft|Space)$/;

// The problems with the program, one string each; none when it is valid.
export function validateProgram({ flight = FLIGHT, clipSeconds = CLIP_SECONDS, stillCount = STILL_COUNT } = {}) {
  const problems = [];
  if (!Array.isArray(flight) || flight.length === 0) return ["FLIGHT needs steps"];
  let total = 0;
  flight.forEach((step, i) => {
    if (!Array.isArray(step.keys) || step.keys.length === 0 || !step.keys.every((k) => KEY.test(k))) {
      problems.push(`FLIGHT step ${i + 1}: keys are W A S D, the arrows, ShiftLeft or Space`);
    }
    if (!Number.isInteger(step.ms) || step.ms < 100 || step.ms > 10_000) problems.push(`FLIGHT step ${i + 1}: ms is 100..10000`);
    else total += step.ms;
  });
  if (!(Number.isInteger(clipSeconds) && clipSeconds >= 4 && clipSeconds <= 15)) problems.push("CLIP_SECONDS is 4..15 (the site's video budget)");
  if (total / 1000 < 2 * clipSeconds) problems.push(`FLIGHT is ${total / 1000} s: fly at least twice CLIP_SECONDS so there is a clip to choose`);
  if (!(Number.isInteger(stillCount) && stillCount >= 1 && stillCount <= 6)) problems.push("STILL_COUNT is 1..6");
  return problems;
}
