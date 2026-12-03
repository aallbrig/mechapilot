class_name BtSelector
extends BtNode
## A priority choice: ticks its children in order and answers with the first
## one that does not fail (SUCCESS or RUNNING). It fails only when every child
## fails. Reactive: every tick starts again from the first child, and any
## lower-priority child left running from an earlier tick is halted.

var _children: Array[BtNode] = []


func _init(node_label: String, nodes: Array[BtNode]) -> void:
	super(node_label)
	_children = nodes.duplicate()


func children() -> Array[BtNode]:
	return _children.duplicate()


func _tick(board: BtBlackboard) -> Status:
	for i: int in _children.size():
		var status: Status = _children[i].tick(board)
		if status != Status.FAILURE:
			_halt_from(i + 1, board)
			return status
	return Status.FAILURE


func _halt(board: BtBlackboard) -> void:
	_halt_from(0, board)


func _halt_from(first: int, board: BtBlackboard) -> void:
	for i: int in range(first, _children.size()):
		_children[i].halt(board)
