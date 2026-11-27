extends Node
## Run after importing: godot --headless --path . res://tests/gameplay_options_test.tscn

const RACE := preload("res://scenes/race.tscn")
const SETUP := preload("res://scenes/race_setup.tscn")
const STEP := 1.0 / 60.0
var failures := 0
var checks := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _race(mode: String, players: int, bots: int, shared := false) -> RaceManager:
	Game.mode = mode
	Game.players = players
	Game.bots = bots
	Game.view_mode = "shared" if shared else "split"
	var race := RACE.instantiate() as RaceManager
	race.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(race)
	race._start_race()
	return race


func _run() -> void:
	_test_soccer()
	_test_party()
	await _test_options()
	_test_setup()
	_test_pads()
	# Let the audio server release completed effects before exiting.
	await get_tree().create_timer(1.0).timeout
	print("GAMEPLAY OPTIONS: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _test_soccer() -> void:
	Game.soccer_time = 60
	Game.soccer_goal_limit = 5
	var race := _race("soccer", 2, 1)
	var soccer := race.game as CarSoccer
	var blue: Car = race.humans[0]
	var red: Car = race.humans[1]
	var teammate: Car = soccer.teams[0][1]
	var opposing_bot: Car = soccer.teams[1][1]
	var rect := race.track_data.arena_rect
	var cy := rect.get_center().y
	_check(soccer.teams[0].size() == 2 and soccer.teams[1].size() == 2, "Odd bot requests create equal teams")
	_check(teammate.stats.id == opposing_bot.stats.id, "Opposing bots have matching car specs")
	_check(not blue.scoring.enabled, "Football disables drift scoring")
	_check(blue.position.x < rect.get_center().x and red.position.x > rect.get_center().x, "Teams start on opposite sides")
	_check(blue.position.distance_to(soccer.ball) < red.position.distance_to(soccer.ball), "Blue has the opening kickoff")
	var speeds: Array = []
	for level in 3:
		Game.bot_skill = level
		soccer._steer_bots()
		speeds.append(minf(teammate.stats.max_speed * teammate.controller.skill, teammate.controller.want_speed))
	_check(speeds[0] < speeds[1] and speeds[1] < speeds[2], "Football difficulty increases effective bot speed")

	soccer.ball = Vector2(rect.end.x + 10, cy)
	soccer.last_touch = blue
	soccer.previous_touch = teammate
	soccer.tick(STEP)
	_check(soccer.score == [1, 0] and soccer.goals[blue] == 1 and blue.scoring.total == 3, "First-half goal awards three points")
	_check(soccer.assists[teammate] == 1 and teammate.scoring.total == 2, "An assist awards two points")
	soccer.tick(2.3)
	_check(soccer.ball == rect.get_center() and soccer.last_touch == null and soccer.previous_touch == null, "Kickoff clears touch history")
	_check(red.position.distance_to(soccer.ball) < blue.position.distance_to(soccer.ball), "The conceding team receives the next kickoff")
	soccer.ball = Vector2(rect.end.x + 10, cy)
	soccer.last_touch = red
	soccer.tick(STEP)
	_check(soccer.score == [2, 0] and red.scoring.total == 0 and blue.scoring.total == 3, "Own goal only changes team score")

	race.race_time = 30.0
	blue.boost_t = 1.0
	soccer.tick(STEP)
	_check(soccer.half == 2 and race.track.soccer_sides_swapped and not soccer.attacks_right(0) and blue.position.x > rect.get_center().x, "Timed halftime swaps teams and kickoff poses")
	_check(blue.boost_t == 0.0 and soccer.score == [2, 0], "Halftime clears active boost and keeps the score")
	soccer.ball = Vector2(rect.position.x - 10, cy)
	soccer.last_touch = blue
	soccer.tick(STEP)
	_check(soccer.score == [3, 0] and soccer.goals[blue] == 2, "The opposite goal scores after halftime")
	soccer.tick(2.3)

	# Blue now defends the right goal. Intercept an opponent's fast shot.
	soccer.ball = Vector2(rect.end.x - 60, cy)
	soccer.ball_v = Vector2(220, 0)
	soccer.last_touch = red
	blue.place(Vector2(rect.end.x - 45, cy), PI)
	soccer.tick(STEP)
	_check(soccer.saves[blue] == 1 and soccer.incredible_saves[blue] == 1 and blue.scoring.total == 8, "Fast save near goal earns two points")
	soccer.kickoff()
	soccer.ball = Vector2(rect.end.x - 45, cy)
	soccer.ball_v = Vector2(100, 0)
	soccer.last_touch = red
	blue.place(Vector2(rect.end.x - 31, cy), PI)
	soccer.tick(STEP)
	_check(soccer.saves[blue] == 2 and soccer.incredible_saves[blue] == 1 and blue.scoring.total == 9, "Regular save earns one point")

	var deviations: Array = []
	for assisted in [false, true]:
		Game.soccer_aim = assisted
		soccer.kickoff()
		soccer.ball = rect.get_center()
		blue.place(soccer.ball + Vector2(14, 0), PI)
		blue.velocity = Vector2(-150, 0)
		soccer.ball_v = Vector2(0, -60)
		soccer.tick(STEP)
		deviations.append(absf(wrapf(soccer.ball_v.angle() - PI, -PI, PI)))
	_check(deviations[1] < deviations[0], "Optional aim assist turns an aligned human shot toward goal")
	race.race_time = 60.0
	_check(soccer.is_done(), "Timed match ends at its limit")
	soccer.score = [1, 2]
	var notes: Array = []
	race._duel_notes([blue, red], notes)
	_check("1P 1 — 2P 2" in notes[0] and (Lang.t("%dP WINS THE DUEL") % 2) in notes[0], "Duel follows team score despite higher personal points")
	_check(race._reward(blue, race.racers[blue], 0) < race._reward(red, race.racers[red], 1), "Football rewards the winning team")
	var historic: Dictionary = SaveManager.get_record("stadium", "soccer").duplicate()
	var career_points := int(SaveManager.data["stats"]["drift_points"])
	race._end_race()
	_check(race.state == "results" and blue.frozen and red.frozen, "Football stops the cars and opens results")
	_check(SaveManager.get_record("stadium", "soccer") == historic and SaveManager.get_record("stadium", Game.record_mode("soccer")).get("best_score", 0) >= blue.scoring.total, "Match points preserve legacy football records")
	_check(int(SaveManager.data["stats"]["drift_points"]) == career_points, "Football points do not inflate career drift points")
	race.free()

	Game.soccer_time = 0
	Game.soccer_goal_limit = 3
	race = _race("soccer", 1, 0)
	soccer = race.game as CarSoccer
	_check(race.cars.size() == 2, "Solo football fills an opponent with zero selected bots")
	soccer.score = [1, 1]
	soccer.tick(STEP)
	_check(soccer.half == 2 and not soccer.is_done(), "Goal-limited match swaps after half the configured goals")
	soccer.score = [3, 1]
	_check(soccer.is_done(), "Goal-limited match ends at the winning goal")
	race.free()


func _test_party() -> void:
	var race := _race("tag", 1, 0)
	var party = race.game
	var holder: Car = party.holder
	var challenger: Car = race.cars[1] if holder == race.cars[0] else race.cars[0]
	party.tick(0.5)
	_check(holder.scoring.total == 5 and holder.badge == "CROWN", "Crown holder alone accrues points")
	holder.bumped.emit(challenger, 24.0)
	_check(party.holder == holder, "Weak contact cannot steal the crown")
	holder.bumped.emit(challenger, 26.0)
	challenger.bumped.emit(holder, 26.0)
	_check(party.holder == challenger, "Crown transfer ignores immediate return contact")
	party.tick(1.6)
	_check(party.ranked()[0] == challenger and not challenger.scoring.enabled, "Crown standings use possession time")
	party.points[holder] = party.points[challenger]
	_check(party.title() == Lang.t("DRAW"), "Equal crown time produces a draw")
	race.race_time = 90.0
	_check(party.is_done(), "Crown Chase ends after 90 seconds")
	race.free()

	race = _race("collector", 2, 0, true)
	party = race.game
	var first: Car = race.humans[0]
	var second: Car = race.humans[1]
	first.position = party.target
	second.position = party.target
	party.tick(STEP)
	_check(first.scoring.total + second.scoring.total == 1 and party.target != first.position, "One pickup is awarded and replaced")
	_check(race.track_data.arena_rect.has_point(party.target) and not first.scoring.enabled, "Replacement stays on the pitch and drift scoring is disabled")
	race.race_time = 90.0
	_check(party.is_done(), "Pickup Battle ends after 90 seconds")
	race.free()


func _test_options() -> void:
	var td := Game.track_data("mountain")
	var hazard: Dictionary = td.hazards[0]
	Game.hazards_enabled = true
	_check(td.hazard_at(hazard["pos"], hazard["idx"]) != "", "Road hazards apply when enabled")
	Game.hazards_enabled = false
	_check(td.hazard_at(hazard["pos"], hazard["idx"]) == "", "Road hazard effects can be disabled")
	var arena := Game.track_data("arena")
	hazard = arena.hazards[0]
	_check(arena.hazard_at(hazard["pos"], 0) != "", "Disabling road hazards preserves training-area fixtures")

	Game.weather_enabled = false
	Game.soccer_camera = "full"
	var race := _race("soccer", 2, 0)
	await get_tree().process_frame
	var center := race.track_data.arena_rect.get_center()
	_check(race.views.cameras.size() == 2, "Split football has two cameras")
	for cam: CameraController in race.views.cameras:
		cam._process(1.0)
		var visible_size := cam.get_viewport_rect().size / cam.zoom
		_check(cam._desired() == center and visible_size.x >= race.track_data.arena_rect.size.x + 2.0 * Fields.GOAL_DEPTH and visible_size.y >= race.track_data.arena_rect.size.y, "Full-pitch camera fits the field in a split viewport")
	_check(not race.day_cycle.enabled and not Game.raining and race.views.weathers[0].kind == "none", "Weather off disables simulation and particles")
	var left: CameraController = race.views.cameras[0]
	var right: CameraController = race.views.cameras[1]
	var left_view := left.get_viewport().get_parent() as SubViewportContainer
	var key := InputEventKey.new()
	key.physical_keycode = KEY_C
	key.pressed = true
	race._unhandled_input(key)
	await get_tree().process_frame
	_check(left.field_view == "follow" and right.field_view == "follow", "C changes both football cameras and wraps to follow")
	_check(left_view.stretch_shrink == int(GraphicsStyle.current()["shrink"]) and left.zoom == Vector2.ONE, "Follow restores the preset resolution and zoom")
	var follow_width := left.get_viewport_rect().size.x / left.zoom.x
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_LEFT_SHOULDER
	pad.device = InputSetup.pad_devices()[0]
	pad.pressed = true
	race._unhandled_input(pad)
	await get_tree().process_frame
	_check(left.field_view == "wide" and right.field_view == "follow", "LB changes only the assigned split-screen view")
	_check(left_view.stretch_shrink == 1 and left.get_viewport_rect().size.x / left.zoom.x > follow_width * 1.3, "Wide follow increases world coverage and renders at full resolution")
	_check(left.post_material == left_view.material, "Changing resolution keeps the original preset shader")
	key.echo = true
	race._unhandled_input(key)
	_check(left.field_view == "wide" and right.field_view == "follow", "Holding C does not repeat camera changes")
	race.state = "results"
	key.echo = false
	race._unhandled_input(key)
	_check(left.field_view == "wide", "Finished matches ignore camera controls")

	race.free()

	SaveManager.data["settings"]["dynamic_weather"] = true
	Game.weather_enabled = true
	Game.soccer_camera = "half"
	race = _race("soccer", 2, 0, true)
	await get_tree().process_frame
	var cam: CameraController = race.views.cameras[0]
	var lead: Car = race.humans[0]
	_check(race.views.cameras.size() == 1 and cam._desired().x < center.x, "Shared half-pitch camera starts on player one's half")
	cam._process(1.0)
	cam.force_update_scroll()
	_check(cam.get_screen_center_position().x < center.x - 200, "Shared half-pitch framing reaches the actual viewport")
	lead.place(center + Vector2(50, 0), 0)
	_check(cam._desired().x > center.x, "Half-pitch camera follows the player across midfield")
	_check(race.day_cycle.enabled, "Weather on restores the day cycle")
	race.free()


func _test_setup() -> void:
	Game.soccer_time = 180
	Game.soccer_goal_limit = 5
	var setup := SETUP.instantiate()
	add_child(setup)
	var time: Widgets.OptionCycler = setup._football_options[0]
	var goals: Widgets.OptionCycler = setup._football_options[1]
	time.step(3)
	goals.step(3)
	_check(time.value() == 180 and goals.value() == 0, "Choosing unlimited goals restores a visible time limit")
	time.step(3)
	_check(time.value() == 0 and goals.value() == 5, "Choosing unlimited time restores a visible goal limit")
	_check(time.visible and not setup._hazards.visible, "Football exposes match limits and hides road hazards")
	setup.free()


func _test_pads() -> void:
	_check(InputSetup._assign_pads([], 0) == [0, 1], "Disconnected fallback slots are distinct")
	_check(InputSetup._assign_pads([1], 0) == [1, 0], "One connected pad goes to player one even with a sparse ID")
	_check(InputSetup._assign_pads([3, 6], 0) == [3, 6], "Two pads map to their actual device IDs")
	_check(InputSetup._assign_pads([6], 1) == [-1, 6], "Keyboard-plus-pad layout gives the connected pad to player two")
	SaveManager.data["settings"]["pad_layout"] = 1
	InputSetup.rebuild()
	var accel := InputEventJoypadButton.new()
	accel.device = InputSetup.pad_devices()[1]
	accel.button_index = JOY_BUTTON_A
	accel.pressed = true
	Input.parse_input_event(accel)
	Input.flush_buffered_events()
	_check(Input.is_action_pressed("p2_accel") and not Input.is_action_pressed("p1_accel"), "A mapped joypad button drives only player two")
	accel = accel.duplicate()
	accel.pressed = false
	Input.parse_input_event(accel)
	Input.flush_buffered_events()
	_check(not Input.is_action_pressed("p2_accel"), "Releasing the joypad button releases throttle")
	Input.action_press("p1_accel")
	Input.joy_connection_changed.emit(3, false)
	_check(not Input.is_action_pressed("p1_accel"), "Rebuilding after hotplug releases stale inputs")
