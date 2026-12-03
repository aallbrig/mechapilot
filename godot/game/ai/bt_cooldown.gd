class_name BtCooldown
extends BtNode
## A decorator that rations its child: once the child succeeds, or stops
## running, the cooldown fails without ticking it for `seconds` of blackboard
## time. Used for the "now and then" moves (a near-miss pass, a break-off), so
## they read as choices rather than a loop.

var seconds: float = 0.0

var _child: BtNode
var _ready_at: float = -INF


func _init(node_label: String, child: BtNode, cooldown_seconds: float) -> void:
	super(node_label)
	_child = child
	seconds = cooldown_seconds


## True when the child may be ticked at blackboard time `clock`.
func is_ready(clock: float) -> bool:
	return clock >= _ready_at


func _tick(board: BtBlackboard) -> Status:
	if not is_ready(board.clock):
		return Status.FAILURE
	var status: Status = _child.tick(board)
	if status == Status.SUCCESS:
		_ready_at = board.clock + seconds
	return status


func _halt(board: BtBlackboard) -> void:
	_child.halt(board)
	_ready_at = board.clock + seconds
