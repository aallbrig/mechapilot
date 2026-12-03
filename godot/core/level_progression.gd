class_name LevelProgression
extends RefCounted
## Runs the Run (#73): six Levels in order, each Level Intro, Skirmish, Boss
## Warning, Boss Fight and Level Clear, then Victory after Level 6, or Game
## Over when the last life is lost. It drives the GameStateMachine and calls
## the RunLedger's lifecycle methods in a fixed order.
##
## The Boss Gauge fills with the base points of shot kills earned during this
## Level's Skirmish (run.kill_counted: the score table, never the combo or
## the point-blank factor, #142), so playing well pays score, not a shorter
## Level. Time fills it too (#142): every TIME_STEP_S of Skirmish adds the
## share of the threshold that brings a gauge with no kills to full in the
## boss's fill_seconds, so a player who struggles still meets the boss.
## And kills fill it at most so fast that, with time's share, it never fills
## in under the boss's fastest_seconds: kill points spend an intake allowance
## that refills at that rate and holds INTAKE_BURST_S of it, so ordinary play
## moves the gauge at once and only a rush is held back (the excess points
## still pay score).
## At the Level's threshold the Boss Warning starts. Losing a
## life keeps the gauge and the boss's health: only the mech respawns.
##
## Listens: flow.play_requested (new Run), flow.continue_requested (next Level),
## flow.game_state_changed (a quit to Title abandons the Run), run.kill_counted
## (the gauge), player.life_lost (respawn or Game Over) and boss.boss_defeated.
## Announces: run.run_started, run.level_intro_started, run.level_intro_completed,
## run.boss_gauge_changed, run.level_cleared, run.run_ended,
## boss.boss_warning_started, boss.boss_summoned and player.player_respawned.
##
## Developer commands (#116, through DevCommands): fill_boss_gauge() and
## skip_level(), which take only the Game State's legal transitions.
##
## The starting Level (#140): every Run starts at Level 1 unless main.gd was
## told otherwise before the game entered the tree (Main.start_level, set only
## by tests such as the feel collector's FeelRun). Then each new Run starts at
## that Level, fresh, and announces it through the normal run.run_started and
## run.level_intro_started.

## Seconds of Skirmish between two time steps of the Boss Gauge.
const TIME_STEP_S: float = 0.5
## Seconds of kill intake the allowance holds (it starts each Level full).
const INTAKE_BURST_S: float = 5.0

## The phases from which Play starts a new Run.
const RUN_START_PHASES: Array[GameState.Phase] = [
	GameState.Phase.TITLE,
	GameState.Phase.GAME_OVER,
	GameState.Phase.VICTORY,
	GameState.Phase.SCOREBOARD,
]

var _events: EventBus
var _machine: GameStateMachine
var _ledger: RunLedger
var _boss_health: BossHealth
var _levels: Array[LevelDefinition] = []
var _level: LevelDefinition = null
var _start_index: int = 0
var _run_active: bool = false
var _gauge: int = 0
var _time_left: float = 0.0
var _time_points: float = 0.0
var _intake: float = 0.0
var _phase_left: float = 0.0
var _respawn_left: float = 0.0
var _game_over_left: float = 0.0
var _game_over_pending: bool = false


func _init(
	events: EventBus,
	machine: GameStateMachine,
	ledger: RunLedger,
	boss_health: BossHealth,
	levels: Array[LevelDefinition]
) -> void:
	_events = events
	_machine = machine
	_ledger = ledger
	_boss_health = boss_health
	_levels = levels.duplicate()
	var subscribed: Array[int] = [
		_events.flow.play_requested.connect(_on_play_requested),
		_events.flow.continue_requested.connect(_on_continue_requested),
		_events.flow.game_state_changed.connect(_on_game_state_changed),
		_events.run.kill_counted.connect(_on_kill_counted),
		_events.player.life_lost.connect(_on_life_lost),
		_events.boss.boss_defeated.connect(_on_boss_defeated),
	]
	Subscriptions.require_ok("LevelProgression", subscribed)


