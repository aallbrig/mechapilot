class_name DestroyCause
extends RefCounted
## Why something was destroyed. A SHOT kill scores with the combo and fills
## the Boss Gauge; a COLLISION (a crash into the player) never scores; a HAZARD
## (a mid-Level event's lightning bolt or debris, #146) pays base points only.

enum Cause { SHOT, COLLISION, HAZARD }
