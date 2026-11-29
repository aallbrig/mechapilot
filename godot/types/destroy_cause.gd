class_name DestroyCause
extends RefCounted
## Why something was destroyed. A SHOT kill scores; a COLLISION (a crash into
## the player) never does, nor does a HAZARD (a mid-Level event's lightning
## bolt or debris, #146).

enum Cause { SHOT, COLLISION, HAZARD }
