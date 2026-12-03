class_name TutorialPrompt
extends RefCounted
## The first-flight tutorial prompts of #73, each shown at most once.
## core/tutorial_progress.gd remembers which ones are done.
##
## Only the verbs a new pilot needs in their first minute get a prompt: Move,
## Aim and fire, Evade, plus the Boss Gauge, which the gauge explains itself
## (its label, not a text box). Everything else (shots drop, Repair Kits, the
## boss) is taught by play and stays in How to Play.

enum Id { MOVE, AIM_AND_FIRE, EVADE, BOSS_GAUGE }

const IDS: Array[StringName] = [&"move", &"aim_and_fire", &"evade", &"boss_gauge"]


## The persisted id of a prompt.
static func id_of(prompt: Id) -> StringName:
	return IDS[prompt]
