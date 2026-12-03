class_name PlayerMech
extends Node3D
## The player's flying mech on the XY play plane. Each physics tick it reads a
## PilotIntent, flies by FlightModel, aims independently of its travel, fires
## gravity shots into its ShotPool and animates its spring limbs.
##
## Damage: the Armor, lives and the authoritative invulnerability window are the
## RunLedger's (#21). The mech reports hits and repairs as signals, which
## PlayerBusLink publishes as Game Events, and it reacts to the ledger's decisions:
## react_to_hit() (white flash, knockback, limb kick), guard_for() (the blink),
## destroy() (the death ragdoll) and respawn(). Standalone (`self_guarding`, used
## before it is linked and in tests) take_hit() also guards and reacts by itself.
##
## Evade (#107): a fresh PilotIntent.evade, once the cooldown is over (a press
## up to MechTuning.evade_buffer early is kept until then), bursts the
## mech along the stick (or its facing, with no stick) and spins it through a
## barrel roll. For the window it refuses every hit; each kind of source it
## refuses (that would otherwise have landed) is reported once (`dodged`), and
## the RunLedger decides the Perfect Evade (attacks only, not body contact),
## which comes back as overdrive_for() (fire rate x RunRules.OVERDRIVE_FIRE_RATE).
##
## The respawn window shows as an energy shield bubble (#196) that breaks
## when the window closes; a hit it refuses ripples the bubble where it struck.
##
## It reaches only the nodes it is given: `input`, `shots`, `debris` and `view`.

## The pilot started steering (the move input crossed the thrust deadzone).
signal steered
## A shot left the muzzle.
signal fired(origin: Vector3, direction: Vector3)
## Something hit the mech outside its invulnerability window. `attack_damage`
## matters only for BOSS_ATTACK (see RunRules.damage_for).
signal hit_taken(source: DamageSource.Source, position: Vector3, attack_damage: int)
## A repair kit was collected.
signal repaired(position: Vector3)
## The mech broke apart.
signal destroyed(position: Vector3)
## The mech is back in play.
signal respawned(position: Vector3)
## One frame of motion, for flames, vapor and eye trails (feedback/).
signal motion_sampled(sample: MechMotionSample)
## An Evade started at `position` along `direction` (unit length).
signal evaded(position: Vector3, direction: Vector3)
## The Evade refused a hit from `source` that would have landed (once per
## source per Evade).
signal dodged(source: DamageSource.Source, position: Vector3)

## Aim at a cursor or tap only when it is at least this far from the mech (units).
const MIN_POINT_AIM: float = 0.5
## Cooldown slack, so float drift never delays a shot by a whole tick (s).
const FIRE_EPSILON: float = 1e-6
## The respawn shield's radius over the model's half size.
const SHIELD_MARGIN: float = 1.15

@export var tuning: MechTuning = MechTuning.new()

## Where intents come from; without one the mech coasts.
var input: PlayerInput
## Where shots go; without one the mech still reports `fired`.
var shots: ShotPool
## Where the death ragdoll goes.
var debris: MechDebris
## The camera, to turn cursor and tap points into aim directions.
var view: CameraRig
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## True: take_hit() and respawn() start the invulnerability window and the hit
## reaction themselves. PlayerBusLink sets it false, so the RunLedger decides.
var self_guarding: bool = true

var velocity: Vector3 = Vector3.ZERO
## +1 faces right, -1 faces left.
var facing: float = 1.0
## The last aim on the play plane (unit length).
var aim_direction: Vector3 = Vector3.RIGHT
var thrust: float = 0.0

var _model: MechModel = MechModel.new()
var _shield: EnergyShield = EnergyShield.new()
var _animator: MechAnimator
var _guard: InvulnerabilityWindow = InvulnerabilityWindow.new()
var _cooldown: float = 0.0
var _since_shot: float = INF
var _was_firing: bool = false
## A Tap Shot waiting for the cooldown (the latest tap wins), so tapping never
## beats the hold rate and never banks a burst. Its target is the world point
## under the tap when it was tapped, so a moving camera can't shift it.
var _tap_queued: bool = false
var _tap_target: Vector3 = Vector3.ZERO
var _was_steering: bool = false
var _flash_left: float = 0.0
var _alive: bool = true
var _last_hit_direction: Vector3 = Vector3.ZERO
var _evade_left: float = 0.0
var _evade_cooldown: float = 0.0
var _evade_direction: Vector3 = Vector3.RIGHT
## The sources this Evade has already reported as dodged (each once).
var _evade_reported: Array[DamageSource.Source] = []
var _evade_buffered: float = 0.0
var _overdrive_left: float = 0.0


