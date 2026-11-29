class_name RunLedger
extends RefCounted
## The Run's accounts (#73): score, the combo multiplier, Armor and
## invulnerability, lives and the one-time bonus life, kills, accuracy and Run
## time. It reacts to reported facts on the bus; LevelProgression calls its
## lifecycle methods (start_run, start_level, respawn, award_boss, close_level)
## so the order of Run-level steps never depends on signal order.
##
## Listens: flow.game_state_changed, player.player_fired, player.player_hit,
## player.repair_collected, player.graze_reported, player.evade_started,
## player.hit_evaded, enemy.enemy_hit,
## enemy.kill_range_reported, enemy.enemy_destroyed, enemy.enemy_left_play_sphere,
## enemy.squadron_member_spawned, boss.boss_hit, mid_event.ace_hit (a hit on
## the Ace counts toward accuracy, #146) and mid_event.mid_event_ended (its
## bonus scores, without combo or Boss Gauge).
## Announces: run.kill_scored, run.point_blank_scored, run.graze_scored,
## run.score_changed, run.combo_changed, run.combo_timer_changed,
## run.squadron_cleared, player.perfect_evade,
## player.armor_changed, player.invulnerability_started,
## player.invulnerability_ended, player.player_destroyed, player.life_lost,
## player.lives_changed and player.bonus_life_awarded.
##
## Rules: only shot kills score (a crash scores 0), and only in timed phases
## (GameState.is_timed) while the player is not down. Hits are ignored while
## invulnerable, while down, and outside timed phases. Damage resets the combo.
##
## Squadrons (#143): when every member of a Squadron falls to a scoring shot
## kill, the ledger adds RunRules.squadron_bonus() of the members' base points
## (once; no combo, and not into the Boss Gauge) and announces squadron_cleared
## at the last kill. A member that escapes the Play Sphere, crashes, or dies
## without scoring spoils its squadron's bonus. A new Level forgets them all.
##
## Risk pays (#144): a shot kill whose kill_range_reported (the one just before
## its enemy_destroyed) is within RunRules.POINT_BLANK_RANGE scores the
## point-blank bonus. A graze scores RunRules.GRAZE_POINTS and refills the
## combo timer, only in timed phases while the player is neither down nor
## invulnerable. The combo timer is announced on every refill, on every tick
## while it drains, and as 0 when it resets.
##
## Perfect Evade (#107): the first attack (RunRules.is_attack) an Evade refuses
## (player.hit_evaded after player.evade_started) is a Perfect Evade in timed
## phases while the player is not down; body contact never is. A running combo
## gains RunRules.PERFECT_EVADE_COMBO_STEPS (capped) and its window restarts; an
## expired one starts again at x1, as a kill's would; either way the combo
## timer refills (_refill_combo, so the HUD bar fills at once). Then
## perfect_evade announces the overdrive. One Perfect Evade per Evade. Grazes
## still score during an Evade (its invulnerability is the mech's, not this
## ledger's); a shot that reaches the mech is spent by the touch and never
## grazes, so one shot earns a Perfect Evade or a graze, never both.
##
## Developer commands (#116, through DevCommands): developer invulnerability
## (hits are ignored while it is on, and a Run started with it on is
## dev-assisted), award_points(), restore_armor() and award_life(). Any of them
## marks the Run dev-assisted; its summary carries the mark.


## One Squadron's account: its size, the base points of the members shot so
## far, and how many of them.
class SquadronAccount:
	extends RefCounted

	var size: int = 0
	var killed: int = 0
	var points: int = 0


