class_name EnemyField
extends Node3D
## Every enemy in play, their projectiles and the Play Sphere. It answers each
## `spawn_requested` from the spawn director with exactly one enemy, placed at
## the order's angle and distance from the player, and reports it as
## `enemy_spawned`. Each tick it flies the enemies and their shots, resolves
## contacts by distance (a crash destroys the enemy with cause COLLISION and
## strikes the player with the kind's contact damage), and despawns whatever
## leaves the Play Sphere. Player shots reach enemies through resolve_shot().
## Enemies never collide with each other.
##
## Squadrons (#143): the members of a squadron's spawn orders are laid out in
## its formation behind the leader (SquadronFormation), each reported as
## `enemy_spawned` and then `squadron_member_spawned` (the leader flagged).
## They fly one SquadronFlight's shared path until it breaks: the player in
## range, a member shot or lost, or its time up (squadron_broke). Leaders wear
## a ring (LeaderMarks, one draw for all of them).
##
## Risk pays (#144): an enemy body or projectile that passes near the live
## player without touching it (GrazeWatch) is reported as player.graze_reported,
## and every shot kill first reports how far the enemy was from the player
## (enemy.kill_range_reported), so the ledger can score a point-blank kill.
##
## It runs only while the Game State is in play (not paused), clears the field
## at Level Clear and whenever the Run ends, and holds fire while the player is
## destroyed (the director stops spawning meanwhile).
##
## A mid-Level event's wing members (#146) arrive the same way, and each is
## also reported as `wing_member_spawned`; its hazards destroy the enemies they
## strike through destroy_in() (cause HAZARD).
##
## Listens: flow.game_state_changed, run.level_intro_started,
## enemy.spawn_requested, mid_event.wing_member_ordered and
## dev.enemies_purge_ordered (#116: every enemy in play is destroyed as by a
## shot, through the same path).
## Announces: enemy.enemy_spawned, enemy.enemy_hit, enemy.kill_range_reported,
## enemy.enemy_destroyed, enemy.enemy_left_play_sphere,
## enemy.squadron_member_spawned, player.graze_reported and
## mid_event.wing_member_spawned.

## An enemy was destroyed at `position` (explosion juice and SFX hook).
signal enemy_burst(position: Vector3, kind: EnemyKind.Kind, cause: DestroyCause.Cause)
## An enemy started its attack telegraph at `position` (charge SFX hook).
signal enemy_telegraphed(position: Vector3, kind: EnemyKind.Kind)
## A Squadron's formation broke apart around `position` with `size` members
## still flying (whoosh SFX hook).
signal squadron_broke(position: Vector3, size: int)

## Hits one player shot deals to an enemy (Heavy: 4 HP = 4 shots).
const PLAYER_SHOT_HITS: int = 1

var _events: EventBus
var _rng: RandomNumberGenerator
var _levels: Array[LevelDefinition] = []
var _target: CombatTarget
var _level: LevelDefinition = null
var _phase: GameState.Phase = GameState.Phase.BOOT
var _shots: EnemyShotPool = EnemyShotPool.new()
var _sphere: PlaySphere = PlaySphere.new(0.0)
var _enemies: Array[Enemy] = []
var _next_id: int = 1
var _glows: TelegraphGlows = TelegraphGlows.new()
var _marks: LeaderMarks = LeaderMarks.new()
var _flights: Dictionary[int, SquadronFlight] = {}


func _init() -> void:
	_shots.name = "EnemyShots"
	add_child(_shots)
	if _shots.shot_grazed.connect(_on_shot_grazed) != OK:
		push_error("EnemyField: could not watch the enemy shots")
	_glows.name = "TelegraphGlows"
	add_child(_glows)
	_marks.name = "LeaderMarks"
	add_child(_marks)


## Wire the field: the bus, its randomness, the Levels (for each Level's Play
## Sphere and bullet speed) and the player it fights. Call once.
func setup(
	events: EventBus,
	rng: RandomNumberGenerator,
	levels: Array[LevelDefinition],
	target: CombatTarget
) -> void:
	_events = events
	_rng = rng
	_levels = levels.duplicate()
	_target = target
	var subscribed: Array[int] = [
		_events.flow.game_state_changed.connect(_on_game_state_changed),
		_events.run.level_intro_started.connect(_on_level_intro_started),
		_events.enemy.spawn_requested.connect(_on_spawn_requested),
		_events.mid_event.wing_member_ordered.connect(_on_wing_member_ordered),
		_events.dev.enemies_purge_ordered.connect(_on_enemies_purge_ordered),
	]
	if subscribed.count(OK) != subscribed.size():
		push_error("EnemyField: could not subscribe to the bus")


func _physics_process(delta: float) -> void:
	advance(delta)


## Advance `delta` seconds if the Game State lets the field run (in play, not
## paused). Whoever drives the field instead of the engine calls this.
func advance(delta: float) -> void:
	if GameState.is_play(_phase):
		step(delta)


