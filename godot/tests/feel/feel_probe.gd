class_name FeelProbe
extends RefCounted
## Samples the assembled game (main.tscn) into one FeelFrame per physics tick
## for FeelRecorder (#140): every enemy in play, the boss while it is in the
## fight and every live hostile projectile, with each one's gap to the mech
## (surface to surface). It only reads the scene; telegraphs reach the
## recorder on the bus.

## Projectile ids start here, clear of enemy ids and the boss's.
const FIRST_SHOT_ID: int = 1 << 30

var _stage: FlightStage
var _run: RunDirector
var _shot_ids: Dictionary[EnemyShot, int] = {}
var _next_shot_id: int = FIRST_SHOT_ID


func _init(main: Node) -> void:
	_stage = main.get_node("FlightStage") as FlightStage
	_run = main.get_node("Run") as RunDirector


## The gameplay camera, which decides what is on screen.
func camera() -> Camera3D:
	return _stage.camera_rig().camera()


## The scene now.
func frame() -> FeelFrame:
	var out: FeelFrame = FeelFrame.new()
	var target: CombatTarget = _run.target()
	var mech_at: Vector3 = target.position()
	var mech_radius: float = target.radius()
	for enemy: Enemy in _run.field().active_enemies():
		var at: Vector3 = enemy.global_position
		var gap: float = _plane(at).distance_to(_plane(mech_at)) - enemy.radius() - mech_radius
		var _e: FeelFrame.Hostile = out.add_enemy(enemy.enemy_id, enemy.kind, at, maxf(gap, 0.0))
	var boss: Boss = _run.arena().boss()
	if boss != null and boss.state() in [Boss.State.ENTERING, Boss.State.FIGHTING]:
		var hull: Rect2 = boss.look().hull_rect()
		var local: Vector2 = _plane(mech_at) - _plane(boss.global_position)
		var nearest: Vector2 = local.clamp(hull.position, hull.end)
		var gap: float = local.distance_to(nearest) - mech_radius
		var _b: FeelFrame.Hostile = out.add_boss(boss.global_position, maxf(gap, 0.0))
	var live: Dictionary[EnemyShot, int] = {}
	for shot: EnemyShot in _run.field().shots().live_shots():
		if not _shot_ids.has(shot):
			_shot_ids[shot] = _next_shot_id
			_next_shot_id += 1
		live[shot] = _shot_ids[shot]
		var shot_radius: float = shot.spec.radius
		var at: Vector3 = shot.global_position
		var gap: float = _plane(at).distance_to(_plane(mech_at)) - shot_radius - mech_radius
		var _s: FeelFrame.Hostile = out.add_shot(live[shot], at, maxf(gap, 0.0))
	# A parked shot that flies again is a new launch, with a new id.
	_shot_ids = live
	return out


static func _plane(at: Vector3) -> Vector2:
	return Vector2(at.x, at.y)
