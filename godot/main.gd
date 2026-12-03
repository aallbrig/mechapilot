class_name Main
extends Node
## The composition root: the only script that knows the concrete classes. It
## builds the core/ rules on the Events bus, binds the juice and audio
## (FeedbackRig) to the bus before the stores restore, so the restored Settings
## reach it, connects the camera juice to the camera rig, hands the stage's
## mech, shots and camera to the fight (game/run), hands the player mech's
## mounts and motion to its feedback, attaches the touch controls (shown only on
## a touch screen) to the player's input, boots the Game State machine and ticks
## the rules on the fixed physics step.
## The screens (ui/) and the Title's attract mode (game/attract) are composed in
## main.tscn and hear only the Events bus; every UI sound plays through the
## FeedbackRig (flow.ui_cue_requested). The attract mode reports its show on its
## own signals, and gets the real juice here: its own explosions and its mech's
## flames, vapor and Evade afterimage, on its own visual layer.
## The boot marker lets the web smoke test see the bus round trip in the browser.

const BOOT_OK_MARKER: String = "mechapilot: boot ok"

## True: every persisted store is kept in memory instead of user://. Tests
## that play the whole game set it before the scene enters the tree, so a
## playthrough never reads or writes a real Scoreboard, Settings or Intel.
var memory_stores: bool = false
## A seed for the rules' and the fight's random decisions (spawns, enemy speeds), or -1 for a random
## one. Tests set it before the scene enters the tree, so a run can be replayed.
var rng_seed: int = -1
## The Level every Run starts at (1 for players). Tests that measure one Level
## from a fresh start (the feel collector, #140) set it before the scene enters
## the tree; a number outside the Levels is refused with an error.
var start_level: int = 1
## True: hit-stop and slow-mo count frames, not the wall clock, as they do when
## Movie Maker renders. Only for a game driven with --fixed-fps, where a frame
## is a fixed slice of game time however fast the machine runs it: the feel
## collector (#140) sets it before the scene enters the tree, so a seed replays
## exactly. Players keep the wall clock, which is right at a varying frame rate.
var fixed_frames: bool = false
## True: attach the touch controls as on a touch screen, whatever the display
## reports (a headless test has none). Tests set it before the scene enters the tree.
var touch_screen: bool = false
## True: the player's mech never loses Armor (the ledger's developer
## invulnerability, so every Run is dev-assisted). Only for pacing tests and
## the feel collector's `alive` mode (#142): the Autopilot never dodges, so
## its survival is not what they measure. Hits still land and are counted.
## Tests set it before the scene enters the tree.
var keep_alive: bool = false
## How many times faster than real time a test runs the engine (GdUnit's
## scene-runner time factor), or 1.0 for players. The hit-stop and slow-mo
## juice drives Engine.time_scale, so it multiplies its scale by this one
## (TimeScaleDirector.engine_factor); without it every kill would put the
## engine back to real time. Tests set it before the scene enters the tree.
var time_factor: float = 1.0

var _machine: GameStateMachine
var _ledger: RunLedger
var _progression: LevelProgression
var _director: SpawnDirector
var _scoreboard: Scoreboard
var _settings: Settings
var _intel: IntelCodex
var _tutorial: TutorialProgress
var _coach: TutorialCoach
var _dev: DevCommands
var _attract_blasts: ExplosionPool = ExplosionPool.new()
var _attract_mech_feedback: MechFeedback = MechFeedback.new()

@onready var _ui: UiRoot = $Ui/UiRoot
@onready var _stage: FlightStage = $FlightStage
@onready var _run: RunDirector = $Run
@onready var _mech_feedback: MechFeedback = $MechFeedback
@onready var _touch: TouchControls = $TouchControls
@onready var _feedback: FeedbackRig = $Feedback
@onready var _attract: AttractDogfight = $Attract


