# Lenses

Apply every lens on every pass. Each one asks a question, says what evidence answers it, and lists **reference moves**: mechanics from the genre that answer the question well. A move is a starting idea, not a prescription; express it in Mecha Fighter's own terms.

## 1. Core loop

**Question:** in any 10 seconds of play, does the player sense a threat, choose a target, act, see a payoff, and feel the next threat coming?

**Evidence:** `first-minute` frames every 5 s; `dead_air_share`; `kills_per_min`.

**Reference moves:**
- Time Pilot keeps the sky full: enemies stream in from every side, so a target is always one turn away.
- Squadrons that arrive in formation and break apart make one decision about many targets.

## 2. Verbs

**Question:** how many meaningful actions does the player have, and does each one have a reason to be used, not just a button?

**Evidence:** the input map; how much each action is used in the autopilot and playtest; whether any action has a cooldown, a cost or a risk.

**Reference moves:**
- Jet Lancer's dodge: brief invulnerability, with a reward for a perfect dodge (#107).
- A charged or alternate shot that trades fire rate for power.
- A short boost that trades control for speed.
- Using the deck as a weapon by luring enemies into it (#106).

## 3. Risk and reward

**Question:** does playing dangerously pay more than playing safely?

**Evidence:** how scoring and combo work (`RunLedger`, `RunRules`); `close_calls_per_min`; whether score depends on distance, speed or exposure.

**Reference moves:**
- A point-blank multiplier.
- Rewarding close calls ("graze").
- A combo that decays, so the player is pushed back into danger.
- A rescue pickup that drifts through danger for a bonus. Time Pilot's parachutists did this.
- Squadron-clear bonuses for killing a whole formation.

## 4. Pacing

**Question:** does each Level have a tension curve (build, spike, release), and does the run as a whole escalate?

**Evidence:** the `game-feel` curves for `skirmish_s`, `boss_fight_s`, `gauge_flat_longest_s` and `enemies_on_screen_p50` by Level; the level JSON's `wave_interval` and `limit_*` fields.

**Reference moves:**
- A wave → breather → bigger wave rhythm.
- A mini-event midway through the Level: an ace pilot, a supply convoy, a sudden squall.
- A boss that changes phase visibly.
- A short victory beat before the next Level.

## 5. Variety

**Question:** does each Level introduce something the player has not handled before, and do enemy kinds differ in how they must be fought, not only in their stats?

**Evidence:** the roster per Level; `kinds_seen_by_half`; each enemy's steering and attack, read in `enemy_profile.gd` and `enemy_steering.gd`.

**Reference moves:**
- One new enemy behaviour per Level, taught alone before it is mixed in.
- Enemy roles: a chaser, a sniper that keeps its distance, a kamikaze, a shield-bearer, a carrier that spawns others.
- Level hazards tied to the sky: storm lightning, sun glare, night searchlights, orbital debris.

## 6. Mastery

**Question:** is there a skill ceiling? Can an expert score twice what a novice does, through understanding rather than grinding?

**Evidence:** the score spread between autopilot modes; whether the scoring rules reward routing, timing or style; whether bosses have learnable patterns.

**Reference moves:**
- Bosses whose attacks are readable and patterned, so a skilled player never gets hit.
- Score systems with depth: a combo, a grade per Level, a time bonus.
- A clear rank at the end of each Level.

## 7. Juice

**Question:** does every action and every hit feel physical: anticipation, impact, aftermath?

**Evidence:** the `playtest` video; the #102 feedback catalogue (hit-stop, shake, explosions, rumble, sounds); whether firing, hitting, killing, taking damage, picking up and clearing a Level each have sight, sound and haptics.

**Reference moves:**
- Muzzle flash and recoil.
- A hit flash on the enemy.
- Debris that keeps the craft's momentum.
- A punchy score popup at the kill.
- Contrails (#108).
- A slow-motion beat on the boss's kill.
- A screen flash that matches the colour of the Level.

## 8. Readability

**Question:** can a first-time player always tell where they are, what will hurt them, and what they can shoot?

**Evidence:** the readability captures (#135, #138); `untelegraphed_hits`; the `playtest` frames on a phone-sized viewport.

**Reference moves:**
- One silhouette language for "hostile".
- A telegraph before every attack.
- Off-screen threat indicators at the screen edge.
- Enemy bullets that contrast with every sky.

## 9. Onboarding

**Question:** within 30 seconds, does a new player know how to move, shoot and what the goal is, without reading?

**Evidence:** the `first-minute` frames; the tutorial prompts (#75); the Boss Gauge's visibility and meaning.

**Reference moves:**
- Teach by situation: the first enemy approaches slowly and head-on.
- Show the goal as a meter that fills visibly with each kill.
- Celebrate the first kill.
