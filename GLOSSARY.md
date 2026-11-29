# Mecha Fighter

A 3D arcade shooter in the spirit of Time Pilot, played in the browser, plus the sites and workflow that ship it.

## Game

**Game Event**:
A named, game-level occurrence (e.g. player died, enemy killed, game state changed) that any part of the game may announce or react to.
_Avoid_: message, notification, callback

**Game State**:
The phase the game is in: Boot, Title, Level Intro, Skirmish, Boss Warning, Boss Fight, Level Clear, Paused, Game Over, Victory or Scoreboard. Only the four phases of play (Level Intro to Boss Fight) can be Paused.
_Avoid_: screen, mode, Menu (now the Title), Gameplay (now the phases of play)

**Run**:
One attempt at the game: the six Levels in order, starting with 3 lives, ending at Game Over or Victory. Its score, kills and time become a Scoreboard entry.
_Avoid_: game, session, playthrough

**Level**:
One stage of a Run, defined by a Level file (`levels/level_N.json`): its sky, enemy roster, spawn ramp, Boss Gauge threshold and Boss. It plays as Level Intro, Skirmish, Boss Warning, Boss Fight and Level Clear.
_Avoid_: stage, wave, mission

**Skirmish**:
The part of a Level before the Boss: enemies spawn from the Level's roster and their points fill the Boss Gauge.
_Avoid_: wave (a wave is a group of enemies spawned together inside the Skirmish)

**Squadron**:
A group of 3 to 6 enemies that enters the Skirmish together in a formation (V, line or echelon) behind a leader marked with a ring, flies one shared path, then breaks apart into their own flight. Shooting down every member pays the squadron-clear bonus: the members' points again. Each Level file defines its Squadrons.
_Avoid_: formation (the shape a Squadron flies), flight, group, wave (a wave is spawned together but flies apart from the start)

**Boss**:
The large enemy that ends each Level, with a health pool, phases and telegraphed attacks. Defeating it clears the Level; defeating Level 6's Boss is Victory.
_Avoid_: mothership, end enemy

**Boss Gauge**:
The meter of points earned from kills in the current Level's Skirmish. When it reaches the Level's threshold, the Boss Warning starts and then the Boss enters. Losing a life does not empty it.
_Avoid_: boss bar (that is the Boss's health bar), progress

**Mid-Level Event**:
The one set-piece each Level stages when its Boss Gauge first crosses half, announced with a banner and a sting and defined in the Level file: a supply convoy (Dawn), lightning (Storm), the Ace duel (Sunset), searchlights and stealth drones (Night), a squadron rush (Stratosphere) or a debris field (Orbit). Meeting its objective in time scores its bonus. A Boss Gauge filled during it waits for it to end.
_Avoid_: mini-boss, random event, wave (a wave is a group of enemies spawned together)

**Hazard**:
A mid-Level event's telegraphed strip (a lightning bolt or a debris lane) that hits the player and enemies alike. It flashes for at least the minimum telegraph time before it strikes. An enemy it destroys pays its base points, with no combo and no Boss Gauge.
_Avoid_: trap, environmental damage

**Ace**:
The named elite fighter of the Sunset Level's mid-Level event: it circles, flashes its guns, then fires a burst or dives, has a health bar, and leaves when its time is up. Shooting it down scores the event's bonus.
_Avoid_: mini-boss, elite (on its own)

**Armor**:
The player mech's health, 0 to 100. Hits take Armor by source; at 0 the player loses a life and respawns at full Armor.
_Avoid_: health, HP, shield

**Repair Kit**:
A pickup that restores 30 Armor when the player flies through it. Kills sometimes drop one and a Boss always does.
_Avoid_: health pack, powerup

**Bonus Life**:
The single extra life awarded once per Run when the score first reaches 100,000.
_Avoid_: extra life, 1UP

**Evade**:
The player's dodge: a short burst along the stick (or the mech's facing) that ignores every hit for 0.35 s, then needs 1 s to recharge, shown as a ring on the mech. Bound to Shift, the right mouse button, LB or RB, and the on-screen EVADE button.
_Avoid_: dash, dodge roll, boost

