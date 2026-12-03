extends GdUnitTestSuite
## The shared post pass (#191): boss-hit shockwaves, the aberration pulse, the
## Evade speed lines and the low-Armor heartbeat vignette, the Screen effects
## setting and reduced motion.

const STEP: float = 1.0 / 60.0
## A main thump jumps the vignette by at least this share of its beat range.
const THUMP_SHARE: float = 0.63
## Near-empty Armor beats at least this much quicker (period ratio).
const QUICKER: float = 0.75

var _bus: EventBus
var _post: ScreenPost
var _camera: Camera3D


func before_test() -> void:
	_bus = EventBus.new()
	_post = ScreenPost.new()
	add_child(_post)
	_post.bind(_bus)


func after_test() -> void:
	_post.free()
	_bus.free()
	if _camera != null:
		_camera.free()


func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		_post.advance(STEP)
		left -= STEP


func _settings(effects: int, reduced_motion: bool) -> void:
	var settings: GameSettings = GameSettings.new()
	settings.screen_effects = effects
	settings.reduced_motion = reduced_motion
	_bus.profile.announce_settings_changed(settings)


## The strongest ring's radius and pull, sampled over `seconds`.
func _peak_ring(seconds: float) -> Vector2:
	var peak: Vector2 = Vector2.ZERO
	var left: float = seconds
	while left > 0.0:
		_post.advance(STEP)
		left -= STEP
		for ring: Vector4 in _post.rings():
			peak = Vector2(maxf(peak.x, ring.z), maxf(peak.y, ring.w))
	return peak


func test_boss_hit_ring_starts_at_the_projected_hit_point() -> void:
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.current = true
	_post.attach_camera(_camera)
	var right: Vector3 = Vector3(3.0, 0.0, -10.0)
	var expected: Vector2 = _camera.unproject_position(right) / _post.screen_size()
	_bus.boss.announce_boss_hit(2, right)
	_advance(STEP)
	var ring: Vector4 = _post.rings()[0]
	_advance(0.1)
	var grown: Vector4 = _post.rings()[0]
	_advance(ScreenPost.HIT_LIFE)
	var _x: GdUnitAssert = assert_float(ring.x).is_equal_approx(expected.x, 0.001)
	var _y: GdUnitAssert = assert_float(ring.y).is_equal_approx(expected.y, 0.001)
	var _right_side: GdUnitAssert = assert_float(ring.x).is_greater(0.5)
	var _pulls: GdUnitAssert = assert_float(ring.w).is_greater(0.0)
	var _grows: GdUnitAssert = assert_float(grown.z).is_greater(ring.z)
	var _fades: GdUnitAssert = assert_float(grown.w).is_less(ring.w)
	var _gone: GdUnitAssert = assert_int(_post.ring_count()).is_equal(0)


func test_ring_size_scales_with_the_event() -> void:
	_bus.boss.announce_boss_hit(1, Vector3.ZERO)
	var hit: Vector2 = _peak_ring(1.0)
	_bus.run.announce_boss_gauge_changed(30, 100)
	var gauge: Vector2 = _peak_ring(1.0)
	_bus.boss.announce_boss_phase_changed(1, 3)
	var phase: Vector2 = _peak_ring(1.0)
	_bus.boss.announce_boss_defeated(&"albatross", Vector3.ZERO)
	var defeat: Vector2 = _peak_ring(1.0)
	var _hit_lt_gauge: GdUnitAssert = assert_float(hit.x).is_less(gauge.x)
	var _gauge_lt_phase: GdUnitAssert = assert_float(gauge.x).is_less(phase.x)
	var _phase_lt_defeat: GdUnitAssert = assert_float(phase.x).is_less(defeat.x)
	var _pull_hit: GdUnitAssert = assert_float(hit.y).is_less(gauge.y)
	var _pull_gauge: GdUnitAssert = assert_float(gauge.y).is_less(phase.y)
	var _pull_phase: GdUnitAssert = assert_float(phase.y).is_less(defeat.y)


func test_boss_gauge_quarters_ring_once() -> void:
	var rings: Array[int] = []
	for points: int in [10, 20, 26, 30, 49, 51, 52, 76, 100]:
		_bus.run.announce_boss_gauge_changed(points, 100)
		rings.append(_post.ring_count())
		_advance(1.0)
	_bus.run.announce_run_started(1)
	_bus.run.announce_boss_gauge_changed(30, 100)
	var after_new_run: int = _post.ring_count()
	var _quarters: GdUnitAssert = assert_array(rings).is_equal([0, 0, 1, 0, 0, 1, 0, 1, 1])
	var _fresh: GdUnitAssert = assert_int(after_new_run).is_equal(1)


