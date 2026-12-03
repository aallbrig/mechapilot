class_name MechFeedback
extends Node3D
## The player mech's motion juice: a layered flame on every thruster nozzle, a
## faint trail behind each red eye, the vapor cone with wingtip ribbons on
## hard turns, the Evade's afterimage (#107) and the heat haze behind the main
## thrusters, which swells on an Evade. It only reacts: main.gd hands it the
## mech's mounts (plain Node3Ds), connects the mech's motion_sampled signal to
## on_motion() and its evaded signal to on_evaded(), and the bus's
## settings_changed to on_settings_changed() (reduced motion turns the haze off).
## It lives in world space, so the vapor stays where the turn happened.

## Speed above which the eye trails streak (units/s).
const EYE_TRAIL_SPEED: float = 3.0

var _flames: Array[ThrusterFlame] = []
var _eye_trails: Array[CPUParticles3D] = []
var _vapor: VaporCone = VaporCone.new()
var _afterimage: EvadeAfterimage = EvadeAfterimage.new()
var _haze: ThrusterHaze = ThrusterHaze.new()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	add_child(_vapor)
	add_child(_afterimage)
	add_child(_haze)


## Mount a flame on each nozzle (exhaust along its +Y) and a trail on each eye.
func attach(
	main_nozzles: Array[Node3D],
	main_size: float,
	foot_nozzles: Array[Node3D],
	foot_size: float,
	eyes: Array[Node3D]
) -> void:
	for nozzle: Node3D in main_nozzles:
		_add_flame(nozzle, main_size, true)
	_haze.attach(main_nozzles)
	for nozzle: Node3D in foot_nozzles:
		_add_flame(nozzle, foot_size, false)
	for eye: Node3D in eyes:
		var trail: CPUParticles3D = FlameParticles.eye_trail()
		eye.add_child(trail)
		_eye_trails.append(trail)


func on_motion(sample: MechMotionSample) -> void:
	for flame: ThrusterFlame in _flames:
		flame.drive(sample.thrust, sample.delta)
	var streaking: bool = sample.velocity.length() > EYE_TRAIL_SPEED
	for trail: CPUParticles3D in _eye_trails:
		trail.emitting = streaking
	_vapor.on_motion(sample)
	_afterimage.on_motion(sample)
	_haze.on_motion(sample)


## The mech evaded: leave its afterimage along the burst, and swell the haze.
func on_evaded() -> void:
	_afterimage.start()
	_haze.on_evaded()


## The settings in effect: reduced motion turns the haze's distortion off.
func on_settings_changed(settings: GameSettings) -> void:
	_haze.set_enabled(JuiceSettings.flashes(settings))


## The mech broke apart: no flames, trails or vapor until it respawns.
func on_destroyed() -> void:
	for flame: ThrusterFlame in _flames:
		flame.extinguish()
	for trail: CPUParticles3D in _eye_trails:
		trail.emitting = false
	_vapor.clear()
	_afterimage.clear()
	_haze.clear()


func on_respawned() -> void:
	for flame: ThrusterFlame in _flames:
		flame.reignite()


func flames() -> Array[ThrusterFlame]:
	return _flames


func eye_trails() -> Array[CPUParticles3D]:
	return _eye_trails


func vapor() -> VaporCone:
	return _vapor


func afterimage() -> EvadeAfterimage:
	return _afterimage


func haze() -> ThrusterHaze:
	return _haze


func _add_flame(nozzle: Node3D, flame_size: float, main_engine: bool) -> void:
	var flame: ThrusterFlame = ThrusterFlame.new()
	nozzle.add_child(flame)
	flame.setup(flame_size, main_engine, _rng)
	_flames.append(flame)
