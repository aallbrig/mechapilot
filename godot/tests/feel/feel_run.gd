class_name FeelRun
extends RefCounted
## One feel Run (#140): the assembled game (main.tscn, in-memory stores,
## seeded) played by the Autopilot in FIGHT mode, through real input, from a
## fresh Run that starts at the target Level (Main.start_level) to the end of
## that Level's boss, while a FeelRecorder measures it.
##
## The game plays in a VIEW_SIZE SubViewport, the shipped landscape window
## (project.godot's window override), so "on screen" means what a player at
## 1280x720 sees whatever the root window is (640x640 when headless). Hit-stop
## and slow-mo count frames (Main.fixed_frames).
##
## In a GdUnit suite (the pacing tests of #142):
##   var run: FeelRun = FeelRun.new(1, 8484)
##   run.time_factor = FeelRun.TIME_FACTOR
##   _view = run.build()  # freed in after_test: scene_runner does not free it
##   var runner: GdUnitSceneRunner = scene_runner(_view)
##   var _fast: GdUnitSceneRunner = runner.set_time_factor(FeelRun.TIME_FACTOR)
##   var metrics: FeelMetrics = await run.play()
##   var bands: FeelBands = FeelBands.committed()
##   var first: float = metrics.value(&"first_contact_s")
##   assert_str(bands.judge(&"first_contact_s", 1, first)).is_equal(FeelBands.IN)
## `task game:feel` (FeelCollect) plays every Level with several seeds this way.
## A seed replays exactly only with a fixed frame clock (--fixed-fps 60, as
## scripts/game-feel runs it; test_feel_run_is_deterministic): GdUnit's frames
## follow the wall clock, so a pacing test there should judge bands, never
## exact values.

## Engine time runs this many times faster than the wall clock under GdUnit
## (as in test_playthrough.gd), at the project's fixed 60 Hz step.
const TIME_FACTOR: float = 8.0
## Game seconds a Run may take before it gives up (outcome "timeout").
const LIMIT_S: float = 900.0
## The shipped landscape window (project.godot window_*_override).
const VIEW_SIZE: Vector2i = Vector2i(1280, 720)

var level: int = 1
var rng_seed: int = 0
var limit_s: float = LIMIT_S
## True: the mech never loses Armor (Main.keep_alive), so the Run measures the
## Level's pacing past the Autopilot's survival: it never dodges (#142).
var keep_alive: bool = false
## The GdUnit time factor the Run is played under (TIME_FACTOR in a suite, 1.0
## under scripts/game-feel): the juice drives the engine's time scale, so the
## game multiplies it by this (Main.time_factor) to keep the speed-up.
var time_factor: float = 1.0
## True: the Run ends at the Boss Warning, for tests that judge only the
## Skirmish (its outcome stays "playing"; the Skirmish metrics are final).
var stop_at_warning: bool = false
## True: the Autopilot flies at a human rate (Autopilot.human(), seeded with
## the Run's seed), the pilot the Skirmish-length bands judge (#142). False:
## the expert, which bounds how fast a Level can go.
var human: bool = false
## The game build() made (null before build()).
var main: Main = null
## The Autopilot flying the Run, only while play() runs (null otherwise): its
## `flown` is the Run's game time, for tests that time their own events.
var pilot: Autopilot = null


func _init(
	level_number: int,
	seed_value: int,
	limit: float = LIMIT_S,
	alive: bool = false,
	until_warning: bool = false
) -> void:
	level = level_number
	rng_seed = seed_value
	limit_s = limit
	keep_alive = alive
	stop_at_warning = until_warning


## The game for this Run in its VIEW_SIZE view, not yet in the tree: in-memory
## stores, the seed, frame-counted hit-stop and every Run starting at the
## target Level. The container passes input on to the game's viewport.
func build() -> SubViewportContainer:
	main = (load("res://main.tscn") as PackedScene).instantiate() as Main
	main.memory_stores = true
	main.rng_seed = rng_seed
	main.start_level = level
	main.fixed_frames = true
	main.keep_alive = keep_alive
	main.time_factor = time_factor
	var view: SubViewport = SubViewport.new()
	view.size = VIEW_SIZE
	view.add_child(main)
	var container: SubViewportContainer = SubViewportContainer.new()
	container.size = Vector2(VIEW_SIZE)
	container.add_child(view)
	return container


## Plays the game (built by build() and already in the tree) through the
## target Level and returns what it measured. The Autopilot is freed before
## this returns, so the caller may free the view at once.
func play() -> FeelMetrics:
	var probe: FeelProbe = FeelProbe.new(main)
	var recorder: FeelRecorder = FeelRecorder.new(Events, probe.camera(), level, roster_of(level))
	recorder.metrics().rng_seed = rng_seed
	pilot = Autopilot.new(main)
	if human:
		pilot.human(rng_seed)
	main.add_child(pilot)
	var flown: float = 0.0
	while not recorder.is_finished() and pilot.flown < limit_s:
		if stop_at_warning and recorder.has_warned():
			break
		await pilot.ticked
		recorder.sample(pilot.flown - flown, probe.frame())
		flown = pilot.flown
	var metrics: FeelMetrics = recorder.metrics()
	if not recorder.is_finished() and not (stop_at_warning and recorder.has_warned()):
		metrics.outcome = FeelMetrics.OUTCOME_TIMEOUT
	# Freed after its own tick has returned, never from inside it.
	var flying: Autopilot = pilot
	pilot = null
	flying.queue_free()
	await flying.tree_exited
	return metrics


## The enemy kind ids of Level `level_number`'s roster.
static func roster_of(level_number: int) -> Array[StringName]:
	var kinds: Array[StringName] = []
	for definition: LevelDefinition in LevelLibrary.all_levels():
		if definition.number == level_number:
			for entry: LevelDefinition.RosterEntry in definition.roster:
				var id: StringName = EnemyKind.id_of(entry.kind)
				if not kinds.has(id):
					kinds.append(id)
	return kinds