**Perfect Evade**:
An Evade that refuses an attack (a bullet, bomb, missile or boss attack, never a ram) which would have landed. It doubles the mech's fire rate for 1 s and adds one step to a Combo that is still running, with a brief slow-motion beat and a flash. One per Evade.
_Avoid_: counter, parry, graze (a near miss, scored separately)

**Combo**:
The score multiplier (x1 to x8) that rises with each kill made within 2.5 s of the last, and resets after 2.5 s without a kill, Graze or Perfect Evade, or when the player takes damage. A Perfect Evade adds a step to a running Combo. The HUD shows its timer draining under the score.
_Avoid_: streak, chain

**Graze**:
An enemy projectile or body that passes within 1.5 units of the mech's edge without touching it, while the mech is neither invulnerable nor destroyed. It scores 50 points and refills the Combo timer.
_Avoid_: near miss, close call (except as the feel metric's name)

**Point Blank**:
A shot kill made with the enemy within 6 units of the mech. It scores x1.5 points, before the Combo.
_Avoid_: close kill

**Intel**:
The codex of enemies, Bosses and mid-Level events. An entry shows "???" until it is first encountered in play, and stays unlocked.
_Avoid_: bestiary, encyclopedia

**Play Sphere**:
The bounded region of space where play happens; things leaving it are out of play.
_Avoid_: arena, play area, bounds

**Scoreboard**:
The top 10 past Runs, each recorded with the player's three initials, score, Level reached and time. Local to the player's browser for now.
_Avoid_: leaderboard (reserved for a future internet-accessible version), high scores

**Juice**:
The feedback that makes every action feel good: hit-stop, screen shake, flashes, particles, pop-ups, rumble, sound and music. It only reacts to Game Events and never changes the rules. Reduced motion turns off its shake, hit-stop and flashing.
_Avoid_: polish, game feel (as a code name), effects

**Hit-stop**:
The brief near-freeze of game time (about 40 ms) when a kill lands, so the hit reads.
_Avoid_: freeze frame, hit pause

**Audio Unlock**:
The player's first press (a key, a click, a touch or the Boot screen's tap). Browsers block audio until a user gesture, so no sound or music plays before it.
_Avoid_: audio start, unmute

## Web presence

**Game Site**:
Where the game itself is played: game.mechafighter.com.
_Avoid_: webgl site, app

**Marketing Site**:
The page at mechafighter.com that tells a player why they would want to play, and sends them to the Game Site.
_Avoid_: landing page, homepage

**QA Environment**:
The pre-release copy of the sites, updated on every merge to main. Also called Staging.
_Avoid_: preview

**Production**:
The public mechafighter.com and game.mechafighter.com, updated only by a Deploy.
_Avoid_: live, prod site

**LAN Preview**:
The legacy site, the Marketing Site and the game, served over HTTPS from a developer's machine to devices on the same local network (`task lan:up`), so they can be tried on a phone. Nothing is deployed, so it is not an environment.
_Avoid_: bare "preview" (ambiguous with the QA Environment), local QA

## Workflow

**Agent Loop**:
A Claude session that checks Production, resumes or claims ready-for-agent work for its machine, and delivers it into main autonomously, shutting itself off when no work remains.
_Avoid_: build loop

**Supervisor**:
The token-free watcher that starts the Agent Loop when work exists, revives it when it stalls, and restarts it before its context grows too large.
_Avoid_: daemon, watchdog

**Release**:
A `vX.Y.Z` tag on main plus its GitHub Release (site and game bundles, manifest, checksums), made automatically for every main commit whose ci is green. A release changes nothing on its own; Production changes only on a Deploy.
_Avoid_: build, version (as a noun for the artifacts)

**Deploy**:
The one human button (Actions, deploy) that puts a Release on Production, with checks before and after and an automatic rollback. Deploying an older Release is a rollback.
_Avoid_: ship, push to prod

**Provably Complete**:
An issue whose acceptance criteria are all demonstrated by the verification stack, so it may merge into main without a human.
_Avoid_: done, finished
