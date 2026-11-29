class_name HitCauseText
extends RefCounted
## The words the HUD shows for what hit the player (#152): a short, punchy
## cause label per hit ("RAMMED BY FIGHTER", "BOMBER BOMB"), and the one-line
## hint the first death of a Run shows about how to avoid that cause.

const LABELS: Dictionary[DamageSource.Source, String] = {
	DamageSource.Source.ENEMY_COLLISION: "RAMMED BY %s",
	DamageSource.Source.ENEMY_BULLET: "SHOT BY %s",
	DamageSource.Source.BOMB: "%s BOMB",
	DamageSource.Source.MISSILE: "%s MISSILE",
	DamageSource.Source.BOSS_ATTACK: "BLASTED BY %s",
}

const HINTS: Dictionary[DamageSource.Source, String] = {
	DamageSource.Source.ENEMY_COLLISION: "They ram you: shoot them first, or dodge sideways",
	DamageSource.Source.ENEMY_BULLET: "Enemies glow before they fire: move when you see it",
	DamageSource.Source.BOMB: "Bombers drop bombs straight down: never fly under one",
	DamageSource.Source.MISSILE: "Drones home in on you: shoot them early, or turn hard",
	DamageSource.Source.BOSS_ATTACK: "Boss attacks glow first: dodge when the turrets light up",
}


## The cause label for a hit from `source` by `attacker`.
static func label(source: DamageSource.Source, attacker: Attacker) -> String:
	return LABELS[source] % attacker.shown_name()


## The first-death hint for a death by `source`.
static func hint(source: DamageSource.Source) -> String:
	return HINTS[source]