## The live rings' pulls, weakest first.
func _live_pulls() -> Array[float]:
	var pulls: Array[float] = []
	for ring: Vector4 in _post.rings():
		if ring.w > 0.0:
			pulls.append(ring.w)
	pulls.sort()
	return pulls


## True when `pulls` holds exactly `wanted`, to float precision.
func _same_pulls(pulls: Array[float], wanted: Array[float]) -> bool:
	if pulls.size() != wanted.size():
		return false
	for i: int in wanted.size():
		if not is_equal_approx(pulls[i], wanted[i]):
			return false
	return true


func test_rings_are_pooled_and_capped() -> void:
	var burst: Array[int] = []
	for _i: int in 3:
		_bus.boss.announce_boss_hit(1, Vector3.ZERO)
		burst.append(_post.ring_count())
	# Fill every slot with live rings at once: a hit, a gauge quarter, two phases.
	_bus.run.announce_boss_gauge_changed(30, 100)
	_bus.boss.announce_boss_phase_changed(1, 3)
	_bus.boss.announce_boss_phase_changed(2, 3)
	var full: int = _post.ring_count()
	# The defeat is stronger than the weakest ring (the hit): it takes that slot.
	_bus.boss.announce_boss_defeated(&"albatross", Vector3.ZERO)
	var after_defeat: Array[float] = _live_pulls()
	# Another phase takes the gauge ring's slot, the weakest now.
	_bus.boss.announce_boss_phase_changed(3, 4)
	var after_phase: Array[float] = _live_pulls()
	# A gauge quarter is weaker than every ring left: it takes no slot.
	_bus.run.announce_boss_gauge_changed(60, 100)
	var after_gauge: Array[float] = _live_pulls()
	var gauge: float = ScreenPost.GAUGE_POWER
	var phase: float = ScreenPost.PHASE_POWER
	var defeat: float = ScreenPost.DEFEAT_POWER
	var _rate_limited: GdUnitAssert = assert_array(burst).is_equal([1, 1, 1])
	var _full: GdUnitAssert = assert_int(full).is_equal(ScreenPost.MAX_RINGS)
	var _evicts_weakest: GdUnitAssert = (
		assert_bool(_same_pulls(after_defeat, [gauge, phase, phase, defeat])).is_true()
	)
	var _evicts_next_weakest: GdUnitAssert = (
		assert_bool(_same_pulls(after_phase, [phase, phase, phase, defeat])).is_true()
	)
	var _weaker_stays_out: GdUnitAssert = (
		assert_bool(_same_pulls(after_gauge, [phase, phase, phase, defeat])).is_true()
	)


func test_aberration_pulses_briefly_on_damage_and_perfect_evade() -> void:
	var calm: float = _post.aberration()
	_bus.player.announce_armor_changed(90, 100, -10)
	var hit: float = _post.aberration()
	_advance(0.25)
	var after_hit: float = _post.aberration()
	_bus.player.announce_perfect_evade(Vector3.ZERO, 1.0)
	var evade: float = _post.aberration()
	_advance(0.25)
	var _calm: GdUnitAssert = assert_float(calm).is_equal(0.0)
	var _hit: GdUnitAssert = assert_float(hit).is_greater(0.0)
	var _small: GdUnitAssert = assert_float(hit).is_less_equal(ScreenPost.MAX_ABERRATION)
	var _brief: GdUnitAssert = assert_float(after_hit).is_equal(0.0)
	var _evade: GdUnitAssert = assert_float(evade).is_greater(0.0)
	var _evade_brief: GdUnitAssert = assert_float(_post.aberration()).is_equal(0.0)


