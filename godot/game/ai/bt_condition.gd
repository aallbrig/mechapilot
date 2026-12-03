class_name BtCondition
extends BtNode
## A leaf that only looks: SUCCESS when _holds() is true, FAILURE otherwise.
## It never runs and never changes the blackboard's outputs. Subclasses
## override _holds().


func _tick(board: BtBlackboard) -> Status:
	return Status.SUCCESS if _holds(board) else Status.FAILURE


func _holds(_board: BtBlackboard) -> bool:
	return false
