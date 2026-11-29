---
name: game-design
description: Diagnose why Mecha Fighter is or is not fun and turn the diagnosis into ranked, testable ready-for-agent issues. It applies arcade-shooter design lenses (core loop, verbs, risk and reward, pacing, variety, mastery, juice, readability, onboarding) with the Time Pilot and Jet Lancer references. Use when asked to make the game more fun or better, plan the next gameplay feature, or review a design idea.
---

# Game design

Fun is a set of answerable questions. Look at each **lens** with evidence, find the biggest gaps, and turn each one into a proposal small enough for one PR, with a number it must move.

## Steps

1. **Gather evidence.** Collect all three:
   - a `game-feel` report on `origin/main`;
   - a `playtest` contact sheet of `first-minute` and `every-level`;
   - the design sources: issue #73 (the 1.0 spec), `GLOSSARY.md`, `godot/levels/level_*.json`, and the Jet Lancer research (`git show origin/research/jet-lancer:docs/research/jet-lancer.md`).

   If a skill's tooling is missing, say which and continue with what exists. Done when you have opened every source that exists and listed the missing ones.
2. **Apply every lens.** For every lens in [LENSES.md](LENSES.md), write:
   - the evidence (a metric, a frame or a data field);
   - a verdict: `strong`, `weak` or `missing`;
   - the gap, in one sentence about the player's experience.

   Done when every lens has all three. A lens with no evidence gets the verdict `unknown`, plus the measurement that would settle it.
3. **Propose.** For the `weak` and `missing` lenses, draft proposals. Each proposal names:
   - **the change**, from the player's side: what they see, do and feel;
   - **the lens** it fixes;
   - **the metric** it must move, with its band from `game-feel`'s BANDS.md, or a new metric with its definition;
   - **the cost**: data only, behaviour, a new system or new content.

   Prefer deepening a verb the player already has over adding a system. Rank the proposals by fun gained per cost. Keep at most 5 per pass.
4. **Check for duplicates.** Search open issues (`gh issue list --state open`) for each proposal. #106 to #109 (Deck, Evade, Contrails, the boss rename) and the readability work (#135, #138) already exist. Re-rank or extend an existing issue instead of filing a second copy.
5. **File.** Create one `ready-for-agent` issue per proposal. Use the delivery format in `AGENTS.md`: every acceptance criterion ends with exactly one check reference in backticks. At least one criterion is a feel test asserting the metric's band, for example `` `test:test_level_1_dead_air_within_band` ``. Done when every proposal has an issue with a measurable criterion.
6. **Report.** Give the lens table (lens, verdict, evidence, gap), then the ranked proposals with links to their issues.

## Rules

- Mecha Fighter's identity is fixed by issue #73: a Time Pilot remix with mechs, a 2.5D side view, gravity-arc shots, armor and lives, 6 Levels each with a boss, and every input device. Every proposal serves that identity. A proposal that changes it goes to the owner as a question, not an issue.
- Steal mechanics, not content. Take the idea behind a reference mechanic (squadron formations, a rescue pickup, a risky dodge) and express it with Mecha Fighter's own names, art and rules.
- Every proposal works on touch, keyboard, keyboard and mouse, and gamepad. Name the input for each.
