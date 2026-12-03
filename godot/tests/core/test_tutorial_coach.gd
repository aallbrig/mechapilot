extends GdUnitTestSuite
## The first-flight tutorial rules (#75): prompts show once each in Level 1 of
## the first Run, dismiss themselves when their condition is met, persist, and
## can be turned off.

var _bus: EventBus
var _store: MemoryDocumentStore
var _progress: TutorialProgress
var _coach: TutorialCoach
var _shown: Array[TutorialPrompt.Id] = []
var _dismissed: Array[Array] = []


func before_test() -> void:
	_bus = EventBus.new()
	_store = MemoryDocumentStore.new()
	var subscribed: Array[int] = [
		_bus.run.tutorial_prompt_shown.connect(_on_shown),
		_bus.run.tutorial_prompt_dismissed.connect(_on_dismissed),
	]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	_new_coach()


func after_test() -> void:
	_bus.free()


func _new_coach() -> void:
	_shown.clear()
	_dismissed.clear()
	_progress = TutorialProgress.new(_store)
	_progress.restore()
	_coach = TutorialCoach.new(_bus, _progress)


func _on_shown(prompt: TutorialPrompt.Id) -> void:
	_shown.append(prompt)


func _on_dismissed(prompt: TutorialPrompt.Id, completed: bool) -> void:
	_dismissed.append([prompt, completed])


## Starts a Run and reaches Level `level`'s Skirmish.
func _fly(level: int = 1) -> void:
	_bus.run.announce_run_started(1)
	_bus.flow.announce_game_state_changed(GameState.Phase.TITLE, GameState.Phase.LEVEL_INTRO)
	_bus.flow.announce_game_state_changed(GameState.Phase.LEVEL_INTRO, GameState.Phase.SKIRMISH)
	_bus.run.announce_level_intro_completed(level)


func _fire(times: int) -> void:
	for i: int in times:
		_bus.player.announce_player_fired(Vector3.ZERO, Vector3.RIGHT)


## Plays `seconds` of Skirmish in small steps.
func _play(seconds: float) -> void:
	var steps: int = ceili(seconds / 0.1)
	for i: int in steps:
		_coach.tick(0.1)


func test_tutorial_prompt_dismisses_on_condition() -> void:
	_fly()
	var at_start: int = _coach.current()
	_play(TutorialCoach.MOVE_GRACE)
	var first: int = _coach.current()
	_bus.player.announce_player_moved()
	var after_move: int = _coach.current()
	_play(TutorialCoach.AIM_GRACE - TutorialCoach.MOVE_GRACE)
	var aim: int = _coach.current()
	_fire(2)
	var after_two: int = _coach.current()
	_fire(1)
	_bus.run.announce_boss_gauge_changed(1000, 4000)
	var at_quarter: int = _coach.current()
	# The first hit taken teaches Evade (#107); it waits behind the gauge.
	_bus.player.announce_armor_changed(90, 100, -10)
	var queued: int = _coach.current()
	_bus.boss.announce_boss_warning_started("Albatross", 3.0)
	var evade: int = _coach.current()
	_bus.player.announce_evade_started(Vector3.ZERO, Vector3.RIGHT)
	var _quiet_start: GdUnitAssert = assert_int(at_start).is_equal(TutorialCoach.NONE)
	var _move: GdUnitAssert = assert_int(first).is_equal(TutorialPrompt.Id.MOVE)
	var _moved: GdUnitAssert = assert_int(after_move).is_equal(TutorialCoach.NONE)
	var _aim: GdUnitAssert = assert_int(aim).is_equal(TutorialPrompt.Id.AIM_AND_FIRE)
	var _three: GdUnitAssert = assert_int(after_two).is_equal(TutorialPrompt.Id.AIM_AND_FIRE)
	var _gauge: GdUnitAssert = assert_int(at_quarter).is_equal(TutorialPrompt.Id.BOSS_GAUGE)
	var _waits: GdUnitAssert = assert_int(queued).is_equal(TutorialPrompt.Id.BOSS_GAUGE)
	var _evade: GdUnitAssert = assert_int(evade).is_equal(TutorialPrompt.Id.EVADE)
	var _cleared: GdUnitAssert = assert_int(_coach.current()).is_equal(TutorialCoach.NONE)
	var _all_once: GdUnitAssert = (
		assert_array(_shown)
		. is_equal(
			[
				TutorialPrompt.Id.MOVE,
				TutorialPrompt.Id.AIM_AND_FIRE,
				TutorialPrompt.Id.BOSS_GAUGE,
				TutorialPrompt.Id.EVADE,
			]
		)
	)
	var _complete: GdUnitAssert = assert_bool(_progress.is_complete()).is_true()