func _init() -> void:
	_model.scale = Vector3.ONE * tuning.mech_scale
	add_child(_model)
	_size_shield()
	add_child(_shield)
	_animator = MechAnimator.new(_model)
	velocity = tuning.spawn_velocity


func _ready() -> void:
	# The tuning may have been replaced after _init (an inspector override).
	_model.scale = Vector3.ONE * tuning.mech_scale
	_size_shield()


func _physics_process(delta: float) -> void:
	if input != null:
		tick(delta, input.read_intent())
	else:
		tick(delta, PilotIntent.new())


## Advance one tick under `intent`.
func tick(delta: float, intent: PilotIntent) -> void:
	if not _alive or delta <= 0.0:
		return
	_guard.tick(delta)
	_model.visible = _guard.blink_visible(tuning.blink_rate, tuning.blink_hidden_share)
	# Break early enough that the flare is over before the mech can be hurt
	# (on a pale sky its white cells hide enemy bullets), with a tick to spare.
	if _shield.is_up() and _guard.remaining() <= ShieldState.BREAK_TIME + delta:
		_shield.break_now()
	_shield.advance(delta)
	if _flash_left > 0.0:
		_flash_left = maxf(_flash_left - delta, 0.0)
		_model.set_flash_amount(MaterialFx.flash_fade(_flash_left, tuning.hit_flash_time))

	thrust = minf(intent.move.length(), 1.0)
	var steering: bool = thrust > tuning.thrust_deadzone
	if steering and not _was_steering:
		steered.emit()
	_was_steering = steering
	_tick_evade(delta)
	if intent.evade and _evade_cooldown <= tuning.evade_buffer:
		_evade_buffered = tuning.evade_buffer
	if _evade_buffered > 0.0 and _evade_cooldown <= FIRE_EPSILON:
		_start_evade(intent.move)
	if _evade_left > 0.0:
		velocity = _evade_direction * _evade_speed_now()
	else:
		velocity = FlightModel.step_velocity(velocity, intent.move, delta, tuning)
	position += velocity * delta
	position.z = 0.0

	# While fire stays held, the cooldown carries its leftover time, so the rate
	# is exact at any tick rate. Otherwise it rests at 0: idling banks no burst,
	# and the first shot of a burst starts the cadence.
	if intent.firing and _was_firing:
		_cooldown -= delta
	else:
		_cooldown = maxf(_cooldown - delta, 0.0)
	_was_firing = intent.firing
	_since_shot += delta
	if absf(velocity.x) > tuning.facing_speed and _since_shot > tuning.facing_fire_hold:
		facing = signf(velocity.x)
	_update_aim(intent)
	if intent.has_tap and view != null:
		_tap_queued = true
		_tap_target = view.screen_to_play_plane(intent.tap_point)
	if intent.firing:
		_tap_queued = false
		_face_aim()
		if _cooldown <= FIRE_EPSILON:
			_fire()
	elif _tap_queued and _cooldown <= FIRE_EPSILON:
		_tap_queued = false
		if _aim_at_world(_tap_target):
			_face_aim()
			_fire()

	_animator.step(_model, delta, velocity, facing, thrust)
	_roll_model()
	var want: Basis = Basis.looking_at(aim_direction, Vector3.BACK)
	_model.gun_pivot.basis = (
		_model
		. gun_pivot
		. basis
		. slerp(want, 1.0 - exp(-tuning.gun_turn_rate * delta))
		. orthonormalized()
	)
	motion_sampled.emit(_sample(delta))


## Forget a Tap Shot waiting for the cooldown. PlayerBusLink calls this on every
## Game State change, so a tap from before a Pause never fires after it.
func drop_queued_tap() -> void:
	_tap_queued = false


## Report a hit from `source` travelling along `direction`. Returns false (and
## does nothing) while invulnerable or destroyed. During an Evade it also
## returns false, and the first hit of each source it refuses is reported as
## `dodged`.
func take_hit(source: DamageSource.Source, direction: Vector3, attack_damage: int = 0) -> bool:
	if not _alive:
		return false
	if _guard.is_active():
		_shield.ripple(_impact_point(direction))
		return false
	if _evade_left > 0.0:
		if not _evade_reported.has(source):
			_evade_reported.append(source)
			dodged.emit(source, global_position if is_inside_tree() else position)
		return false
	_last_hit_direction = Vector3(direction.x, direction.y, 0.0)
	if self_guarding:
		guard_for(tuning.hit_invulnerability)
		react_to_hit()
	hit_taken.emit(source, global_position, attack_damage)
	return true


