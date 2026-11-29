// Playtest scenarios (task game:playtest -- <scenario>, see
// .claude/skills/playtest/SKILL.md). Each one is a fixed reference you can
// compare across commits: to ask a new question, add a scenario rather than
// tune an existing one.
//
// A scenario is { description, steps, viewport?, touch? }. `viewport` is
// { width, height } in CSS pixels (default 1280x720); `touch: true` makes a
// touch-screen phone context. Each step is an object with exactly one action:
//
//   { marker: "<text>", timeoutMs }  wait until the game prints a console line
//                                    containing <text> (after the line the
//                                    previous marker step matched)
//   { capture: "<name>" }            a labelled frame of the canvas
//   { wait: <ms> }                   do nothing for <ms>
//   { tap: "centre" }                tap (touch) or click the canvas centre
//   { press: "<key>", times? }       press a key (Playwright key name) `times`
//                                    times, a human pause apart
//   { hold: ["<key>", ...], ms }     hold keys down together for `ms`
//   { hold: [...], untilMs }         hold them until `untilMs` after the
//                                    last marker step's line printed
//   { touch: [[fx, fy], ...], ms }   hold fingers at canvas fractions for `ms`
//   { click: [x, y], from: [ax, ay] } click a point given in UI pixels (the
//                                    game's 640-pixel short side) from an
//                                    anchor in canvas fractions ([0, 0] the
//                                    top-left corner, [1, 1] the bottom-right).
//                                    A marker step must follow it before the
//                                    next capture: the game's proof it landed.
//
// Level jumps use the Developer console's own buttons (#116); the game has no
// test-only hooks.

export const BOOT_MARKER = "mechapilot: boot ok";
export const playMarker = (level) => `mechapilot: level ${level} in play`;

const BOOT_TIMEOUT_MS = 90_000;
const PLAY_TIMEOUT_MS = 30_000;
const LEVEL_COUNT = 6;

// Fly a varied pattern while firing: move (WASD) and aim (arrows) each half.
const FLIGHT = [
  ["KeyD", "ArrowRight", "Space"],
  ["KeyW", "ArrowUp", "Space"],
  ["KeyA", "ArrowLeft", "Space"],
  ["KeyS", "ArrowDown", "Space"],
  ["KeyD", "KeyW", "ArrowUp", "Space"],
  ["KeyA", "KeyS", "ArrowRight", "Space"],
];
const fly = (ms, offset = 0) => [
  { hold: FLIGHT[offset % FLIGHT.length], ms: ms / 2 },
  { hold: FLIGHT[(offset + 1) % FLIGHT.length], ms: ms / 2 },
];

// Touch: the left half steers, the right half aims and fires (#25).
const TOUCH_FLIGHT = [
  [
    [0.2, 0.75],
    [0.85, 0.6],
  ],
  [
    [0.3, 0.7],
    [0.75, 0.45],
  ],
  [
    [0.15, 0.65],
    [0.9, 0.75],
  ],
];

// The Developer console's command buttons (godot/ui/dev/dev_console.gd): each
// one's centre in UI pixels from the top-left corner, measured from a capture
// of the open console in the landscape 1280x720 viewport every-level uses. The
// panel there is as wide as its content needs, so these hold for that
// viewport only. Each click is proven by the marker the game prints when the
// rules apply the command (godot/game/run/play_markers.gd), so a click that
// misses fails the playtest instead of capturing the wrong moment.
const CONSOLE_BUTTONS = {
  invulnerable: { at: [609, 477], command: "TOGGLE_INVULNERABILITY" },
  boss: { at: [609, 531], command: "FILL_BOSS_GAUGE" },
  skip: { at: [807, 531], command: "SKIP_LEVEL" },
};
const COMMAND_TIMEOUT_MS = 5_000;
const BOSS_TIMEOUT_MS = 10_000;
export const devCommandMarker = (command) => `mechapilot: dev command ${command} applied`;
const BOSS_MARKER = "mechapilot: boss ";
const TOGGLE_CONSOLE = { press: "Backquote" };
const consoleCommand = (id) => [
  TOGGLE_CONSOLE,
  { wait: 400 },
  { click: CONSOLE_BUTTONS[id].at, from: [0, 0] },
  { marker: devCommandMarker(CONSOLE_BUTTONS[id].command), timeoutMs: COMMAND_TIMEOUT_MS },
  TOGGLE_CONSOLE,
];

// The end-of-Run screens (Game Over, Victory, Level Clear, the Scoreboard)
// ignore any press in their first 0.4 s, and again whenever the initials, the
// buttons or Continue appear (#149). Each press there waits past that guard.
const END_SCREEN_GUARD_MS = 600;
const guardedPresses = (key, times) =>
  Array.from({ length: times }, () => [{ wait: END_SCREEN_GUARD_MS }, { press: key }]).flat();

