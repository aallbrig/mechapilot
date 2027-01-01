extends GdUnitTestSuite
## Console markers (PlayMarkers) that the browser tests watch for (#141): a
## Developer command the rules applied and a boss summoned each print one
## line, so the playtest can prove a Developer console click landed.

var _bus: EventBus
var _markers: PlayMarkers
var _printed: Array[String] = []


func before_test() -> void:
	_bus = EventBus.new()
	_markers = PlayMarkers.new()
	_printed.clear()
	var _heard: GdUnitAssert = assert_int(_markers.marker_printed.connect(_on_printed)).is_equal(OK)
	_markers.setup(_bus, null)


func after_test() -> void:
	_markers.free()
	_bus.free()


func _on_printed(line: String) -> void:
	_printed.append(line)


func test_play_markers_name_each_applied_dev_command() -> void:
	_bus.dev.announce_dev_command_applied(DevCommand.Command.FILL_BOSS_GAUGE)
	_bus.dev.announce_dev_command_applied(DevCommand.Command.TOGGLE_INVULNERABILITY)
	# Only what the rules applied prints; a request alone never does.
	_bus.dev.announce_dev_command_requested(DevCommand.Command.SKIP_LEVEL)
	var _lines: GdUnitAssert = (
		assert_array(_printed)
		. is_equal(
			[
				"mechapilot: dev command FILL_BOSS_GAUGE applied",
				"mechapilot: dev command TOGGLE_INVULNERABILITY applied",
			]
		)
	)


func test_play_markers_name_the_summoned_boss() -> void:
	_bus.boss.announce_boss_summoned(&"albatross", "Albatross", 100, 2)
	_bus.boss.announce_boss_warning_started("Albatross", RunRules.BOSS_WARNING_DURATION)
	var _lines: GdUnitAssert = assert_array(_printed).is_equal(
		["mechapilot: boss albatross summoned"]
	)


func test_play_markers_print_the_level_in_play_once_per_level() -> void:
	_bus.run.announce_level_intro_completed(2)
	var _lines: GdUnitAssert = assert_array(_printed).is_equal(["mechapilot: level 2 in play"])
