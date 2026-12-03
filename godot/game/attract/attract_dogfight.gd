class_name AttractDogfight
extends Node3D
## The Title's attract mode (#73): a dogfight behind the menu, under the
## Level 1 sky, flown by behaviour trees. The mech is the real PlayerMech (its
## flight model, Evade, recoil, gun and spring-limbed animation) flown by a
## MechPilot instead of the player's input; the enemies are AttractCrafts in
## the real enemy looks, each flown by an EnemyPilot. Shots are the game's own
## bolts and enemy rounds. Squadrons of 3 or 4 enter in formation from beyond
## the edge of every screen, break, pursue, flank, break off and flee when
## hurt; replacements come in from the edges the same way, so nothing ever
## appears or vanishes on screen except by being shot down.
##
## It announces no Game Events (it never scores, unlocks Intel or spawns
## through the rules): it decides its own hits and reports the show through
## its own signals. main.gd hangs the real juice on them: an ExplosionPool for
## `craft_destroyed`, and the mech's thruster flames, vapor and Evade
## afterimage (MechFeedback) on its mech's signals, adopted onto this scene's
## visual layer (adopt()).
##
## It is the one title view: its camera is current and it runs only while
## ACTIVE_PHASES holds the Game State, and it hands the view back otherwise. Its
## models sit on their own visual layer and its camera renders only that layer,
## so the flight stage resting behind the Title never shows through.
##
## Deterministic: every random choice comes from one generator seeded with
## `rng_seed`, and it runs on the fixed physics step, so a seed and a frame
## count replay the same fight.

## An enemy craft entered (beyond the edge of every screen).
signal craft_entered(craft: AttractCraft)
## A craft left for good (beyond the edge of every screen), not shot down.
signal craft_retired(craft: AttractCraft)
## A craft was shot down (or rammed) at `at`: the explosion hook.
signal craft_destroyed(at: Vector3, kind: EnemyKind.Kind)

const ACTIVE_PHASES: Array[GameState.Phase] = [GameState.Phase.BOOT, GameState.Phase.TITLE]
## The enemy kinds that fly in the attract mode.
const ROSTER: Array[EnemyKind.Kind] = [
	EnemyKind.Kind.FIGHTER,
	EnemyKind.Kind.INTERCEPTOR,
	EnemyKind.Kind.DRONE,
	EnemyKind.Kind.HEAVY,
]
## The sky the Title shows: Level 1's.
const SKY_ID: StringName = &"dawn"
## The visual layer (1-based) the attract scene draws on, alone.
const VISUAL_LAYER: int = 20
## The default seed: the Title flies the same fight every time.
const DEFAULT_SEED: int = 73

## The camera: vertical FOV (degrees), distance from the play plane, the
## least half-width portrait screens keep (units), and the aspect range the
## off-screen rule must hold for (width / height).
const FOV: float = 60.0
const CAMERA_DISTANCE: float = 17.0
const MIN_HALF_WIDTH: float = 8.0
const MAX_ASPECT: float = 2.4
const MIN_ASPECT: float = 0.4
## On wide screens the mech is framed right of centre, clear of the menu, by
## FRAME_SHIFT of the visible half-width; on tall screens (below TALL_ASPECT)
## below it, by TALL_SHIFT of the visible half-height.
const FRAME_SHIFT: float = 0.3
const WIDE_ASPECT: float = 1.2
const TALL_SHIFT: float = 0.35
const TALL_ASPECT: float = 0.8
## The dead zone and safe frame of the follow, as shares of the visible half
## extents (the safe frame is the mech's hard limit).
const DEAD_ZONE_SHARE: float = 0.15
const SAFE_FRAME_SHARE: float = 0.55
## Crafts enter and leave this far (units) beyond the edge of the widest and
## tallest screen, plus the Squadron's own reach.
const OFF_SCREEN_MARGIN: float = 3.0