## Advances the Level Intro, Boss Warning, respawn and Game Over timers by
## `delta` seconds. Nothing advances while paused or outside a Run.
func tick(delta: float) -> void:
	if not _run_active or _machine.state() == GameState.Phase.PAUSED or delta <= 0.0:
		return
	if _game_over_pending:
		_game_over_left -= delta
		if _game_over_left <= 0.0:
			_end_run(false)
		return
	if _respawn_left > 0.0:
		_respawn_left -= delta
		if _respawn_left <= 0.0:
			_respawn()
	match _machine.state():
		GameState.Phase.LEVEL_INTRO:
			_phase_left -= delta
			if _phase_left <= 0.0 and _machine.request(GameState.Phase.SKIRMISH):
				_events.run.announce_level_intro_completed(_level.number)
		GameState.Phase.SKIRMISH:
			_intake = minf(_intake + _intake_rate() * delta, _intake_rate() * INTAKE_BURST_S)
			_fill_with_time(delta)
		GameState.Phase.BOSS_WARNING:
			_phase_left -= delta
			if _phase_left <= 0.0:
				_summon_boss()
		_:
			pass


## Makes every new Run start at Level `number` (1 to the number of Levels).
## Returns false, and changes nothing, for any other number.
func set_start_level(number: int) -> bool:
	if number < 1 or number > _levels.size():
		return false
	_start_index = number - 1
	return true


## The Level a new Run starts at.
func start_level() -> int:
	return _start_index + 1


## The current Level (null outside a Run).
func current_level() -> LevelDefinition:
	return _level


## The current Level's number, or 0 outside a Run.
func level_number() -> int:
	return _level.number if _level != null else 0


## Boss Gauge points earned in this Level (never above the threshold).
func gauge() -> int:
	return _gauge


func is_run_active() -> bool:
	return _run_active


## True between losing the last life and Game Over.
func is_game_over_pending() -> bool:
	return _game_over_pending


## Fills the Boss Gauge to the Level's threshold, which starts the Boss
## Warning as a full gauge always does. Only in the Skirmish; returns true
## when it filled the gauge.
func fill_boss_gauge() -> bool:
	if not _run_active or _game_over_pending or _machine.state() != GameState.Phase.SKIRMISH:
		return false
	_raise_gauge(_level.boss.threshold)
	return true


## Closes the current Level at once, without the boss's score: from the Level
## Intro, Skirmish, Boss Warning or Boss Fight it walks the legal transitions
## to the Boss Fight (no boss is summoned) and clears the Level, to Level Clear
## or, on the last Level, Victory. Returns true when the Level was closed.
func skip_level() -> bool:
	if not _run_active or _game_over_pending:
		return false
	if _machine.state() == GameState.Phase.LEVEL_INTRO:
		if not _machine.request(GameState.Phase.SKIRMISH):
			return false
		_events.run.announce_level_intro_completed(_level.number)
	if _machine.state() == GameState.Phase.SKIRMISH:
		var _warned: bool = _machine.request(GameState.Phase.BOSS_WARNING)
	if _machine.state() == GameState.Phase.BOSS_WARNING:
		var _fought: bool = _machine.request(GameState.Phase.BOSS_FIGHT)
	if _machine.state() != GameState.Phase.BOSS_FIGHT:
		return false
	_clear_level(false)
	return true


func _on_play_requested() -> void:
	if _levels.is_empty() or not RUN_START_PHASES.has(_machine.state()):
		return
	_run_active = true
	_ledger.start_run()
	_events.run.announce_run_started(_start_index + 1)
	_enter_level(_start_index)


func _on_continue_requested() -> void:
	if not _run_active or _machine.state() != GameState.Phase.LEVEL_CLEAR:
		return
	_enter_level(_level.number)


func _on_game_state_changed(from: GameState.Phase, to: GameState.Phase) -> void:
	if from == GameState.Phase.PAUSED and to == GameState.Phase.TITLE:
		_abandon()


func _on_kill_counted(_kind: EnemyKind.Kind, base_points: int) -> void:
	if not _run_active or _machine.state() != GameState.Phase.SKIRMISH:
		return
	var taken: int = mini(base_points, floori(_intake))
	_intake -= taken
	if taken > 0:
		_raise_gauge(taken)


