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
  // A Developer console command as every-level runs one: open the console,
  // press the command's key, wait for the marker the game prints when the
  // command is applied.
  "console-command": {
    description: "Run a console command by its key and wait for the game's proof",
    steps: [
      { marker: "mechapilot: boot ok", timeoutMs: 20_000 },
      { press: "Backquote" },
      { command: "FILL_BOSS_GAUGE" },
      { marker: "mechapilot: dev command FILL_BOSS_GAUGE applied", timeoutMs: 3_000 },
      { capture: "after-command" },
    ],
  },
  // The same key with the console closed: the game ignores it.
  "closed-console-command": {
    description: "Press a command's key with the console closed",
    steps: [
      { marker: "mechapilot: boot ok", timeoutMs: 20_000 },
      { command: "FILL_BOSS_GAUGE" },
      { marker: "mechapilot: dev command FILL_BOSS_GAUGE applied", timeoutMs: 3_000 },
      { capture: "after-command" },
    ],
  },
};
