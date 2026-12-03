extends GdUnitTestSuite
## Material effects on the mechs, enemies and bosses (#196): the per-sky rim
## light, the white hit flash that fades on the shared material, the kill
## dissolve, and the energy shield bubble on a boss's entry and shielded phase
## and on the player's respawn window.

const STEP: float = FieldHarness.STEP
## Where a hull probe sits, as a share of the hull's top edge (clear of the bays).
const HULL_PROBE: float = 0.75
## Skies whose silhouettes the rim light must lift (bright dawn and sunset,
## and orbit's Earth).
const RIM_SKIES: Array[StringName] = [&"dawn", &"sunset", &"orbit"]

var _h: FieldHarness
var _health: BossHealth
var _arena: BossArena


func before_test() -> void:
	_h = FieldHarness.new()
	add_child(_h.field)
	_health = BossHealth.new(_h.bus)
	_arena = BossArena.new()
	add_child(_arena)
	_arena.setup(_h.bus, _h.levels, _h.field)


func after_test() -> void:
	MaterialFx.apply_settings(GameSettings.new())
	_arena.free()
	_h.dispose()


func _summon(level_number: int) -> Boss:
	_h.enter_level(level_number)
	var boss: BossDefinition = _h.levels[level_number - 1].boss
	_h.bus.flow.announce_game_state_changed(
		GameState.Phase.BOSS_WARNING, GameState.Phase.BOSS_FIGHT
	)
	_health.arm(boss)
	_h.bus.boss.announce_boss_summoned(boss.id, boss.display_name, boss.health, boss.phases.size())
	return _arena.boss()


func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 1e-6:
		_arena.step(STEP)
		_h.field.step(STEP)
		left -= STEP


func _enter(boss: Boss) -> void:
	var guard: int = 0
	while boss.state() == Boss.State.ENTERING and guard < 1000:
		_advance(STEP)
		guard += 1


func _flash_of(enemy: Enemy) -> float:
	return enemy.look().model().pieces()[0].flash()


func _dissolve_of(enemy: Enemy) -> float:
	return enemy.look().model().pieces()[0].dissolve()


func test_every_sky_sets_the_rim_light() -> void:
	var wrong: Array[String] = []
	for sky_id: StringName in SkyLibrary.ids():
		var sky: SkyEnvironment = SkyLibrary.instantiate(sky_id)
		add_child(sky)
		sky.follow(Vector3.ZERO)
		var hull: ShaderMaterial = VisualPiece.HULL_MATERIAL
		if hull.get_shader_parameter(&"rim_color") != sky.mech_rim_color:
			wrong.append("%s: the mechs' rim colour is not the sky's" % sky_id)
		if hull.get_shader_parameter(&"rim_energy") != sky.mech_rim_energy:
			wrong.append("%s: the mechs' rim energy is not the sky's" % sky_id)
		var glow: Variant = VisualPiece.HOSTILE_MATERIAL.get_shader_parameter(&"rim_glow")
		if glow != sky.hostile_rim_glow:
			wrong.append("%s: the enemies' rim glow is not the sky's" % sky_id)
		if sky_id in RIM_SKIES and sky.mech_rim_energy < 1.0:
			wrong.append("%s: rim energy %s is too faint" % [sky_id, sky.mech_rim_energy])
		# The rim stays cool, the player's colour, never the enemies' accent.
		if absf(sky.mech_rim_color.h - sky.hostile_accent.h) * 360.0 < 60.0:
			wrong.append("%s: the rim's hue is the enemies' accent" % sky_id)
		sky.free()
	var _lit: GdUnitAssert = assert_array(wrong).is_empty()


