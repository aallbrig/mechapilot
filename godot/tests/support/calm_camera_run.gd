class_name CalmCameraRun
extends RefCounted
## Test support for the calm camera and the boss in view (#174): one seeded Run
## of the assembled game (main.tscn, in-memory stores) played by the Autopilot
## through real input, in a 1280x720 view whose UI canvas is 1138x640 (as
## project.godot's canvas_items stretch maps that window). It plays the Levels
## in order: each is measured to its Boss Warning or through its
## boss, then the Developer console's Skip Level (the rule path a developer
## uses) moves on, so every Level is measured from its own Intro:
##
##   camera_shake_view_share_p90  the 90th percentile, over the Skirmish, of the
##                                camera's shake offset as a share of the
##                                visible view height (CameraRig.shake_view_share).
##   boss_under_hud_share         the share of Boss Fight time with the boss in
##                                play in which its projected hull intersects a
##                                visible HUD control that draws.
##
## The bands are in .claude/skills/game-feel/BANDS.md. GdUnit's frames follow
## the wall clock, so the seed narrows a replay, not pins it: judge bands, never
## exact values.
##
##   var run: CalmCameraRun = CalmCameraRun.new(1, CalmCameraRun.Until.WARNING)
##   var runner: GdUnitSceneRunner = scene_runner(run.build())
##   var _fast: GdUnitSceneRunner = runner.set_time_factor(CalmCameraRun.TIME_FACTOR)
##   var feels: Array[CalmCameraRun.LevelFeel] = await run.play()
##   run.free_view()
## CalmCameraRun.every_level() does this until every Level is measured.

## What each Level measures. WARNING: its Skirmish, to the Boss Warning, with
## every hit. BOSS: its boss, until defeated or BOSS_SAMPLE_S of its fight are
## sampled; the Skirmish is cut short (Fill Boss Gauge) and the mech made
## invulnerable, so the Autopilot reaches every boss.
enum Until { WARNING, BOSS }

const TIME_FACTOR: float = 8.0
const SEED: int = 8484
const LEVELS: int = 6
## Game seconds a Run may take before it gives up.
const LIMIT_S: float = 600.0
## Game seconds of each Boss Fight sampled at most (a long fight's opening is
## its station-keeping, which is what the HUD can cover).
const BOSS_SAMPLE_S: float = 15.0
## The shipped landscape window and the UI canvas it maps to.
const VIEW_SIZE: Vector2i = Vector2i(1280, 720)
const UI_SIZE: Vector2i = Vector2i(1138, 640)


## What one Level's Run measured.
class LevelFeel:
	extends RefCounted
	var level: int = 0
	var shake_shares: Array[float] = []
	var skirmish_s: float = 0.0
	var boss_s: float = 0.0
	var boss_under_hud_s: float = 0.0
	## Seconds the boss spent under each HUD control.
	var under: Dictionary[String, float] = {}

	func shake_p90() -> float:
		if shake_shares.is_empty():
			return INF
		var sorted: Array[float] = shake_shares.duplicate()
		sorted.sort()
		return sorted[mini(floori(0.9 * float(sorted.size())), sorted.size() - 1)]

	func boss_under_hud_share() -> float:
		return boss_under_hud_s / boss_s if boss_s > 0.0 else 0.0

	func line() -> String:
		return (
			(
				(
					"FEEL L%d: skirmish %.1f s, camera_shake_view_share_p90 %.5f;"
					+ " boss %.1f s, boss_under_hud_share %.3f"
				)
				% [level, skirmish_s, shake_p90(), boss_s, boss_under_hud_share()]
			)
			+ (" under %s" % under if not under.is_empty() else "")
		)


var _first: int = 1
var _until: Until = Until.WARNING
var _view_size: Vector2i = VIEW_SIZE
var _ui_size: Vector2i = UI_SIZE
var _container: SubViewportContainer = null
var _main: Main = null
var _phase: GameState.Phase = GameState.Phase.BOOT
var _level: int = 0
var _boss_done: bool = false
var _skipped: int = 0
var _filled: int = 0


## A Run that measures Level `first` and every Level after it.
## `view` and `ui` are the window and its UI canvas (default: 1280x720).
func _init(first: int, until: Until, view: Vector2i = VIEW_SIZE, ui: Vector2i = UI_SIZE) -> void:
	_first = first
	_until = until
	_view_size = view
	_ui_size = ui


