class_name Attacker
extends RefCounted
## Who is behind a hit on the player (#152): an enemy of some kind, or the
## Level's boss. It rides on `player.player_hit`, so the HUD can name the cause
## and the game can point at and flash the attacker.
##
## An enemy or a boss owns one Attacker for as long as it is in play and keeps
## `position` up to date, and every shot it fires carries the same Attacker. So
## a listener that keeps it sees where the attacker is now, and where it was
## last once it has gone.

enum Role { ENEMY, BOSS }

## `enemy_id` of an attacker that is not an enemy in play (the boss).
const NO_ENEMY: int = -1

var role: Role = Role.ENEMY
## The enemy kind (ENEMY only).
var kind: EnemyKind.Kind = EnemyKind.Kind.FIGHTER
## The enemy's id in play (ENEMY), or NO_ENEMY.
var enemy_id: int = NO_ENEMY
## The boss's display name (BOSS only).
var boss_name: String = ""
## Where the attacker is on the play plane (z = 0), or was when it left play.
var position: Vector3 = Vector3.ZERO


## An enemy of `enemy_kind`, in play as `id`, at `at`.
static func enemy(enemy_kind: EnemyKind.Kind, id: int, at: Vector3) -> Attacker:
	var made: Attacker = Attacker.new()
	made.role = Role.ENEMY
	made.kind = enemy_kind
	made.enemy_id = id
	made.position = at
	return made


## The boss named `display_name`, at `at`.
static func boss(display_name: String, at: Vector3) -> Attacker:
	var made: Attacker = Attacker.new()
	made.role = Role.BOSS
	made.boss_name = display_name
	made.position = at
	return made


## The attacker's name as the HUD shows it: "FIGHTER", "ENEMY MECH", "ALBATROSS".
func shown_name() -> String:
	if role == Role.BOSS:
		return boss_name.to_upper()
	return String(EnemyKind.id_of(kind)).replace("_", " ").to_upper()


func _to_string() -> String:
	return "%s@(%.1f, %.1f)" % [shown_name(), position.x, position.y]
