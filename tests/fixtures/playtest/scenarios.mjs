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
};
