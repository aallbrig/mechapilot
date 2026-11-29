class_name MidEventDefinition
extends RefCounted
## A Level's mid-Level event (#146), parsed from the Level data's `mid_event`
## object: what it is, what the banner says, how long it lasts, its bonus, and
## the block its kind needs (MidEvent):
##
##   wing     CONVOY, SEARCHLIGHTS, SQUADRON_RUSH: `waves` waves of `count`
##            enemies of one kind, `wave_gap` seconds apart, each member
##            `stagger` seconds behind the last, to shoot down
##   hazards  LIGHTNING, DEBRIS: `count` telegraphed strips, `interval` apart
##   ace      ACE: the named elite's name, health and attack rhythm
##
## The cross-field rules a Schema cannot express are checked here: the block
## matches the kind, every hazard telegraph is at least RunRules.MIN_TELEGRAPH,
## and every wave and strike fits inside the event's duration.


## The wing of enemies a CONVOY, SEARCHLIGHTS or SQUADRON_RUSH sends.
class Wing:
	extends RefCounted

	var kind: EnemyKind.Kind = EnemyKind.Kind.FIGHTER
	## Enemies per wave, and how many waves.
	var count: int = 0
	var waves: int = 0
	## Seconds between waves.
	var wave_gap: float = 0.0
	## Seconds between the members of a wave: they enter from one point, so
	## they fly in a line.
	var stagger: float = 0.0
	## Multiplier on the kind's speed (a slow convoy is below 1).
	var speed_scale: float = 1.0


## The telegraphed strips of a LIGHTNING or DEBRIS event (see HazardOrder).
class Hazards:
	extends RefCounted

	var count: int = 0
	## Seconds between one warning and the next.
	var interval: float = 0.0
	## Seconds from each warning to its strike.
	var telegraph: float = 0.0
	## Half the strip's width.
	var half_width: float = 0.0
	## Strips fall within this many units of the player.
	var reach: float = 0.0
	## Seconds each strike lasts (debris drifting along its lane; 0 for a bolt).
	var sweep_time: float = 0.0


## The Ace of an ACE event: a named elite fighter with a health bar.
class Ace:
	extends RefCounted

	var display_name: String = ""
	var health: int = 0
	## Seconds its wing glow shows before each burst, and from burst to burst.
	var telegraph: float = 0.0
	var interval: float = 0.0
	## Rounds per burst.
	var burst: int = 0


var kind: MidEvent.Kind = MidEvent.Kind.CONVOY
## The Intel id (the kind's id): one event of each kind per Run.
var id: StringName = &""
## The banner's title and objective, and the Intel description.
var display_name: String = ""
var objective: String = ""
var description: String = ""
## Seconds the event lasts at most (its objective may end it sooner).
var duration: float = 0.0
## Points for meeting the objective.
var bonus: int = 0
## True: the Skirmish spawner holds while the event runs (a duel, not a brawl).
var quiet: bool = false
## The kind's block; the others stay null.
var wing: Wing = null
var hazards: Hazards = null
var ace: Ace = null


## Parses `data` (the `mid_event` object). Failures are recorded in `reader`.
static func parse(data: Dictionary, reader: DataReader, path: String) -> MidEventDefinition:
	var event: MidEventDefinition = MidEventDefinition.new()
	var kind_id: StringName = StringName(reader.text(data, "kind", path))
	if not MidEvent.is_id(kind_id):
		reader.fail(path + ".kind", "unknown kind '%s'" % kind_id)
		return event
	event.kind = MidEvent.from_id(kind_id)
	event.id = kind_id
	event.display_name = reader.text(data, "name", path)
	event.objective = reader.text(data, "objective", path)
	event.description = reader.text(data, "description", path)
	event.duration = reader.number(data, "duration", path, 1.0, LevelDefinition.MAX_SECONDS)
	event.bonus = reader.integer(data, "bonus", path, 0, LevelDefinition.MAX_POINTS)
	event.quiet = reader.flag(data, "quiet", path, false)
	var blocks: Array[String] = ["wing", "hazards", "ace"]
	var wanted: String = (
		"wing"
		if MidEvent.has_wing(event.kind)
		else ("hazards" if MidEvent.has_hazards(event.kind) else "ace")
	)
	for block: String in blocks:
		if block != wanted and data.has(block):
			reader.fail("%s.%s" % [path, block], "a %s event has no %s" % [kind_id, block])
	var block_path: String = "%s.%s" % [path, wanted]
	var block_data: Dictionary = reader.object(data, wanted, path)
	match wanted:
		"wing":
			event.wing = _parse_wing(block_data, reader, block_path, event.duration)
		"hazards":
			event.hazards = _parse_hazards(block_data, reader, block_path, event.duration)
		_:
			event.ace = _parse_ace(block_data, reader, block_path)
	return event


