class_name TutorialCoach
extends RefCounted
## The first-flight tutorial rules (#73, #75). In Level 1 of the first Run, a
## few short prompts teach one verb each, only when the pilot needs it:
##
##   MOVE           MOVE_GRACE s into the Skirmish if the pilot has not steered,
##                  until they do
##   AIM_AND_FIRE   AIM_GRACE s into the Skirmish if the pilot has fired fewer
##                  than AIM_SHOTS shots, until they have
##   EVADE          on the first hit taken (#107), until the pilot evades (or a while)
##   BOSS_GAUGE     when the Boss Gauge first reaches GAUGE_SHARE, until the Boss
##                  Warning (or a while); the HUD shows it on the gauge itself
##
## Silence when the pilot already does it: a prompt whose condition is met
## before it shows is done and never shows. One prompt shows at a time; others
## wait in order. Done prompts persist in TutorialProgress and never show
## again; leaving Level 1 or ending the first Run ends the tutorial for good.
## Turning GameSettings.tutorial_hints off hides every prompt at once.
##
## Never while dead: from player_destroyed until the respawn's invulnerability
## ends, the shown prompt is put away (it is not done) and nothing shows or
## times out; then the first waiting prompt shows.
##
## The mech reports steering once per press, and it flies during the Level
## intro, before any prompt shows. A press during Level 1's intro of the first
## Run therefore completes MOVE when the Skirmish starts, so a pilot who holds
## the stick through the intro is never told to do what they are doing. Any
## other steering (the Title's attract mode, before a Run starts, Levels 2 to
## 6) is ignored by design: it is not the pilot learning to fly in Level 1.
##
## Listens: profile.settings_changed, flow.game_state_changed, run.run_started,
## run.level_intro_completed, run.level_cleared, run.run_ended,
## run.boss_gauge_changed, player.player_moved, player.player_fired,
## player.armor_changed, player.evade_started, player.player_destroyed,
## player.player_respawned, player.invulnerability_ended and
## boss.boss_warning_started.
## Announces: run.tutorial_prompt_shown and run.tutorial_prompt_dismissed.

## Prompts that leave by themselves after this many seconds of play.
const HOLD_TIME: float = 4.0
## Seconds of Skirmish before MOVE shows to a pilot who has not steered.
const MOVE_GRACE: float = 1.5
## Seconds of Skirmish before AIM_AND_FIRE shows to a pilot who has not fired.
const AIM_GRACE: float = 3.0
## Shots that complete "Aim & fire".
const AIM_SHOTS: int = 3
## The Boss Gauge share that shows the gauge's own prompt.
const GAUGE_SHARE: float = 0.25
## The only Level the tutorial runs in.
const TUTORIAL_LEVEL: int = 1
## Prompts that only need to be read: they time out.
const TIMED: Array[TutorialPrompt.Id] = [TutorialPrompt.Id.EVADE, TutorialPrompt.Id.BOSS_GAUGE]
const NONE: int = -1

var _events: EventBus
var _progress: TutorialProgress
var _hints: bool = true
var _first_run: bool = false
var _in_level: bool = false
var _phase: GameState.Phase = GameState.Phase.BOOT
var _current: int = NONE
var _shown_for: float = 0.0
var _queue: Array[TutorialPrompt.Id] = []
var _shots: int = 0
## Seconds of Skirmish play flown so far in Level 1 (for the graces).
var _flown: float = 0.0
## The pilot is down: destroyed, or respawned but still in its invulnerability.
var _down: bool = false
var _respawning: bool = false
## The pilot steered after this Run started, before Level 1's Skirmish.
var _moved_before_skirmish: bool = false


func _init(events: EventBus, progress: TutorialProgress) -> void:
	_events = events
	_progress = progress
	var subscribed: Array[int] = [
		_events.profile.settings_changed.connect(_on_settings_changed),
		_events.flow.game_state_changed.connect(_on_game_state_changed),
		_events.run.run_started.connect(_on_run_started),
		_events.run.level_intro_completed.connect(_on_level_intro_completed),
		_events.run.level_cleared.connect(_on_level_cleared),
		_events.run.run_ended.connect(_on_run_ended),
		_events.run.boss_gauge_changed.connect(_on_boss_gauge_changed),
		_events.player.player_moved.connect(_on_player_moved),
		_events.player.player_fired.connect(_on_player_fired),
		_events.player.armor_changed.connect(_on_armor_changed),
		_events.player.evade_started.connect(_on_evade_started),
		_events.player.player_destroyed.connect(_on_player_destroyed),
		_events.player.player_respawned.connect(_on_player_respawned),
		_events.player.invulnerability_ended.connect(_on_invulnerability_ended),
		_events.boss.boss_warning_started.connect(_on_boss_warning_started),
	]
	Subscriptions.require_ok("TutorialCoach", subscribed)


## Advances the tutorial by `delta` seconds of play (not while paused, between
## phases or while the pilot is down): the graces run out, and timed prompts
## leave after HOLD_TIME.
func tick(delta: float) -> void:
	if not is_running() or not GameState.is_play(_phase) or _down or delta <= 0.0:
		return
	var before: float = _flown
	_flown += delta
	if before < MOVE_GRACE and _flown >= MOVE_GRACE:
		_offer(TutorialPrompt.Id.MOVE)
	if before < AIM_GRACE and _flown >= AIM_GRACE and _shots < AIM_SHOTS:
		_offer(TutorialPrompt.Id.AIM_AND_FIRE)
	if _current == NONE:
		return
	_shown_for += delta
	if TIMED.has(_current as TutorialPrompt.Id) and _shown_for >= HOLD_TIME:
		_complete(_current as TutorialPrompt.Id)


