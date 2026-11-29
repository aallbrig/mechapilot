extends GdUnitTestSuite
## The power-up pickup (#145): it drifts, is pulled in by the mech's magnet,
## is collected by flying through it, and blinks faster and faster before it
## despawns after its lifetime. The flight stage spawns one per drop.

const TICK: float = 1.0 / 60.0

var _collected: Array[PowerUp.Kind] = []


func before_test() -> void:
	_collected.clear()


func _on_collected(kind: PowerUp.Kind, _position: Vector3) -> void:
	_collected.append(kind)


func test_pickup_blinks_then_despawns() -> void:
	var pickup: PowerUpPickup = PowerUpPickup.new(PowerUp.Kind.PIERCE)
	add_child(pickup)
	var hidden_before_blink: int = 0
	var hidden_in_blink: int = 0
	var ticks: int = 0
	while not pickup.is_spent() and ticks < 2000:
		pickup.step(TICK)
		ticks += 1
		var in_blink: bool = ticks * TICK > PowerUpPickup.LIFETIME - PowerUpPickup.BLINK_FROM
		if not pickup.visible and not pickup.is_spent():
			if in_blink:
				hidden_in_blink += 1
			else:
				hidden_before_blink += 1
	pickup.free()
	var _steady: GdUnitAssert = assert_int(hidden_before_blink).is_equal(0)
	var _blinks: GdUnitAssert = assert_int(hidden_in_blink).is_greater(0)
	var _despawns: GdUnitAssert = assert_float(ticks * TICK).is_between(
		PowerUpPickup.LIFETIME - 1e-4, PowerUpPickup.LIFETIME + TICK
	)


func test_magnet_pulls_pickup_in_and_mech_collects_it() -> void:
	var mech: PlayerMech = PlayerMech.new()
	add_child(mech)
	var err: Error = mech.pickup_collected.connect(_on_collected) as Error
	mech.position = Vector3.ZERO
	var far: PowerUpPickup = PowerUpPickup.new(PowerUp.Kind.SHIELD)
	far.collector = mech
	far.position = Vector3(PickupMagnet.RANGE + 3.0, 0.0, 0.0)
	add_child(far)
	var near: PowerUpPickup = PowerUpPickup.new(PowerUp.Kind.RAPID)
	near.collector = mech
	near.position = Vector3(PickupMagnet.RANGE - 0.5, 0.0, 0.0)
	add_child(near)
	var ticks: int = 0
	while not near.is_spent() and ticks < 180:
		near.step(TICK)
		far.step(TICK)
		ticks += 1
	var far_x: float = far.position.x
	mech.free()
	near.free()
	far.free()
	var _ok: GdUnitAssert = assert_int(err).is_equal(OK)
	var _pulled_in: GdUnitAssert = assert_array(_collected).is_equal([PowerUp.Kind.RAPID])
	var _far_stays: GdUnitAssert = assert_float(far_x).is_equal(PickupMagnet.RANGE + 3.0)
