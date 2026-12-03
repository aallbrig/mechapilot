class_name CameraRig
extends Node3D
## The side-on camera for the 2.5D view: it looks down -Z at the XY play plane
## from DISTANCE away and follows the mech lazily (LazyFollow). Portrait screens
## pull back so at least MIN_HALF_WIDTH units stay visible either side. A safe
## frame, SAFE_FRAME_SHARE of the visible half extents worked out from the resting
## FOV, distance and aspect, is a hard limit the mech never crosses.
## It also carries the camera's share of the juice: trauma shake (with roll for
## the big moments) and FOV punches, which feedback triggers through its methods.
## Shake is sized as a share of the visible view height (#174), so a camera that
## sits closer or further back shakes the same amount on screen.

const FOV: float = 60.0
const DISTANCE: float = 34.0
## Half the visible width, in world units, that portrait screens keep at least.
const MIN_HALF_WIDTH: float = 14.0
## Share of the visible half extents where the mech moves without the camera.
const DEAD_ZONE_SHARE: float = 0.2
## Share of the visible half extents the mech may never leave (the safe frame).
const SAFE_FRAME_SHARE: float = 0.7
const NEAR: float = 0.3
const FAR: float = 200.0
## Shake: trauma decays per second; the offset (a share of the visible view
## height) and the roll (radians) scale with trauma squared.
const TRAUMA_DECAY: float = 1.5
const SHAKE_VIEW_SHARE: float = 0.05
const SHAKE_ROLL: float = 0.08
const SHAKE_SPEED: float = 40.0
const SHAKE_NOISE_FREQUENCY: float = 0.5
## How fast FOV punches return to rest (1/s).
const PUNCH_RETURN: float = 8.0
## Never run the follow on a frame longer than this (s), e.g. after a stall.
const MAX_STEP: float = 0.1
const MIN_TIME_SCALE: float = 0.01

## The mech to follow; the stage sets it.
var target: PlayerMech

var _follow: LazyFollow = LazyFollow.new()
var _camera: Camera3D = Camera3D.new()
var _noise: FastNoiseLite = FastNoiseLite.new()
var _aspect: float = 16.0 / 9.0
var _distance: float = DISTANCE
var _trauma: float = 0.0
## The part of the trauma that also rolls the view (hits, deaths, bosses).
var _roll_trauma: float = 0.0
var _jitter: Vector3 = Vector3.ZERO
var _punch: float = 0.0
var _clock: float = 0.0


func _init() -> void:
	_camera.fov = FOV
	_camera.near = NEAR
	_camera.far = FAR
	_camera.position = Vector3(0.0, 0.0, DISTANCE)
	_noise.frequency = SHAKE_NOISE_FREQUENCY
	add_child(_camera)


func _process(delta: float) -> void:
	var size: Vector2i = DisplayServer.window_get_size()
	if size.y > 0:
		set_view_aspect(float(size.x) / float(size.y))
	if target != null:
		# Real time, so hit-stop and slow-mo never freeze or slur the camera.
		var real_delta: float = delta / maxf(Engine.time_scale, MIN_TIME_SCALE)
		advance(minf(real_delta, MAX_STEP), target.position, target.velocity)


## The camera distance that fits `aspect` (width / height).
static func distance_for_aspect(aspect: float) -> float:
	var tan_half: float = tan(deg_to_rad(FOV * 0.5))
	return maxf(DISTANCE, MIN_HALF_WIDTH / (tan_half * maxf(aspect, 0.01)))


## The dead zone's half extents (world units) at `distance` and `aspect`.
static func dead_zone_for(distance: float, aspect: float) -> Vector2:
	return visible_half_extents(distance, aspect, FOV) * DEAD_ZONE_SHARE


## The safe frame's half extents (world units) on the play plane, for a camera
## `distance` away with a vertical FOV of `fov` degrees at `aspect`.
static func safe_frame_for(distance: float, aspect: float, fov: float) -> Vector2:
	return visible_half_extents(distance, aspect, fov) * SAFE_FRAME_SHARE