## The hit landed: flash white, get knocked along the last hit's direction and
## kick the limbs.
func react_to_hit() -> void:
	if not _alive:
		return
	if _last_hit_direction.length_squared() > 0.0:
		var push: Vector3 = _last_hit_direction.normalized()
		velocity += push * tuning.knockback
		_animator.impulse(push, facing, rng)
	_flash_left = tuning.hit_flash_time
	_model.set_flash(true)


## Fire at RunRules.OVERDRIVE_FIRE_RATE times the rate for `duration` seconds
## (a Perfect Evade); a shorter overdrive never cuts a longer one short.
func overdrive_for(duration: float) -> void:
	if not _alive:
		return
	_overdrive_left = maxf(_overdrive_left, duration)


## Ignore hits (and blink) for `duration` seconds. Linked (not
## `self_guarding`), the window stays open until end_guard(): the RunLedger
## announces when it ends, so the two windows can never disagree.
func guard_for(duration: float) -> void:
	_guard.start(duration, not self_guarding)


## The invulnerability window closed early.
func end_guard() -> void:
	_guard.clear()


## Report collecting a repair kit (the RunLedger adds the Armor).
func repair() -> void:
	if not _alive:
		return
	repaired.emit(global_position)


## Break apart into the death ragdoll. The mech stays hidden until respawn().
func destroy() -> void:
	if not _alive:
		return
	_alive = false
	if debris != null:
		debris.burst(_model.meshes(), _model.global_position, velocity, rng)
	_model.visible = false
	_model.set_flash(false)
	_shield.drop()
	destroyed.emit(global_position)


## Back in play at `at`, at rest. Standalone it opens the respawn window itself;
## linked, it keeps the window the RunLedger opened just before (LevelProgression
## calls ledger.respawn(), which announces invulnerability_started, and only then
## announces player_respawned).
func respawn(at: Vector3) -> void:
	_alive = true
	position = Vector3(at.x, at.y, 0.0)
	velocity = Vector3.ZERO
	facing = 1.0
	aim_direction = Vector3.RIGHT
	_cooldown = 0.0
	_was_firing = false
	_tap_queued = false
	_since_shot = INF
	_flash_left = 0.0
	_evade_left = 0.0
	_evade_cooldown = 0.0
	_evade_reported.clear()
	_evade_buffered = 0.0
	_overdrive_left = 0.0
	_model.set_flash(false)
	_model.visible = true
	_animator.reset(_model)
	_roll_model()
	if self_guarding:
		_guard.clear()
		guard_for(tuning.respawn_invulnerability)
	_shield.drop()
	if _guard.is_active():
		_shield.raise()
	respawned.emit(global_position)


func is_alive() -> bool:
	return _alive


## True while the hit window or an Evade refuses hits.
func is_invulnerable() -> bool:
	return _guard.is_active() or _evade_left > 0.0


## The respawn window's energy shield bubble.
func shield() -> EnergyShield:
	return _shield


## True during an Evade's invulnerable window.
func is_evading() -> bool:
	return _evade_left > 0.0


## The share of the Evade cooldown still to run: 1 just after an Evade, 0 when
## the next one is ready.
func evade_cooldown_ratio() -> float:
	if tuning.evade_cooldown <= 0.0:
		return 0.0
	return clampf(_evade_cooldown / tuning.evade_cooldown, 0.0, 1.0)


## The share of a Perfect Evade's overdrive still to run (0 when none).
func overdrive_ratio() -> float:
	return clampf(_overdrive_left / RunRules.PERFECT_EVADE_OVERDRIVE, 0.0, 1.0)


## Seconds between shots now: halved (at the default rate) while overdriven.
func fire_interval() -> float:
	if _overdrive_left > 0.0:
		return tuning.fire_interval / RunRules.OVERDRIVE_FIRE_RATE
	return tuning.fire_interval


func contact_radius() -> float:
	return tuning.contact_radius()


func model() -> MechModel:
	return _model


func animator() -> MechAnimator:
	return _animator


func _update_aim(intent: PilotIntent) -> void:
	if intent.aim != Vector2.ZERO:
		aim_direction = Vector3(intent.aim.x, intent.aim.y, 0.0).normalized()
	elif intent.has_aim_point:
		var _aimed: bool = _aim_at_point(intent.aim_point)


