class_name BtSequence
extends BtNode
## A chain of steps: ticks its children in order while they succeed and
## answers with the first one that does not (FAILURE or RUNNING). It succeeds
## only when every child succeeds. Reactive: every tick starts again from the
## first child, so its guarding conditions are checked every frame; a later
## child left running from an earlier tick is halted when an earlier one stops
## the chain.

var _children: Array[BtNode] = []


func _init(node_label: String, nodes: Array[BtNode]) -> void:
	super(node_label)
	_children = nodes.duplicate()


func children() -> Array[BtNode]:
	return _children.duplicate()


func _tick(board: BtBlackboard) -> Status:
	for i: int in _children.size():
		var status: Status = _children[i].tick(board)
		if status != Status.SUCCESS:
			_halt_from(i + 1, board)
			return status
	return Status.SUCCESS


func _halt(board: BtBlackboard) -> void:
	_halt_from(0, board)


func _halt_from(first: int, board: BtBlackboard) -> void:
	for i: int in range(first, _children.size()):
		_children[i].halt(board)
