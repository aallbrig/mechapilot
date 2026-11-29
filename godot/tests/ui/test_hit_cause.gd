extends GdUnitTestSuite
## Show what hit you (#152): every hit on the player names the enemy or boss
## behind it on `player_hit`; the HUD shows a cause label, the HitMarker
## points an arrow from the mech toward the attacker, which blinks; tips stay
## clear of the flight area and hide through a death; and the first death of a
## Run shows a hint matched to its cause.

const STEP: float = FightHarness.STEP
## Game seconds to wait for an ordered enemy to land its hit.
const HIT_LIMIT: float = 20.0
## How closely (radians) the arrow must point at the attacker.
const AIM_TOLERANCE: float = 0.05
## The share of each side of the screen around the flight area (#152: the
## central 60% stays clear of tips).
const EDGE_SHARE: float = 0.2
const TIP_SIZES: Array[Vector2] = [
	UiHarness.LANDSCAPE, Vector2(853.0, 640.0), Vector2(640.0, 1385.0), UiHarness.PORTRAIT
]

var _hits: Array[DamageSource.Source] = []
var _attackers: Array[Attacker] = []
var _framed: Array[Attacker] = []


func _on_killer_framed(killer: Attacker) -> void:
	_framed.append(killer)


func _on_player_hit(
	source: DamageSource.Source, _position: Vector3, _attack_damage: int, attacker: Attacker
) -> void:
	_hits.append(source)
	_attackers.append(attacker)


## A fight with the real screens on its bus, in Level 1's Skirmish.
func _fight_with_hud() -> FightHarness:
	_hits.clear()
	_attackers.clear()
	var h: FightHarness = FightHarness.new()
	add_child(h.world)
	var host: Control = Control.new()
	host.size = UiHarness.LANDSCAPE
	var ui: UiRoot = (load("res://ui/ui_root.tscn") as PackedScene).instantiate() as UiRoot
	ui.use_bus(h.bus)
	host.add_child(ui)
	h.world.add_child(host)
	var _heard: GdUnitAssert = assert_int(h.bus.player.player_hit.connect(_on_player_hit)).is_equal(
		OK
	)
	h.reach_skirmish()
	return h


func _hud_of(h: FightHarness) -> Hud:
	var hosts: Array[Node] = h.world.get_children().filter(
		func(n: Node) -> bool: return n is Control
	)
	return ((hosts[0] as Control).get_child(0) as UiRoot).screen(&"Hud") as Hud


## Steps the fight until the first hit lands (or HIT_LIMIT passes).
func _until_hit(h: FightHarness) -> void:
	var left: float = HIT_LIMIT
	while _hits.is_empty() and left > 0.0:
		h.advance(STEP)
		left -= STEP


func _assert_arrow_at(h: FightHarness, at: Vector3, what: String) -> void:
	var marker: HitMarker = h.director.hit_marker()
	marker.refresh(0.0)
	var from: Vector2 = marker.projector.to_screen(h.mech.position, marker.size)
	var want: Vector2 = (marker.projector.to_screen(at, marker.size) - from).normalized()
	var _shown: GdUnitAssert = (
		assert_bool(marker.arrow_shown())
		. override_failure_message("no arrow toward the %s" % what)
		. is_true()
	)
	var _aimed: GdUnitAssert = assert_float(marker.arrow_direction().angle_to(want)).is_between(
		-AIM_TOLERANCE, AIM_TOLERANCE
	)


