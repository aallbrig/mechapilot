class_name FeelCollect
extends Node
## The driver of `task game:feel` (#140): plays every Level with every seed in
## SEEDS (one FeelRun each, from a fresh start), then writes the FeelReport to
## user://feel_report.json and user://feel_done.txt last. It runs only through
## scripts/game-feel, headless with --fixed-fps 60, so every frame is one 60 Hz
## physics step and the game runs as fast as the machine allows (the done
## file is written last, after the report). It is not a
## test suite: CI never runs it (a full collection takes minutes).
##
## With `from_fixture` (feel_fixture.tscn) it plays nothing: it builds the
## report from the committed rows in fixture_runs.json instead, so the shell
## suite can check a report end to end in seconds. It writes
## user://feel_fixture_report.json and user://feel_fixture_done.txt.
##
## With `repeat_level` (feel_repeat.tscn) it plays that Level with
## `repeat_seed` twice, from two fresh games, so the shell suite can check that
## a seed replays exactly (test_feel_run_is_deterministic). It writes
## user://feel_repeat_report.json and user://feel_repeat_done.txt.
##
## With `keep_alive` (feel_alive.tscn, `scripts/game-feel alive`, #142) it
## plays every Level as a collection does, but the mech never loses Armor
## (FeelRun.keep_alive): the Autopilot never dodges, so this measures each
## Level's Skirmish and boss past its survival. Hits are still counted. It
## writes user://feel_alive_report.json and user://feel_alive_done.txt.
##
## With `human` as well (feel_human.tscn, `scripts/game-feel human`, #142) the
## Autopilot flies at a human rate (FeelRun.human), the pace the
## Skirmish-length bands are set for. It writes user://feel_human_report.json
## and user://feel_human_done.txt.

## The seeds every Level is played with. Keep them when comparing two reports.
const SEEDS: Array[int] = [8484, 1401, 2718, 3141, 5772]
## Seconds to let a finished game leave the tree before the next one is built.
const SETTLE_S: float = 0.05

## Build the report from fixture_runs.json instead of playing.
@export var from_fixture: bool = false
## Play only this Level (twice, with repeat_seed); 0 plays every Level.
@export var repeat_level: int = 0
## The seed of both repeat Runs.
@export var repeat_seed: int = 0
## Play every Level with a mech that never loses Armor.
@export var keep_alive: bool = false
## Fly every Run at a human rate (with keep_alive).
@export var human: bool = false


func _ready() -> void:
	await _collect()


func _collect() -> void:
	var bands: FeelBands = FeelBands.committed()
	for problem: String in bands.errors:
		push_error("FeelCollect: %s" % problem)
	var runs: Array[FeelMetrics] = []
	if from_fixture:
		runs = _fixture_runs()
	elif repeat_level > 0:
		for _time: int in range(2):
			runs.append(await _play(repeat_level, repeat_seed))
	else:
		for level: int in range(1, LevelLibrary.all_levels().size() + 1):
			for seed_value: int in SEEDS:
				runs.append(await _play(level, seed_value))
	var text: String = JSON.stringify(FeelReport.build(runs, bands), "  ", false)
	var summary: String = "%d runs" % runs.size()
	# Its own files per mode, so a fixture check never touches a collection's.
	if from_fixture:
		_write(FileAccess.open("user://feel_fixture_report.json", FileAccess.WRITE), text)
		_write(FileAccess.open("user://feel_fixture_done.txt", FileAccess.WRITE), summary)
	elif repeat_level > 0:
		_write(FileAccess.open("user://feel_repeat_report.json", FileAccess.WRITE), text)
		_write(FileAccess.open("user://feel_repeat_done.txt", FileAccess.WRITE), summary)
	elif human:
		_write(FileAccess.open("user://feel_human_report.json", FileAccess.WRITE), text)
		_write(FileAccess.open("user://feel_human_done.txt", FileAccess.WRITE), summary)
	elif keep_alive:
		_write(FileAccess.open("user://feel_alive_report.json", FileAccess.WRITE), text)
		_write(FileAccess.open("user://feel_alive_done.txt", FileAccess.WRITE), summary)
	else:
		_write(FileAccess.open("user://feel_report.json", FileAccess.WRITE), text)
		_write(FileAccess.open("user://feel_done.txt", FileAccess.WRITE), summary)


func _write(file: FileAccess, text: String) -> void:
	if file == null:
		push_error("FeelCollect: cannot write the report")
		return
	var _stored: bool = file.store_line(text)
	file.close()


func _play(level: int, seed_value: int) -> FeelMetrics:
	var run: FeelRun = FeelRun.new(level, seed_value, FeelRun.LIMIT_S, keep_alive)
	run.human = human
	var view: SubViewportContainer = run.build()
	add_child(view)
	var metrics: FeelMetrics = await run.play()
	view.queue_free()
	var timer: Timer = Timer.new()
	add_child(timer)
	timer.start(SETTLE_S)
	await timer.timeout
	timer.queue_free()
	print(
		(
			"feel: level %d seed %d %s skirmish %.1f s"
			% [level, seed_value, metrics.outcome, metrics.value(&"skirmish_s")]
		)
	)
	return metrics


static func _fixture_runs() -> Array[FeelMetrics]:
	var runs: Array[FeelMetrics] = []
	var file: FileAccess = FileAccess.open("res://tests/feel/fixture_runs.json", FileAccess.READ)
	if file == null:
		push_error("FeelCollect: cannot read fixture_runs.json")
		return runs
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Array:
		push_error("FeelCollect: fixture_runs.json is not a list")
		return runs
	var rows: Array = parsed
	for row: Variant in rows:
		var run: FeelMetrics = null
		if row is Dictionary:
			var fields: Dictionary = row
			run = FeelMetrics.from_row(fields)
		if run == null:
			push_error("FeelCollect: a malformed fixture row")
			continue
		runs.append(run)
	return runs
