// Scenarios the validator must refuse (tests/shell/test_playtest), one fault each.
export const scenarios = {
  "no-captures": {
    description: "never captures",
    steps: [{ marker: "mechapilot: boot ok", timeoutMs: 1_000 }],
  },
  "duplicate-capture": {
    description: "two frames, one name",
    steps: [{ marker: "mechapilot: boot ok", timeoutMs: 1_000 }, { capture: "a" }, { capture: "a" }],
  },
  "two-actions": {
    description: "a step that does two things",
    steps: [{ marker: "mechapilot: boot ok", timeoutMs: 1_000 }, { capture: "a", wait: 10 }],
  },
  "unconfirmed-command": {
    description: "a command captured before its marker proves it applied",
    steps: [{ marker: "mechapilot: boot ok", timeoutMs: 1_000 }, { command: "FILL_BOSS_GAUGE" }, { capture: "a" }],
  },
  "wrong-command-marker": {
    description: "a command followed by some other marker",
    steps: [
      { marker: "mechapilot: boot ok", timeoutMs: 1_000 },
      { command: "SKIP_LEVEL" },
      { marker: "mechapilot: boss ", timeoutMs: 1_000 },
      { capture: "a" },
    ],
  },
  "digit-press": {
    description: "a console command run by a plain key press, past the marker rule",
    steps: [{ marker: "mechapilot: boot ok", timeoutMs: 1_000 }, { press: "Digit3" }, { capture: "a" }],
  },
  "touch-on-desktop": {
    description: "a touch step outside a touch scenario",
    steps: [{ marker: "mechapilot: boot ok", timeoutMs: 1_000 }, { touch: [[0.5, 0.5]], ms: 100 }, { capture: "a" }],
  },
};
