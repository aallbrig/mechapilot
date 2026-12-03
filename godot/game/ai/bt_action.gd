class_name BtAction
extends BtNode
## A leaf that acts: it writes the pilot's outputs on the blackboard and
## answers SUCCESS, FAILURE or RUNNING. Each tick it answers anything but
## FAILURE it adds its label to the blackboard's trail, so a test (or the
## Developer console) can see which behaviour flew this frame. Subclasses
## override _act() and, if they keep state while running, _halt().


func _tick(board: BtBlackboard) -> Status:
	var status: Status = _act(board)
	if status != Status.FAILURE:
		board.note(label)
	return status


func _act(_board: BtBlackboard) -> Status:
	return Status.FAILURE