## The mech fights within an ellipse of these half extents (units) round the
## origin (wide, like the screen), so nothing drifts.
const LEASH: Vector2 = Vector2(16.0, 8.0)
## Nothing is ever farther than this from the origin (units).
const WORLD_BOUND: float = 80.0
## Never run a frame longer than this (s), e.g. after a stall.
const MAX_STEP: float = 0.1

## Squadrons: keep at least MIN_LIVE crafts fighting; a new Squadron of
## SQUADRON_SIZE crafts comes SQUADRON_GAP seconds (min, max) after the last one
## once fewer are left. Their cruise is this share of the kind's top speed.
const MIN_LIVE: int = 4
const SQUADRON_SIZE: Vector2i = Vector2i(3, 4)
const SQUADRON_GAP: Vector2 = Vector2(0.5, 1.5)
const CRUISE_SHARE: float = 0.85
## A formation breaks when its leader comes within BREAK_RANGE of the mech
## (units), when one of it is hit, or after FORMATION_TIME seconds.
const BREAK_RANGE: float = 11.0
## A Squadron's leader aims to pass this far (units) beside the mech.
const PASS_WIDE: float = 4.0
const FORMATION_TIME: float = 6.0
## Enemy fire: one telegraph at a time, at least FIRE_GAP seconds apart.
const FIRE_GAP: float = 0.8
## Incoming rounds closer than THREAT_RADIUS (units, edge to edge) at their
## closest pass count as threats for the mech's pilot.
const THREAT_RADIUS: float = 2.5
## A dodged attack overdrives the mech's guns, as a Perfect Evade does.
const DODGE_OVERDRIVE: float = RunRules.PERFECT_EVADE_OVERDRIVE
## How long the mech keeps a target before it may switch (s).
const TARGET_HOLD: float = 1.5

## The seed for every random choice; set it before the node enters the tree.
var rng_seed: int = DEFAULT_SEED

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _sky: SkyEnvironment
var _camera: Camera3D
var _follow: LazyFollow = LazyFollow.new()
var _aspect: float = 16.0 / 9.0
var _mech: PlayerMech
var _pilot: MechPilot = MechPilot.new()
var _mech_board: PilotBoard = PilotBoard.new()
var _shots: ShotPool = ShotPool.new()
var _enemy_shots: EnemyShotPool = EnemyShotPool.new()
var _glows: TelegraphGlows = TelegraphGlows.new()
var _marks: LeaderMarks = LeaderMarks.new()
var _crafts: Array[AttractCraft] = []
var _squadrons: Dictionary[int, AttractCraft] = {}
var _squadron_age: Dictionary[int, float] = {}
var _squadron_shape: Dictionary[int, SquadronFormation.Shape] = {}
var _next_squadron_id: int = 1
var _next_squadron_in: float = 0.0
var _fire_gap_left: float = 0.0
var _target: AttractCraft
var _target_held: float = 0.0
var _layered_shots: int = -1
var _time: float = 0.0
var _kills: int = 0
var _hits_landed: int = 0
var _collisions: int = 0
var _dodges: int = 0
var _rounds_fired: int = 0


