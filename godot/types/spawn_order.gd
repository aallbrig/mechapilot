class_name SpawnOrder
extends RefCounted
## A spawn decision from core/spawn_director.gd, announced as
## `Events.enemy.spawn_requested`. game/ places the enemy and then reports
## `enemy_spawned` with the id it gave it.

## Which enemy to spawn.
var kind: EnemyKind.Kind = EnemyKind.Kind.FIGHTER
## Direction from the player in the play plane, in radians (0 = +X, PI/2 = +Y).
var angle: float = 0.0
## Distance from the player, in world units.
var distance: float = 0.0
## How aggressive the enemy flies and fires, 0 (calm) to 1 (relentless).
var aggression: float = 0.0
## Multiplier on the kind's base speed (the Level's difficulty).
var speed_scale: float = 1.0
## Multiplier on the kind's base fire rate (the Level's difficulty).
var fire_rate_scale: float = 1.0
## True for a boss escort (spawned during the Boss Fight).
var escort: bool = false
## The Squadron (#143) this enemy flies in: 0 for a lone enemy, otherwise an
## id unique within the Run, shared by every member's order.
var squadron_id: int = 0
## Its slot in the formation (0 is the leader) and the squadron's size.
var squadron_slot: int = 0
var squadron_size: int = 0
## The formation's shape (meaningful only when squadron_id is not 0).
var formation: SquadronFormation.Shape = SquadronFormation.Shape.V
## True for a squadron's leader (slot 0), the craft with the distinct accent.
var leader: bool = false


func _init(
	order_kind: EnemyKind.Kind,
	order_angle: float,
	order_distance: float,
	order_aggression: float,
	order_speed_scale: float,
	order_fire_rate_scale: float,
	order_escort: bool
) -> void:
	kind = order_kind
	angle = order_angle
	distance = order_distance
	aggression = order_aggression
	speed_scale = order_speed_scale
	fire_rate_scale = order_fire_rate_scale
	escort = order_escort


## Makes this the order of `slot` in squadron `id` of `size` flying in `shape`.
## Slot 0 is the leader. Returns the order, for chaining.
func in_squadron(id: int, slot: int, size: int, shape: SquadronFormation.Shape) -> SpawnOrder:
	squadron_id = id
	squadron_slot = slot
	squadron_size = size
	formation = shape
	leader = slot == 0
	return self


## True when the order is a squadron member's.
func is_squadron() -> bool:
	return squadron_id != 0


## True when both orders describe the same spawn (used by determinism tests).
func equals(other: SpawnOrder) -> bool:
	return (
		kind == other.kind
		and is_equal_approx(angle, other.angle)
		and is_equal_approx(distance, other.distance)
		and is_equal_approx(aggression, other.aggression)
		and is_equal_approx(speed_scale, other.speed_scale)
		and is_equal_approx(fire_rate_scale, other.fire_rate_scale)
		and escort == other.escort
		and squadron_id == other.squadron_id
		and squadron_slot == other.squadron_slot
		and squadron_size == other.squadron_size
		and formation == other.formation
		and leader == other.leader
	)