var _events: EventBus
var _phase: GameState.Phase = GameState.Phase.BOOT
var _score: int = 0
var _lives: int = RunRules.START_LIVES
var _armor: int = RunRules.MAX_ARMOR
var _bonus_awarded: bool = false
var _down: bool = false
var _invulnerable_left: float = 0.0
var _multiplier: int = 1
var _combo_left: float = 0.0
## The enemy and range of the last kill_range_reported (-1: none pending).
var _range_enemy_id: int = -1
var _range: float = -1.0
var _run_time: float = 0.0
var _run_kills: int = 0
var _level_number: int = 1
var _level_kills: int = 0
var _level_shots: int = 0
var _level_hits: int = 0
var _level_life_lost: bool = false
var _dev_invulnerable: bool = false
var _dev_assisted: bool = false
## Squadrons in the air: squadron id -> account, and enemy id -> squadron id.
## A spoiled squadron's account is dropped; its members stay mapped to it.
var _squadrons: Dictionary[int, SquadronAccount] = {}
var _squadron_of: Dictionary[int, int] = {}
## The current Evade may still earn its one Perfect Evade.
var _perfect_armed: bool = false


func _init(events: EventBus) -> void:
	_events = events
	var subscribed: Array[int] = [
		_events.flow.game_state_changed.connect(_on_game_state_changed),
		_events.player.player_fired.connect(_on_player_fired),
		_events.player.player_hit.connect(_on_player_hit),
		_events.player.repair_collected.connect(_on_repair_collected),
		_events.player.graze_reported.connect(_on_graze_reported),
		_events.player.evade_started.connect(_on_evade_started),
		_events.player.hit_evaded.connect(_on_hit_evaded),
		_events.enemy.enemy_hit.connect(_on_enemy_hit),
		_events.enemy.kill_range_reported.connect(_on_kill_range_reported),
		_events.enemy.enemy_destroyed.connect(_on_enemy_destroyed),
		_events.enemy.enemy_left_play_sphere.connect(_on_enemy_left_play_sphere),
		_events.enemy.squadron_member_spawned.connect(_on_squadron_member_spawned),
		_events.boss.boss_hit.connect(_on_boss_hit),
		_events.mid_event.ace_hit.connect(_on_ace_hit),
		_events.mid_event.mid_event_ended.connect(_on_mid_event_ended),
	]
	Subscriptions.require_ok("RunLedger", subscribed)


## Resets every account for a new Run and announces the starting values.
func start_run() -> void:
	_score = 0
	_lives = RunRules.START_LIVES
	_armor = RunRules.MAX_ARMOR
	_bonus_awarded = false
	_down = false
	_invulnerable_left = 0.0
	_multiplier = 1
	_combo_left = 0.0
	_range_enemy_id = -1
	_run_time = 0.0
	_run_kills = 0
	_dev_assisted = _dev_invulnerable
	start_level(1)
	_events.run.announce_score_changed(_score, 0)
	_events.run.announce_combo_changed(_multiplier)
	_events.run.announce_combo_timer_changed(0.0, RunRules.COMBO_WINDOW)
	_events.player.announce_armor_changed(_armor, RunRules.MAX_ARMOR, 0)
	_events.player.announce_lives_changed(_lives)


## Starts the per-Level accounts (kills, shots, hits, the no-death flag).
func start_level(level_number: int) -> void:
	_level_number = level_number
	_level_kills = 0
	_level_shots = 0
	_level_hits = 0
	_level_life_lost = false
	_squadrons.clear()
	_squadron_of.clear()


## Brings the player back at full Armor with the respawn invulnerability.
## Does nothing unless the player is down with a life left.
func respawn() -> void:
	if not _down or _lives <= 0:
		return
	_down = false
	var delta: int = RunRules.MAX_ARMOR - _armor
	_armor = RunRules.MAX_ARMOR
	_events.player.announce_armor_changed(_armor, RunRules.MAX_ARMOR, delta)
	_start_invulnerability(RunRules.RESPAWN_INVULNERABILITY)


## Adds the boss score for the current Level (5,000 times the Level number).
func award_boss() -> void:
	_add_points(RunRules.boss_points(_level_number))


