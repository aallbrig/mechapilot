class_name Contrails
extends MeshInstance3D
## Contrails behind every craft (#108, #194): thin ribbons that draw the dogfight's
## loops in the sky. GPU particle trails do not exist in the Compatibility
## renderer, so every trail is a ring buffer of points rebuilt each frame into
## ONE ImmediateMesh triangle strip (degenerate triangles join the trails),
## with one shared unshaded vertex-colour material: all trails together cost a
## single draw call, and none when nothing trails.
##
## Pooled and capped: MAX_TRAILS trail slots of POINTS points each, allocated
## once. An emitter that stops reporting (destroyed, parked) leaves its trail
## to fade out in place; when every slot is busy a fading trail is reused, and
## a live emitter beyond the cap is refused (counted in dropped()).
##
## A point fades with its age (gone after LIFE) and with the emitter's speed
## when it was laid, so a hovering craft leaves nothing and a fast loop leaves a
## bright line. A step longer than JUMP (a respawn, a pooled craft reused far
## away) breaks the trail instead of streaking across the screen.
##
## Per frame: begin(delta), feed() for every emitter, then finish().
## RunDirector feeds it the player's wingtips and thrusters, every enemy, the
## boss and every live missile.

## Trail slots and points per trail.
const MAX_TRAILS: int = 48
const POINTS: int = 12
## Seconds between kept points, and how long a point lasts.
const SPACING: float = 0.055
const LIFE: float = 0.6
## Emitter speed (units/s) below which a trail is invisible, and where it is full.
const SPEED_MIN: float = 1.5
const SPEED_FULL: float = 8.0
## A step longer than this (units) in one frame starts a new trail.
const JUMP: float = 6.0
## The width a point keeps at the end of its life, as a share of its start.
const TAIL_WIDTH: float = 0.25
## Drawn just behind the play plane, so a trail never covers its craft or a shot.
const DEPTH: float = -0.2

## Trail colours: alpha is the trail's peak opacity. Low, so a trail never hides
## a bullet; per EnemyKind.Kind (FIGHTER, HEAVY, INTERCEPTOR, DRONE, BOMBER,
## ENEMY_MECH).
const PLAYER_WING_COLOR: Color = Color(0.85, 0.95, 1.0, 0.6)
const PLAYER_THRUST_COLOR: Color = Color(1.0, 0.8, 0.55, 0.45)
const KIND_COLOR: Array[Color] = [
	Color(1.0, 0.85, 0.75, 0.45),
	Color(1.0, 0.72, 0.55, 0.45),
	Color(0.7, 0.85, 1.0, 0.5),
	Color(1.0, 0.95, 0.6, 0.5),
	Color(0.95, 0.8, 0.6, 0.45),
	Color(1.0, 0.65, 0.7, 0.45),
]
const MISSILE_COLOR: Color = Color(1.0, 0.92, 0.75, 0.6)
const BOSS_COLOR: Color = Color(1.0, 0.78, 0.62, 0.45)
## Widths (units): the player's wingtips and thrusters, a share of an enemy's
## contact radius, a missile and the boss.
const PLAYER_WING_WIDTH: float = 0.07
const PLAYER_THRUST_WIDTH: float = 0.12
const RADIUS_WIDTH: float = 0.45
const MISSILE_WIDTH: float = 0.12
const BOSS_WIDTH: float = 0.5

var _trails: Array[Trail] = []
var _slots: Dictionary[int, int] = {}
var _delta: float = 0.0
var _dropped: int = 0
var _drawn_points: int = 0
var _strip: ImmediateMesh = ImmediateMesh.new()


## One emitter's trail: a ring buffer, newest point at `head`.
class Trail:
	extends RefCounted
	var key: int = 0
	var used: bool = false
	var live: bool = false
	var seen: bool = false
	var head: int = 0
	var count: int = 0
	var since: float = 0.0
	var color: Color = Color.WHITE
	var width: float = 0.1
	var last: Vector3 = Vector3.ZERO
	var points: PackedVector3Array = PackedVector3Array()
	var ages: PackedFloat32Array = PackedFloat32Array()
	var weights: PackedFloat32Array = PackedFloat32Array()

	func _init() -> void:
		var _p: int = points.resize(Contrails.POINTS)
		var _a: int = ages.resize(Contrails.POINTS)
		var _w: int = weights.resize(Contrails.POINTS)

	func tail() -> int:
		return posmod(head - count + 1, Contrails.POINTS)

	func restart(at: Vector3, weight: float) -> void:
		head = 0
		count = 1
		since = 0.0
		points[0] = at
		ages[0] = 0.0
		weights[0] = weight
		last = at


func _init() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true
	mesh = _strip
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	material.disable_fog = true
	material_override = material
	for _i: int in MAX_TRAILS:
		_trails.append(Trail.new())
	visible = false


## Start a frame `delta` seconds after the last: age every point.
func begin(delta: float) -> void:
	_delta = maxf(delta, 0.0)
	for trail: Trail in _trails:
		if not trail.used:
			continue
		trail.seen = false
		trail.since += _delta
		for i: int in POINTS:
			trail.ages[i] += _delta