## The game in its view, not yet in the tree (hand it to scene_runner).
func build() -> SubViewportContainer:
	_main = (load("res://main.tscn") as PackedScene).instantiate() as Main
	_main.memory_stores = true
	_main.rng_seed = SEED
	var view: SubViewport = SubViewport.new()
	view.size = _view_size
	view.size_2d_override = _ui_size
	view.size_2d_override_stretch = true
	view.add_child(_main)
	_container = SubViewportContainer.new()
	_container.size = Vector2(_view_size)
	_container.add_child(view)
	return _container


## Measures every Level for `suite`, one Run after another: a Run that ends in
## a Game Over is followed by one from the next Level. Levels no Run reached
## are missing from the result.
static func every_level(
	suite: GdUnitTestSuite, until: Until, view: Vector2i = VIEW_SIZE, ui: Vector2i = UI_SIZE
) -> Array[LevelFeel]:
	var feels: Array[LevelFeel] = []
	var next: int = 1
	while next <= LEVELS:
		var run: CalmCameraRun = CalmCameraRun.new(next, until, view, ui)
		var runner: GdUnitSceneRunner = suite.scene_runner(run.build())
		var _fast: GdUnitSceneRunner = runner.set_time_factor(TIME_FACTOR)
		var played: Array[LevelFeel] = await run.play()
		run.free_view()
		for feel: LevelFeel in played:
			print(feel.line())
		feels.append_array(played)
		next = (played[-1].level if not played.is_empty() else next) + 1
	return feels


## Frees the view build() made. Call after play() returns.
func free_view() -> void:
	_container.free()


## Plays the Run (built and in the tree) from Level `first` (Levels before it are
## skipped at their Intro) and returns a measurement per Level it reached. Each
## Level is measured to its Boss Warning (Until.WARNING) or through its boss
## (Until.BOSS, BOSS_SAMPLE_S at most), then skipped, so the Run goes on to the
## next. A Game Over ends the Run early: run again from the next Level.
func play() -> Array[LevelFeel]:
	var subscribed: Array[int] = [
		Events.flow.game_state_changed.connect(_on_state),
		Events.run.level_intro_started.connect(_on_intro),
		Events.boss.boss_defeated.connect(_on_boss_defeated),
	]
	Subscriptions.require_ok("CalmCameraRun", subscribed)
	var developer: GameSettings = GameSettings.new()
	developer.developer_mode = true
	Events.profile.announce_settings_change_requested(developer)
	if _until == Until.BOSS:
		# Only the boss's place on screen is measured, and it holds station on
		# the mech whether or not the mech is hit: an invulnerable mech reaches
		# every boss. The Skirmish's shake keeps every hit (Until.WARNING).
		Events.dev.announce_dev_command_requested(DevCommand.Command.TOGGLE_INVULNERABILITY)
	var stage: FlightStage = _main.get_node("FlightStage") as FlightStage
	var run: RunDirector = _main.get_node("Run") as RunDirector
	var hud: Hud = (_main.get_node("Ui/UiRoot") as UiRoot).screen(&"Hud") as Hud
	var rig: CameraRig = stage.camera_rig()
	var pilot: Autopilot = Autopilot.new(_main)
	_main.add_child(pilot)
	var feels: Array[LevelFeel] = []
	var flown: float = 0.0
	while pilot.flown < LIMIT_S and not _run_over():
		await pilot.ticked
		var step: float = pilot.flown - flown
		flown = pilot.flown
		if _level < _first:
			_skip_at(GameState.Phase.LEVEL_INTRO)
			continue
		if feels.is_empty() or feels[-1].level != _level:
			var started: LevelFeel = LevelFeel.new()
			started.level = _level
			feels.append(started)
		var feel: LevelFeel = feels[-1]
		if _phase == GameState.Phase.SKIRMISH and _until == Until.BOSS:
			# Straight to the boss: its Skirmish is the other suite's to measure.
			_fill_gauge_once()
		elif _phase == GameState.Phase.SKIRMISH:
			feel.skirmish_s += step
			feel.shake_shares.append(rig.shake_view_share())
		elif _phase == GameState.Phase.BOSS_WARNING and _until == Until.WARNING:
			_skip_at(GameState.Phase.BOSS_WARNING)
		elif _phase == GameState.Phase.BOSS_FIGHT:
			var boss: Boss = run.arena().boss()
			if boss != null and boss.state() in [Boss.State.ENTERING, Boss.State.FIGHTING]:
				feel.boss_s += step
				var under: String = boss_under_hud(boss, rig.camera(), hud)
				if under != "":
					feel.boss_under_hud_s += step
					if not feel.under.has(under):
						feel.under[under] = 0.0
					feel.under[under] += step
			if feel.boss_s >= BOSS_SAMPLE_S and not _boss_done:
				_skip_at(GameState.Phase.BOSS_FIGHT)
	pilot.queue_free()
	await pilot.tree_exited
	Events.flow.game_state_changed.disconnect(_on_state)
	Events.run.level_intro_started.disconnect(_on_intro)
	Events.boss.boss_defeated.disconnect(_on_boss_defeated)
	Events.profile.announce_settings_change_requested(GameSettings.new())
	return feels