## Closes the current Level: adds the Level Clear bonus to the score and
## returns the tally (the caller announces it).
func close_level() -> LevelTally:
	var armor_points: int = (0 if _down else _armor) * RunRules.ARMOR_BONUS_PER_POINT
	var no_death_points: int = 0 if _level_life_lost else RunRules.NO_DEATH_BONUS
	var tally: LevelTally = LevelTally.new(
		_level_number, _level_kills, _level_shots, _level_hits, armor_points, no_death_points
	)
	_add_points(tally.bonus_total())
	return tally


## The Run's summary so far.
func summary(victory: bool) -> RunSummary:
	var made: RunSummary = RunSummary.new(_score, _level_number, _run_time, _run_kills, victory)
	made.dev_assisted = _dev_assisted
	return made


## Turns developer invulnerability on or off and returns the new state. While
## it is on a hit does no damage (it still opens the hit window). Turning it
## on marks the Run dev-assisted (and every Run started while it stays on).
func toggle_dev_invulnerability() -> bool:
	_dev_invulnerable = not _dev_invulnerable
	if _dev_invulnerable:
		mark_dev_assisted()
	return _dev_invulnerable


## Marks the Run dev-assisted until the next start_run().
func mark_dev_assisted() -> void:
	_dev_assisted = true


## True when a developer command changed this Run.
func is_dev_assisted() -> bool:
	return _dev_assisted


## Adds `points` to the score as any award does (the bonus life included),
## without touching the combo or the Boss Gauge. Marks the Run dev-assisted.
func award_points(points: int) -> void:
	if points <= 0:
		return
	mark_dev_assisted()
	_add_points(points)


## Repairs the mech to full Armor, as a Repair Kit does, at any Armor. Returns
## false (and changes nothing) while the player is down or already at full Armor.
## Marks the Run dev-assisted when it repairs.
func restore_armor() -> bool:
	if _down or _armor >= RunRules.MAX_ARMOR:
		return false
	mark_dev_assisted()
	var before: int = _armor
	_armor = RunRules.MAX_ARMOR
	_events.player.announce_armor_changed(_armor, RunRules.MAX_ARMOR, _armor - before)
	return true


## Gives one extra life (not the one-time bonus life). Marks the Run dev-assisted.
func award_life() -> void:
	mark_dev_assisted()
	_lives += 1
	_events.player.announce_lives_changed(_lives)


## Advances the combo window, invulnerability and Run time by `delta` seconds.
## Nothing advances while paused; Run time advances only in timed phases.
func tick(delta: float) -> void:
	if _phase == GameState.Phase.PAUSED or delta <= 0.0:
		return
	if GameState.is_timed(_phase):
		_run_time += delta
	if _combo_left > 0.0:
		_combo_left -= delta
		if _combo_left <= 0.0:
			_combo_left = 0.0
			_events.run.announce_combo_timer_changed(0.0, RunRules.COMBO_WINDOW)
			_reset_combo()
		else:
			_events.run.announce_combo_timer_changed(_combo_left, RunRules.COMBO_WINDOW)
	if _invulnerable_left > 0.0:
		_invulnerable_left -= delta
		if _invulnerable_left <= 0.0:
			_invulnerable_left = 0.0
			_events.player.announce_invulnerability_ended()


func score() -> int:
	return _score


func lives() -> int:
	return _lives


func armor() -> int:
	return _armor


## The current combo multiplier, 1 to RunRules.COMBO_MAX_MULTIPLIER.
func multiplier() -> int:
	return _multiplier


## True between losing a life and respawning (or for good, at 0 lives).
func is_down() -> bool:
	return _down


func is_invulnerable() -> bool:
	return _invulnerable_left > 0.0


## Seconds of Run time (timed phases only).
func run_time() -> float:
	return _run_time


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	_phase = to


func _on_player_fired(_origin: Vector3, _direction: Vector3) -> void:
	if GameState.is_timed(_phase) and not _down:
		_level_shots += 1


