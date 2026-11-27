extends Node
## Headless smoke test: opens every menu, then plays one race per config with
## the CPU driving the "human" cars, and reports how each race ended.
## Run: godot --headless --path . --fixed-fps 60 res://tests/smoke_test.tscn [-- low|football]

const CONFIGS := [
	{"players": 1, "mode": "time_attack", "track": "mountain"},
	{"players": 1, "mode": "drift_attack", "track": "neon"},
	{"players": 1, "mode": "ghost", "track": "forest"},
	{"players": 1, "mode": "championship", "track": "mountain"},
	{"players": 1, "mode": "practice", "track": "snow"},
	{"players": 2, "mode": "versus", "track": "snow", "view": "split"},
	{"players": 2, "mode": "coop", "track": "mountain", "view": "shared"},
	{"players": 2, "mode": "time_attack", "track": "forest", "view": "split"},
	{"players": 1, "mode": "time_attack", "track": "desk"},
	{"players": 1, "mode": "drift_attack", "track": "midnight"},
	{"players": 2, "mode": "versus", "track": "vector", "view": "split"},
	{"players": 1, "mode": "ghost", "track": "autumn"},
	{"players": 1, "mode": "time_attack", "track": "sakura", "reverse": true},
	{"players": 2, "mode": "versus", "track": "neonring", "view": "split"},
	{"players": 1, "mode": "drift_attack", "track": "pines"},
	{"players": 1, "mode": "championship", "track": "glacier"},
	{"players": 1, "mode": "gymkhana", "track": "arena"},
	{"players": 2, "mode": "gymkhana", "track": "arena", "view": "split"},
	{"players": 2, "mode": "tandem", "track": "mountain", "view": "split"},
	{"players": 1, "mode": "training", "track": "arena", "runs_only": 15.0},
	{"players": 1, "mode": "time_attack", "track": "neonring", "bots": 5},
	{"players": 2, "mode": "versus", "track": "mountain", "view": "split", "bots": 2},
	{"players": 1, "mode": "elimination", "track": "pines", "bots": 3, "timeout": 120.0},
	{"players": 1, "mode": "police", "track": "city", "roles": ["robber", "cop"], "cops": 4, "timeout": 170.0},
	{"players": 1, "mode": "police", "track": "city", "roles": ["cop", "cop"], "cops": 3, "timeout": 170.0},
	{"players": 2, "mode": "police", "track": "city", "roles": ["robber", "cop"], "cops": 2, "view": "shared", "timeout": 170.0},
	{"players": 1, "mode": "bomb", "track": "city", "bots": 4, "timeout": 170.0},
	{"players": 1, "mode": "delivery", "track": "city", "bots": 2, "timeout": 200.0},
	{"players": 2, "mode": "koth", "track": "city", "bots": 2, "view": "split", "timeout": 170.0},
	{"players": 1, "mode": "soccer", "track": "stadium", "bots": 3, "timeout": 200.0},
	{"players": 2, "mode": "sumo", "track": "sumo", "bots": 2, "view": "shared", "timeout": 220.0},
	{"players": 1, "mode": "gates", "track": "stadium", "bots": 2, "timeout": 200.0},
	{"players": 1, "mode": "tag", "track": "stadium", "bots": 2},
	{"players": 2, "mode": "collector", "track": "stadium", "bots": 2, "view": "shared"},
]
const FOOTBALL_CONFIGS := [
	{"players": 1, "mode": "soccer", "track": "stadium", "bots": 0, "skill": 0},
	{"players": 1, "mode": "soccer", "track": "stadium", "bots": 3, "skill": 1},
	{"players": 1, "mode": "soccer", "track": "stadium", "bots": 5, "skill": 2},
	{"players": 2, "mode": "soccer", "track": "stadium", "bots": 0, "skill": 1, "mirror": true},
	{"players": 2, "mode": "soccer", "track": "stadium", "bots": 3, "skill": 1, "view": "shared", "mirror": true},
	{"players": 2, "mode": "soccer", "track": "stadium", "bots": 5, "skill": 2, "mirror": true},
]
const RACE_TIMEOUT := 110.0

var _failures := 0