## The prompt on screen, or NONE (-1).
func current() -> int:
	return _current


## True while prompts may show: hints on, Level 1 of the first Run.
func is_running() -> bool:
	return _hints and _first_run and _in_level


func _offer(prompt: TutorialPrompt.Id) -> void:
	if not is_running() or _progress.is_done(prompt):
		return
	if _current == prompt or _queue.has(prompt):
		return
	if _current == NONE and not _down:
		_show(prompt)
	else:
		_queue.append(prompt)


func _show(prompt: TutorialPrompt.Id) -> void:
	_current = prompt
	_shown_for = 0.0
	_events.run.announce_tutorial_prompt_shown(prompt)


## The condition of `prompt` is met: it is done, shown or not (a pilot who
## already does it is never told to).
func _complete(prompt: TutorialPrompt.Id) -> void:
	if not is_running():
		return
	var _new: bool = _progress.mark_done(prompt)
	_queue.erase(prompt)
	if _current != prompt:
		return
	_current = NONE
	_events.run.announce_tutorial_prompt_dismissed(prompt, true)
	_next()


func _next() -> void:
	if _down:
		return
	while not _queue.is_empty():
		var prompt: TutorialPrompt.Id = _queue.pop_front()
		if not _progress.is_done(prompt):
			_show(prompt)
			return


## Hides what is shown without completing it, and forgets the queue.
func _stop() -> void:
	_queue.clear()
	_put_away()


## Hides what is shown without completing it.
func _put_away() -> void:
	if _current != NONE:
		var prompt: TutorialPrompt.Id = _current as TutorialPrompt.Id
		_current = NONE
		_events.run.announce_tutorial_prompt_dismissed(prompt, false)


func _end_first_run() -> void:
	_stop()
	_in_level = false
	_down = false
	_respawning = false
	if _first_run:
		_first_run = false
		_progress.mark_first_run_done()


func _on_settings_changed(settings: GameSettings) -> void:
	_hints = settings.tutorial_hints
	if not _hints:
		_stop()


func _on_game_state_changed(from: GameState.Phase, to: GameState.Phase) -> void:
	_phase = to
	if from == GameState.Phase.PAUSED and to == GameState.Phase.TITLE:
		# The Run was abandoned: Level 1 may be flown again as the first Run.
		_stop()
		_in_level = false


func _on_run_started(_level_number: int) -> void:
	_stop()
	_first_run = not _progress.is_first_run_done() and not _progress.is_complete()
	_in_level = false
	_shots = 0
	_flown = 0.0
	_down = false
	_respawning = false
	_moved_before_skirmish = false


func _on_level_intro_completed(level_number: int) -> void:
	_in_level = level_number == TUTORIAL_LEVEL
	_flown = 0.0
	_down = false
	_respawning = false
	if _moved_before_skirmish and is_running():
		var _new: bool = _progress.mark_done(TutorialPrompt.Id.MOVE)
	_moved_before_skirmish = false


func _on_level_cleared(tally: LevelTally) -> void:
	if tally.level_number == TUTORIAL_LEVEL:
		_end_first_run()


func _on_run_ended(_summary: RunSummary) -> void:
	_end_first_run()


func _on_boss_gauge_changed(points: int, threshold: int) -> void:
	if threshold > 0 and points >= threshold * GAUGE_SHARE:
		_offer(TutorialPrompt.Id.BOSS_GAUGE)


func _on_player_moved() -> void:
	if _first_run and not _in_level and _phase == GameState.Phase.LEVEL_INTRO:
		_moved_before_skirmish = true
	_complete(TutorialPrompt.Id.MOVE)


func _on_player_fired(_origin: Vector3, _direction: Vector3) -> void:
	_shots += 1
	if _shots >= AIM_SHOTS:
		_complete(TutorialPrompt.Id.AIM_AND_FIRE)


## The first hit teaches the dodge: the pilot now knows what Evade is for.
func _on_armor_changed(_armor: int, _max_armor: int, delta: int) -> void:
	if delta < 0:
		_offer(TutorialPrompt.Id.EVADE)


## A pilot who evades before ever being hit already knows: never offer it.
func _on_evade_started(_position: Vector3, _direction: Vector3) -> void:
	_complete(TutorialPrompt.Id.EVADE)


## Down: the shown prompt goes back to the front of the queue, unfinished.
func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	if not is_running():
		return
	_down = true
	_respawning = false
	if _current != NONE:
		_queue.push_front(_current as TutorialPrompt.Id)
		_put_away()


func _on_player_respawned() -> void:
	_respawning = _down


## Back in control once the respawn's invulnerability ends.
func _on_invulnerability_ended() -> void:
	if not _respawning:
		return
	_respawning = false
	_down = false
	_next()


func _on_boss_warning_started(_boss_name: String, _duration: float) -> void:
	_complete(TutorialPrompt.Id.BOSS_GAUGE)