## Aim at a screen point through the camera. False when there is no camera or
## the point is too close to the mech to give a direction.
func _aim_at_point(screen_point: Vector2) -> bool:
	if view == null:
		return false
	return _aim_at_world(view.screen_to_play_plane(screen_point))


## Aim at a point on the play plane. False when it is too close to the mech.
func _aim_at_world(point: Vector3) -> bool:
	var to_point: Vector3 = point - global_position
	to_point.z = 0.0
	if to_point.length() < MIN_POINT_AIM:
		return false
	aim_direction = to_point.normalized()
	return true


func _face_aim() -> void:
	if absf(aim_direction.x) > tuning.facing_aim:
		facing = signf(aim_direction.x)


func _fire() -> void:
	# Carry at most one interval of debt, so a long frame can't queue a burst.
	var interval: float = fire_interval()
	_cooldown = maxf(_cooldown, -interval) + interval
	_since_shot = 0.0
	var spread: float = rng.randf_range(-tuning.shot_spread, tuning.shot_spread)
	var dir: Vector3 = aim_direction.rotated(Vector3.BACK, spread)
	var muzzle: Vector3 = _model.muzzle_position() if _model.is_inside_tree() else global_position
	var launch: Vector3 = Ballistics.launch_velocity(
		dir, velocity, tuning.shot_speed, tuning.shot_inherit
	)
	if shots != null:
		var _shot: PlayerShot = shots.fire(muzzle, launch, tuning.shot_life, tuning.shot_gravity)
	velocity -= dir * tuning.recoil
	_animator.impulse(-dir, facing, rng)
	fired.emit(muzzle, dir)


func _tick_evade(delta: float) -> void:
	_evade_left = maxf(_evade_left - delta, 0.0)
	_evade_cooldown = maxf(_evade_cooldown - delta, 0.0)
	_overdrive_left = maxf(_overdrive_left - delta, 0.0)
	_evade_buffered = maxf(_evade_buffered - delta, 0.0)


## Burst along `move`, or along the facing when the stick is in its deadzone.
func _start_evade(move: Vector2) -> void:
	if FlightModel.is_thrusting(move, tuning):
		_evade_direction = Vector3(move.x, move.y, 0.0).normalized()
	else:
		_evade_direction = Vector3(facing, 0.0, 0.0)
	_evade_buffered = 0.0
	_evade_left = tuning.evade_window
	_evade_cooldown = tuning.evade_cooldown
	_evade_reported.clear()
	if absf(_evade_direction.x) > tuning.facing_aim:
		facing = signf(_evade_direction.x)
	_animator.impulse(-_evade_direction, facing, rng)
	evaded.emit(global_position if is_inside_tree() else position, _evade_direction)


## The burst's speed now: evade_speed at the start, easing to `speed` by the end.
func _evade_speed_now() -> float:
	if tuning.evade_window <= 0.0:
		return tuning.speed
	var left: float = _evade_left / tuning.evade_window
	return lerpf(tuning.speed, tuning.evade_speed, left * left)


## Spin the model through its barrel roll about the burst direction, or rest
## it upright outside an Evade.
func _roll_model() -> void:
	var turn: Basis = Basis.IDENTITY
	if _evade_left > 0.0 and tuning.evade_window > 0.0:
		var done: float = 1.0 - _evade_left / tuning.evade_window
		var ease_out: float = 1.0 - (1.0 - done) * (1.0 - done)
		turn = Basis(_evade_direction, TAU * tuning.evade_rolls * ease_out)
	_model.basis = turn.scaled(Vector3.ONE * tuning.mech_scale)


func _sample(delta: float) -> MechMotionSample:
	var s: MechMotionSample = MechMotionSample.new()
	s.position = global_position if is_inside_tree() else position
	s.velocity = velocity
	s.lateral_g = _animator.lateral_g
	s.thrust = thrust
	s.wing_tips = _model.wing_tip_positions() if _model.is_inside_tree() else PackedVector3Array()
	s.scale = tuning.mech_scale
	s.delta = delta
	return s


func _size_shield() -> void:
	var size: Vector3 = _model.visual().bounds().size * tuning.mech_scale
	_shield.set_radius(maxf(size.x, size.y) * 0.5 * SHIELD_MARGIN)


## Where a hit arriving along `direction` meets the shield (world space).
func _impact_point(direction: Vector3) -> Vector3:
	var at: Vector3 = global_position if is_inside_tree() else position
	var along: Vector3 = Vector3(direction.x, direction.y, 0.0)
	if along.length_squared() < 1e-6:
		return at
	return at - along.normalized() * _shield.scale.x
