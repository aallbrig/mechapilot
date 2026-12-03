class_name AttractWatch
extends RefCounted
## Flies an AttractDogfight on the fixed physics step and measures the show
## the way a viewer sees it, at one screen aspect: what enters and leaves and
## where, the kills and their spacing, the mech's lean and framing, the hits
## it takes, and which behaviours both kinds of pilot flew. The attract tests
## assert on these numbers (#73's attract mode, flown by behaviour trees).

const STEP: float = 1.0 / 60.0

## Entries and exits (not by death) that happened inside the visible frame,
## each as "<what> <kind> at <offset from the screen centre>".
var pops: Array[String] = []
var entries: int = 0
var retirements: int = 0
## Seconds into the run of every kill.
var kill_times: Array[float] = []
## The mech's body pitch (its lean into turns) over the run (radians).
var lean_min: float = INF
var lean_max: float = -INF
## Times the mech turned to face the other way.
var facing_flips: int = 0
## Frames the mech was outside the visible frame (less its own size).
var mech_off_frames: int = 0
## Frames with at least one craft on screen, and frames in all.
var busy_frames: int = 0
var frames: int = 0
## Evades the mech started.
var evades: int = 0
## Labels of every behaviour each kind of pilot flew at least once.
var mech_moves: Dictionary[String, int] = {}
var craft_moves: Dictionary[String, int] = {}
## The most crafts on screen at once.
var most_on_screen: int = 0

var _attract: AttractDogfight
var _time: float = 0.0
var _facing: float = 0.0


func _init(attract: AttractDogfight) -> void:
	_attract = attract
	var wired: Array[int] = [
		attract.craft_entered.connect(_on_entered),
		attract.craft_retired.connect(_on_retired),
		attract.craft_destroyed.connect(_on_destroyed),
		attract.mech().evaded.connect(_on_evaded),
	]
	if wired.count(OK) != wired.size():
		push_error("AttractWatch: could not watch the dogfight")
	_facing = attract.mech().facing
	# The first Squadron entered as the dogfight became ready.
	for craft: AttractCraft in attract.crafts():
		_on_entered(craft)


## Fly `seconds` of the show.
func fly(seconds: float) -> void:
	for _frame: int in roundi(seconds / STEP):
		_attract.step(STEP)
		_time += STEP
		_sample()


## Whether a body of `radius` at `at` shows anywhere on screen now.
func on_screen(at: Vector3, radius: float) -> bool:
	var gap: Vector3 = at - _attract.screen_centre()
	var half: Vector2 = AttractDogfight.visible_half_extents(_attract.view_aspect())
	return absf(gap.x) - radius < half.x and absf(gap.y) - radius < half.y


## The longest wait between kills (s), counting from the start.
func longest_kill_gap() -> float:
	var longest: float = 0.0
	var last: float = 0.0
	for at: float in kill_times:
		longest = maxf(longest, at - last)
		last = at
	return maxf(longest, _time - last)


func _sample() -> void:
	frames += 1
	var mech: PlayerMech = _attract.mech()
	var lean: float = mech.model().body.rotation.x
	lean_min = minf(lean_min, lean)
	lean_max = maxf(lean_max, lean)
	if mech.facing != _facing:
		facing_flips += 1
		_facing = mech.facing
	# The mech's own size: about its contact radius times three.
	if not _inside_frame(mech.position, mech.contact_radius() * 3.0):
		mech_off_frames += 1
	var shown: int = 0
	for craft: AttractCraft in _attract.crafts():
		if on_screen(craft.position, craft.radius()):
			shown += 1
		for move: String in craft.trail():
			_count(craft_moves, move)
	most_on_screen = maxi(most_on_screen, shown)
	if shown > 0:
		busy_frames += 1
	for move: String in _attract.mech_board().trail():
		_count(mech_moves, move)


static func _count(tally: Dictionary[String, int], move: String) -> void:
	tally[move] = (tally[move] if tally.has(move) else 0) + 1


func _inside_frame(at: Vector3, size: float) -> bool:
	var gap: Vector3 = at - _attract.screen_centre()
	var half: Vector2 = AttractDogfight.visible_half_extents(_attract.view_aspect())
	return absf(gap.x) + size <= half.x and absf(gap.y) + size <= half.y


func _on_entered(craft: AttractCraft) -> void:
	entries += 1
	if on_screen(craft.position, craft.radius()):
		pops.append("entered %s at %s" % [craft.kind, craft.position - _attract.screen_centre()])


func _on_retired(craft: AttractCraft) -> void:
	retirements += 1
	if on_screen(craft.position, craft.radius()):
		pops.append("left %s at %s" % [craft.kind, craft.position - _attract.screen_centre()])


func _on_destroyed(_at: Vector3, _kind: EnemyKind.Kind) -> void:
	kill_times.append(_time)


func _on_evaded(_at: Vector3, _direction: Vector3) -> void:
	evades += 1