func test_tutorial_timed_prompt_leaves_after_hold_but_not_while_paused() -> void:
	_fly()
	_bus.player.announce_player_moved()
	_fire(3)
	_bus.player.announce_armor_changed(90, 100, -10)
	_bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.PAUSED)
	_coach.tick(TutorialCoach.HOLD_TIME * 2.0)
	var while_paused: int = _coach.current()
	_bus.flow.announce_game_state_changed(GameState.Phase.PAUSED, GameState.Phase.SKIRMISH)
	_play(TutorialCoach.HOLD_TIME + 0.1)
	var _held: GdUnitAssert = assert_int(while_paused).is_equal(TutorialPrompt.Id.EVADE)
	var _gone: GdUnitAssert = assert_int(_coach.current()).is_equal(TutorialCoach.NONE)
	var _done: GdUnitAssert = assert_bool(_progress.is_done(TutorialPrompt.Id.EVADE)).is_true()


func test_tutorial_progress_persists_and_can_be_disabled() -> void:
	_fly()
	_bus.player.announce_player_moved()
	_play(TutorialCoach.AIM_GRACE)
	var hints_off: GameSettings = GameSettings.new()
	hints_off.tutorial_hints = false
	_bus.profile.announce_settings_changed(hints_off)
	var hidden: Array = _dismissed.back()
	_bus.player.announce_armor_changed(90, 100, -10)
	_play(TutorialCoach.AIM_GRACE)
	var while_off: int = _coach.current()
	# A new session from the same store: MOVE stays done.
	_new_coach()
	_fly()
	_play(TutorialCoach.AIM_GRACE)
	var resumed: Array[TutorialPrompt.Id] = _shown.duplicate()
	# Leaving Level 1 ends the first Run's tutorial for good.
	_bus.run.announce_level_cleared(LevelTally.new(1, 0, 0, 0, 0, 0))
	_new_coach()
	_fly()
	_play(TutorialCoach.AIM_GRACE)
	var after_first_run: int = _coach.current()
	var _hidden: GdUnitAssert = assert_array(hidden).is_equal(
		[TutorialPrompt.Id.AIM_AND_FIRE, false]
	)
	var _silent: GdUnitAssert = assert_int(while_off).is_equal(TutorialCoach.NONE)
	var _not_again: GdUnitAssert = assert_array(resumed).is_equal([TutorialPrompt.Id.AIM_AND_FIRE])
	var _never: GdUnitAssert = assert_int(after_first_run).is_equal(TutorialCoach.NONE)
	var _kept: GdUnitAssert = assert_bool(_progress.is_first_run_done()).is_true()


## A pilot who already moves and fires is never told to: no prompt shows, and
## both are done.
func test_tutorial_stays_silent_when_the_pilot_already_does_it() -> void:
	_fly()
	_play(TutorialCoach.MOVE_GRACE * 0.5)
	_bus.player.announce_player_moved()
	_fire(TutorialCoach.AIM_SHOTS)
	_play(TutorialCoach.AIM_GRACE * 2.0)
	var _quiet: GdUnitAssert = assert_array(_shown).is_empty()
	var _move: GdUnitAssert = assert_bool(_progress.is_done(TutorialPrompt.Id.MOVE)).is_true()
	var _aim: GdUnitAssert = (
		assert_bool(_progress.is_done(TutorialPrompt.Id.AIM_AND_FIRE)).is_true()
	)


