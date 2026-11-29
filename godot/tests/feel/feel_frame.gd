class_name FeelFrame
extends RefCounted
## One physics tick of the fight as the feel collector (#140) sees it: every
## hostile in play, where it is and how close it comes to the player mech.
## FeelProbe builds one from the real scene; the recorder's tests build them by
## hand with known answers. Telegraphs are not here: they come from the bus.

## A hostile id that is not an enemy's: the boss.
const BOSS_ID: int = -1
## The `kind` of a hostile that is not an enemy: the boss or a projectile.
const NOT_AN_ENEMY: int = -1


## One hostile in play: an enemy, the boss or an enemy (or boss) projectile.
class Hostile:
	extends RefCounted

	## Stable while it stays in play: an enemy's enemy_id, BOSS_ID, or a
	## probe-assigned id per projectile launch.
	var id: int = 0
	## The EnemyKind.Kind of an enemy, else NOT_AN_ENEMY.
	var kind: int = NOT_AN_ENEMY
	var is_shot: bool = false
	var position: Vector3 = Vector3.ZERO
	## Distance between the mech's surface and this hostile's (units); 0 when touching.
	var gap: float = INF

	func is_enemy() -> bool:
		return not is_shot and kind != NOT_AN_ENEMY


var hostiles: Array[Hostile] = []


## Adds an enemy body of `kind` and returns it.
func add_enemy(enemy_id: int, enemy_kind: EnemyKind.Kind, at: Vector3, gap: float) -> Hostile:
	return _add(enemy_id, enemy_kind as int, false, at, gap)


## Adds the boss and returns it.
func add_boss(at: Vector3, gap: float) -> Hostile:
	return _add(BOSS_ID, NOT_AN_ENEMY, false, at, gap)


## Adds one hostile projectile and returns it.
func add_shot(shot_id: int, at: Vector3, gap: float) -> Hostile:
	return _add(shot_id, NOT_AN_ENEMY, true, at, gap)


func _add(hostile_id: int, hostile_kind: int, shot: bool, at: Vector3, gap: float) -> Hostile:
	var hostile: Hostile = Hostile.new()
	hostile.id = hostile_id
	hostile.kind = hostile_kind
	hostile.is_shot = shot
	hostile.position = at
	hostile.gap = gap
	hostiles.append(hostile)
	return hostile
