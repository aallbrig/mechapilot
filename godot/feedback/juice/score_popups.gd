class_name ScorePopups
extends Node3D
## Score pop-ups in the sky (#26): every scored kill floats its points up from
## where the enemy died, with the Combo multiplier when there is one, bigger and
## hotter as the Combo grows. Repair Kits pop "+ARMOR"; a graze pops "GRAZE"
## and a point-blank kill "POINT BLANK" (#144). A Squadron clear (#143) slams a
## big "SQUADRON +N" in at the last kill, then lets it drift up. A Perfect
## Evade (#107) pops "PERFECT EVADE!". Labels are
## pooled; the oldest is reused when all are showing.

const POOL_SIZE: int = 12
## Pop-ups start a little above and in front of the kill, then rise.
const OFFSET: Vector3 = Vector3(0.0, 1.0, 2.0)
const RISE: float = 2.5
const SECONDS: float = 0.8
const FONT_SIZE: int = 64
const FONT_SIZE_PER_COMBO: int = 8
const OUTLINE_SIZE: int = 16
const PIXEL_SIZE: float = 0.012
## Colour by Combo multiplier (index = multiplier - 1, 1 to 8).
const COMBO_COLORS: Array[Color] = [
	Color(1.0, 1.0, 1.0),
	Color(1.0, 0.95, 0.6),
	Color(1.0, 0.88, 0.35),
	Color(1.0, 0.75, 0.25),
	Color(1.0, 0.6, 0.2),
	Color(1.0, 0.45, 0.2),
	Color(1.0, 0.32, 0.25),
	Color(1.0, 0.2, 0.35),
]
const REPAIR_COLOR: Color = Color(0.45, 1.0, 0.55)
const REPAIR_TEXT: String = "+ARMOR"
## The Squadron clear: its colour (the leader ring's), size, slam and hold.
const SQUADRON_COLOR: Color = Color(0.3, 1.0, 0.95)
const SQUADRON_FONT_SIZE: int = 112
const SQUADRON_PUNCH: float = 2.2
const SQUADRON_RISE: float = 3.5
const SQUADRON_SECONDS: float = 1.6
const GRAZE_COLOR: Color = Color(0.7, 0.95, 1.0)
const GRAZE_TEXT: String = "GRAZE +%d"
const GRAZE_FONT_SIZE: int = 44
const POINT_BLANK_COLOR: Color = Color(1.0, 0.4, 0.9)
const POINT_BLANK_TEXT: String = "POINT BLANK!"
## The point-blank tag sits above the kill's own pop-up, so both read.
const POINT_BLANK_LIFT: Vector3 = Vector3(0.0, 1.2, 0.0)
## A Perfect Evade (#107): its pop-up, bigger than a kill's.
const PERFECT_EVADE_COLOR: Color = Color(0.35, 0.9, 1.0)
const PERFECT_EVADE_TEXT: String = "PERFECT EVADE!"
const PERFECT_EVADE_FONT_SIZE: int = 80

var _labels: Array[Label3D] = []
var _tweens: Array[Tween] = []
var _next: int = 0


func _init() -> void:
	for _i: int in POOL_SIZE:
		var label: Label3D = Label3D.new()
		label.pixel_size = PIXEL_SIZE
		label.outline_size = OUTLINE_SIZE
		label.no_depth_test = true
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.visible = false
		add_child(label)
		_labels.append(label)
		_tweens.append(null)


## Subscribe to `bus` (the Events autoload, or a test bus).
func bind(bus: EventBus) -> void:
	(
		BusLinks
		. require_ok(
			"ScorePopups",
			[
				bus.run.kill_scored.connect(_on_kill_scored),
				bus.player.repair_collected.connect(_on_repair_collected),
				bus.run.squadron_cleared.connect(_on_squadron_cleared),
				bus.run.graze_scored.connect(_on_graze_scored),
				bus.run.point_blank_scored.connect(_on_point_blank_scored),
				bus.player.perfect_evade.connect(_on_perfect_evade),
			]
		)
	)


## The text of every pop-up on show, oldest first.
func showing() -> Array[String]:
	var texts: Array[String] = []
	for i: int in POOL_SIZE:
		var label: Label3D = _labels[(_next + i) % POOL_SIZE]
		if label.visible:
			texts.append(label.text)
	return texts


## The text of a kill pop-up: the points, then the multiplier when above 1.
static func kill_text(points: int, multiplier: int) -> String:
	if multiplier > 1:
		return "+%d\nx%d" % [points, multiplier]
	return "+%d" % points


## The text of a Squadron clear pop-up.
static func squadron_text(bonus: int) -> String:
	return "SQUADRON\n+%d" % bonus


func _show(text: String, at: Vector3, color: Color, font_size: int) -> int:
	var index: int = _next
	_next = (_next + 1) % POOL_SIZE
	var label: Label3D = _labels[index]
	label.text = text
	label.font_size = font_size
	label.modulate = color
	label.position = at + OFFSET
	label.scale = Vector3.ONE
	label.render_priority = 0
	label.visible = true
	_tweens[index] = JuiceTween.rise_and_fade(label, _tweens[index], RISE, SECONDS)
	return index


func _on_kill_scored(points: int, multiplier: int, at: Vector3) -> void:
	var step: int = clampi(multiplier, 1, COMBO_COLORS.size()) - 1
	var _index: int = _show(
		kill_text(points, multiplier),
		at,
		COMBO_COLORS[step],
		FONT_SIZE + FONT_SIZE_PER_COMBO * step
	)


func _on_repair_collected(at: Vector3) -> void:
	var _index: int = _show(REPAIR_TEXT, at, REPAIR_COLOR, FONT_SIZE)


func _on_squadron_cleared(_squadron_id: int, bonus: int, at: Vector3) -> void:
	var index: int = _show(squadron_text(bonus), at, SQUADRON_COLOR, SQUADRON_FONT_SIZE)
	# Drawn over the kill pop-ups it lands among.
	_labels[index].render_priority = 1
	_tweens[index] = JuiceTween.slam_and_rise(
		_labels[index], _tweens[index], SQUADRON_PUNCH, SQUADRON_RISE, SQUADRON_SECONDS
	)


func _on_graze_scored(points: int, at: Vector3) -> void:
	var _index: int = _show(GRAZE_TEXT % points, at, GRAZE_COLOR, GRAZE_FONT_SIZE)


func _on_point_blank_scored(_bonus: int, at: Vector3) -> void:
	var _index: int = _show(POINT_BLANK_TEXT, at + POINT_BLANK_LIFT, POINT_BLANK_COLOR, FONT_SIZE)


func _on_perfect_evade(at: Vector3, _overdrive: float) -> void:
	var _index: int = _show(PERFECT_EVADE_TEXT, at, PERFECT_EVADE_COLOR, PERFECT_EVADE_FONT_SIZE)
