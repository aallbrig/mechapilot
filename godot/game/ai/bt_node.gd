class_name BtNode
extends RefCounted
## One node of a behaviour tree: a small, deterministic decision layer for
## pilots (the Title's attract mode first, gameplay enemies later). A tree is
## ticked once per frame against a BtBlackboard and every node answers with a
## Status. Nodes keep no hidden clock or randomness: time and any random draw
## come from the blackboard, so a seeded run replays exactly.
##
## Composites (BtSelector, BtSequence) are reactive: each tick they re-check
## their children from the first, so a higher-priority branch (an incoming
## shot) pre-empts a running one at once. A node that was RUNNING and is not
## reached again is halted, so it can drop any state it kept.
##
## Subclasses override _tick() and, if they keep state while running, _halt().

enum Status { SUCCESS, FAILURE, RUNNING }

## Shown in traces (BtBlackboard.trail()); a leaf's label names what it does.
var label: String = ""

var _running: bool = false


func _init(node_label: String = "") -> void:
	label = node_label


## Tick this node once against `board`.
func tick(board: BtBlackboard) -> Status:
	var status: Status = _tick(board)
	_running = status == Status.RUNNING
	return status


## Stop this node if it is running (a higher-priority branch took over).
func halt(board: BtBlackboard) -> void:
	if _running:
		_running = false
		_halt(board)


## True when the last tick answered RUNNING and nothing halted it since.
func is_running() -> bool:
	return _running


func _tick(_board: BtBlackboard) -> Status:
	return Status.FAILURE


func _halt(_board: BtBlackboard) -> void:
	pass