func test_enemy_hit_flash_fades_out() -> void:
	_h.enter_level(1)
	var enemy: Enemy = _h.order(EnemyKind.Kind.HEAVY, 0.0, 12.0)
	var _survived: bool = enemy.take_hits(1, Vector3.RIGHT)
	var white: float = _flash_of(enemy)
	var shared: bool = (
		enemy.look().model().pieces()[0].material_override == VisualPiece.HOSTILE_MATERIAL
	)
	_h.field.step(Enemy.FLASH_TIME * 0.75)
	var fading: float = _flash_of(enemy)
	_h.field.step(Enemy.FLASH_TIME)
	var done: float = _flash_of(enemy)
	var _white: GdUnitAssert = assert_float(white).is_equal(1.0)
	var _shared: GdUnitAssert = assert_bool(shared).is_true()
	var _fading: GdUnitAssert = assert_float(fading).is_between(0.01, 0.99)
	var _done: GdUnitAssert = assert_float(done).is_equal(0.0)


func test_killed_enemy_dissolves_then_parks() -> void:
	_h.enter_level(1)
	var enemy: Enemy = _h.order(EnemyKind.Kind.FIGHTER, 0.0, 12.0)
	var hit: bool = _h.field.resolve_shot(enemy.position, 0.3, Vector3.RIGHT)
	var out_of_play: bool = not enemy.is_active() and _h.field.active_enemies().is_empty()
	var shown: bool = enemy.visible and enemy.is_dissolving()
	_h.field.step(Enemy.DISSOLVE_TIME * 0.5)
	var halfway: float = _dissolve_of(enemy)
	_h.field.step(Enemy.DISSOLVE_TIME)
	var _hit: GdUnitAssert = assert_bool(hit).is_true()
	var _reported: GdUnitAssert = assert_bool(_h.destroyed.has(enemy.enemy_id)).is_true()
	var _out: GdUnitAssert = assert_bool(out_of_play).is_true()
	var _shown: GdUnitAssert = assert_bool(shown).is_true()
	var _halfway: GdUnitAssert = assert_float(halfway).is_between(0.3, 0.7)
	var _short: GdUnitAssert = assert_float(Enemy.DISSOLVE_TIME).is_between(0.3, 0.5)
	var _parked: GdUnitAssert = assert_bool(enemy.visible or enemy.is_dissolving()).is_false()


func test_dissolving_enemy_takes_no_shots() -> void:
	_h.enter_level(1)
	var enemy: Enemy = _h.order(EnemyKind.Kind.FIGHTER, 0.0, 12.0)
	var _killed: bool = _h.field.resolve_shot(enemy.position, 0.3, Vector3.RIGHT)
	var hits_before: int = _h.hits.size()
	var second: bool = _h.field.resolve_shot(enemy.position, 0.3, Vector3.RIGHT)
	# Nor does it ram the player while it burns away.
	_h.target.at = enemy.position
	_h.field.step(STEP)
	var _spent_nothing: GdUnitAssert = assert_bool(second).is_false()
	var _no_hit: GdUnitAssert = assert_int(_h.hits.size()).is_equal(hits_before)
	var _no_ram: GdUnitAssert = assert_array(_h.player_hits).is_empty()


func test_dissolving_enemies_are_reused_from_the_pool() -> void:
	_h.enter_level(1)
	var first: Enemy = _h.order(EnemyKind.Kind.FIGHTER, 0.0, 12.0)
	var _killed: bool = _h.field.resolve_shot(first.position, 0.3, Vector3.RIGHT)
	var pooled: int = _h.field.pooled_count()
	# No parked enemy is left: the dissolving one is cut short and reused.
	var second: Enemy = _h.order(EnemyKind.Kind.FIGHTER, PI, 12.0)
	var _reused: GdUnitAssert = assert_object(second).is_same(first)
	var _no_growth: GdUnitAssert = assert_int(_h.field.pooled_count()).is_equal(pooled)
	var _whole: GdUnitAssert = assert_float(_dissolve_of(second)).is_equal(0.0)
	var _live: GdUnitAssert = (
		assert_bool(second.is_active() and not second.is_dissolving()).is_true()
	)


## The shield strength shown on a boss's pieces: [hull pieces, bay pieces].
func _boss_shield_shown(boss: Boss) -> Array[float]:
	var hull: float = 0.0
	var bays: float = 0.0
	var model: BossVisual = boss.look().model()
	for piece: VisualPiece in model.pieces():
		var on_bay: bool = false
		for marker_name: StringName in model.extra_markers:
			var marker: Node3D = model.marker(marker_name)
			if String(marker_name).begins_with(BossLook.BAY_PREFIX) and marker != null:
				on_bay = on_bay or marker == piece or marker.is_ancestor_of(piece)
		if on_bay:
			bays = maxf(bays, piece.shield())
		else:
			hull = maxf(hull, piece.shield())
	return [hull, bays]