func _ready() -> void:
	get_parent().remove_child.call_deferred(self)
	get_tree().root.add_child.call_deferred(self)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _run() -> void:
	if "low" in OS.get_cmdline_user_args():
		# Low quality + a non-default style exercise the other drawing paths.
		SaveManager.data["settings"]["quality"] = 0
		SaveManager.data["settings"]["style"] = "toy_racer"
	await _frames(2)
	for key in ["menu", "setup", "garage", "records", "settings"]:
		Game.goto(key)
		await _frames(30)
		print("SCENE ok: ", key, " -> ", get_tree().current_scene.name)
	var args := OS.get_cmdline_user_args()
	if "football" in args:
		for cfg in FOOTBALL_CONFIGS:
			await _race(cfg)
	else:
		var first := 20 if "new" in args else 0
		if first == 0:
			for mode in Game.MODES:
				if not CONFIGS.any(func(cfg): return cfg["mode"] == mode):
					_failures += 1
					push_error("Missing smoke test for mode " + mode)
		for k in range(first, CONFIGS.size()):
			await _race(CONFIGS[k])
	print("SMOKE DONE, failures: ", _failures)
	get_tree().quit(1 if _failures > 0 else 0)


func _race(cfg: Dictionary) -> void:
	Game.players = cfg["players"]
	Game.mode = cfg["mode"]
	Game.laps = 1
	Game.view_mode = cfg.get("view", "split")
	Game.reverse = cfg.get("reverse", false)
	Game.bots = cfg.get("bots", 0)
	Game.bot_skill = cfg.get("skill", 1)
	if cfg.has("skill"):
		Game.soccer_time = 60
		Game.soccer_goal_limit = 0
		Game.soccer_aim = false
	Game.roles = cfg.get("roles", ["robber", "cop"])
	Game.cops = cfg.get("cops", 3)
	if Game.mode == "championship":
		Game.start_championship(cfg["track"])
	else:
		Game.track_id = cfg["track"]
	var previous_car: String = SaveManager.data["selected"][1]
	var mirror := bool(cfg.get("mirror", false))
	if mirror:
		SaveManager.data["selected"][1] = SaveManager.get_selected(1)
	Game.goto("race")
	await _frames(3)
	if mirror:
		SaveManager.data["selected"][1] = previous_car
	var race := get_tree().current_scene as RaceManager
	if race == null:
		_failures += 1
		print("FAIL no race scene for ", cfg)
		return
	for h in race.humans:
		if race.track_data.city:
			(h as Car).controller = CityDriver.new(race.track_data, 9, 0.9)
		elif race.track_data.field != "":
			(h as Car).controller = FieldDriver.new([0.8, 0.9, 1.0][Game.bot_skill])
		else:
			(h as Car).controller = AutopilotController.new(0.95, 0.0, 5)
	if race.game and race.game.has_method("_update_drivers"):
		race.game.call("_update_drivers")
	var t := 0.0
	var limit := 45.0 if Game.mode == "practice" else float(cfg.get("runs_only", cfg.get("timeout", RACE_TIMEOUT)))
	var replay_frames := 0
	var first_half: Array = []
	while t < limit + replay_frames / 60.0 and race.state != "results":
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if cfg.has("skill") and race.game.half == 1:
			first_half = race.game.score.duplicate()
		if race.state == "replay":
			replay_frames += 1
	var line := "%s %dP %s: state=%s t=%.1fs replay=%.1fs" % [Game.mode, Game.players, race.track_data.id, race.state, t, replay_frames / 60.0]
	for c in race.cars:
		var info: Dictionary = race.racers[c]
		line += " | %s laps=%d score=%d%s" % [info["name"], int(info["laps_done"]), (c as Car).scoring.total,
				(" out@%.0f" % float(info["out_at"])) if info.has("out_at") else ""]
	if race.game:
		line += " | " + str(race.game.title())
	if cfg.has("skill"):
		var soccer := race.game as CarSoccer
		var second_half := [soccer.score[0] - first_half[0], soccer.score[1] - first_half[1]]
		line += " | level=%d team_sizes=%d/%d goals_by_half=%s/%s" % [
			Game.bot_skill, soccer.teams[0].size(), soccer.teams[1].size(), str(first_half), str(second_half)]
	var ok := race.state == "results" or (Game.mode == "practice" and int(race.racers[race.humans[0]]["laps_done"]) >= 1) \
			or (cfg.has("runs_only") and race.state == "racing")
	if cfg.has("skill"):
		var soccer := race.game as CarSoccer
		ok = ok and soccer.half == 2 and soccer.teams[0].size() == soccer.teams[1].size()
	if not ok:
		_failures += 1
	print(("RACE ok: " if ok else "RACE FAIL: ") + line)
