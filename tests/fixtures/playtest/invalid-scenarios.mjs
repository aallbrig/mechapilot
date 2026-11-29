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
  "unconfirmed-click": {
    description: "a click captured before any marker proves it landed",
    steps: [{ marker: "mechapilot: boot ok", timeoutMs: 1_000 }, { click: [10, 10], from: [0, 0] }, { capture: "a" }],
  },
  "touch-on-desktop": {
    description: "a touch step outside a touch scenario",
    steps: [{ marker: "mechapilot: boot ok", timeoutMs: 1_000 }, { touch: [[0.5, 0.5]], ms: 100 }, { capture: "a" }],
  },
};