## Advance the field `delta` seconds.
func step(delta: float) -> void:
	if _target == null or _level == null or delta <= 0.0:
		return
	_sphere.follow(_target.position())
	_advance_flights(delta)
	var bullet_scale: float = _level.enemy_bullet_speed_scale
	for enemy: Enemy in active_enemies():
		enemy.step(delta, _target, _shots, bullet_scale)
		if _sphere.is_outside(enemy.position):
			enemy.park()
			_events.enemy.announce_enemy_left_play_sphere(enemy.enemy_id)
		# Checked per enemy: a crash earlier in this tick may have destroyed the player.
		elif _target.is_alive() and _touches(enemy.position, enemy.radius()):
			var into: Vector3 = FiringSolution.aimed(enemy.position, _target.position())
			var _landed: bool = _target.strike(enemy.profile.contact, 0, into)
			_destroy(enemy, DestroyCause.Cause.COLLISION)
		elif _target.is_alive():
			_watch_graze(enemy)
	_shots.step(delta, _target)
	_shots.cull_outside(_sphere.centre, _sphere.radius)
	show_telegraphs(delta)


## Draw the telegraph glow of every active enemy that is charging, and the
## ring of every squadron leader (one draw each); `delta` advances the rings' pulse.
func show_telegraphs(delta: float = 0.0) -> void:
	var looks: Array[EnemyLook] = []
	for enemy: Enemy in active_enemies():
		looks.append(enemy.look())
	_glows.show_glows(looks)
	_marks.show_marks(looks, delta)


func leader_marks() -> LeaderMarks:
	return _marks


## True while Squadron `squadron_id` still holds its formation.
func is_in_formation(squadron_id: int) -> bool:
	return _flights.has(squadron_id) and _flights[squadron_id].is_formed()


func telegraph_glows() -> TelegraphGlows:
	return _glows


## A player shot of contact `shot_radius` at `at`, travelling along
## `direction`: the first enemy it touches takes PLAYER_SHOT_HITS (reported as
## `enemy_hit`, then `enemy_destroyed` with cause SHOT if that was its last).
## Returns true when it hit, so the caller spends the shot.
func resolve_shot(at: Vector3, shot_radius: float, direction: Vector3) -> bool:
	for enemy: Enemy in _enemies:
		if not enemy.is_active():
			continue
		if _plane_distance(enemy.position, at) > enemy.radius() + shot_radius:
			continue
		_events.enemy.announce_enemy_hit(enemy.enemy_id, enemy.position)
		_break_flight(enemy.squadron_id)
		if enemy.take_hits(PLAYER_SHOT_HITS, direction):
			_destroy(enemy, DestroyCause.Cause.SHOT)
		return true
	return false


## Destroy every enemy in play whose contact circle touches `area` (in the
## play plane), with cause HAZARD: a mid-Level event's bolt or debris (#146).
## Returns how many.
func destroy_in(area: Rect2) -> int:
	var struck: int = 0
	for enemy: Enemy in active_enemies():
		if area.grow(enemy.radius()).has_point(Vector2(enemy.position.x, enemy.position.y)):
			_destroy(enemy, DestroyCause.Cause.HAZARD)
			struck += 1
	return struck


## Put an enemy of `kind` in play at `at`, heading along `heading`, and report
## it. Bosses launch drones through this; spawn orders arrive here too.
func launch(kind: EnemyKind.Kind, at: Vector3, heading: Vector3, aggression: float) -> Enemy:
	var speed_scale: float = _level.enemy_speed_scale if _level != null else 1.0
	var fire_scale: float = _level.enemy_fire_rate_scale if _level != null else 1.0
	return _place(kind, at, heading, aggression, speed_scale, fire_scale)


## Every enemy in play.
func active_enemies() -> Array[Enemy]:
	var out: Array[Enemy] = []
	for enemy: Enemy in _enemies:
		if enemy.is_active():
			out.append(enemy)
	return out


## The enemy in play with `enemy_id`, or null.
func find_enemy(enemy_id: int) -> Enemy:
	for enemy: Enemy in _enemies:
		if enemy.is_active() and enemy.enemy_id == enemy_id:
			return enemy
	return null


## Enemy nodes made so far, in play or parked.
func pooled_count() -> int:
	return _enemies.size()


func shots() -> EnemyShotPool:
	return _shots


func sphere() -> PlaySphere:
	return _sphere


## The player the field fights.
func player_target() -> CombatTarget:
	return _target


## Park every enemy and shot without reporting them (Level Clear, Run over).
func clear() -> void:
	for enemy: Enemy in _enemies:
		enemy.park()
	_flights.clear()
	_shots.clear()
	show_telegraphs()


func _place(
	kind: EnemyKind.Kind,
	at: Vector3,
	heading: Vector3,
	aggression: float,
	speed_scale: float,
	fire_scale: float
) -> Enemy:
	var enemy: Enemy = _parked_enemy()
	if enemy == null:
		enemy = Enemy.new()
		add_child(enemy)
		_enemies.append(enemy)
		var errs: Array[int] = [
			enemy.telegraphed.connect(_on_enemy_telegraphed),
		]
		if errs.count(OK) != errs.size():
			push_error("EnemyField: could not watch an enemy")
	var id: int = _next_id
	_next_id += 1
	enemy.activate(id, kind, at, heading, aggression, speed_scale, fire_scale, _rng)
	_events.enemy.announce_enemy_spawned(id, kind, enemy.position)
	return enemy


