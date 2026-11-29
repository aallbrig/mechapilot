extends GdUnitTestSuite
## Screen-size bands (#151): the camera and the craft are framed together so the
## player mech has presence (8 to 12% of the viewport height), every enemy kind
## reads as a craft rather than a dot (its longest on-screen extent at least 3%
## of the viewport height), and the HUD and the world pop-ups use text of 18 px
## or more at 720p. Sizes are measured in pixels: the real models are posed in
## a SubViewport of the screen's size, in front of the real CameraRig, and the
## corners of every mesh's box are projected through its Camera3D.

const TICK: float = 1.0 / 60.0
const LANDSCAPE: Vector2i = Vector2i(1280, 720)
## A phone held upright (390x844 CSS pixels).
const PORTRAIT: Vector2i = Vector2i(390, 844)
const MECH_BAND_MIN: float = 0.08
const MECH_BAND_MAX: float = 0.12
const ENEMY_FLOOR: float = 0.03
const MIN_TEXT_PX: float = 18.0
## Flights the mech is measured through: each move is held for HOLD ticks, so
## the poses cover cruising, climbing, diving, braking and coasting.
const MOVES: Array[Vector2] = [
	Vector2.ZERO,
	Vector2.RIGHT,
	Vector2(1.0, 1.0),
	Vector2(-1.0, -1.0),
	Vector2.LEFT,
	Vector2.ZERO,
]
const HOLD: int = 40
const SAMPLE_EVERY: int = 10


func test_player_mech_screen_size_in_band() -> void:
	var out_of_band: Array[String] = []
	var samples: int = 0
	for screen: Vector2i in [LANDSCAPE, PORTRAIT]:
		var view: SubViewport = _view(screen)
		var rig: CameraRig = _rig(view, screen)
		var mech: PlayerMech = PlayerMech.new()
		mech.tuning = MechTuning.new()
		mech.rng.seed = 7
		view.add_child(mech)
		rig.snap_to(mech.position)
		for move: Vector2 in MOVES:
			for i: int in HOLD:
				var intent: PilotIntent = PilotIntent.new()
				intent.move = move
				intent.aim = Vector2.RIGHT
				mech.tick(TICK, intent)
				rig.advance(TICK, mech.position, mech.velocity)
				if i % SAMPLE_EVERY != 0:
					continue
				samples += 1
				var share: float = _screen_rect(rig.camera(), mech).size.y / screen.y
				if share < MECH_BAND_MIN or share > MECH_BAND_MAX:
					out_of_band.append("%s move %s: %.3f" % [screen, move, share])
		view.free()
	var _sampled: GdUnitAssert = assert_int(samples).is_greater(20)
	var _in_band: GdUnitAssert = assert_array(out_of_band).is_empty()


func test_enemy_screen_size_floor() -> void:
	var too_small: Array[String] = []
	var measured: int = 0
	for screen: Vector2i in [LANDSCAPE, PORTRAIT]:
		var view: SubViewport = _view(screen)
		var rig: CameraRig = _rig(view, screen)
		rig.snap_to(Vector3.ZERO)
		for kind: EnemyKind.Kind in EnemyKind.Kind.values():
			# Fully grown (the model at its kind's look_scale), side-on at the
			# centre of the play plane, as it flies.
			var look: EnemyLook = EnemyLook.new(kind, EnemyProfile.of(kind).look_scale)
			view.add_child(look)
			var rect: Rect2 = _screen_rect(rig.camera(), look)
			var share: float = maxf(rect.size.x, rect.size.y) / screen.y
			measured += 1
			if share < ENEMY_FLOOR:
				too_small.append("%s %s: %.3f" % [screen, EnemyKind.Kind.find_key(kind), share])
			look.free()
		view.free()
	var _all_kinds: GdUnitAssert = assert_int(measured).is_equal(EnemyKind.Kind.size() * 2)
	var _readable: GdUnitAssert = assert_array(too_small).is_empty()


func test_hud_and_popup_text_readable_size() -> void:
	var too_small: Array[String] = []
	# HUD: theme font sizes are in UI pixels; the canvas_items stretch maps the
	# window's shorter side onto the base height, so 720p scales them by 720/640.
	var base_height: int = ProjectSettings.get_setting("display/window/size/viewport_height")
	var ui_scale: float = float(LANDSCAPE.y) / float(base_height)
	var h: UiHarness = UiHarness.new(UiHarness.LANDSCAPE)
	add_child(h.host)
	h.reach_title()
	h.bus.flow.announce_play_requested()
	h.run.advance(h.run.levels[0].intro_duration + RunHarness.STEP)
	await await_idle_frame()
	var hud: Hud = h.screen(&"Hud") as Hud
	var labels: Array[Label] = _labels_below(hud)
	for label: Label in labels:
		var px: float = label.get_theme_font_size(&"font_size") * ui_scale
		if px < MIN_TEXT_PX:
			too_small.append("HUD %s: %.1f px" % [label.text, px])
	h.dispose()
	# World pop-ups: the em height of each pop-up's text, projected at 720p from
	# a kill and a repair at the centre of the view.
	var bus: EventBus = EventBus.new()
	var view: SubViewport = _view(LANDSCAPE)
	var rig: CameraRig = _rig(view, LANDSCAPE)
	rig.snap_to(Vector3.ZERO)
	var popups: ScorePopups = ScorePopups.new()
	view.add_child(popups)
	popups.bind(bus)
	bus.run.announce_kill_scored(100, 1, Vector3.ZERO)
	bus.player.announce_repair_collected(Vector3.ZERO)
	var shown: Array[Label3D] = popups.shown_labels()
	for label: Label3D in shown:
		var px: float = _label_em_px(rig.camera(), label)
		if px < MIN_TEXT_PX:
			too_small.append("popup %s: %.1f px" % [label.text, px])
	view.free()
	bus.free()
	var _hud_seen: GdUnitAssert = assert_int(labels.size()).is_greater(2)
	var _popups_seen: GdUnitAssert = assert_int(shown.size()).is_equal(2)
	var _readable: GdUnitAssert = assert_array(too_small).is_empty()


