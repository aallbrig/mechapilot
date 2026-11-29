class_name GrazeSparks
extends Node3D
## The spark of a graze (#144): a bright, cold-white additive pop where the near
## miss left the mech's graze band, and a hotter, bigger one for a point-blank
## kill. Pooled, sharing one mesh and one material. Reduced flashes turns them
## off, as for the muzzle flashes.

const POOL_SIZE: int = 6
const GRAZE_SIZE: float = 1.1
const GRAZE_SECONDS: float = 0.12
const POINT_BLANK_SIZE: float = 2.4
const POINT_BLANK_SECONDS: float = 0.18
## Cold white-cyan: reads apart from the warm hit flashes and explosions.
const COLOR: Color = Color(0.7, 0.95, 1.0)
## HDR, so the Environment's glow blooms the spark.
const GLOW: float = 3.0

var _sparks: Array[MeshInstance3D] = []
var _tweens: Array[Tween] = []
var _next: int = 0
var _enabled: bool = true


func _init() -> void:
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 8
	sphere.rings = 4
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.disable_fog = true
	material.albedo_color = Color(COLOR.r * GLOW, COLOR.g * GLOW, COLOR.b * GLOW, 1.0)
	sphere.material = material
	for _i: int in POOL_SIZE:
		var spark: MeshInstance3D = MeshInstance3D.new()
		spark.mesh = sphere
		spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spark.visible = false
		add_child(spark)
		_sparks.append(spark)
		_tweens.append(null)


## Subscribe to `bus` (the Events autoload, or a test bus).
func bind(bus: EventBus) -> void:
	(
		BusLinks
		. require_ok(
			"GrazeSparks",
			[
				bus.run.graze_scored.connect(_on_graze_scored),
				bus.run.point_blank_scored.connect(_on_point_blank_scored),
				bus.profile.settings_changed.connect(_on_settings_changed),
			]
		)
	)


## How many sparks are on show.
func showing() -> int:
	var count: int = 0
	for spark: MeshInstance3D in _sparks:
		if spark.visible:
			count += 1
	return count


func _pop(at: Vector3, peak: float, seconds: float) -> void:
	if not _enabled:
		return
	var index: int = _next
	_next = (_next + 1) % POOL_SIZE
	var spark: MeshInstance3D = _sparks[index]
	spark.position = at
	spark.visible = true
	_tweens[index] = JuiceTween.pop(spark, _tweens[index], peak, seconds)


func _on_graze_scored(_points: int, at: Vector3) -> void:
	_pop(at, GRAZE_SIZE, GRAZE_SECONDS)


func _on_point_blank_scored(_bonus: int, at: Vector3) -> void:
	_pop(at, POINT_BLANK_SIZE, POINT_BLANK_SECONDS)


func _on_settings_changed(settings: GameSettings) -> void:
	_enabled = JuiceSettings.flashes(settings)