## However the triggers pile up, at most one prompt is up at any moment, and
## none shows twice.
func test_tutorial_never_shows_two_prompts_at_once() -> void:
	var up: Array[int] = [0, 0]
	var count_up: Callable = func(_prompt: TutorialPrompt.Id) -> void:
		up[0] += 1
		up[1] = maxi(up[1], up[0])
	var count_down: Callable = func(_prompt: TutorialPrompt.Id, _completed: bool) -> void:
		up[0] -= 1
	var subscribed: Array[int] = [
		_bus.run.tutorial_prompt_shown.connect(count_up),
		_bus.run.tutorial_prompt_dismissed.connect(count_down),
	]
	_fly()
	_play(TutorialCoach.AIM_GRACE)
	_bus.run.announce_boss_gauge_changed(4000, 4000)
	_bus.player.announce_armor_changed(90, 100, -10)
	_bus.player.announce_player_moved()
	_fire(TutorialCoach.AIM_SHOTS)
	_play(TutorialCoach.HOLD_TIME * 3.0)
	var once: Dictionary[int, int] = {}
	for prompt: TutorialPrompt.Id in _shown:
		once[prompt] = (once[prompt] if once.has(prompt) else 0) + 1
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	var _one_at_a_time: GdUnitAssert = assert_int(up[1]).is_equal(1)
	var _all_down: GdUnitAssert = assert_int(up[0]).is_equal(0)
	var _all_four: GdUnitAssert = assert_int(once.size()).is_equal(TutorialPrompt.IDS.size())
	var _never_twice: GdUnitAssert = assert_int(_shown.size()).is_equal(once.size())


## Not while dead: a death puts the prompt away (not done), and nothing shows
## or times out until the respawn's invulnerability ends.
func test_tutorial_prompt_waits_out_death_and_respawn() -> void:
	_fly()
	_bus.player.announce_player_moved()
	_fire(TutorialCoach.AIM_SHOTS)
	# A fatal first hit: Armor drops, then the mech is destroyed.
	_bus.player.announce_armor_changed(0, 100, -100)
	var on_hit: int = _coach.current()
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	var put_away: Array = _dismissed.back()
	_play(TutorialCoach.HOLD_TIME * 2.0)
	_bus.run.announce_boss_gauge_changed(4000, 4000)
	var while_down: int = _coach.current()
	_bus.player.announce_player_respawned()
	_play(TutorialCoach.HOLD_TIME * 2.0)
	var respawning: int = _coach.current()
	_bus.player.announce_invulnerability_ended()
	var back: int = _coach.current()
	var _offered: GdUnitAssert = assert_int(on_hit).is_equal(TutorialPrompt.Id.EVADE)
	var _away: GdUnitAssert = assert_array(put_away).is_equal([TutorialPrompt.Id.EVADE, false])
	var _not_done: GdUnitAssert = assert_bool(_progress.is_done(TutorialPrompt.Id.EVADE)).is_false()
	var _dead: GdUnitAssert = assert_int(while_down).is_equal(TutorialCoach.NONE)
	var _invulnerable: GdUnitAssert = assert_int(respawning).is_equal(TutorialCoach.NONE)
	var _resumed: GdUnitAssert = assert_int(back).is_equal(TutorialPrompt.Id.EVADE)


func test_tutorial_runs_only_in_level_one() -> void:
	_fly(2)
	var _none: GdUnitAssert = assert_int(_coach.current()).is_equal(TutorialCoach.NONE)
	var _quiet: GdUnitAssert = assert_array(_shown).is_empty()


func test_tutorial_evade_prompt_skipped_when_pilot_already_evades() -> void:
	_fly()
	_bus.player.announce_player_moved()
	_fire(TutorialCoach.AIM_SHOTS)
	_bus.player.announce_evade_started(Vector3.ZERO, Vector3.RIGHT)
	_bus.player.announce_armor_changed(90, 100, -10)
	var _never_shown: GdUnitAssert = assert_array(_shown).not_contains([TutorialPrompt.Id.EVADE])
	var _done: GdUnitAssert = assert_bool(_progress.is_done(TutorialPrompt.Id.EVADE)).is_true()