static func _parse_wing(
	data: Dictionary, reader: DataReader, path: String, event_duration: float
) -> Wing:
	var made: Wing = Wing.new()
	var kind_id: StringName = StringName(reader.text(data, "kind", path))
	if EnemyKind.is_id(kind_id):
		made.kind = EnemyKind.from_id(kind_id)
	else:
		reader.fail(path + ".kind", "unknown enemy kind '%s'" % kind_id)
	made.count = reader.integer(data, "count", path, 1, LevelDefinition.MAX_LIVE)
	made.waves = reader.integer(data, "waves", path, 1, LevelDefinition.MAX_LIVE)
	made.wave_gap = reader.number(data, "wave_gap", path, 0.0, LevelDefinition.MAX_SECONDS)
	made.stagger = reader.number(data, "stagger", path, 0.0, LevelDefinition.MAX_SECONDS)
	made.speed_scale = reader.number(
		data, "speed_scale", path, LevelDefinition.MIN_SCALE, LevelDefinition.MAX_SCALE
	)
	var last_arrives: float = (
		RunRules.MID_EVENT_LEAD + (made.waves - 1) * made.wave_gap + (made.count - 1) * made.stagger
	)
	if last_arrives >= event_duration:
		reader.fail(path, "every wave must arrive before the event's duration ends")
	return made


static func _parse_hazards(
	data: Dictionary, reader: DataReader, path: String, event_duration: float
) -> Hazards:
	var made: Hazards = Hazards.new()
	made.count = reader.integer(data, "count", path, 1, LevelDefinition.MAX_LIVE)
	made.interval = reader.number(data, "interval", path, 0.0, LevelDefinition.MAX_SECONDS)
	made.telegraph = reader.number(
		data, "telegraph", path, RunRules.MIN_TELEGRAPH, LevelDefinition.MAX_SECONDS
	)
	made.half_width = reader.number(data, "half_width", path, 0.0, LevelDefinition.MAX_DISTANCE)
	made.reach = reader.number(data, "reach", path, 0.0, LevelDefinition.MAX_DISTANCE)
	made.sweep_time = reader.number(data, "sweep_time", path, 0.0, LevelDefinition.MAX_SECONDS)
	if made.half_width <= 0.0:
		reader.fail(path + ".half_width", "must be positive")
	var last_strike_ends: float = (
		RunRules.MID_EVENT_LEAD
		+ (made.count - 1) * made.interval
		+ made.telegraph
		+ made.sweep_time
	)
	if last_strike_ends > event_duration:
		reader.fail(path, "every strike must end before the event's duration ends")
	return made


static func _parse_ace(data: Dictionary, reader: DataReader, path: String) -> Ace:
	var made: Ace = Ace.new()
	made.display_name = reader.text(data, "name", path)
	made.health = reader.integer(data, "health", path, 1, LevelDefinition.MAX_POINTS)
	made.telegraph = reader.number(
		data, "telegraph", path, RunRules.MIN_TELEGRAPH, LevelDefinition.MAX_SECONDS
	)
	made.interval = reader.number(data, "interval", path, 0.0, LevelDefinition.MAX_SECONDS)
	made.burst = reader.integer(data, "burst", path, 1, LevelDefinition.MAX_LIVE)
	if made.interval < made.telegraph:
		reader.fail(path + ".interval", "must be at least the telegraph")
	return made