func test_hit_shows_its_cause() -> void:
	# A Heavy's aimed shot: its kind and id ride on player_hit, the HUD names
	# it, the Heavy blinks and the arrow follows it as it flies.
	var h: FightHarness = _fight_with_hud()
	var heavy: Enemy = h.order(EnemyKind.Kind.HEAVY, 0.0, 18.0)
	_until_hit(h)
	var _shot: GdUnitAssert = assert_array(_hits).is_equal([DamageSource.Source.ENEMY_BULLET])
	var by: Attacker = _attackers[0]
	var _kind: GdUnitAssert = assert_int(by.kind).is_equal(EnemyKind.Kind.HEAVY)
	var _who: GdUnitAssert = assert_int(by.enemy_id).is_equal(heavy.enemy_id)
	var _label: GdUnitAssert = assert_str(_hud_of(h).cause_text()).is_equal("SHOT BY HEAVY")
	var _blinks: GdUnitAssert = assert_bool(heavy.is_marked()).is_true()
	h.advance(0.3)
	_assert_arrow_at(h, heavy.position, "Heavy")
	# The arrow and the label go once the moment has passed.
	h.director.hit_marker().refresh(HitMarker.SHOW_TIME)
	var _arrow_gone: GdUnitAssert = assert_bool(h.director.hit_marker().arrow_shown()).is_false()
	h.dispose()

	# A Fighter's ram: it is destroyed by the crash, so the arrow points at
	# where it was.
	h = _fight_with_hud()
	var fighter: Enemy = h.order(EnemyKind.Kind.FIGHTER, 0.0, 6.0)
	var fighter_id: int = fighter.enemy_id
	_until_hit(h)
	var _rammed: GdUnitAssert = assert_array(_hits).is_equal([DamageSource.Source.ENEMY_COLLISION])
	var _fighter: GdUnitAssert = assert_int(_attackers[0].enemy_id).is_equal(fighter_id)
	var _ram_label: GdUnitAssert = assert_str(_hud_of(h).cause_text()).is_equal("RAMMED BY FIGHTER")
	_assert_arrow_at(h, _attackers[0].position, "Fighter's wreck")
	h.dispose()


func test_tips_stay_clear_of_flight_and_deaths() -> void:
	var problems: Array[String] = []
	for screen_size: Vector2 in TIP_SIZES:
		var h: UiHarness = UiHarness.new(screen_size)
		add_child(h.host)
		h.reach_title()
		h.bus.flow.announce_play_requested()
		h.run.advance(h.run.levels[0].intro_duration + RunHarness.STEP)
		var hud: Hud = h.screen(&"Hud") as Hud
		var flight: Rect2 = Rect2(screen_size * EDGE_SHARE, screen_size * (1.0 - 2.0 * EDGE_SHARE))
		for prompt: int in TutorialPrompt.Id.size():
			h.bus.run.announce_tutorial_prompt_shown(prompt as TutorialPrompt.Id)
			await await_idle_frame()
			await await_idle_frame()
			var rect: Rect2 = hud.tutorial_rect()
			if hud.tutorial_text() == "":
				problems.append("%s prompt %d not shown" % [screen_size, prompt])
			elif rect.intersects(flight):
				problems.append(
					"%s prompt %d over the flight area: %s" % [screen_size, prompt, rect]
				)
		# A death hides the tip until the respawn's invulnerability ends.
		h.run.lose_life()
		await await_idle_frame()
		if hud.tutorial_text() != "":
			problems.append("%s tip shown while dead" % screen_size)
		h.run.advance(RunRules.RESPAWN_DELAY + RunHarness.STEP)
		await await_idle_frame()
		if h.run.respawns != 1 or hud.tutorial_text() != "":
			problems.append("%s tip shown while respawning" % screen_size)
		h.run.advance(RunRules.RESPAWN_INVULNERABILITY + RunHarness.STEP)
		await await_idle_frame()
		if hud.tutorial_text() == "":
			problems.append("%s tip not back after the respawn" % screen_size)
		h.dispose()
	var _clear: GdUnitAssert = assert_array(problems).is_empty()