func _on_enemy_hit(_enemy_id: int, _position: Vector3) -> void:
	if GameState.is_timed(_phase):
		_level_hits += 1


func _on_boss_hit(_damage: int, _position: Vector3) -> void:
	if GameState.is_timed(_phase):
		_level_hits += 1


func _on_ace_hit(_damage: int, _position: Vector3) -> void:
	if GameState.is_timed(_phase):
		_level_hits += 1


## A mid-Level event's bonus (#146) scores as any award does (the bonus life
## included), without touching the combo or the Boss Gauge.
func _on_mid_event_ended(_kind: MidEvent.Kind, _succeeded: bool, bonus: int) -> void:
	if GameState.is_timed(_phase):
		_add_points(bonus)


func _on_enemy_destroyed(
	enemy_id: int, kind: EnemyKind.Kind, position: Vector3, cause: DestroyCause.Cause
) -> void:
	var distance: float = _range if enemy_id == _range_enemy_id else -1.0
	_range_enemy_id = -1
	if cause != DestroyCause.Cause.SHOT or not GameState.is_timed(_phase) or _down:
		_spoil_squadron(enemy_id)
		# A hazard kill (#146) pays the enemy's base points, with no combo and
		# no Boss Gauge (it announces no kill_scored), so luring is worth it.
		if cause == DestroyCause.Cause.HAZARD and GameState.is_timed(_phase) and not _down:
			_add_points(RunRules.kill_points(kind))
		return
	_run_kills += 1
	_level_kills += 1
	var before: int = _multiplier
	_multiplier = mini(_multiplier + 1, RunRules.COMBO_MAX_MULTIPLIER) if _combo_left > 0.0 else 1
	_refill_combo()
	if _multiplier != before:
		_events.run.announce_combo_changed(_multiplier)
	var base: int = RunRules.ranged_kill_points(kind, distance)
	var points: int = base * _multiplier
	_events.run.announce_kill_scored(points, _multiplier, position)
	if RunRules.is_point_blank(distance):
		var bonus: int = (base - RunRules.kill_points(kind)) * _multiplier
		_events.run.announce_point_blank_scored(bonus, position)
	_add_points(points)
	_count_squadron_kill(enemy_id, kind, position)


func _on_squadron_member_spawned(enemy_id: int, squadron_id: int, size: int, _leader: bool) -> void:
	if squadron_id == 0 or _squadron_of.has(enemy_id):
		return
	_squadron_of[enemy_id] = squadron_id
	if not _squadrons.has(squadron_id):
		var account: SquadronAccount = SquadronAccount.new()
		account.size = size
		_squadrons[squadron_id] = account


func _on_enemy_left_play_sphere(enemy_id: int) -> void:
	_spoil_squadron(enemy_id)


## A member fell without scoring (or escaped): its squadron pays no bonus.
func _spoil_squadron(enemy_id: int) -> void:
	if _squadron_of.has(enemy_id):
		var _dropped: bool = _squadrons.erase(_squadron_of[enemy_id])


## A member's scoring kill; the last one pays the squadron-clear bonus.
func _count_squadron_kill(enemy_id: int, kind: EnemyKind.Kind, position: Vector3) -> void:
	if not _squadron_of.has(enemy_id):
		return
	var squadron_id: int = _squadron_of[enemy_id]
	# Counted once: a repeated report of this enemy finds no squadron.
	var _forgotten: bool = _squadron_of.erase(enemy_id)
	if not _squadrons.has(squadron_id):
		return
	var account: SquadronAccount = _squadrons[squadron_id]
	account.killed += 1
	account.points += RunRules.kill_points(kind)
	if account.killed < account.size:
		return
	var _closed: bool = _squadrons.erase(squadron_id)
	var bonus: int = RunRules.squadron_bonus(account.points)
	_add_points(bonus)
	_events.run.announce_squadron_cleared(squadron_id, bonus, position)