func _destroy(enemy: Enemy, cause: DestroyCause.Cause) -> void:
	var at: Vector3 = enemy.position
	_break_flight(enemy.squadron_id)
	enemy.park()
	if cause == DestroyCause.Cause.SHOT and _target != null:
		_events.enemy.announce_kill_range_reported(
			enemy.enemy_id, _plane_distance(at, _target.position())
		)
	_events.enemy.announce_enemy_destroyed(enemy.enemy_id, enemy.kind, at, cause)
	enemy_burst.emit(at, enemy.kind, cause)


func _watch_graze(enemy: Enemy) -> void:
	var before: GrazeWatch.State = enemy.graze
	enemy.graze = GrazeWatch.step(before, GrazeWatch.gap(enemy.position, enemy.radius(), _target))
	if GrazeWatch.grazed(before, enemy.graze):
		_events.player.announce_graze_reported(enemy.position)


func _on_shot_grazed(at: Vector3) -> void:
	if _events != null:
		_events.player.announce_graze_reported(at)


func _touches(at: Vector3, enemy_radius: float) -> bool:
	return _plane_distance(at, _target.position()) <= enemy_radius + _target.radius()


func _parked_enemy() -> Enemy:
	for enemy: Enemy in _enemies:
		if not enemy.is_active():
			return enemy
	return null


func _on_spawn_requested(order: SpawnOrder) -> void:
	var _enemy: Enemy = _place_order(order)


func _on_wing_member_ordered(order: SpawnOrder) -> void:
	if _level == null or _target == null:
		return
	var member: Enemy = _place_order(order)
	_events.mid_event.announce_wing_member_spawned(member.enemy_id)


## Place the enemy `order` describes, at its angle and distance from the player.
func _place_order(order: SpawnOrder) -> Enemy:
	var origin: Vector3 = _target.position() if _target != null else Vector3.ZERO
	var offset: Vector3 = Vector3(cos(order.angle), sin(order.angle), 0.0) * order.distance
	var at: Vector3 = origin + offset
	if order.is_squadron():
		# Every member shares the leader's spawn point and heading; its slot
		# sets it back from the leader in the formation's shape.
		var slot: Vector2 = SquadronFormation.world_offset(
			order.formation, order.squadron_slot, Vector2(-offset.x, -offset.y)
		)
		at += Vector3(slot.x, slot.y, 0.0)
	var enemy: Enemy = _place(
		order.kind, at, -offset, order.aggression, order.speed_scale, order.fire_rate_scale
	)
	enemy.escort = order.escort
	if order.is_squadron():
		_join(enemy, order, -offset)
	return enemy


## Puts `enemy` in its squadron's flight and reports it as a member.
func _join(enemy: Enemy, order: SpawnOrder, heading: Vector3) -> void:
	if not _flights.has(order.squadron_id):
		_flights[order.squadron_id] = SquadronFlight.new(order.squadron_id)
	var flight: SquadronFlight = _flights[order.squadron_id]
	enemy.join_squadron(order.squadron_id, order.leader)
	flight.add(enemy, heading, enemy.speed)
	_events.enemy.announce_squadron_member_spawned(
		enemy.enemy_id, order.squadron_id, order.squadron_size, order.leader
	)


## Advances every formation; breaks those whose moment has come and forgets
## those with no member left.
func _advance_flights(delta: float) -> void:
	var at: Vector3 = _target.position()
	for id: int in _flights.keys():
		var flight: SquadronFlight = _flights[id]
		if not flight.has_members():
			var _gone: bool = _flights.erase(id)
		elif flight.advance(delta, at):
			_break_flight(id)


## Breaks Squadron `squadron_id`'s formation, if it still holds one.
func _break_flight(squadron_id: int) -> void:
	if not is_in_formation(squadron_id):
		return
	var flight: SquadronFlight = _flights[squadron_id]
	var at: Vector3 = flight.centre()
	var flying: Array[Enemy] = flight.break_apart()
	squadron_broke.emit(at, flying.size())


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	_phase = to
	if not GameState.is_play(to) and to != GameState.Phase.PAUSED:
		clear()


func _on_level_intro_started(
	level_number: int, _level_name: String, _objective: String, _duration: float
) -> void:
	clear()
	if level_number < 1 or level_number > _levels.size():
		_level = null
		return
	_level = _levels[level_number - 1]
	_sphere.radius = _level.play_sphere_radius


func _on_enemies_purge_ordered() -> void:
	for enemy: Enemy in active_enemies():
		_destroy(enemy, DestroyCause.Cause.SHOT)


func _on_enemy_telegraphed(enemy: Enemy) -> void:
	enemy_telegraphed.emit(enemy.position, enemy.kind)


static func _plane_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.y - b.y).length()