func test_first_death_shows_cause_hint() -> void:
	var causes: Dictionary[DamageSource.Source, Attacker] = {
		DamageSource.Source.BOMB: Attacker.enemy(EnemyKind.Kind.BOMBER, 7, Vector3(4.0, 9.0, 0.0)),
		DamageSource.Source.ENEMY_COLLISION:
		Attacker.enemy(EnemyKind.Kind.FIGHTER, 8, Vector3(-3.0, 0.0, 0.0)),
		DamageSource.Source.BOSS_ATTACK: Attacker.boss("Albatross", Vector3(0.0, 8.0, 0.0)),
	}
	var labels: Dictionary[DamageSource.Source, String] = {
		DamageSource.Source.BOMB: "BOMBER BOMB",
		DamageSource.Source.ENEMY_COLLISION: "RAMMED BY FIGHTER",
		DamageSource.Source.BOSS_ATTACK: "BLASTED BY ALBATROSS",
	}
	for source: DamageSource.Source in causes:
		var h: UiHarness = UiHarness.new()
		add_child(h.host)
		h.reach_title()
		h.bus.flow.announce_play_requested()
		h.run.advance(h.run.levels[0].intro_duration + RunHarness.STEP)
		var hud: Hud = h.screen(&"Hud") as Hud
		h.run.lose_life(source, causes[source])
		await await_idle_frame()
		var _label: GdUnitAssert = assert_str(hud.cause_text()).is_equal(labels[source])
		var _hint: GdUnitAssert = assert_str(hud.death_hint_text()).is_equal(
			"[%s] %s" % [InputGlyphs.TIP, HitCauseText.hint(source)]
		)
		# The respawn clears it, and the second death of the Run shows no hint.
		h.run.advance(RunRules.RESPAWN_DELAY + RunHarness.STEP)
		await await_idle_frame()
		var _cleared: GdUnitAssert = assert_str(hud.death_hint_text()).is_empty()
		h.run.lose_life()
		await await_idle_frame()
		var _second: GdUnitAssert = assert_str(hud.cause_text()).is_equal("RAMMED BY FIGHTER")
		var _once: GdUnitAssert = assert_str(hud.death_hint_text()).is_empty()
		h.dispose()
	# Every cause has its own hint.
	var hints: Array[String] = []
	for source: int in DamageSource.Source.size():
		var hint: String = HitCauseText.hint(source as DamageSource.Source)
		if not hints.has(hint):
			hints.append(hint)
	var _distinct: GdUnitAssert = assert_int(hints.size()).is_equal(DamageSource.Source.size())


## The death slow-mo frames the killer: the marker asks once per death, with
## the attacker of the killing hit, and the camera eases toward it (keeping the
## wreck on screen) until the respawn snaps it back.
func test_death_frames_the_killer() -> void:
	var h: FightHarness = _fight_with_hud()
	_framed.clear()
	var marker: HitMarker = h.director.hit_marker()
	var _heard: GdUnitAssert = assert_int(marker.killer_framed.connect(_on_killer_framed)).is_equal(
		OK
	)
	var killer: Attacker = Attacker.enemy(EnemyKind.Kind.BOMBER, 3, Vector3(30.0, 12.0, 0.0))
	h.run.lose_life(DamageSource.Source.BOMB, killer)
	var _once: GdUnitAssert = assert_array(_framed).is_equal([killer])
	var _held: GdUnitAssert = assert_bool(marker.arrow_shown()).is_true()
	h.dispose()

	var rig: CameraRig = auto_free(CameraRig.new())
	add_child(rig)
	rig.set_process(false)
	rig.snap_to(Vector3.ZERO)
	rig.frame_killer(killer)
	for _i: int in 120:
		rig.advance(1.0 / 60.0, Vector3.ZERO, Vector3.ZERO)
	var offset: Vector3 = rig.killer_offset()
	var reach: Vector2 = (
		CameraRig.visible_half_extents(CameraRig.DISTANCE, 16.0 / 9.0, CameraRig.FOV)
		* CameraRig.KILLER_REACH
	)
	var _toward: GdUnitAssert = assert_bool(offset.x > 0.0 and offset.y > 0.0).is_true()
	var _wreck_kept: GdUnitAssert = (
		assert_bool(offset.x <= reach.x + 1e-3 and offset.y <= reach.y + 1e-3).is_true()
	)
	rig.snap_to(Vector3.ZERO)
	var _released: GdUnitAssert = assert_vector(rig.killer_offset()).is_equal(Vector3.ZERO)
	# A wreck off the camera's centre, its killer far the other way: the pull
	# stops where the wreck would leave the safe frame.
	var wreck: Vector3 = Vector3(9.0, -6.0, 0.0)
	rig.frame_killer(Attacker.enemy(EnemyKind.Kind.FIGHTER, 4, Vector3(-60.0, 40.0, 0.0)))
	var safe: Vector2 = CameraRig.safe_frame_for(CameraRig.DISTANCE, 16.0 / 9.0, CameraRig.FOV)
	var worst: Vector2 = Vector2.ZERO
	for _i: int in 240:
		rig.advance(1.0 / 60.0, wreck, Vector3.ZERO)
		var seen: Vector3 = wreck - rig.camera().position
		worst = Vector2(maxf(worst.x, absf(seen.x)), maxf(worst.y, absf(seen.y)))
	var _in_safe_frame: GdUnitAssert = (
		assert_bool(worst.x <= safe.x + 1e-3 and worst.y <= safe.y + 1e-3)
		. override_failure_message("wreck left the safe frame: %s vs %s" % [worst, safe])
		. is_true()
	)