func test_boss_shield_raises_on_entry_and_breaks_when_fight_starts() -> void:
	var boss: Boss = _summon(1)
	var shield: ShieldState = boss.look().shield()
	var raised: bool = shield.is_up()
	_advance(STEP)
	var shown: float = _boss_shield_shown(boss)[0]
	var core_hidden: bool = not boss.look().is_core_shown()
	_enter(boss)
	var breaking: bool = shield.is_breaking()
	_advance(ShieldState.BREAK_TIME + STEP)
	var _raised: GdUnitAssert = assert_bool(raised).is_true()
	var _on_hull: GdUnitAssert = assert_float(shown).is_greater(0.0)
	var _core_behind: GdUnitAssert = assert_bool(core_hidden).is_true()
	var _breaks: GdUnitAssert = assert_bool(breaking).is_true()
	var _down: GdUnitAssert = assert_int(shield.state()).is_equal(ShieldState.State.DOWN)
	var _off_hull: GdUnitAssert = assert_float(_boss_shield_shown(boss)[0]).is_equal(0.0)
	var _core_out: GdUnitAssert = assert_bool(boss.look().is_core_shown()).is_true()


func test_leviathan_shield_breaks_with_its_bays() -> void:
	var boss: Boss = _summon(4)
	_enter(boss)
	var shield: ShieldState = boss.look().shield()
	var up_while_shielded: bool = boss.is_shielded() and shield.is_up()
	var shown: Array[float] = _boss_shield_shown(boss)
	var guard: int = 0
	while boss.phase() == 0 and guard < 1000:
		var _bay_hit: bool = _arena.resolve_shot(boss.weak_point(), 0.3)
		guard += 1
	var _up: GdUnitAssert = assert_bool(up_while_shielded).is_true()
	var _hull: GdUnitAssert = assert_float(shown[0]).is_greater(0.0)
	# The launch bays, the way in, stay bare.
	var _bare_bays: GdUnitAssert = assert_float(shown[1]).is_equal(0.0)
	var _exposed: GdUnitAssert = assert_bool(boss.is_shielded()).is_false()
	var _breaks: GdUnitAssert = assert_bool(shield.is_breaking()).is_true()


func test_shield_ripples_where_a_shot_glances() -> void:
	var boss: Boss = _summon(4)
	_enter(boss)
	var shield: ShieldState = boss.look().shield()
	var quiet: float = shield.ripple_age()
	var hull: Rect2 = boss.look().hull_rect()
	var on_hull: Vector3 = boss.position + Vector3(0.0, hull.end.y * HULL_PROBE, 0.0)
	var deflected: bool = _arena.resolve_shot(on_hull, 0.3)
	var piece: VisualPiece = boss.look().model().pieces()[0]
	var at: Variant = piece.get_instance_shader_parameter(MaterialFx.RIPPLE_AT)
	var age: Variant = piece.get_instance_shader_parameter(MaterialFx.RIPPLE_AGE)
	var _deflected: GdUnitAssert = assert_bool(deflected).is_true()
	var _was_quiet: GdUnitAssert = assert_float(quiet).is_equal(ShieldState.RIPPLE_SPENT)
	var _ripples: GdUnitAssert = assert_float(_number(age)).is_equal(0.0)
	var struck: Vector3 = at if at is Vector3 else Vector3.INF
	var _where_struck: GdUnitAssert = assert_vector(struck).is_equal_approx(
		Vector3(on_hull.x, on_hull.y, 0.0), Vector3.ONE * 0.001
	)