func _ready() -> void:
	_rng.seed = rng_seed
	_build_world()
	_mech = PlayerMech.new()
	_mech.rng.seed = _rng.randi()
	add_child(_mech)
	# The dogfight flies the mech and its shots on its own step.
	_mech.set_physics_process(false)
	_mech.respawn(Vector3(-LEASH.x * 0.5, 0.0, 0.0))
	_mech.velocity = _mech.tuning.spawn_velocity
	# No respawn blink: the Title's mech is never hurt.
	_mech.end_guard()
	_watch(_mech.dodged.connect(_on_dodged))
	_watch(_mech.hit_taken.connect(_on_hit_taken))
	add_child(_shots)
	_shots.set_physics_process(false)
	_mech.shots = _shots
	add_child(_enemy_shots)
	add_child(_glows)
	add_child(_marks)
	_mech_board.rng = _rng
	_mech_board.home = Vector3.ZERO
	_mech_board.leash = LEASH
	_mech_board.top_speed = _mech.tuning.speed
	_mech_board.shot_speed = _mech.tuning.shot_speed
	_mech_board.shot_gravity = _mech.tuning.shot_gravity
	_mech_board.shot_inherit = _mech.tuning.shot_inherit
	_mech_board.target_radius = 1.0
	_mech_board.radius = _mech.contact_radius()
	_follow.snap(_mech.position)
	# Frame the mech first: the first Squadron enters off the screen it frames.
	_frame(0.0)
	_put_on_layer(self)
	_watch(Events.flow.game_state_changed.connect(_on_game_state_changed))
	_launch_squadron()
	step(0.0)
	_activate(true)


func _physics_process(delta: float) -> void:
	step(delta)


func _process(_delta: float) -> void:
	var size: Vector2i = DisplayServer.window_get_size()
	if size.y > 0:
		set_view_aspect(float(size.x) / float(size.y))


## True while the dogfight runs.
func is_active() -> bool:
	return visible


## Whether its camera is the view (it is, exactly while active).
func has_view() -> bool:
	return _camera.current


## The Environment its camera looks through (the sky's own).
func view_environment() -> Environment:
	return _camera.environment


## The visual layers its camera renders (the attract scene's own, alone).
func view_layers() -> int:
	return _camera.cull_mask


## Enemies shot down so far (the dogfight is alive).
func kills() -> int:
	return _kills


## Enemy hits that got through the mech's Evade, and crafts that rammed it.
func hits_landed() -> int:
	return _hits_landed


func collisions() -> int:
	return _collisions


## Rounds the enemy crafts fired.
func rounds_fired() -> int:
	return _rounds_fired


## Enemy rounds the mech's Evade refused.
func dodges() -> int:
	return _dodges


## The sky behind the dogfight.
func sky() -> SkyEnvironment:
	return _sky


## The real player mech the pilot flies.
func mech() -> PlayerMech:
	return _mech


## The mech's pilot and its blackboard (what it saw and did this frame).
func mech_board() -> PilotBoard:
	return _mech_board


## The enemy crafts in the fight now.
func crafts() -> Array[AttractCraft]:
	return _crafts.duplicate()


## The camera the Title looks through.
func camera() -> Camera3D:
	return _camera


## The point on the play plane at the centre of the screen.
func screen_centre() -> Vector3:
	return Vector3(_camera.position.x, _camera.position.y, 0.0)


## The view's aspect (width / height), which sets the distance and framing.
func set_view_aspect(aspect: float) -> void:
	_aspect = clampf(aspect, MIN_ASPECT, MAX_ASPECT)


func view_aspect() -> float:
	return _aspect


## Half the visible width and height (units) on the play plane at `aspect`.
static func visible_half_extents(aspect: float) -> Vector2:
	var distance: float = distance_for(aspect)
	var half_h: float = tan(deg_to_rad(FOV * 0.5)) * distance
	return Vector2(half_h * aspect, half_h)


## The camera distance at `aspect`: portrait screens pull back to keep at
## least MIN_HALF_WIDTH units either side.
static func distance_for(aspect: float) -> float:
	var tan_half: float = tan(deg_to_rad(FOV * 0.5))
	return maxf(CAMERA_DISTANCE, MIN_HALF_WIDTH / (tan_half * maxf(aspect, 0.01)))


## Half extents (units) around the screen's centre that are off every
## screen this dogfight supports, from the widest to the tallest.
static func off_screen_extents() -> Vector2:
	var wide: Vector2 = visible_half_extents(MAX_ASPECT)
	var tall: Vector2 = visible_half_extents(MIN_ASPECT)
	return Vector2(maxf(wide.x, tall.x), maxf(wide.y, tall.y))


