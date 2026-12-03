extends GdUnitTestSuite
## The Title's attract mode (#24, #73): a live dogfight that runs only behind
## the Boot and Title screens, never reports anything to the rules, and is
## flown by behaviour trees (MechPilot, EnemyPilot). Measured from a seeded
## minute of the show (AttractWatch), the way a viewer sees it.

const STEP: float = 1.0 / 60.0
const FLY_SECONDS: float = 12.0
## One minute of the show per measurement.
const SHOW_SECONDS: float = 60.0
## The screens it must hold for: a wide desktop and a tall phone.
const LANDSCAPE: float = 16.0 / 9.0
const PORTRAIT: float = 9.0 / 19.5
## A kill every 2 to 5 s on average, and never more than LONGEST_WAIT
## seconds of chasing without one.
const KILLS_PER_MINUTE: Vector2i = Vector2i(12, 30)
const LONGEST_WAIT: float = 8.0
## The mech leans through at least this range (radians) and turns round at
## least this often a minute, so it never flies stiff.
const LEAN_RANGE: float = 1.2
const TURNS_PER_MINUTE: int = 10
const EVADES_PER_MINUTE: int = 3
## Share of frames with at least one enemy on screen.
const BUSY_SHARE: float = 0.9

var _reported: int = 0
## One measured minute of the default show on each screen, flown once for the
## whole suite (each minute is 3,600 frames of the full dogfight).
var _wide: AttractWatch
var _tall: AttractWatch
var _wide_attract: AttractDogfight
var _tall_attract: AttractDogfight


func before() -> void:
	_wide_attract = AttractDogfight.new()
	_wide = _show(_wide_attract, LANDSCAPE, AttractDogfight.DEFAULT_SEED)
	_tall_attract = AttractDogfight.new()
	_tall = _show(_tall_attract, PORTRAIT, AttractDogfight.DEFAULT_SEED)


func after() -> void:
	_wide_attract.free()
	_tall_attract.free()


func _on_reported(_enemy_id: int, _kind: EnemyKind.Kind, _position: Vector3) -> void:
	_reported += 1


func test_attract_dogfight_runs_only_on_title() -> void:
	var listening: bool = Events.enemy.enemy_spawned.connect(_on_reported) == OK
	var attract: AttractDogfight = auto_free(AttractDogfight.new())
	add_child(attract)
	Events.flow.announce_game_state_changed(GameState.Phase.TITLE, GameState.Phase.TITLE)
	var on_title: bool = attract.is_active()
	var steps: int = roundi(FLY_SECONDS / STEP)
	for i: int in steps:
		attract.step(STEP)
	var kills: int = attract.kills()
	Events.flow.announce_game_state_changed(GameState.Phase.TITLE, GameState.Phase.LEVEL_INTRO)
	var in_play: bool = attract.is_active()
	Events.enemy.enemy_spawned.disconnect(_on_reported)
	var _listening: GdUnitAssert = assert_bool(listening).is_true()
	var _active: GdUnitAssert = assert_bool(on_title).is_true()
	var _fights: GdUnitAssert = assert_int(kills).is_greater(0)
	var _idle: GdUnitAssert = assert_bool(in_play).is_false()
	var _silent: GdUnitAssert = assert_int(_reported).is_equal(0)


func test_attract_enemies_never_appear_or_vanish_on_screen() -> void:
	for watch: AttractWatch in [_wide, _tall]:
		# Squadrons keep coming in, and some leave (fled or strayed), all of them
		# beyond the edge of the screen; on screen, only a kill removes one.
		var _came: GdUnitAssert = assert_int(watch.entries).is_greater_equal(10)
		var _left: GdUnitAssert = assert_int(watch.retirements).is_greater_equal(1)
		var _no_pops: GdUnitAssert = assert_array(watch.pops).is_empty()


func test_attract_kills_land_at_a_watchable_rate() -> void:
	var watch: AttractWatch = _wide
	var kills: int = watch.kill_times.size()
	var _often: GdUnitAssert = assert_int(kills).is_greater_equal(KILLS_PER_MINUTE.x)
	var _not_a_massacre: GdUnitAssert = assert_int(kills).is_less_equal(KILLS_PER_MINUTE.y)
	var _no_lull: GdUnitAssert = assert_float(watch.longest_kill_gap()).is_less_equal(LONGEST_WAIT)


func test_attract_mech_banks_turns_and_evades_with_intent() -> void:
	var watch: AttractWatch = _wide
	var lean: float = watch.lean_max - watch.lean_min
	var _leans: GdUnitAssert = assert_float(lean).is_greater_equal(LEAN_RANGE)
	var _turns: GdUnitAssert = assert_int(watch.facing_flips).is_greater_equal(TURNS_PER_MINUTE)
	var _evades: GdUnitAssert = assert_int(watch.evades).is_greater_equal(EVADES_PER_MINUTE)
	# Every branch of the mech's tree flies within the minute.
	for move: String in ["dodge", "loop back", "regroup", "pull through", "attack run"]:
		var _flown: GdUnitAssert = assert_bool(watch.mech_moves.has(move)).is_true()


func test_attract_mech_is_never_hit_and_stays_framed_with_the_action() -> void:
	for attract: AttractDogfight in [_wide_attract, _tall_attract]:
		var watch: AttractWatch = _wide if attract == _wide_attract else _tall
		var _unhit: GdUnitAssert = assert_int(attract.hits_landed()).is_equal(0)
		var _no_rams: GdUnitAssert = assert_int(attract.collisions()).is_equal(0)
		var _framed: GdUnitAssert = assert_int(watch.mech_off_frames).is_equal(0)
		var busy: float = float(watch.busy_frames) / float(watch.frames)
		var _busy: GdUnitAssert = assert_float(busy).is_greater_equal(BUSY_SHARE)


func test_attract_enemies_fly_formations_flank_break_off_and_flee() -> void:
	var watch: AttractWatch = _wide
	for move: String in ["hold slot", "pursue", "flank", "break off", "swerve", "flee", "leave"]:
		var _flown: GdUnitAssert = assert_bool(watch.craft_moves.has(move)).is_true()
	var _crowd: GdUnitAssert = assert_int(watch.most_on_screen).is_greater_equal(3)


func test_attract_replays_exactly_from_its_seed() -> void:
	var first: AttractWatch = _wide
	var replay: AttractDogfight = auto_free(AttractDogfight.new())
	var again: AttractWatch = _show(replay, LANDSCAPE, AttractDogfight.DEFAULT_SEED)
	var reseeded: AttractDogfight = auto_free(AttractDogfight.new())
	var other: AttractWatch = _show(reseeded, LANDSCAPE, AttractDogfight.DEFAULT_SEED + 1)
	var _same: GdUnitAssert = assert_array(again.kill_times).is_equal(first.kill_times)
	var _same_lean: GdUnitAssert = assert_float(again.lean_min).is_equal(first.lean_min)
	var _differs: GdUnitAssert = assert_array(other.kill_times).is_not_equal(first.kill_times)


## A minute of `attract`'s show at `aspect` from `seed_value`, measured.
func _show(attract: AttractDogfight, aspect: float, seed_value: int) -> AttractWatch:
	attract.rng_seed = seed_value
	attract.set_view_aspect(aspect)
	add_child(attract)
	var watch: AttractWatch = AttractWatch.new(attract)
	watch.fly(SHOW_SECONDS)
	return watch