const boot = (startTap = "centre") => [
  { marker: BOOT_MARKER, timeoutMs: BOOT_TIMEOUT_MS },
  { wait: 1_000 },
  { capture: "boot" },
  { tap: startTap },
  { wait: 1_200 },
  { capture: "title" },
];

function firstMinute() {
  const steps = [
    ...boot(),
    { press: "Enter" },
    { wait: 700 },
    { capture: "level-intro" },
    { marker: playMarker(1), timeoutMs: PLAY_TIMEOUT_MS },
  ];
  // Each capture lands 5 s of play after the last, by the game's play marker.
  for (let i = 1; i <= 12; i++) {
    steps.push(
      { hold: FLIGHT[i % FLIGHT.length], untilMs: i * 5_000 - 2_500 },
      { hold: FLIGHT[(i + 1) % FLIGHT.length], untilMs: i * 5_000 },
      { capture: `play-${String(i * 5).padStart(2, "0")}s` },
    );
  }
  return steps;
}

function touchMinute() {
  const steps = [
    ...boot(),
    // The Title's PLAY button is focused: a tap anywhere is an emulated click
    // on the canvas, so Enter is the reliable way in (as on the smoke test).
    { press: "Enter" },
    { wait: 700 },
    { capture: "level-intro" },
    { marker: playMarker(1), timeoutMs: PLAY_TIMEOUT_MS },
  ];
  for (let i = 1; i <= 12; i++) {
    steps.push({ touch: TOUCH_FLIGHT[i % TOUCH_FLIGHT.length], ms: 5_000 });
    steps.push({ capture: `play-${String(i * 5).padStart(2, "0")}s` });
  }
  return steps;
}

function everyLevel() {
  const steps = [
    ...boot(),
    // Title: PLAY, HOW TO PLAY, INTEL, SCOREBOARD, SETTINGS, CREDITS.
    { press: "ArrowDown", times: 4 },
    { press: "Enter" },
    { wait: 800 },
    // Settings: Tab walks the controls in order; Developer mode is the ninth.
    { press: "Tab", times: 8 },
    { press: "Enter" },
    { wait: 500 },
    { capture: "settings-developer-mode" },
    { press: "Escape" },
    { wait: 800 },
    { press: "ArrowUp", times: 4 },
    { press: "Enter" },
    { marker: playMarker(1), timeoutMs: PLAY_TIMEOUT_MS },
    ...consoleCommand("invulnerable"),
  ];
  for (let level = 1; level <= LEVEL_COUNT; level++) {
    if (level > 1) steps.push({ marker: playMarker(level), timeoutMs: PLAY_TIMEOUT_MS });
    steps.push(...fly(4_000, level), { capture: `level-${level}-skirmish` });
    steps.push(...consoleCommand("boss"));
    steps.push(...fly(1_000, level + 1), { capture: `level-${level}-boss-warning` });
    // The boss arrives when the warning ends.
    steps.push({ marker: BOSS_MARKER, timeoutMs: BOSS_TIMEOUT_MS });
    steps.push(...fly(4_000, level + 2), { capture: `level-${level}-boss-fight` });
    // Skipping the last Level wins the Run: Victory, where Enter would play again.
    const last = level === LEVEL_COUNT;
    steps.push(...consoleCommand("skip"), { wait: 1_500 }, { capture: last ? "victory" : `level-${level}-clear` });
    // Level Clear: the first confirm ends the count, the second continues.
    if (!last) steps.push(...guardedPresses("Enter", 2));
  }
  return steps;
}

function gameOver() {
  const steps = [...boot(), { press: "Enter" }, { marker: playMarker(1), timeoutMs: PLAY_TIMEOUT_MS }];
  // Sit still and never fire: the enemies win. Capture every 10 s until the
  // Run ends (the last captures are the Game Over and initials entry).
  for (let i = 1; i <= 12; i++) {
    steps.push({ wait: 10_000 }, { capture: `idle-${String(i * 10).padStart(3, "0")}s` });
  }
  steps.push(
    // Initials: confirm the default letters, then the Scoreboard.
    ...guardedPresses("Enter", 4),
    { wait: 1_500 },
    { capture: "after-initials" },
    ...guardedPresses("Enter", 1),
    { wait: 1_500 },
    { capture: "scoreboard" },
  );
  return steps;
}

export const scenarios = {
  "first-minute": {
    description: "Boot, Title, the first 60 s of Level 1 in play, one capture every 5 s",
    steps: firstMinute(),
  },
  "every-level": {
    description: "Turns on Developer mode, then for each Level: the Skirmish, the Boss Warning and the boss fight",
    viewport: { width: 1280, height: 720 },
    steps: everyLevel(),
  },
  "game-over": {
    description: "A Run that loses every life, then the Game Over and initials entry, and the Scoreboard",
    steps: gameOver(),
  },
  touch: {
    description: "first-minute on a phone portrait viewport with touch input",
    viewport: { width: 390, height: 844 },
    touch: true,
    steps: touchMinute(),
  },
};