## Emitter `key` is at `at` this frame: extend its trail in `color` (alpha is
## the peak opacity), `width` units wide. Returns false when every slot holds a
## live trail and it was refused.
func feed(key: int, at: Vector3, color: Color, width: float) -> bool:
	var slot: int = _slot_of(key)
	if slot < 0:
		slot = _claim()
		if slot < 0:
			_dropped += 1
			return false
		_slots[key] = slot
		var fresh: Trail = _trails[slot]
		fresh.key = key
		fresh.used = true
		fresh.live = true
		fresh.color = color
		fresh.width = width
		fresh.restart(at, 0.0)
	var trail: Trail = _trails[slot]
	trail.seen = true
	trail.color = color
	trail.width = width
	var step: float = at.distance_to(trail.last)
	if step > JUMP:
		trail.restart(at, 0.0)
		return true
	var weight: float = 0.0
	if _delta > 0.0:
		weight = clampf((step / _delta - SPEED_MIN) / (SPEED_FULL - SPEED_MIN), 0.0, 1.0)
	trail.last = at
	if trail.since >= SPACING:
		trail.since = 0.0
		trail.head = (trail.head + 1) % POINTS
		trail.count = mini(trail.count + 1, POINTS)
	trail.points[trail.head] = at
	trail.ages[trail.head] = 0.0
	trail.weights[trail.head] = weight
	return true


## End the frame: let go of every emitter that did not report, drop expired
## points and rebuild the mesh.
func finish() -> void:
	for trail: Trail in _trails:
		if not trail.used:
			continue
		if trail.live and not trail.seen:
			trail.live = false
			var _gone: bool = _slots.erase(trail.key)
		while trail.count > 0 and trail.ages[trail.tail()] >= LIFE:
			trail.count -= 1
		if not trail.live and trail.count == 0:
			trail.used = false
	_rebuild()


## Drop every trail at once (a new Level, the Title).
func clear() -> void:
	for trail: Trail in _trails:
		trail.used = false
		trail.live = false
		trail.count = 0
	_slots.clear()
	_rebuild()


## Trails holding points (live or fading).
func trail_count() -> int:
	var n: int = 0
	for trail: Trail in _trails:
		if trail.used:
			n += 1
	return n


## Emitters reporting now.
func live_count() -> int:
	return _slots.size()


## Live emitters refused because every slot held a live trail.
func dropped() -> int:
	return _dropped


## Points drawn in the last rebuild.
func drawn_points() -> int:
	return _drawn_points


## The trail slots, allocated once (for the pooling tests).
func slot_count() -> int:
	return _trails.size()


## Whether emitter `key` has a live trail, and that trail's colour and opacity.
func has_trail(key: int) -> bool:
	return _slots.has(key)


func trail_color(key: int) -> Color:
	var slot: int = _slot_of(key)
	return _trails[slot].color if slot >= 0 else Color.TRANSPARENT


## The opacity the trail of `key` is drawn at, at its newest kept point (0 when
## there is none).
func trail_opacity(key: int) -> float:
	var slot: int = _slot_of(key)
	if slot < 0:
		return 0.0
	var trail: Trail = _trails[slot]
	if trail.count < 2:
		return 0.0
	return _alpha(trail, posmod(trail.head - 1, POINTS))


## The faintest and brightest opacity in every drawn trail.
func opacity_range() -> Vector2:
	var low: float = INF
	var high: float = 0.0
	for trail: Trail in _trails:
		if not trail.used or trail.count < 2:
			continue
		for n: int in trail.count:
			var a: float = _alpha(trail, (trail.tail() + n) % POINTS)
			low = minf(low, a)
			high = maxf(high, a)
	return Vector2(0.0 if low == INF else low, high)


func _claim() -> int:
	var oldest: int = -1
	var oldest_age: float = -1.0
	for i: int in _trails.size():
		var trail: Trail = _trails[i]
		if not trail.used:
			return i
		if not trail.live and trail.count > 0:
			var age: float = trail.ages[trail.head]
			if age > oldest_age:
				oldest_age = age
				oldest = i
	return oldest


func _alpha(trail: Trail, i: int) -> float:
	var life: float = clampf(1.0 - trail.ages[i] / LIFE, 0.0, 1.0)
	return trail.color.a * life * trail.weights[i]


func _rebuild() -> void:
	_strip.clear_surfaces()
	_drawn_points = 0
	var started: bool = false
	var depth: Vector3 = Vector3(0.0, 0.0, DEPTH)
	for trail: Trail in _trails:
		if not trail.used or trail.count < 2:
			continue
		var tail: int = trail.tail()
		for n: int in trail.count:
			var i: int = (tail + n) % POINTS
			var before: int = (tail + maxi(n - 1, 0)) % POINTS
			var after: int = (tail + mini(n + 1, trail.count - 1)) % POINTS
			var along: Vector3 = trail.points[after] - trail.points[before]
			var side: Vector3 = Vector3(-along.y, along.x, 0.0).normalized()
			var life: float = clampf(1.0 - trail.ages[i] / LIFE, 0.0, 1.0)
			var half: float = trail.width * 0.5 * lerpf(TAIL_WIDTH, 1.0, life)
			var tint: Color = trail.color
			tint.a = _alpha(trail, i)
			var p: Vector3 = trail.points[i] + depth
			if not started:
				_strip.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
				started = true
			elif n == 0:
				# Two degenerate triangles join this trail to the last one.
				_strip.surface_set_color(Color.TRANSPARENT)
				_strip.surface_add_vertex(p + side * half)
			_strip.surface_set_color(tint)
			_strip.surface_add_vertex(p + side * half)
			_strip.surface_set_color(tint)
			_strip.surface_add_vertex(p - side * half)
			if n == trail.count - 1:
				_strip.surface_set_color(Color.TRANSPARENT)
				_strip.surface_add_vertex(p - side * half)
			_drawn_points += 1
	if started:
		_strip.surface_end()
	visible = started


func _slot_of(key: int) -> int:
	return _slots[key] if _slots.has(key) else -1