## True when a body of `radius` at `at` shows on no screen at all.
func is_off_screen(at: Vector3, radius: float) -> bool:
	var gap: Vector3 = at - screen_centre()
	var edge: Vector2 = off_screen_extents()
	return absf(gap.x) - radius > edge.x or absf(gap.y) - radius > edge.y


## Hang `node` (unparented feedback built by the composition root) on this
## scene and put everything below it on the attract layer, the mech's
## thruster flames included (mount them first).
func adopt(node: Node3D) -> void:
	add_child(node)
	_put_on_layer(self)


## Advances the dogfight by `delta` seconds (the engine calls it every
## physics frame).
func step(delta: float) -> void:
	delta = minf(delta, MAX_STEP)
	_time += delta
	_fire_gap_left = maxf(_fire_gap_left - delta, 0.0)
	_schedule_squadrons(delta)
	_fly_mech(delta)
	_fly_crafts(delta)
	_shots.step(delta)
	_resolve_player_shots()
	_enemy_shots.step(delta, null)
	_resolve_enemy_shots()
	_frame(delta)
	_retire_strays()
	if _shots.pooled_count() != _layered_shots:
		_layered_shots = _shots.pooled_count()
		_put_on_layer(_shots)
	var looks: Array[EnemyLook] = []
	for craft: AttractCraft in _crafts:
		looks.append(craft.look())
	_glows.show_glows(looks)
	_marks.show_marks(looks, delta)
	_sky.follow(_camera.position)


func _fly_mech(delta: float) -> void:
	var board: PilotBoard = _mech_board
	board.position = _mech.position
	board.velocity = _mech.velocity
	board.facing = _mech.facing
	board.can_evade = _mech.evade_cooldown_ratio() <= 0.0 and not _mech.is_evading()
	board.since_kill += delta
	_aim_mech(delta)
	_sense_threats()
	_mech.tick(delta, _pilot.decide(board, delta))


## Pick the mech's target: hold one for TARGET_HOLD, then the nearest craft
## (weighing in how far it is from home) that is on screen, or the nearest at all.
func _aim_mech(delta: float) -> void:
	_target_held += delta
	if _target != null and not _crafts.has(_target):
		_target = null
	if _target == null or _target_held >= TARGET_HOLD:
		var best: AttractCraft = null
		var best_score: float = INF
		for craft: AttractCraft in _crafts:
			# Near the mech, and near home, so the chase stays on its leash.
			var score: float = (
				craft.position.distance_to(_mech.position) + craft.position.length() * 0.5
			)
			if is_off_screen(craft.position, 0.0):
				score += WORLD_BOUND
			if craft == _target:
				score *= 0.8
			if score < best_score:
				best_score = score
				best = craft
		if best != _target:
			_target_held = 0.0
		_target = best
	var board: PilotBoard = _mech_board
	board.has_target = _target != null
	if _target != null:
		board.target_position = _target.position
		board.target_velocity = _target.velocity
		board.target_radius = _target.radius()


## The incoming round whose closest pass comes soonest, within THREAT_RADIUS.
## Craft bodies on a collision course count too.
func _sense_threats() -> void:
	var board: PilotBoard = _mech_board
	board.threat_eta = INF
	board.threat_miss = INF
	for shot: EnemyShot in _enemy_shots.live_shots():
		_weigh_threat(shot.position, shot.velocity, shot.spec.radius)
	for craft: AttractCraft in _crafts:
		_weigh_threat(craft.position, craft.velocity, craft.radius())


