extends GdUnitTestSuite
## Squadrons in the enemy field (#143): the members of a squadron enter as one
## formation on a shared path behind their leader, then break into their own
## steering when the player comes in range, when one is shot, or after
## SquadronFlight.BREAK_TIME seconds.

const TOLERANCE: float = 0.01

var _h: FieldHarness


func before_test() -> void:
	_h = FieldHarness.new()
	add_child(_h.field)
	_h.enter_level(1)
	_h.target.invulnerable = true


func after_test() -> void:
	_h.dispose()


## Each member's place relative to the leader.
static func _offsets(members: Array[Enemy]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for enemy: Enemy in members:
		var gap: Vector3 = enemy.position - members[0].position
		out.append(Vector2(gap.x, gap.y))
	return out


static func _same_offsets(a: Array[Vector2], b: Array[Vector2]) -> bool:
	if a.size() != b.size():
		return false
	for i: int in a.size():
		if a[i].distance_to(b[i]) > TOLERANCE:
			return false
	return true


## True when every member flies the same velocity.
static func _shared_velocity(members: Array[Enemy]) -> bool:
	for enemy: Enemy in members:
		if enemy.velocity.distance_to(members[0].velocity) > TOLERANCE:
			return false
	return true


func test_squadron_flies_in_formation_then_breaks() -> void:
	var shape: SquadronFormation.Shape = SquadronFormation.Shape.V
	var members: Array[Enemy] = _h.squadron(EnemyKind.Kind.FIGHTER, 5, shape, 0.0, 28.0, 1)
	var heading: Vector2 = Vector2(members[0].velocity.x, members[0].velocity.y)
	var expected: Array[Vector2] = []
	for slot: int in members.size():
		expected.append(SquadronFormation.world_offset(shape, slot, heading))
	var placed: Array[Vector2] = _offsets(members)
	var leaders: Array[int] = []
	for enemy: Enemy in members:
		var record: Array = _h.squadron_members[enemy.enemy_id]
		var _same_squadron: GdUnitAssert = assert_array(record.slice(0, 2)).is_equal([1, 5])
		if record[2]:
			leaders.append(enemy.enemy_id)
	_h.advance(0.5)
	var held: Array[Vector2] = _offsets(members)
	var shared: bool = _shared_velocity(members)
	var formed: bool = _h.field.is_in_formation(1)
	var marked: bool = members[0].is_leader() and not members[1].is_leader()
	# The leader closes on the player: in range, or at BREAK_TIME at the latest.
	var waited: float = 0.0
	while _h.field.is_in_formation(1) and waited < SquadronFlight.BREAK_TIME:
		_h.advance(FieldHarness.STEP)
		waited += FieldHarness.STEP
	var broke: bool = not _h.field.is_in_formation(1)
	var breaks: int = _h.squadron_breaks.size()
	_h.advance(1.0)
	var later: Array[Vector2] = _offsets(members)
	var _five: GdUnitAssert = assert_int(members.size()).is_equal(5)
	var _one_leader: GdUnitAssert = assert_array(leaders).is_equal([members[0].enemy_id])
	var _accent: GdUnitAssert = assert_bool(marked).is_true()
	var _in_shape: GdUnitAssert = assert_bool(_same_offsets(placed, expected)).is_true()
	var _holds_shape: GdUnitAssert = assert_bool(_same_offsets(held, expected)).is_true()
	var _shared_path: GdUnitAssert = assert_bool(shared).is_true()
	var _formed: GdUnitAssert = assert_bool(formed).is_true()
	var _broke: GdUnitAssert = assert_bool(broke).is_true()
	var _one_break: GdUnitAssert = assert_int(breaks).is_equal(1)
	var _own_steering: GdUnitAssert = assert_bool(_same_offsets(later, expected)).is_false()
	var _own_paths: GdUnitAssert = assert_bool(_shared_velocity(members)).is_false()


func test_squadron_breaks_when_a_member_is_shot() -> void:
	var members: Array[Enemy] = _h.squadron(
		EnemyKind.Kind.HEAVY, 3, SquadronFormation.Shape.LINE, PI, 34.0, 2
	)
	_h.advance(0.2)
	var formed: bool = _h.field.is_in_formation(2)
	var _hit: bool = _h.field.resolve_shot(members[1].position, 0.3, Vector3.RIGHT)
	_h.advance(FieldHarness.STEP)
	var _formed: GdUnitAssert = assert_bool(formed).is_true()
	var _broke: GdUnitAssert = assert_bool(_h.field.is_in_formation(2)).is_false()
	var _one_break: GdUnitAssert = assert_int(_h.squadron_breaks.size()).is_equal(1)


func test_lone_enemies_are_not_in_a_squadron() -> void:
	var lone: Enemy = _h.order(EnemyKind.Kind.FIGHTER, 0.0, 20.0)
	var _no_squadron: GdUnitAssert = assert_int(lone.squadron_id).is_equal(0)
	var _no_leader: GdUnitAssert = assert_bool(lone.is_leader()).is_false()
	var _not_reported: GdUnitAssert = assert_bool(_h.squadron_members.is_empty()).is_true()
