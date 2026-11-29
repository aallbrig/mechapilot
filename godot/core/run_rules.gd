class_name RunRules
extends RefCounted
## The fixed tuning constants of a Run (#73, "Run structure", "Health and lives"
## and "Scoring"). Per-Level tuning lives in levels/level_N.json instead.

## Armor the mech starts with, respawns with and can be repaired up to.
const MAX_ARMOR: int = 100
## Armor damage per hit by source (BOSS_ATTACK takes the attack's own damage).
const COLLISION_DAMAGE: int = 25
const BULLET_DAMAGE: int = 10
const BOMB_DAMAGE: int = 20
const MISSILE_DAMAGE: int = 20
## A mid-Level event's lightning bolt or debris (#146).
const HAZARD_DAMAGE: int = 15
## The legal range of a boss attack's damage (the Level Schema enforces it too).
const BOSS_ATTACK_DAMAGE_MIN: int = 15
const BOSS_ATTACK_DAMAGE_MAX: int = 35
## Every enemy and boss attack glows or charges at least this many seconds first.
const MIN_TELEGRAPH: float = 0.4
## Seconds of invulnerability after a hit, and after a respawn.
const HIT_INVULNERABILITY: float = 0.6
const RESPAWN_INVULNERABILITY: float = 2.0
## Seconds between losing a life and respawning (the death ragdoll and slow-mo).
const RESPAWN_DELAY: float = 1.6

## Evade (#107): seconds of the dodge's invulnerable window, and seconds from
## one Evade to the next (the window included).
const EVADE_WINDOW: float = 0.35
const EVADE_COOLDOWN: float = 1.0
## A Perfect Evade (an Evade that refused an attack which would have landed,
## see is_attack) speeds the mech's fire rate by OVERDRIVE_FIRE_RATE for
## PERFECT_EVADE_OVERDRIVE seconds, and adds PERFECT_EVADE_COMBO_STEPS to a
## Combo that is still running. The overdrive is no longer than the cooldown,
## so one Perfect Evade can never chain off its own overdrive.
const PERFECT_EVADE_OVERDRIVE: float = 1.0
const OVERDRIVE_FIRE_RATE: float = 2.0
const PERFECT_EVADE_COMBO_STEPS: int = 1

## Lives at the start of a Run, and the one-time bonus life.
const START_LIVES: int = 3
const BONUS_LIFE_SCORE: int = 100000

## Kills within this many seconds of each other raise the combo multiplier
## (#144 raised it from 1.2 s, so a combo survives the current enemy density;
## a graze refills it too).
const COMBO_WINDOW: float = 2.5
const COMBO_MAX_MULTIPLIER: int = 8

## Grazes (#144): an enemy projectile or body whose edge passes within this many
## units of the mech's contact edge without touching it scores GRAZE_POINTS
## (flat, not multiplied) and refills the combo timer. No graze scores while
## the mech is invulnerable or down: there was no risk.
const GRAZE_RADIUS: float = 1.5
const GRAZE_POINTS: int = 50

## Point-blank kills (#144): a shot kill with the enemy's centre within this many
## units of the mech's scores its base points times POINT_BLANK_FACTOR (rounded),
## before the combo multiplier.
const POINT_BLANK_RANGE: float = 6.0
const POINT_BLANK_FACTOR: float = 1.5

## Base points per shot kill (#73's scoring table), before the combo multiplier.
const KILL_POINTS: Dictionary[EnemyKind.Kind, int] = {
	EnemyKind.Kind.FIGHTER: 100,
	EnemyKind.Kind.HEAVY: 300,
	EnemyKind.Kind.INTERCEPTOR: 200,
	EnemyKind.Kind.DRONE: 150,
	EnemyKind.Kind.BOMBER: 400,
	EnemyKind.Kind.ENEMY_MECH: 500,
}
## Squadron-clear bonus (#143): wiping out every member of a Squadron with
## shots pays this many times the members' base points again (no combo).
const SQUADRON_BONUS_SHARE: int = 1
## The boss scores this times the Level number.
const BOSS_POINTS_PER_LEVEL: int = 5000
## Level Clear bonus: points per remaining Armor point, plus a no-death bonus.
const ARMOR_BONUS_PER_POINT: int = 50
const NO_DEATH_BONUS: int = 10000

## Repair Kits: Armor restored, drop chance per shot kill (a boss always drops one).
const REPAIR_ARMOR: int = 30
const REPAIR_DROP_CHANCE: float = 0.06

## The mid-Level event (#146) is staged once per Level, when the Boss Gauge
## first reaches this share of the threshold in the Skirmish.
const MID_EVENT_GAUGE_SHARE: float = 0.5
## Seconds between the event's banner and its first wave or hazard warning, so
## the banner is read before anything arrives.
const MID_EVENT_LEAD: float = 1.5
## Seconds a waiting Boss Warning holds after a mid-Level event ends, so its
## result banner is read before the warning takes the screen.
const MID_EVENT_RESULT_BEAT: float = 1.5

## Seconds the Boss Warning lasts before the boss enters.
const BOSS_WARNING_DURATION: float = 3.0
## The number of Levels in a Run; defeating the last Level's boss is Victory.
const LEVEL_COUNT: int = 6


## Base points for a shot kill of `kind`, before the combo multiplier.
static func kill_points(kind: EnemyKind.Kind) -> int:
	return KILL_POINTS[kind]


## Base points for a shot kill of `kind` from `distance` units away (the
## point-blank bonus included), before the combo multiplier. A negative
## `distance` means the range is unknown: no bonus.
static func ranged_kill_points(kind: EnemyKind.Kind, distance: float) -> int:
	if is_point_blank(distance):
		return roundi(kill_points(kind) * POINT_BLANK_FACTOR)
	return kill_points(kind)


## True when a kill from `distance` units is point-blank (unknown, < 0, is not).
static func is_point_blank(distance: float) -> bool:
	return distance >= 0.0 and distance <= POINT_BLANK_RANGE


## Armor damage of a hit. `attack_damage` is used only for BOSS_ATTACK and is
## clamped to the legal boss attack range.
static func damage_for(source: DamageSource.Source, attack_damage: int) -> int:
	match source:
		DamageSource.Source.ENEMY_COLLISION:
			return COLLISION_DAMAGE
		DamageSource.Source.ENEMY_BULLET:
			return BULLET_DAMAGE
		DamageSource.Source.BOMB:
			return BOMB_DAMAGE
		DamageSource.Source.MISSILE:
			return MISSILE_DAMAGE
		DamageSource.Source.HAZARD:
			return HAZARD_DAMAGE
		DamageSource.Source.BOSS_ATTACK:
			return clampi(attack_damage, BOSS_ATTACK_DAMAGE_MIN, BOSS_ATTACK_DAMAGE_MAX)
	return 0


## The squadron-clear bonus for a squadron whose members' base points sum to
## `member_points`.
static func squadron_bonus(member_points: int) -> int:
	return maxi(member_points, 0) * SQUADRON_BONUS_SHARE


## True for the attacks a Perfect Evade can dodge: bullets, bombs, missiles and
## boss attacks. Body contact (an enemy or a boss hull) is refused during an
## Evade but earns nothing, or ramming would pay more than fighting (#107).
static func is_attack(source: DamageSource.Source) -> bool:
	return source != DamageSource.Source.ENEMY_COLLISION


## Points for defeating the boss of `level_number`.
static func boss_points(level_number: int) -> int:
	return BOSS_POINTS_PER_LEVEL * level_number