func test_speed_lines_mark_the_evade_window() -> void:
	_post.evade_window = RunRules.EVADE_WINDOW
	_bus.player.announce_evade_started(Vector3.ZERO, Vector3.RIGHT)
	_advance(RunRules.EVADE_WINDOW - 2.0 * STEP)
	var in_window: float = _post.speed_lines()
	_advance(3.0 * STEP)
	var after_window: float = _post.speed_lines()
	_bus.player.announce_perfect_evade(Vector3.ZERO, RunRules.PERFECT_EVADE_OVERDRIVE)
	_advance(RunRules.PERFECT_EVADE_OVERDRIVE - 2.0 * STEP)
	var overdrive: float = _post.speed_lines()
	_advance(3.0 * STEP)
	var _full: GdUnitAssert = assert_float(in_window).is_equal(ScreenPost.EVADE_LINES)
	var _cut: GdUnitAssert = assert_float(after_window).is_equal(0.0)
	var _faint: GdUnitAssert = assert_float(overdrive).is_equal(ScreenPost.OVERDRIVE_LINES)
	var _fainter: GdUnitAssert = assert_float(overdrive).is_less(in_window)
	var _over: GdUnitAssert = assert_float(_post.speed_lines()).is_equal(0.0)
	var _rules: GdUnitAssert = assert_float(ScreenPost.DEFAULT_EVADE_WINDOW).is_equal(
		RunRules.EVADE_WINDOW
	)


## The vignette's lowest and highest level over `seconds`.
func _vignette_range(seconds: float) -> Vector2:
	var low: float = INF
	var high: float = 0.0
	var left: float = seconds
	while left > 0.0:
		_post.advance(STEP)
		left -= STEP
		low = minf(low, _post.low_armor_vignette())
		high = maxf(high, _post.low_armor_vignette())
	return Vector2(low, high)


## Seconds between the heartbeat's main thumps, averaged over `seconds`. A
## main thump is the beat's big jump (the whole beat range); the second, softer
## thump jumps less than THUMP_SHARE of it, so it is never counted.
func _beat_period(seconds: float) -> float:
	var span: Vector2 = _vignette_range(2.0)
	var jump: float = THUMP_SHARE * (span.y - span.x)
	var thumps: Array[float] = []
	var clock: float = 0.0
	var last: float = _post.low_armor_vignette()
	while clock < seconds:
		_post.advance(STEP)
		clock += STEP
		var now: float = _post.low_armor_vignette()
		if now - last > jump:
			thumps.append(clock)
		last = now
	if thumps.size() < 2:
		return INF
	return (thumps[-1] - thumps[0]) / float(thumps.size() - 1)


func test_low_armor_heartbeat_vignette_is_dark_and_beats() -> void:
	var healthy: float = _post.low_armor_vignette()
	_bus.player.announce_armor_changed(25, 100, -10)
	var mild: Vector2 = _vignette_range(2.0)
	var slow_period: float = _beat_period(8.0)
	_bus.player.announce_armor_changed(5, 100, -20)
	var severe: Vector2 = _vignette_range(2.0)
	var fast_period: float = _beat_period(8.0)
	var tint: Color = _post.vignette_tint()
	_bus.player.announce_armor_changed(60, 100, 55)
	var repaired: float = _post.low_armor_vignette()
	_bus.player.announce_armor_changed(10, 100, -50)
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	var destroyed: float = _post.low_armor_vignette()
	_bus.player.announce_armor_changed(10, 100, -50)
	_bus.run.announce_run_started(1)
	var _healthy: GdUnitAssert = assert_float(healthy).is_equal(0.0)
	var _shows: GdUnitAssert = assert_float(mild.x).is_greater(0.0)
	var _pulses: GdUnitAssert = assert_float(mild.y - mild.x).is_greater(0.1)
	var _stronger: GdUnitAssert = assert_float(severe.y).is_greater(mild.y)
	var _quicker: GdUnitAssert = assert_float(fast_period).is_less(slow_period * QUICKER)
	var _slow_rate: GdUnitAssert = assert_float(1.0 / slow_period).is_equal_approx(
		lerpf(ScreenPost.BEAT_SLOW, ScreenPost.BEAT_FAST, 1.0 - 0.25 / ScreenPost.LOW_ARMOR_SHARE),
		0.05
	)
	var _dark: GdUnitAssert = assert_float(tint.get_luminance()).is_less(0.1)
	var _not_red: GdUnitAssert = assert_float(tint.r - tint.b).is_less_equal(0.02)
	var _repaired: GdUnitAssert = assert_float(repaired).is_equal(0.0)
	var _destroyed: GdUnitAssert = assert_float(destroyed).is_equal(0.0)
	var _new_run: GdUnitAssert = assert_float(_post.low_armor_vignette()).is_equal(0.0)