func _ready() -> void:
	var errors: Array[String] = []
	var levels: Array[LevelDefinition] = LevelLibrary.all_levels(errors)
	for problem: String in errors:
		push_error("mechapilot: %s" % problem)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if rng_seed >= 0:
		rng.seed = rng_seed
	else:
		rng.randomize()
	_machine = GameStateMachine.new(Events)
	_ledger = RunLedger.new(Events)
	if keep_alive:
		var _invulnerable: bool = _ledger.toggle_dev_invulnerability()
	_progression = LevelProgression.new(Events, _machine, _ledger, BossHealth.new(Events), levels)
	if start_level != 1 and not _progression.set_start_level(start_level):
		push_error("mechapilot: no Level %d to start at" % start_level)
	_director = SpawnDirector.new(Events, rng, levels)
	_scoreboard = Scoreboard.new(Events, _store(LocalDocumentStore.Slot.SCOREBOARD))
	_settings = Settings.new(Events, _store(LocalDocumentStore.Slot.SETTINGS))
	_intel = IntelCodex.new(
		Events,
		_store(LocalDocumentStore.Slot.INTEL),
		IntelCodex.catalog(levels),
		IntelCodex.entries_for(levels)
	)
	_tutorial = TutorialProgress.new(_store(LocalDocumentStore.Slot.TUTORIAL))
	# Before the stores restore, so the touch sticks hear the saved opacity.
	_touch.attach(
		Events, _stage.player_input(), touch_screen or DisplayServer.is_touchscreen_available()
	)
	_wire_feedback()
	_wire_attract()
	_coach = TutorialCoach.new(Events, _tutorial)
	# Before the restore, so a saved Developer mode reaches it (#116).
	_dev = DevCommands.new(Events, _machine, _ledger, _progression)
	_settings.restore()
	_scoreboard.restore()
	_intel.restore()
	_tutorial.restore()
	_stage.use_levels(levels)
	_run.setup(Events, rng, levels, _stage.player(), _stage.shots(), _stage.camera_rig().camera())
	_touch.watch_evade(_stage.player())
	_wire_mech_feedback()
	_machine.boot()
	if _ui.visible_screens() == [&"Boot"]:
		print(BOOT_OK_MARKER)
	else:
		push_error("mechapilot: the Boot screen did not receive game_state_changed")


func _physics_process(delta: float) -> void:
	_ledger.tick(delta)
	_progression.tick(delta)
	_director.tick(delta)
	_coach.tick(delta)


func _wire_feedback() -> void:
	_feedback.bind(Events)
	# Movie Maker and the feel collector run at a fixed FPS: hit-stop and
	# slow-mo count frames.
	_feedback.time.fixed_frames = fixed_frames or Engine.get_write_movie_path() != ""
	_feedback.time.engine_factor = time_factor
	_feedback.drive_engine()
	_check(_run.field().enemy_telegraphed.connect(_feedback.sfx.play_charge) as Error)
	_check(_run.field().squadron_broke.connect(_feedback.sfx.play_squadron_break) as Error)
	var rig: CameraRig = _stage.camera_rig()
	_check(_feedback.camera.trauma_requested.connect(rig.add_trauma) as Error)
	_check(_feedback.camera.kick_requested.connect(rig.kick) as Error)
	_check(_feedback.camera.fov_punch_requested.connect(rig.punch_fov) as Error)


func _store(slot: LocalDocumentStore.Slot) -> DocumentStore:
	if memory_stores:
		return MemoryDocumentStore.new()
	return LocalDocumentStore.new(slot)


func _wire_mech_feedback() -> void:
	_mech_feedback_for(_stage.player(), _mech_feedback)


## The Title's attract mode: blasts for its kills and its mech's own juice,
## adopted onto its visual layer. Before the stores restore, so its blasts
## hear the saved reduced-motion setting.
func _wire_attract() -> void:
	_attract_blasts.bind_settings(Events)
	_attract.adopt(_attract_blasts)
	_check(_attract.craft_destroyed.connect(_on_attract_craft_destroyed) as Error)
	_mech_feedback_for(_attract.mech(), _attract_mech_feedback)
	_attract.adopt(_attract_mech_feedback)


func _on_attract_craft_destroyed(at: Vector3, kind: EnemyKind.Kind) -> void:
	var _blast: Explosion = _attract_blasts.burst_enemy(kind, at)


func _mech_feedback_for(player: PlayerMech, feedback: MechFeedback) -> void:
	var model: MechModel = player.model()
	feedback.attach(
		model.main_nozzles,
		MechModel.WING_FLAME_SIZE,
		model.foot_nozzles,
		MechModel.FOOT_FLAME_SIZE,
		model.eyes
	)
	_check(player.motion_sampled.connect(feedback.on_motion) as Error)
	_check(player.destroyed.connect(feedback.on_destroyed.unbind(1)) as Error)
	_check(player.respawned.connect(feedback.on_respawned.unbind(1)) as Error)
	_check(player.evaded.connect(feedback.on_evaded.unbind(2)) as Error)


func _check(err: Error) -> void:
	if err != OK:
		push_error("mechapilot: could not wire a signal: %s" % error_string(err))