const ACTIONS = ["marker", "capture", "wait", "tap", "press", "hold", "touch", "click"];
const NAME = /^[a-z0-9][a-z0-9-]*$/;
const isMs = (v) => Number.isInteger(v) && v > 0 && v <= 600_000;
const isFraction = (v) => typeof v === "number" && v >= 0 && v <= 1;
const isPoint = (p, check) => Array.isArray(p) && p.length === 2 && p.every(check);

// The problems with scenario `s` named `name`, one string each; none when valid.
export function validateScenario(name, s) {
  const problems = [];
  const bad = (msg) => problems.push(`${name}: ${msg}`);
  if (!NAME.test(name)) bad("the name must be lowercase kebab-case");
  if (s === null || typeof s !== "object") return [`${name}: not an object`];
  const extra = Object.keys(s).filter((k) => !["description", "steps", "viewport", "touch"].includes(k));
  if (extra.length > 0) bad(`unknown keys: ${extra.join(", ")}`);
  if (typeof s.description !== "string" || s.description.length === 0) bad("needs a description");
  if (s.touch !== undefined && typeof s.touch !== "boolean") bad("touch must be a boolean");
  if (s.viewport !== undefined) {
    const v = s.viewport;
    const ok = v && Object.keys(v).length === 2 && [v.width, v.height].every((n) => Number.isInteger(n) && n >= 200 && n <= 4096);
    if (!ok) bad("viewport must be { width, height }, integers in 200..4096");
  }
  if (!Array.isArray(s.steps) || s.steps.length === 0) return [...problems, `${name}: needs steps`];
  const names = new Set();
  let firstMarker = true;
  // The step number of a click no marker has confirmed yet, or 0.
  let unconfirmedClick = 0;
  s.steps.forEach((step, i) => {
    const at = (msg) => bad(`step ${i + 1}: ${msg}`);
    if (step === null || typeof step !== "object") return at("not an object");
    const actions = Object.keys(step).filter((k) => ACTIONS.includes(k));
    if (actions.length !== 1) return at(`needs exactly one of ${ACTIONS.join(", ")}`);
    const [action] = actions;
    const allowed = { marker: ["timeoutMs"], press: ["times"], hold: ["ms", "untilMs"], touch: ["ms"], click: ["from"] }[action] ?? [];
    const extraKeys = Object.keys(step).filter((k) => k !== action && !allowed.includes(k));
    if (extraKeys.length > 0) return at(`unknown keys: ${extraKeys.join(", ")}`);
    const v = step[action];
    switch (action) {
      case "marker":
        if (typeof v !== "string" || !v.startsWith("mechapilot: ")) at('a marker is a "mechapilot: " console line');
        if (!isMs(step.timeoutMs)) at("marker needs timeoutMs");
        if (firstMarker && v !== BOOT_MARKER) at(`the first marker must be "${BOOT_MARKER}"`);
        firstMarker = false;
        unconfirmedClick = 0;
        break;
      case "capture":
        if (unconfirmedClick > 0) at(`the click at step ${unconfirmedClick} needs a marker step before this capture`);
        if (typeof v !== "string" || !NAME.test(v)) at("a capture name is lowercase kebab-case");
        else if (names.has(v)) at(`capture "${v}" is not unique`);
        else names.add(v);
        break;
      case "wait":
        if (!isMs(v)) at("wait is a positive number of ms");
        break;
      case "tap":
        if (v !== "centre") at('tap is "centre"');
        break;
      case "press":
        if (typeof v !== "string" || v.length === 0) at("press needs a key");
        if (step.times !== undefined && !(Number.isInteger(step.times) && step.times >= 1 && step.times <= 20)) at("times is 1..20");
        break;
      case "hold":
        if (!Array.isArray(v) || v.length === 0 || !v.every((k) => typeof k === "string" && k.length > 0)) at("hold needs keys");
        if (isMs(step.ms) === isMs(step.untilMs) || Object.keys(step).length !== 2) at("hold needs ms or untilMs, not both");
        if (step.untilMs !== undefined && firstMarker) at("untilMs counts from a marker: put a marker step first");
        break;
      case "touch":
        if (s.touch !== true) at("touch steps need a touch scenario");
        if (!Array.isArray(v) || v.length === 0 || v.length > 5 || !v.every((p) => isPoint(p, isFraction))) at("touch needs 1..5 [fx, fy] canvas fractions");
        if (!isMs(step.ms)) at("touch needs ms");
        break;
      case "click":
        if (!isPoint(v, Number.isFinite)) at("click needs [x, y] UI pixels");
        if (!isPoint(step.from, isFraction)) at("click needs from: [ax, ay] canvas fractions");
        unconfirmedClick = i + 1;
        break;
    }
  });
  if (unconfirmedClick > 0) bad(`the click at step ${unconfirmedClick} needs a marker step after it`);
  if (names.size === 0) bad("needs at least one capture");
  if (firstMarker) bad("needs a marker step");
  return problems;
}