## Every effect's peak at once: [ring pull, aberration, lines, vignette].
func _all_effects() -> Array[float]:
	_bus.run.announce_run_started(1)
	_bus.player.announce_armor_changed(10, 100, -40)
	_bus.player.announce_evade_started(Vector3.ZERO, Vector3.RIGHT)
	_bus.boss.announce_boss_defeated(&"albatross", Vector3.ZERO)
	_post.advance(STEP)
	var pull: float = 0.0
	for ring: Vector4 in _post.rings():
		pull = maxf(pull, ring.w)
	var split: float = _post.aberration()
	var lines: float = _post.speed_lines()
	var vignette: Vector2 = _vignette_range(1.0)
	return [pull, split, lines, vignette.y]


func test_screen_effects_setting_scales_every_effect() -> void:
	var full: Array[float] = _all_effects()
	_settings(GameSettings.SCREEN_EFFECTS_LOW, false)
	var low: Array[float] = _all_effects()
	_settings(GameSettings.SCREEN_EFFECTS_OFF, false)
	var off: Array[float] = _all_effects()
	var drawing_off: bool = _post.drawing()
	for i: int in full.size():
		var _on: GdUnitAssert = assert_float(full[i]).is_greater(0.0)
		var _less: GdUnitAssert = assert_float(low[i]).is_greater(0.0)
		var _less_than_full: GdUnitAssert = assert_float(low[i]).is_less(full[i])
		var _none: GdUnitAssert = assert_float(off[i]).is_equal(0.0)
	var _hidden: GdUnitAssert = assert_bool(drawing_off).is_false()


func test_reduced_motion_stops_distortion_and_pulses() -> void:
	_settings(GameSettings.SCREEN_EFFECTS_FULL, true)
	var effects: Array[float] = _all_effects()
	var clock: float = _post.lines_clock()
	_bus.player.announce_evade_started(Vector3.ZERO, Vector3.RIGHT)
	_advance(0.2)
	var frozen: float = _post.lines_clock()
	_bus.player.announce_perfect_evade(Vector3.ZERO, 1.0)
	var steady: Vector2 = _vignette_range(2.0)
	var _no_ring: GdUnitAssert = assert_float(effects[0]).is_equal(0.0)
	var _no_split: GdUnitAssert = assert_float(effects[1]).is_equal(0.0)
	var _no_split_on_evade: GdUnitAssert = assert_float(_post.aberration()).is_equal(0.0)
	var _frozen: GdUnitAssert = assert_float(frozen).is_equal(clock)
	var _shown: GdUnitAssert = assert_float(steady.x).is_greater(0.0)
	var _steady: GdUnitAssert = assert_float(steady.x).is_equal(steady.y)


func test_post_pass_is_hidden_while_idle() -> void:
	var idle: bool = _post.drawing()
	_bus.boss.announce_boss_hit(1, Vector3.ZERO)
	var rippling: bool = _post.drawing()
	_advance(1.0)
	var faded: bool = _post.drawing()
	_bus.player.announce_armor_changed(10, 100, -40)
	_advance(0.5)
	var low_armor: bool = _post.drawing()
	_bus.flow.announce_game_state_changed(GameState.Phase.BOSS_FIGHT, GameState.Phase.LEVEL_CLEAR)
	var _idle: GdUnitAssert = assert_bool(idle).is_false()
	var _on: GdUnitAssert = assert_bool(rippling).is_true()
	var _off_again: GdUnitAssert = assert_bool(faded).is_false()
	var _low: GdUnitAssert = assert_bool(low_armor).is_true()
	var _cleared: GdUnitAssert = assert_bool(_post.drawing()).is_false()


## The shader parses under the project's renderer: a failed compile leaves its
## uniform list empty.
func test_screen_post_shader_compiles_with_every_uniform() -> void:
	var names: Array[String] = []
	for uniform: Dictionary in ScreenPost.SHADER.get_shader_uniform_list():
		names.append(str(uniform[&"name"]))
	var wanted: Array[String] = [
		"ring0",
		"ring1",
		"ring2",
		"ring3",
		"ring_width",
		"aberration",
		"lines",
		"lines_time",
		"lines_tint",
		"vignette",
		"vignette_tint",
	]
	var _all: GdUnitAssert = assert_array(names).contains(wanted)