func _weigh_threat(at: Vector3, velocity: Vector3, radius: float) -> void:
	var board: PilotBoard = _mech_board
	var rel: Vector3 = at - _mech.position
	var rel_v: Vector3 = velocity - _mech.velocity
	var closing: float = rel_v.length_squared()
	if closing < 1e-4:
		return
	var eta: float = -rel.dot(rel_v) / closing
	if eta < 0.0:
		return
	var miss: float = (rel + rel_v * eta).length() - radius - _mech.contact_radius()
	if miss <= THREAT_RADIUS and eta < board.threat_eta:
		board.threat_eta = eta
		board.threat_miss = maxf(miss, 0.0)
		board.threat_velocity = rel_v
		board.threat_offset = rel + rel_v * eta


func _fly_crafts(delta: float) -> void:
	var telegraphing: bool = false
	for craft: AttractCraft in _crafts:
		telegraphing = telegraphing or craft.is_telegraphing()
	for craft: AttractCraft in _crafts:
		_brief(craft)
		# One telegraph at a time, FIRE_GAP apart: the mech can always answer it.
		var may_fire: bool = craft.is_telegraphing() or (not telegraphing and _fire_gap_left <= 0.0)
		if craft.fly(delta, may_fire) == AttackCycle.Step.FIRE:
			_enemy_fire(craft)
			_fire_gap_left = FIRE_GAP
		telegraphing = telegraphing or craft.is_telegraphing()
	for squadron_id: int in _squadrons.keys():
		_squadron_age[squadron_id] += delta
		var leader: AttractCraft = _squadrons[squadron_id]
		var near: bool = leader.position.distance_to(_mech.position) < BREAK_RANGE
		if near or _squadron_age[squadron_id] > FORMATION_TIME:
			_break_squadron(squadron_id)


## Fill `craft`'s blackboard with what it sees this frame.
func _brief(craft: AttractCraft) -> void:
	var board: CraftBoard = craft.board
	board.has_target = true
	board.target_position = _mech.position
	board.target_velocity = _mech.velocity
	board.target_radius = _mech.contact_radius()
	board.screen_centre = screen_centre()
	board.off_screen = off_screen_extents()
	board.in_formation = _squadrons.has(craft.squadron_id)
	if board.in_formation:
		var leader: AttractCraft = _squadrons[craft.squadron_id]
		if craft == leader:
			# Lead the Squadron past the mech, not into it.
			var line: Vector3 = FiringSolution.aimed(craft.position, _mech.position)
			board.slot_point = _mech.position + line.rotated(Vector3.BACK, PI * 0.5) * PASS_WIDE
		else:
			var heading: Vector2 = Vector2(leader.velocity.x, leader.velocity.y)
			var offset: Vector2 = SquadronFormation.world_offset(
				_squadron_shape[craft.squadron_id], craft.slot, heading
			)
			board.slot_point = leader.position + Vector3(offset.x, offset.y, 0.0)


func _enemy_fire(craft: AttractCraft) -> void:
	var spec: ShotSpec = craft.shot_spec()
	var flight: float = craft.position.distance_to(_mech.position) / maxf(spec.speed, 0.01)
	var lead: Vector3 = _mech.position + _mech.velocity * flight
	var aim: Vector3 = FiringSolution.arc(craft.position, lead, spec.speed, spec.gravity)
	var from: Vector3 = craft.position + aim * craft.radius() * Enemy.MUZZLE_REACH
	var inherit: Vector3 = craft.velocity * Enemy.SHOT_INHERIT
	var _shot: EnemyShot = _enemy_shots.fire(spec, from, aim, 1.0, inherit)
	_rounds_fired += 1


func _resolve_player_shots() -> void:
	for shot: PlayerShot in _shots.live_shots():
		for craft: AttractCraft in _crafts:
			if shot.position.distance_to(craft.position) > craft.radius() + PlayerShot.RADIUS:
				continue
			shot.spend()
			if craft.squadron_id != 0:
				_break_squadron(craft.squadron_id)
			if craft.take_hit(shot.velocity):
				_kills += 1
				_mech_board.since_kill = 0.0
				_destroy(craft)
			break