func test_boss_dissolves_at_the_end_of_its_defeat() -> void:
	var boss: Boss = _summon(1)
	_enter(boss)
	boss.begin_defeat()
	_advance(BossProfile.DEFEAT_TIME - Boss.DISSOLVE_TIME - STEP * 2.0)
	var whole: float = boss.look().model().pieces()[0].dissolve()
	_advance(Boss.DISSOLVE_TIME * 0.5)
	var burning: float = boss.look().model().pieces()[0].dissolve()
	var _whole: GdUnitAssert = assert_float(whole).is_equal(0.0)
	var _burning: GdUnitAssert = assert_float(burning).is_between(0.2, 0.8)


func test_respawn_shield_covers_the_invulnerability_window() -> void:
	var mech: PlayerMech = PlayerMech.new()
	mech.tuning = MechTuning.new()
	add_child(mech)
	var down_at_start: bool = not mech.shield().is_up()
	mech.destroy()
	mech.respawn(Vector3.ZERO)
	var raised: bool = mech.shield().is_up() and mech.shield().visible
	var refused: bool = not mech.take_hit(DamageSource.Source.ENEMY_BULLET, Vector3.LEFT)
	var rippled: bool = mech.shield().life().ripple_age() == 0.0
	var ticks: int = 0
	var broke: bool = false
	while mech.is_invulnerable() and ticks < 600:
		mech.tick(STEP, PilotIntent.new())
		broke = broke or mech.shield().is_breaking()
		ticks += 1
	var gone: bool = not mech.shield().visible
	# A hit window (not a respawn) shows no shield.
	var _landed: bool = mech.take_hit(DamageSource.Source.ENEMY_BULLET, Vector3.LEFT)
	var no_shield_on_hit: bool = not mech.shield().is_up()
	mech.free()
	var _down: GdUnitAssert = assert_bool(down_at_start).is_true()
	var _raised: GdUnitAssert = assert_bool(raised).is_true()
	var _refused: GdUnitAssert = assert_bool(refused).is_true()
	var _rippled: GdUnitAssert = assert_bool(rippled).is_true()
	var _window: GdUnitAssert = assert_int(ticks).is_between(100, 140)
	# It breaks inside the window and is gone by the time the window closes.
	var _breaks: GdUnitAssert = assert_bool(broke).is_true()
	var _gone: GdUnitAssert = assert_bool(gone).is_true()
	var _hit_only: GdUnitAssert = assert_bool(no_shield_on_hit).is_true()


## The break's flare hides enemy bullets on a pale sky (Dawn, Sunset), so it
## must be over while the player still cannot be hurt: on the first tick the
## player is vulnerable again, the shield has finished breaking.
func test_respawn_shield_break_ends_before_vulnerability() -> void:
	var mech: PlayerMech = PlayerMech.new()
	mech.tuning = MechTuning.new()
	add_child(mech)
	mech.destroy()
	mech.respawn(Vector3.ZERO)
	var ticks: int = 0
	var flare_while_vulnerable: int = 0
	while ticks < 600:
		mech.tick(STEP, PilotIntent.new())
		ticks += 1
		if not mech.is_invulnerable() and mech.shield().is_breaking():
			flare_while_vulnerable += 1
	var shown_after: bool = mech.shield().visible
	mech.free()
	var _no_flare: GdUnitAssert = assert_int(flare_while_vulnerable).is_equal(0)
	var _hidden: GdUnitAssert = assert_bool(shown_after).is_false()