func _on_kill_range_reported(enemy_id: int, distance: float) -> void:
	_range_enemy_id = enemy_id
	_range = distance


func _on_graze_reported(position: Vector3) -> void:
	if not GameState.is_timed(_phase) or _down or _invulnerable_left > 0.0:
		return
	_refill_combo()
	_events.run.announce_graze_scored(RunRules.GRAZE_POINTS, position)
	_add_points(RunRules.GRAZE_POINTS)


func _on_player_hit(source: DamageSource.Source, position: Vector3, attack_damage: int) -> void:
	if not GameState.is_timed(_phase) or _down or _invulnerable_left > 0.0:
		return
	if _dev_invulnerable:
		# No damage, but the hit window still opens, so contact that repeats
		# every frame lands once per window, as for any hit.
		_start_invulnerability(RunRules.HIT_INVULNERABILITY)
		return
	var damage: int = RunRules.damage_for(source, attack_damage)
	var before: int = _armor
	_armor = maxi(_armor - damage, 0)
	_events.player.announce_armor_changed(_armor, RunRules.MAX_ARMOR, _armor - before)
	_reset_combo()
	if _armor > 0:
		_start_invulnerability(RunRules.HIT_INVULNERABILITY)
		return
	_down = true
	_level_life_lost = true
	_lives -= 1
	var cause: DestroyCause.Cause = (
		DestroyCause.Cause.COLLISION
		if source == DamageSource.Source.ENEMY_COLLISION
		else DestroyCause.Cause.SHOT
	)
	_events.player.announce_player_destroyed(position, cause)
	_events.player.announce_life_lost(_lives)
	_events.player.announce_lives_changed(_lives)


func _on_evade_started(_position: Vector3, _direction: Vector3) -> void:
	_perfect_armed = true


func _on_hit_evaded(source: DamageSource.Source, position: Vector3) -> void:
	if not _perfect_armed or not RunRules.is_attack(source):
		return
	if not GameState.is_timed(_phase) or _down:
		return
	_perfect_armed = false
	var before: int = _multiplier
	if _combo_left > 0.0:
		_multiplier = mini(
			_multiplier + RunRules.PERFECT_EVADE_COMBO_STEPS, RunRules.COMBO_MAX_MULTIPLIER
		)
	else:
		_multiplier = 1
	_refill_combo()
	if _multiplier != before:
		_events.run.announce_combo_changed(_multiplier)
	_events.player.announce_perfect_evade(position, RunRules.PERFECT_EVADE_OVERDRIVE)


func _on_repair_collected(_position: Vector3) -> void:
	if not GameState.is_play(_phase) or _down or _armor >= RunRules.MAX_ARMOR:
		return
	var before: int = _armor
	_armor = mini(_armor + RunRules.REPAIR_ARMOR, RunRules.MAX_ARMOR)
	_events.player.announce_armor_changed(_armor, RunRules.MAX_ARMOR, _armor - before)


func _add_points(points: int) -> void:
	if points <= 0:
		return
	_score += points
	_events.run.announce_score_changed(_score, points)
	if not _bonus_awarded and _score >= RunRules.BONUS_LIFE_SCORE:
		_bonus_awarded = true
		_lives += 1
		_events.player.announce_bonus_life_awarded(_lives)
		_events.player.announce_lives_changed(_lives)


func _refill_combo() -> void:
	_combo_left = RunRules.COMBO_WINDOW
	_events.run.announce_combo_timer_changed(_combo_left, RunRules.COMBO_WINDOW)


func _reset_combo() -> void:
	if _combo_left > 0.0:
		_events.run.announce_combo_timer_changed(0.0, RunRules.COMBO_WINDOW)
	_combo_left = 0.0
	if _multiplier != 1:
		_multiplier = 1
		_events.run.announce_combo_changed(_multiplier)


func _start_invulnerability(duration: float) -> void:
	_invulnerable_left = duration
	_events.player.announce_invulnerability_started(duration)