func _resolve_enemy_shots() -> void:
	var reach: float = _mech.contact_radius()
	for shot: EnemyShot in _enemy_shots.live_shots():
		var gap: Vector3 = shot.position - _mech.position
		gap.z = 0.0
		if gap.length() <= shot.spec.radius + reach:
			var _landed: bool = _mech.take_hit(shot.spec.source, shot.velocity.normalized())
			shot.park()
	for craft: AttractCraft in _crafts.duplicate():
		var gap: float = craft.position.distance_to(_mech.position)
		if gap <= craft.radius() + reach:
			_collisions += 1
			var _rammed: bool = _mech.take_hit(
				craft.profile.contact, (_mech.position - craft.position).normalized()
			)
			_destroy(craft)
	_enemy_shots.cull_outside(screen_centre(), off_screen_extents().length() * 1.5)


func _destroy(craft: AttractCraft) -> void:
	_drop(craft)
	craft_destroyed.emit(craft.position, craft.kind)
	craft.queue_free()


## Retire crafts that are leaving (fled) or strayed too far, once they are
## beyond the edge of every screen. A free craft that strays off-screen
## otherwise turns back to the fight by itself.
func _retire_strays() -> void:
	for craft: AttractCraft in _crafts.duplicate():
		var far: bool = craft.position.length() > WORLD_BOUND * 0.9
		if is_off_screen(craft.position, craft.radius()) and (craft.board.leaving or far):
			_drop(craft)
			craft_retired.emit(craft)
			craft.queue_free()


func _drop(craft: AttractCraft) -> void:
	_crafts.erase(craft)
	if craft == _target:
		_target = null
	if _squadrons.has(craft.squadron_id) and _squadrons[craft.squadron_id] == craft:
		_break_squadron(craft.squadron_id)


func _live_count() -> int:
	var live: int = 0
	for craft: AttractCraft in _crafts:
		if not craft.board.leaving:
			live += 1
	return live


func _schedule_squadrons(delta: float) -> void:
	if _live_count() >= MIN_LIVE:
		return
	_next_squadron_in -= delta
	if _next_squadron_in <= 0.0:
		_launch_squadron()


## Send a Squadron in, in formation, from beyond the edge of every screen,
## heading for the mech.
func _launch_squadron() -> void:
	_next_squadron_in = _rng.randf_range(SQUADRON_GAP.x, SQUADRON_GAP.y)
	var size: int = _rng.randi_range(SQUADRON_SIZE.x, SQUADRON_SIZE.y)
	var shape: SquadronFormation.Shape = _rng.randi_range(0, 2) as SquadronFormation.Shape
	var kind: EnemyKind.Kind = ROSTER[_rng.randi_range(0, ROSTER.size() - 1)]
	var leader_kind: EnemyKind.Kind = ROSTER[_rng.randi_range(0, ROSTER.size() - 1)]
	# From a side, most often left or right (the long edges of a wide screen).
	var angle: float = _rng.randf_range(-0.6, 0.6) + (PI if _rng.randf() < 0.5 else 0.0)
	var from: Vector3 = Vector3(cos(angle), sin(angle), 0.0)
	var edge: Vector2 = off_screen_extents()
	var to_edge: float = minf(edge.x / maxf(absf(from.x), 1e-3), edge.y / maxf(absf(from.y), 1e-3))
	var lead_at: Vector3 = (
		screen_centre() + from * (to_edge + OFF_SCREEN_MARGIN + EnemyProfile.of(kind).radius)
	)
	var heading: Vector3 = FiringSolution.aimed(lead_at, _mech.position)
	var squadron_id: int = _next_squadron_id
	_next_squadron_id += 1
	_squadron_age[squadron_id] = 0.0
	_squadron_shape[squadron_id] = shape
	for slot: int in size:
		var offset: Vector2 = SquadronFormation.world_offset(
			shape, slot, Vector2(heading.x, heading.y)
		)
		var member_kind: EnemyKind.Kind = leader_kind if slot == 0 else kind
		var profile: EnemyProfile = EnemyProfile.of(member_kind)
		var cruise: float = profile.speed_max * CRUISE_SHARE
		var craft: AttractCraft = AttractCraft.new(
			member_kind,
			lead_at + Vector3(offset.x, offset.y, 0.0),
			heading,
			cruise,
			_rng.randf_range(0.5, 2.5)
		)
		craft.squadron_id = squadron_id
		craft.slot = slot
		craft.board.rng = _rng
		craft.board.side = 1.0 if slot % 2 == 0 else -1.0
		craft.board.role = CraftBoard.Role.FLANK if slot % 2 == 1 else CraftBoard.Role.CHASE
		craft.look().set_leader(slot == 0)
		add_child(craft)
		_put_on_layer(craft)
		_crafts.append(craft)
		if slot == 0:
			_squadrons[squadron_id] = craft
		craft_entered.emit(craft)