func test_shield_raises_breaks_and_drops() -> void:
	var shield: ShieldState = ShieldState.new()
	var hidden: bool = not shield.is_shown()
	shield.raise()
	shield.advance(ShieldState.RAISE_TIME * 0.5)
	var half: float = shield.strength()
	shield.advance(ShieldState.RAISE_TIME)
	var up: bool = shield.state() == ShieldState.State.UP
	var breaks: Array[int] = [0]
	var err: Error = shield.broke.connect(_count.bind(breaks)) as Error
	shield.break_now()
	shield.break_now()
	shield.advance(ShieldState.BREAK_TIME * 0.5)
	var progress: float = shield.break_progress()
	shield.advance(ShieldState.BREAK_TIME)
	var down: bool = shield.state() == ShieldState.State.DOWN
	var no_ripple_when_down: bool = not shield.ripple(Vector3.ONE)
	shield.raise()
	shield.drop()
	var dropped: bool = shield.state() == ShieldState.State.DOWN
	var _connected: GdUnitAssert = assert_int(err).is_equal(OK)
	var _hidden: GdUnitAssert = assert_bool(hidden).is_true()
	var _fading_in: GdUnitAssert = assert_float(half).is_between(0.3, 0.7)
	var _up: GdUnitAssert = assert_bool(up).is_true()
	var _once: GdUnitAssert = assert_int(breaks[0]).is_equal(1)
	var _breaking: GdUnitAssert = assert_float(progress).is_between(0.3, 0.7)
	var _down: GdUnitAssert = assert_bool(down).is_true()
	var _quiet: GdUnitAssert = assert_bool(no_ripple_when_down).is_true()
	var _no_break_on_drop: GdUnitAssert = assert_bool(dropped).is_true()
	var _short: GdUnitAssert = assert_float(ShieldState.BREAK_TIME).is_between(0.25, 0.6)


func _count(counter: Array[int]) -> void:
	counter[0] += 1


func test_reduced_motion_tints_instead_of_flashing() -> void:
	var settings: GameSettings = GameSettings.new()
	MaterialFx.apply_settings(settings)
	var full: float = MaterialFx.flash_scale()
	var full_flare: Variant = MaterialFx.SHIELD_MATERIAL.get_shader_parameter(
		MaterialFx.FLARE_SCALE
	)
	settings.reduced_motion = true
	# Through the bus, as the game hears it.
	var director: RunDirector = RunDirector.new()
	add_child(director)
	var mech: PlayerMech = PlayerMech.new()
	add_child(mech)
	var shots: ShotPool = ShotPool.new()
	add_child(shots)
	var camera: Camera3D = Camera3D.new()
	add_child(camera)
	director.setup(_h.bus, _h.rng, _h.levels, mech, shots, camera)
	_h.bus.profile.announce_settings_changed(settings)
	var reduced: float = MaterialFx.flash_scale()
	var hostile: Variant = VisualPiece.HOSTILE_MATERIAL.get_shader_parameter(MaterialFx.FLASH_SCALE)
	var reduced_flare: Variant = MaterialFx.SHIELD_MATERIAL.get_shader_parameter(
		MaterialFx.FLARE_SCALE
	)
	director.free()
	mech.free()
	shots.free()
	camera.free()
	var _full: GdUnitAssert = assert_float(full).is_equal(1.0)
	var _full_flare: GdUnitAssert = assert_float(_number(full_flare)).is_equal(1.0)
	var _tint: GdUnitAssert = assert_float(reduced).is_equal(MaterialFx.REDUCED_FLASH)
	var _below: GdUnitAssert = assert_float(reduced).is_less(0.5)
	var _hostile: GdUnitAssert = assert_float(_number(hostile)).is_equal(reduced)
	var _dim_flare: GdUnitAssert = assert_float(_number(reduced_flare)).is_less(0.5)


## A Run's director stops hearing settings when it is freed, so the next Run
## (the feel collector plays several in one process) can listen again.
func test_freed_director_stops_hearing_settings() -> void:
	MaterialFx.apply_settings(GameSettings.new())
	var mech: PlayerMech = PlayerMech.new()
	add_child(mech)
	var shots: ShotPool = ShotPool.new()
	add_child(shots)
	var camera: Camera3D = Camera3D.new()
	add_child(camera)
	var director: RunDirector = RunDirector.new()
	add_child(director)
	director.setup(_h.bus, _h.rng, _h.levels, mech, shots, camera)
	director.free()
	var reduced: GameSettings = GameSettings.new()
	reduced.reduced_motion = true
	_h.bus.profile.announce_settings_changed(reduced)
	var heard: float = MaterialFx.flash_scale()
	mech.free()
	shots.free()
	camera.free()
	MaterialFx.apply_settings(GameSettings.new())
	var _deaf: GdUnitAssert = assert_float(heard).is_equal(1.0)


static func _number(value: Variant) -> float:
	return value if value is float else -1.0
