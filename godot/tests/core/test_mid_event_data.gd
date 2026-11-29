extends GdUnitTestSuite
## The Level data's `mid_event` block (#146): every Level has its event, its
## bonus is about half that Level's boss points, and the parser rejects a block
## that does not fit its kind, a telegraph below RunRules.MIN_TELEGRAPH, or
## waves and strikes that overrun the duration.


func test_every_level_has_its_mid_level_event() -> void:
	var levels: Array[LevelDefinition] = LevelLibrary.all_levels()
	var kinds: Array[MidEvent.Kind] = []
	var problems: Array[String] = []
	for level: LevelDefinition in levels:
		var event: MidEventDefinition = level.mid_event
		kinds.append(event.kind)
		if event.bonus <= 0 or event.display_name.is_empty() or event.objective.is_empty():
			problems.append("L%d: no bonus or banner" % level.number)
		# The bonus keeps pace with the Level: about half that Level's boss.
		var boss: int = RunRules.boss_points(level.number)
		if event.bonus * 10 < boss * 4 or event.bonus * 10 > boss * 7:
			problems.append(
				"L%d: bonus %d is not about half of %d" % [level.number, event.bonus, boss]
			)
		var blocks: int = (
			int(event.wing != null) + int(event.hazards != null) + int(event.ace != null)
		)
		if blocks != 1:
			problems.append("L%d: %d blocks" % [level.number, blocks])
	var _all: GdUnitAssert = (
		assert_array(kinds)
		. is_equal(
			[
				MidEvent.Kind.CONVOY,
				MidEvent.Kind.LIGHTNING,
				MidEvent.Kind.ACE,
				MidEvent.Kind.SEARCHLIGHTS,
				MidEvent.Kind.SQUADRON_RUSH,
				MidEvent.Kind.DEBRIS,
			]
		)
	)
	var _sound: GdUnitAssert = assert_array(problems).is_empty()
	var _duel_is_quiet: GdUnitAssert = assert_bool(levels[2].mid_event.quiet).is_true()


func test_mid_event_parser_rejects_invalid_blocks() -> void:
	var cases: Dictionary[String, Dictionary] = {
		"missing block": _lightning({}, "hazards"),
		"wrong block": _with(_lightning({}), "ace", _ace_block()),
		"short telegraph": _lightning({"telegraph": 0.2}),
		"strikes overrun": _lightning({"count": 30, "interval": 2.0}),
		"waves overrun":
		{
			"kind": "squadron_rush",
			"name": "Rush",
			"objective": "Down them.",
			"description": "A rush.",
			"duration": 10,
			"bonus": 1000,
			"quiet": false,
			"wing":
			{
				"kind": "fighter",
				"count": 5,
				"waves": 3,
				"wave_gap": 6,
				"stagger": 0.3,
				"speed_scale": 1.0
			},
		},
		"unknown kind": _with(_lightning({}), "kind", "tornado"),
	}
	var accepted: Array[String] = []
	for label: String in cases:
		var reader: DataReader = DataReader.new()
		var _event: MidEventDefinition = MidEventDefinition.parse(cases[label], reader, "mid_event")
		if reader.is_ok():
			accepted.append(label)
	var good: DataReader = DataReader.new()
	var _parsed: MidEventDefinition = MidEventDefinition.parse(_lightning({}), good, "mid_event")
	var _good_is_ok: GdUnitAssert = assert_array(good.errors()).is_empty()
	var _all_rejected: GdUnitAssert = assert_array(accepted).is_empty()


## A valid lightning block, with `hazards` fields overridden and `drop` removed.
static func _lightning(overrides: Dictionary, drop: String = "") -> Dictionary:
	var hazards: Dictionary = {
		"count": 4,
		"interval": 1.5,
		"telegraph": 0.8,
		"half_width": 1.5,
		"reach": 6,
		"sweep_time": 0,
	}
	hazards.merge(overrides, true)
	var data: Dictionary = {
		"kind": "lightning",
		"name": "Storm",
		"objective": "Dodge.",
		"description": "Bolts.",
		"duration": 20,
		"bonus": 1000,
		"quiet": false,
		"hazards": hazards,
	}
	var _dropped: bool = data.erase(drop)
	return data


static func _ace_block() -> Dictionary:
	return {"name": "Vesper", "health": 40, "telegraph": 0.6, "interval": 2.0, "burst": 3}


static func _with(data: Dictionary, key: String, value: Variant) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out[key] = value
	return out