## Half the visible width and height (world units) on the play plane. Camera3D
## keeps its height, so `fov` is vertical.
static func visible_half_extents(distance: float, aspect: float, fov: float) -> Vector2:
	var half_h: float = tan(deg_to_rad(fov * 0.5)) * distance
	return Vector2(half_h * aspect, half_h)


func camera() -> Camera3D:
	return _camera


func set_view_aspect(aspect: float) -> void:
	_aspect = aspect
	_distance = distance_for_aspect(aspect)


## Frame `point` at once, with no follow motion (spawn and respawn). Leftover
## shake, roll and FOV punches are dropped too, so the new life starts centred
## and still.
func snap_to(point: Vector3) -> void:
	_follow.snap(point)
	_trauma = 0.0
	_roll_trauma = 0.0
	_punch = 0.0
	_place()


func advance(delta: float, target_position: Vector3, target_velocity: Vector3) -> void:
	_clock += delta
	_trauma = maxf(0.0, _trauma - TRAUMA_DECAY * delta)
	_roll_trauma = maxf(0.0, _roll_trauma - TRAUMA_DECAY * delta)
	_punch = lerpf(_punch, 0.0, 1.0 - exp(-PUNCH_RETURN * delta))
	# The safe frame uses the resting FOV: an FOV punch never narrows it, so a
	# hit cannot shove the camera, and the frame's margin keeps the mech on
	# screen through the punch.
	var _focus: Vector3 = _follow.step(
		target_position,
		target_velocity,
		dead_zone_for(_distance, _aspect),
		delta,
		safe_frame_for(_distance, _aspect, FOV)
	)
	_place()


## Add screen shake (0..1); it decays on its own. `roll` also rolls the view,
## and rolling trauma (hits, deaths, boss beats) adds up. Trauma without roll
## (kills, a squadron wiped out) only raises the shake to `amount`, so a kill
## streak shakes no more than one kill (#174).
func add_trauma(amount: float, roll: bool) -> void:
	if roll:
		_trauma = clampf(_trauma + amount, 0.0, 1.0)
		_roll_trauma = clampf(_roll_trauma + amount, 0.0, 1.0)
	else:
		_trauma = clampf(maxf(_trauma, amount), 0.0, 1.0)


## Narrow the FOV by `degrees` for a moment.
func punch_fov(degrees: float) -> void:
	_punch = maxf(_punch, degrees)


## The camera's shake offset now, as a share of the visible view height.
func shake_view_share() -> float:
	return _jitter.length() / _view_height()


## Where the screen point `screen` falls on the play plane (z = 0).
func screen_to_play_plane(screen: Vector2) -> Vector3:
	var origin: Vector3 = _camera.project_ray_origin(screen)
	var normal: Vector3 = _camera.project_ray_normal(screen)
	if absf(normal.z) < 1e-3:
		return Vector3(origin.x, origin.y, 0.0)
	return origin + normal * (-origin.z / normal.z)


## The visible view height (world units) on the play plane at rest.
func _view_height() -> float:
	return visible_half_extents(_distance, _aspect, FOV).y * 2.0


func _place() -> void:
	var t: float = _clock * SHAKE_SPEED
	_jitter = (
		Vector3(_noise.get_noise_2d(t, 0.0), _noise.get_noise_2d(0.0, t), 0.0)
		* _trauma
		* _trauma
		* SHAKE_VIEW_SHARE
		* _view_height()
	)
	_camera.position = _follow.focus() + Vector3(0.0, 0.0, _distance) + _jitter
	var roll: float = _roll_trauma * _roll_trauma * SHAKE_ROLL
	_camera.rotation = Vector3(0.0, 0.0, _noise.get_noise_2d(t, t) * roll)
	_camera.fov = FOV - _punch