## The closer view and the Level's spawn ring fit together: with the camera on
## the mech, every enemy (even the longest kind) appears wholly outside the
## landscape view, and its centre spawns inside the Play Sphere (a Squadron's
## whole formation too), so it flies in from off screen instead of popping up in view
## or being culled at once.
func test_enemies_spawn_outside_the_landscape_view() -> void:
	var levels: Array[LevelDefinition] = LevelLibrary.all_levels()
	var _levels_seen: GdUnitAssert = assert_int(levels.size()).is_greater(0)
	var _coherent: GdUnitAssert = assert_array(_spawn_incoherence(LANDSCAPE, levels)).is_empty()


## The same on an upright phone, whose view is narrow but taller.
func test_enemies_spawn_outside_the_portrait_view() -> void:
	var levels: Array[LevelDefinition] = LevelLibrary.all_levels()
	var _levels_seen: GdUnitAssert = assert_int(levels.size()).is_greater(0)
	var _coherent: GdUnitAssert = assert_array(_spawn_incoherence(PORTRAIT, levels)).is_empty()


## Every way `levels`' spawn rings break the rule on `screen`.
func _spawn_incoherence(screen: Vector2i, levels: Array[LevelDefinition]) -> Array[String]:
	var longest: float = 0.0
	for kind: EnemyKind.Kind in EnemyKind.Kind.values():
		longest = maxf(longest, EnemyLook.MODEL_LENGTH * EnemyProfile.of(kind).look_scale)
	var aspect: float = float(screen.x) / float(screen.y)
	var half: Vector2 = CameraRig.visible_half_extents(
		CameraRig.distance_for_aspect(aspect), aspect, CameraRig.FOV
	)
	var incoherent: Array[String] = []
	for level: LevelDefinition in levels:
		var formation: float = 0.0
		for pattern: LevelDefinition.SquadronPattern in level.squadrons:
			formation = maxf(formation, SquadronFormation.reach(pattern.formation, pattern.size))
		var nearest: float = level.spawn.spawn_distance - longest * 0.5
		# The Play Sphere culls by centre. Lone enemies spawn up to the jitter
		# out; a Squadron's leader spawns on the ring and its slots trail it.
		var farthest: float = (
			level.spawn.spawn_distance + maxf(level.spawn.spawn_distance_jitter, formation)
		)
		if nearest <= half.length():
			incoherent.append("%s %s spawns in view: %.1f" % [screen, level.id, nearest])
		if farthest >= level.play_sphere_radius:
			incoherent.append(
				"%s %s spawns at the sphere's edge: %.1f" % [screen, level.id, farthest]
			)
	return incoherent


## A SubViewport of `screen` pixels in this suite's tree.
func _view(screen: Vector2i) -> SubViewport:
	var view: SubViewport = SubViewport.new()
	view.size = screen
	view.own_world_3d = true
	add_child(view)
	return view


func _rig(view: SubViewport, screen: Vector2i) -> CameraRig:
	var rig: CameraRig = CameraRig.new()
	rig.set_process(false)
	view.add_child(rig)
	rig.set_view_aspect(float(screen.x) / float(screen.y))
	rig.camera().current = true
	return rig


## The pixel rectangle covering every visible mesh below `node`, seen by `cam`.
func _screen_rect(cam: Camera3D, node: Node) -> Rect2:
	var rect: Rect2 = Rect2()
	var found: bool = false
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var m: MeshInstance3D = n as MeshInstance3D
		if m == null or m.mesh == null or not m.is_visible_in_tree():
			continue
		var box: AABB = m.global_transform * m.mesh.get_aabb()
		for i: int in 8:
			var p: Vector2 = cam.unproject_position(box.get_endpoint(i))
			rect = rect.expand(p) if found else Rect2(p, Vector2.ZERO)
			found = true
	return rect


## The on-screen height (pixels) of one em of `label`'s text.
func _label_em_px(cam: Camera3D, label: Label3D) -> float:
	var at: Vector3 = label.global_position
	var em: float = label.font_size * label.pixel_size * label.global_basis.get_scale().y
	return absf(cam.unproject_position(at).y - cam.unproject_position(at + Vector3.UP * em).y)


func _labels_below(node: Node) -> Array[Label]:
	var labels: Array[Label] = []
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is Label:
			labels.append(n as Label)
	return labels
