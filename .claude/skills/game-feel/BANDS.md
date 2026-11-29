# Feel bands

Target bands for an arcade aerial shooter in the Time Pilot mould: a sky that is never empty, constant low-grade threat, short tension spikes, and a boss after one to two minutes of Skirmish. `kills_per_min`, `skirmish_s` and each Level's Boss Gauge threshold are coupled: retuning one moves the others, so retune them together. They are opinionated starting values, set on 2026-11-28 before any measurement. Retune each one with a reason (see SKILL.md).

"On screen" means inside the gameplay camera's view frustum. "Skirmish" is the part of a Level before the Boss Warning.

| Metric | Definition | Band |
| --- | --- | --- |
| `dead_air_share` | Share of Skirmish time with no enemy on screen | ≤ 5% |
| `dead_air_longest_s` | Longest stretch with no enemy on screen, in seconds | ≤ 2.0 |
| `first_contact_s` | Seconds from the start of the Skirmish to the first enemy on screen | ≤ 2.0 |
| `enemies_on_screen_p50` | Median number of enemies on screen during the Skirmish | L1 ≥ 3, rising by about 1 per Level, so L6 ≥ 8 |
| `hostile_shots_on_screen_p50` | Median number of enemy projectiles on screen | L1 ≥ 1, L6 ≥ 4 |
| `kills_per_min` | Shot kills per minute of Skirmish | 20 to 45 |
| `shots_per_kill` | Player shots fired per shot kill | 2 to 8 |
| `close_calls_per_min` | Enemy projectiles or bodies passing within 1.5 units of the mech without hitting | ≥ 4 |
| `damage_events_per_min` | Times the player was hit | 0.5 to 4 |
| `skirmish_s` | Seconds from the start of the Skirmish to the Boss Warning | 60 to 120 |
| `boss_fight_s` | Seconds from the Boss Warning to the boss's defeat | 25 to 75 |
| `gauge_flat_longest_s` | Longest stretch in which the Boss Gauge did not rise | ≤ 10 |
| `kinds_seen_by_half` | Distinct enemy kinds seen by the halfway point of the Skirmish, out of the Level's roster | the whole roster |
| `untelegraphed_hits` | Hits on the player with no telegraph shown at least 0.3 s before | 0 |