## The Squadron breaks up: every member flies free from now.
func _break_squadron(squadron_id: int) -> void:
	if not _squadrons.has(squadron_id):
		return
	var _gone: bool = _squadrons.erase(squadron_id)
	_gone = _squadron_age.erase(squadron_id)
	_gone = _squadron_shape.erase(squadron_id)


## Follow the mech lazily, framed clear of the menu (right of it on wide
## screens, below it on tall ones).
func _frame(delta: float) -> void:
	var half: Vector2 = visible_half_extents(_aspect)
	var focus: Vector3 = _follow.step(
		_mech.position, _mech.velocity, half * DEAD_ZONE_SHARE, delta, half * SAFE_FRAME_SHARE
	)
	var shift: float = half.x * FRAME_SHIFT if _aspect >= WIDE_ASPECT else 0.0
	var lift: float = half.y * TALL_SHIFT if _aspect < TALL_ASPECT else 0.0
	_camera.position = Vector3(focus.x - shift, focus.y + lift, distance_for(_aspect))


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	_activate(ACTIVE_PHASES.has(to))


func _on_dodged(_source: DamageSource.Source, _at: Vector3) -> void:
	_dodges += 1
	_mech.overdrive_for(DODGE_OVERDRIVE)


func _on_hit_taken(_source: DamageSource.Source, _at: Vector3, _damage: int) -> void:
	_hits_landed += 1


func _activate(on: bool) -> void:
	visible = on
	set_physics_process(on)
	set_process(on)
	# Hand the view back to the game's camera outside the Title.
	_camera.current = on
	if not on:
		_shots.clear()
		_enemy_shots.clear()


func _build_world() -> void:
	_camera = Camera3D.new()
	_camera.fov = FOV
	_camera.position = Vector3(0.0, 0.0, CAMERA_DISTANCE)
	_camera.cull_mask = layer_mask()
	add_child(_camera)
	_sky = SkyLibrary.instantiate(SKY_ID)
	add_child(_sky)
	# The camera looks through the sky's own Environment, so the Title shows the
	# dawn sky whichever WorldEnvironment the world uses, and the sky's sun
	# lights only the attract scene.
	# Its WorldEnvironment node is released: the world's one is the stage's sky.
	_camera.environment = _sky.release_world_environment()
	_sky.sun().light_cull_mask = layer_mask()


## Move every visual node below `node` onto the attract scene's own layer.
static func _put_on_layer(node: Node) -> void:
	var visual: VisualInstance3D = node as VisualInstance3D
	if visual != null:
		visual.layers = layer_mask()
	for child: Node in node.get_children():
		_put_on_layer(child)


## The visual-layer bit of the attract scene (other lights leave it alone).
static func layer_mask() -> int:
	return 1 << (VISUAL_LAYER - 1)


func _watch(err: int) -> void:
	if err != OK:
		push_error("AttractDogfight: could not wire a signal: %s" % error_string(err))