## The hit flash wins over the attacker blink: the player's shots on a marked
## enemy still flash on every tick the blink would hide it.
func test_hit_flash_wins_over_attacker_blink() -> void:
	var h: FightHarness = _fight_with_hud()
	var heavy: Enemy = h.order(EnemyKind.Kind.HEAVY, PI * 0.5, 20.0)
	heavy.mark_attacker()
	var missed: int = 0
	for _i: int in 30:
		var _killed: bool = heavy.take_hits(0, Vector3.LEFT)
		heavy.step(STEP * 0.5, h.director.target(), h.director.field().shots(), 1.0)
		if not heavy.look().is_flashing():
			missed += 1
	var _always_flashes: GdUnitAssert = assert_int(missed).is_equal(0)
	var _still_marked: GdUnitAssert = assert_bool(heavy.is_marked()).is_true()
	h.dispose()


## The cause label fits every screen, even at the peak of its pop and of the
## death punch: every boss name with every verb, on a 16:9 desktop and on
## phones in portrait (window sizes, mapped to UI units as project.godot does).
func test_cause_label_fits_every_screen() -> void:
	var windows: Array[Vector2] = [
		Vector2(640.0, 1138.0), Vector2(390.0, 844.0), Vector2(1280.0, 720.0)
	]
	var problems: Array[String] = []
	for window: Vector2 in windows:
		var screen_size: Vector2 = window * (640.0 / minf(window.x, window.y))
		var h: UiHarness = UiHarness.new(screen_size, false)
		add_child(h.host)
		h.reach_title()
		h.bus.flow.announce_play_requested()
		h.run.advance(h.run.levels[0].intro_duration + RunHarness.STEP)
		var hud: Hud = h.screen(&"Hud") as Hud
		var bounds: Rect2 = Rect2(Vector2.ZERO, screen_size)
		for level: LevelDefinition in h.run.levels:
			var boss: Attacker = Attacker.boss(level.boss.display_name, Vector3.ZERO)
			for source: int in DamageSource.Source.size():
				var cause: DamageSource.Source = source as DamageSource.Source
				h.bus.player.announce_player_hit(cause, Vector3.ZERO, 0, boss)
				await await_idle_frame()
				var popped: Rect2 = hud.cause_peak_rect()
				if not bounds.encloses(popped):
					problems.append("%s hit %s: %s" % [window, hud.cause_text(), popped])
				h.bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
				await await_idle_frame()
				await await_idle_frame()
				var punched: Rect2 = hud.cause_peak_rect()
				if not bounds.encloses(punched):
					problems.append("%s death %s: %s" % [window, hud.cause_text(), punched])
				h.bus.player.announce_player_respawned()
		h.dispose()
	var _fits: GdUnitAssert = assert_array(problems).is_empty()
