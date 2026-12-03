class_name FeelRuns
extends RefCounted
## The feel Runs of one GdUnit suite (#142), each flown once and shared by
## every test that judges it: a FeelRun to the Boss Warning, the mech kept
## alive (the Autopilot never dodges, and a Game Over would leave the Skirmish
## unmeasured), under FeelRun.TIME_FACTOR. Flying a Run takes seconds of wall
## time, so a suite never flies the same Level, seed and pilot twice.
##
## A suite makes one in before() and calls dispose() in after():
##   _runs = FeelRuns.new(self)
##   var metrics: FeelMetrics = await _runs.metrics(1, 8484, true)
## GdUnit frames follow the wall clock, so tests judge bands, never exact
## values; `scripts/game-feel` replays seeds exactly.

var _suite: GdUnitTestSuite
var _metrics: Dictionary[String, FeelMetrics] = {}
var _telegraphs: Dictionary[String, float] = {}
## The view of the Run in flight (the scene runner does not free a node it was
## handed), freed when its Run ends or by dispose().
var _view: SubViewportContainer = null
var _run: FeelRun = null
var _skirmish_at: float = -1.0
var _first_telegraph_at: float = -1.0


func _init(suite: GdUnitTestSuite) -> void:
	_suite = suite


## What the Run of Level `level` with `seed_value` measured, flown by the
## human-rate pilot (`human`) or the expert. Flies it on the first call.
func metrics(level: int, seed_value: int, human: bool) -> FeelMetrics:
	var key: String = _key(level, seed_value, human)
	if not _metrics.has(key):
		await _fly(level, seed_value, human)
	return _metrics[key]


## Game seconds from the start of that Run's Skirmish to the first enemy
## attack telegraph (a charge glow before a shot), or -1 if none came.
func first_telegraph_s(level: int, seed_value: int, human: bool) -> float:
	var key: String = _key(level, seed_value, human)
	if not _telegraphs.has(key):
		await _fly(level, seed_value, human)
	return _telegraphs[key]


## Frees a view left over by a Run that never finished (a failed test).
func dispose() -> void:
	_listen(false)
	if _view != null:
		_view.free()
	_view = null
	_run = null


func _fly(level: int, seed_value: int, human: bool) -> void:
	var key: String = _key(level, seed_value, human)
	_run = FeelRun.new(level, seed_value, FeelRun.LIMIT_S, true, true)
	_run.time_factor = FeelRun.TIME_FACTOR
	_run.human = human
	_view = _run.build()
	_skirmish_at = -1.0
	_first_telegraph_at = -1.0
	_listen(true)
	var runner: GdUnitSceneRunner = _suite.scene_runner(_view)
	var _fast: GdUnitSceneRunner = runner.set_time_factor(FeelRun.TIME_FACTOR)
	var measured: FeelMetrics = await _run.play()
	_listen(false)
	_metrics[key] = measured
	var telegraphed: bool = _skirmish_at >= 0.0 and _first_telegraph_at >= 0.0
	_telegraphs[key] = _first_telegraph_at - _skirmish_at if telegraphed else -1.0
	_view.free()
	_view = null
	_run = null


func _listen(on: bool) -> void:
	if Events.run.level_intro_completed.is_connected(_on_intro_completed):
		Events.run.level_intro_completed.disconnect(_on_intro_completed)
	if Events.enemy.enemy_telegraph_started.is_connected(_on_telegraph):
		Events.enemy.enemy_telegraph_started.disconnect(_on_telegraph)
	if not on:
		return
	var heard: Array[int] = [
		Events.run.level_intro_completed.connect(_on_intro_completed),
		Events.enemy.enemy_telegraph_started.connect(_on_telegraph),
	]
	if heard.count(OK) != heard.size():
		push_error("FeelRuns: could not listen")


func _on_intro_completed(_level_number: int) -> void:
	if _skirmish_at < 0.0 and _run != null and _run.pilot != null:
		_skirmish_at = _run.pilot.flown


func _on_telegraph(_enemy_id: int, _kind: EnemyKind.Kind, _position: Vector3) -> void:
	if _first_telegraph_at < 0.0 and _skirmish_at >= 0.0 and _run != null and _run.pilot != null:
		_first_telegraph_at = _run.pilot.flown


static func _key(level: int, seed_value: int, human: bool) -> String:
	return "%d/%d/%s" % [level, seed_value, "human" if human else "expert"]