## Kill points per second the gauge takes in at most: with time's share, the
## rate that fills it in fastest_seconds.
func _intake_rate() -> float:
	var boss: BossDefinition = _level.boss
	var rate: float = float(boss.threshold) / boss.fastest_seconds
	return maxf(rate - float(boss.threshold) / boss.fill_seconds, 0.0)


## Adds the gauge's time share every TIME_STEP_S of Skirmish.
func _fill_with_time(delta: float) -> void:
	_time_left -= delta
	while _time_left <= 0.0 and _machine.state() == GameState.Phase.SKIRMISH:
		_time_left += TIME_STEP_S
		var boss: BossDefinition = _level.boss
		_time_points += float(boss.threshold) * TIME_STEP_S / boss.fill_seconds
		var whole: int = floori(_time_points)
		_time_points -= whole
		if whole > 0:
			_raise_gauge(whole)


func _raise_gauge(points: int) -> void:
	var threshold: int = _level.boss.threshold
	_gauge = mini(_gauge + points, threshold)
	_events.run.announce_boss_gauge_changed(_gauge, threshold)
	if _gauge >= threshold and _machine.request(GameState.Phase.BOSS_WARNING):
		_phase_left = RunRules.BOSS_WARNING_DURATION
		_events.boss.announce_boss_warning_started(
			_level.boss.display_name, RunRules.BOSS_WARNING_DURATION
		)


func _on_life_lost(lives_left: int) -> void:
	if not _run_active:
		return
	if lives_left > 0:
		_respawn_left = RunRules.RESPAWN_DELAY
		return
	_respawn_left = 0.0
	_game_over_pending = true
	_game_over_left = _level.game_over_delay
	if _game_over_left <= 0.0:
		_end_run(false)


func _on_boss_defeated(_boss_id: StringName, _position: Vector3) -> void:
	if not _run_active or _game_over_pending or _machine.state() != GameState.Phase.BOSS_FIGHT:
		return
	_clear_level(true)


## Closes the Level from the Boss Fight: the boss's score (when `award_boss`),
## the tally, then Level Clear, or Victory after the last Level.
func _clear_level(award_boss: bool) -> void:
	_boss_health.disarm()
	if award_boss:
		_ledger.award_boss()
	_events.run.announce_level_cleared(_ledger.close_level())
	if _level.number >= _levels.size():
		_end_run(true)
	else:
		var _cleared: bool = _machine.request(GameState.Phase.LEVEL_CLEAR)


func _enter_level(index: int) -> void:
	_level = _levels[index]
	_gauge = 0
	_time_left = TIME_STEP_S
	_time_points = 0.0
	_intake = _intake_rate() * INTAKE_BURST_S
	_phase_left = _level.intro_duration
	_boss_health.disarm()
	if _ledger.is_down():
		_respawn()
	_respawn_left = 0.0
	_ledger.start_level(_level.number)
	_events.run.announce_level_intro_started(
		_level.number, _level.display_name, _level.objective, _level.intro_duration
	)
	_events.run.announce_boss_gauge_changed(_gauge, _level.boss.threshold)
	var _entered: bool = _machine.request(GameState.Phase.LEVEL_INTRO)


func _summon_boss() -> void:
	if not _machine.request(GameState.Phase.BOSS_FIGHT):
		return
	var boss: BossDefinition = _level.boss
	_boss_health.arm(boss)
	_events.boss.announce_boss_summoned(boss.id, boss.display_name, boss.health, boss.phases.size())


func _respawn() -> void:
	_respawn_left = 0.0
	_ledger.respawn()
	_events.player.announce_player_respawned()


func _end_run(victory: bool) -> void:
	var target: GameState.Phase = GameState.Phase.VICTORY if victory else GameState.Phase.GAME_OVER
	if not _machine.request(target):
		return
	_run_active = false
	_game_over_pending = false
	_boss_health.disarm()
	_events.run.announce_run_ended(_ledger.summary(victory))


func _abandon() -> void:
	_run_active = false
	_game_over_pending = false
	_respawn_left = 0.0
	_boss_health.disarm()
	_level = null