## Skips the current Level once, while it is in `phase`.
func _skip_at(phase: GameState.Phase) -> void:
	if _phase == phase and _skipped < _level:
		_skipped = _level
		Events.dev.announce_dev_command_requested(DevCommand.Command.SKIP_LEVEL)


## Fills the current Level's Boss Gauge once (the Developer console's command).
func _fill_gauge_once() -> void:
	if _filled < _level:
		_filled = _level
		Events.dev.announce_dev_command_requested(DevCommand.Command.FILL_BOSS_GAUGE)


func _run_over() -> bool:
	return _phase in [GameState.Phase.GAME_OVER, GameState.Phase.VICTORY]


## The first drawn HUD control (a label's text, a bar, the lives or a tutorial
## banner) that the boss's hull, projected through `camera`, intersects, or "".
static func boss_under_hud(boss: Boss, camera: Camera3D, hud: Hud) -> String:
	var hull: Rect2 = boss.look().hull_rect()
	var canvas: Vector2 = hud.get_viewport_rect().size
	var proj: Projection = Projection.create_perspective(
		camera.fov, canvas.x / canvas.y, camera.near, camera.far
	)
	var to_camera: Transform3D = camera.global_transform.affine_inverse()
	var corners: Array[Vector2] = [
		hull.position,
		hull.end,
		Vector2(hull.position.x, hull.end.y),
		Vector2(hull.end.x, hull.position.y)
	]
	var screen: Rect2 = Rect2()
	for i: int in corners.size():
		var world: Vector3 = boss.global_position + Vector3(corners[i].x, corners[i].y, 0.0)
		var local: Vector3 = to_camera * world
		var clip: Vector4 = proj * Vector4(local.x, local.y, local.z, 1.0)
		var ndc: Vector2 = Vector2(clip.x / clip.w, clip.y / clip.w)
		var point: Vector2 = Vector2((ndc.x + 1.0) * 0.5 * canvas.x, (1.0 - ndc.y) * 0.5 * canvas.y)
		screen = Rect2(point, Vector2.ZERO) if i == 0 else screen.expand(point)
	for control: Control in drawn_controls(hud):
		if screen.intersects(ink_rect(control)):
			return _describe(control)
	return ""


## Every visible control under `root` that draws something.
static func drawn_controls(root: Node) -> Array[Control]:
	var found: Array[Control] = []
	for child: Node in root.get_children():
		if not child is Control:
			continue
		var control: Control = child as Control
		# A faded-out control (the 1UP pop after its fade) draws nothing.
		if not control.is_visible_in_tree() or control.modulate.a < 0.05:
			continue
		var draws: bool = (
			(control is Label and (control as Label).text != "")
			or control is ProgressBar
			or control is LifeIcons
			or control is TutorialBanner
		)
		if draws and control.size != Vector2.ZERO:
			found.append(control)
		found.append_array(drawn_controls(control))
	return found


## Where `control` draws: a label's text (aligned in its rect, which may be
## much wider), or the whole rect of anything else.
static func ink_rect(control: Control) -> Rect2:
	var rect: Rect2 = control.get_global_rect()
	if not control is Label:
		return rect
	var label: Label = control as Label
	var font: Font = label.get_theme_font(&"font")
	var font_size: int = label.get_theme_font_size(&"font_size")
	var width: float = 0.0
	for line: String in label.text.split("\n"):
		width = maxf(width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	width = minf(width, rect.size.x)
	var slack: float = rect.size.x - width
	var shift: float = 0.0
	if label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		shift = slack * 0.5
	elif label.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		shift = slack
	return Rect2(rect.position + Vector2(shift, 0.0), Vector2(width, rect.size.y))


static func _describe(control: Control) -> String:
	if control is Label:
		return "label '%s'" % (control as Label).text
	if control is LifeIcons:
		return "lives"
	if control is TutorialBanner:
		return "tutorial banner"
	return control.get_class()


func _on_state(_from: GameState.Phase, to: GameState.Phase) -> void:
	_phase = to


func _on_intro(level_number: int, _name: String, _objective: String, _duration: float) -> void:
	_level = level_number
	_boss_done = false


func _on_boss_defeated(_boss_id: StringName, _position: Vector3) -> void:
	_boss_done = true
