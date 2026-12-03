class_name RunDirector
extends Node3D
## The fight of a Run, assembled around the player mech (#84): the enemy field,
## the boss arena, the shot referee, the off-screen indicators and the Evade
## cooldown ring on the mech (EvadeGauge, #107). main.gd
## hands it the bus, the Levels and the stage's mech, shot pool and camera;
## nothing here knows the screens or the feedback.
##
## Each physics tick it advances, in this order, the enemy field, the boss
## arena and then the referee, which runs every live player shot past the boss
## and the enemies. The field and the arena gate themselves on the Game State
## (EnemyField.advance(), BossArena.advance()); the referee runs in play only.
## The mech is seen through a PlayerTarget, so CombatTarget.strike() is the one
## place a hit becomes `player_hit`.
##
## It also prints the PlayMarkers the web smoke test watches for, and lays the
## Contrails (#108) behind the mech's wingtips and thrusters, every enemy, the
## boss and every missile, after each step.
##
## Seams for the other 1.0 parts: field() and arena() carry the juice and sound
## hooks (enemy_burst, enemy_telegraphed, boss_entered, boss_burst), and each
## Enemy and Boss builds its own model, so the visual pass swaps models there.
##
## Listens: flow.game_state_changed (indicators and the Evade ring show in play
## only; contrails clear outside play).

## The off-screen arrows draw above the world and below the screens (UI layer 10).
const INDICATOR_LAYER: int = 5
## Contrail keys for the mech's wingtips and thrusters (below every enemy id,
## which starts at 1) and the boss.
const PLAYER_TRAIL_KEY: int = -1
const BOSS_TRAIL_KEY: int = -100

var _field: EnemyField = EnemyField.new()
var _arena: BossArena = BossArena.new()
var _indicator_layer: CanvasLayer = CanvasLayer.new()
var _indicators: OffscreenIndicators = OffscreenIndicators.new()
var _evade_gauge: EvadeGauge = EvadeGauge.new()
var _markers: PlayMarkers = PlayMarkers.new()
var _contrails: Contrails = Contrails.new()
var _mech: PlayerMech
var _shots: ShotPool
var _target: PlayerTarget
var _phase: GameState.Phase = GameState.Phase.BOOT


func _init() -> void:
	_field.name = "EnemyField"
	_arena.name = "BossArena"
	_indicator_layer.name = "Indicators"
	_indicator_layer.layer = INDICATOR_LAYER
	_indicators.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# This node drives them, in a fixed order, instead of the engine.
	_field.set_physics_process(false)
	_arena.set_physics_process(false)
	add_child(_field)
	add_child(_arena)
	_indicator_layer.add_child(_indicators)
	_evade_gauge.name = "EvadeGauge"
	_evade_gauge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_indicator_layer.add_child(_evade_gauge)
	add_child(_indicator_layer)
	_markers.name = "PlayMarkers"
	add_child(_markers)
	_contrails.name = "Contrails"
	add_child(_contrails)
	_show_indicators(false)


## Wire the fight: the bus, its randomness, the Levels, the player `mech`, its
## `shots` and the `camera` the indicators project through. Call once.
func setup(
	events: EventBus,
	rng: RandomNumberGenerator,
	levels: Array[LevelDefinition],
	mech: PlayerMech,
	shots: ShotPool,
	camera: Camera3D
) -> void:
	_shots = shots
	_mech = mech
	_target = PlayerTarget.new(events, mech)
	_field.setup(events, rng, levels, _target)
	_arena.setup(events, levels, _field)
	_indicators.field = _field
	_indicators.projector = CameraProjector.new(camera)
	_evade_gauge.mech = mech
	_evade_gauge.projector = _indicators.projector
	_markers.setup(events, mech)
	if events.flow.game_state_changed.connect(_on_game_state_changed) != OK:
		push_error("RunDirector: could not hear game_state_changed")


func _physics_process(delta: float) -> void:
	step(delta)


## Advance the fight `delta` seconds: the field, the arena, then the referee.
func step(delta: float) -> void:
	if _target == null or delta <= 0.0:
		return
	_field.advance(delta)
	_arena.advance(delta)
	if GameState.is_play(_phase):
		var _struck: int = ShotReferee.resolve(_shots, _arena, _field)
	_lay_contrails(delta)


func field() -> EnemyField:
	return _field


func arena() -> BossArena:
	return _arena


func indicators() -> OffscreenIndicators:
	return _indicators


## The Evade cooldown ring on the mech.
func evade_gauge() -> EvadeGauge:
	return _evade_gauge


## The contrails behind every craft (#108).
func contrails() -> Contrails:
	return _contrails


## What enemies and bosses fight: the player mech.
func target() -> CombatTarget:
	return _target


func _show_indicators(on: bool) -> void:
	_indicator_layer.visible = on
	_indicators.visible = on
	_indicators.set_process(on)
	_evade_gauge.visible = on
	_evade_gauge.set_process(on)


func _lay_contrails(delta: float) -> void:
	_contrails.begin(delta)
	if GameState.is_play(_phase) and _mech.is_alive():
		var model: MechModel = _mech.model()
		var key: int = PLAYER_TRAIL_KEY
		for tip: Node3D in model.wing_tips:
			var _w: bool = _contrails.feed(
				key, tip.global_position, Contrails.PLAYER_WING_COLOR, Contrails.PLAYER_WING_WIDTH
			)
			key -= 1
		for nozzle: Node3D in model.main_nozzles:
			var _t: bool = _contrails.feed(
				key,
				nozzle.global_position,
				Contrails.PLAYER_THRUST_COLOR,
				Contrails.PLAYER_THRUST_WIDTH
			)
			key -= 1
	for enemy: Enemy in _field.active_enemies():
		var _e: bool = _contrails.feed(
			enemy.enemy_id,
			enemy.global_position,
			Contrails.KIND_COLOR[enemy.kind],
			enemy.profile.radius * Contrails.RADIUS_WIDTH
		)
	var boss: Boss = _arena.boss()
	if boss != null and boss.state() != Boss.State.GONE:
		var _b: bool = _contrails.feed(
			BOSS_TRAIL_KEY, boss.global_position, Contrails.BOSS_COLOR, Contrails.BOSS_WIDTH
		)
	for shot: EnemyShot in _field.shots().live_shots():
		if shot.spec.style == ShotSpec.Style.MISSILE:
			var _m: bool = _contrails.feed(
				shot.get_instance_id(),
				shot.global_position,
				Contrails.MISSILE_COLOR,
				Contrails.MISSILE_WIDTH
			)
	_contrails.finish()


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	_phase = to
	if not GameState.is_play(to):
		_contrails.clear()
	_show_indicators(GameState.is_play(to))
