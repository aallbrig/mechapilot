// A short scenario for tests/shell/test_playtest, played against a stand-in
// page (no Godot export) and held to the real validator. Three capture steps.
export const scenarios = {
  "stand-in": {
    description: "Boot, a key press, a held key",
    steps: [
      { marker: "mechapilot: boot ok", timeoutMs: 20_000 },
      { capture: "boot" },
      { press: "Enter" },
      { marker: "mechapilot: level 1 in play", timeoutMs: 10_000 },
      { capture: "in-play" },
      { hold: ["Space"], untilMs: 600 },
      { capture: "after-hold" },
    ],
  },
  // A Developer console command as every-level runs one: the click, then the
  // marker the game prints when the command is applied.
  "console-click": {
    description: "Click a console button and wait for the game's proof",
    steps: [
      { marker: "mechapilot: boot ok", timeoutMs: 20_000 },
      { click: [100, 100], from: [0, 0] },
      { marker: "mechapilot: dev command FILL_BOSS_GAUGE applied", timeoutMs: 3_000 },
      { capture: "after-click" },
    ],
  },
};
