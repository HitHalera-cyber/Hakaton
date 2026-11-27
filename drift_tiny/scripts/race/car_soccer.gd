class_name CarSoccer
extends RefCounted
## Car soccer on the stadium: blue (left goal) against red (right goal).
## The ball has its own simple physics: it rolls, slows down, bounces off
## the walls and off the cars (a moving car kicks it, a boosting car hard).
## Match time and goal limit are chosen in race setup.

const BALL_R := 8.0
const CAR_R := 9.0
const BALL_DRAG := 0.55
const GOAL_POINTS := 3
const ASSIST_POINTS := 2
var half := 1
var previous_touch: Car
var assists: Dictionary = {}
var saves: Dictionary = {}
var incredible_saves: Dictionary = {}
var save_cooldown := 0.0

var race: RaceManager
var teams: Array = [[], []]      # Blue and red, respectively
var score := [0, 0]
var goals: Dictionary = {}       # car -> goals scored
var ball := Vector2.ZERO
var ball_v := Vector2.ZERO
var last_touch: Car
var kickoff_team := 0
var _pause := 0.0                # after a goal
var _spin := 0.0


func setup(the_race: RaceManager, blue: Array, red: Array) -> void:
	race = the_race
	teams = [blue, red]
	for t in 2:
		for c in teams[t]:
			goals[c] = 0
			assists[c] = 0
			saves[c] = 0
			incredible_saves[c] = 0
			(c as Car).badge = "BLUE" if t == 0 else "RED"
			(c as Car).badge_color = Color("6aa0ff") if t == 0 else Color("ff6a6a")
	kickoff()


func team_of(c: Car) -> int:
	return 0 if c in teams[0] else 1


func attacks_right(t: int) -> bool:
	return (t == 0) == (half == 1)


func kickoff() -> void:
	last_touch = null
	previous_touch = null
	save_cooldown = 0.0
	var r := race.track_data.arena_rect
	var c := r.get_center()
	ball = c
	ball_v = Vector2.ZERO
	for t in 2:
		var side := -1.0 if attacks_right(t) else 1.0
		var n: int = (teams[t] as Array).size()
		for k in n:
			var car := teams[t][k] as Car
			var y := c.y + (k - (n - 1) * 0.5) * 70.0
			var distance := 175.0 + (k % 2) * 80.0
			if t == kickoff_team and k == 0:
				distance = 95.0
			car.place(Vector2(c.x + side * distance, y), 0.0 if attacks_right(t) else PI)
			car.boost_t = 0.0


func tick(dt: float) -> void:
	save_cooldown = maxf(0.0, save_cooldown - dt)
	var halftime: bool = race.race_time >= Game.soccer_time * 0.5 if Game.soccer_time > 0 \
			else Game.soccer_goal_limit > 0 and score[0] + score[1] >= ceili(Game.soccer_goal_limit * 0.5)
	if half == 1 and halftime:
		half = 2
		Fields.swap_goals(race.track)
		kickoff_team = 1
		_pause = 0.0
		kickoff()
		race.views.message_all(Lang.t("HALF TIME — SWITCH SIDES"), Color.WHITE, 2.0)
		return
	_steer_bots()
	if _pause > 0.0:
		_pause -= dt
		if _pause <= 0.0:
			kickoff()
		return
	var r := race.track_data.arena_rect
	var cy := r.get_center().y
	var gh := race.track_data.goal_h * 0.5
	ball_v *= exp(-BALL_DRAG * dt)
	ball += ball_v * dt
	_spin += ball_v.length() * dt * 0.15
	# Cars kick the ball.
	for t in 2:
		for c in teams[t]:
			var car := c as Car
			var d := ball - car.global_position
			var dist := d.length()
			if dist < BALL_R + CAR_R:
				var n := d / dist if dist > 0.01 else Vector2.from_angle(car.rotation)
				ball = car.global_position + n * (BALL_R + CAR_R)
				var rel := ball_v - car.velocity
				var along := rel.dot(n)
				if along < 0.0:
					var kick := 1.25 if car.boost_t > 0.0 else 1.0
					var was_shot := last_touch != null and team_of(last_touch) != t \
							and save_cooldown <= 0.0 and _threatens_goal(t, ball_v)
					var shot_speed := ball_v.length()
					ball_v = car.velocity * kick + (rel - n * along * 1.7)
					ball_v += n * 40.0
					if Game.soccer_aim and car in race.humans and car.velocity.length() > 50.0:
						var target := Vector2(r.end.x if attacks_right(t) else r.position.x, cy)
						var direction := (target - ball).normalized()
						if ball_v.normalized().dot(direction) > 0.8:
							ball_v = ball_v.lerp(direction * ball_v.length(), 0.12)
					if was_shot and not _threatens_goal(t, ball_v):
						var spectacular := shot_speed > 180.0 and absf(ball.x - (r.position.x if attacks_right(t) else r.end.x)) < 90.0
						saves[car] += 1
						if spectacular:
							incredible_saves[car] += 1
						_award(car, 2 if spectacular else 1, Lang.t("INCREDIBLE SAVE" if spectacular else "SAVE"))
						save_cooldown = 0.75
					if last_touch != car:
						previous_touch = last_touch if last_touch and team_of(last_touch) == t else null
					last_touch = car
					if absf(along) > 150.0:
						AudioManager.play("bump", 1.3, -8.0)
	# Walls; the goal mouths are open.
	var in_mouth := absf(ball.y - cy) < gh - BALL_R
	if ball.y < r.position.y + BALL_R:
		ball.y = r.position.y + BALL_R
		ball_v.y = absf(ball_v.y) * 0.8
	elif ball.y > r.end.y - BALL_R:
		ball.y = r.end.y - BALL_R
		ball_v.y = -absf(ball_v.y) * 0.8
	if not in_mouth:
		if ball.x < r.position.x + BALL_R:
			ball.x = r.position.x + BALL_R
			ball_v.x = absf(ball_v.x) * 0.8
		elif ball.x > r.end.x - BALL_R:
			ball.x = r.end.x - BALL_R
			ball_v.x = -absf(ball_v.x) * 0.8
	elif ball.x < r.position.x - BALL_R:
		_goal(1 if half == 1 else 0)
	elif ball.x > r.end.x + BALL_R:
		_goal(0 if half == 1 else 1)


func _threatens_goal(t: int, v: Vector2) -> bool:
	var r := race.track_data.arena_rect
	var x := r.position.x - BALL_R if attacks_right(t) else r.end.x + BALL_R
	if absf(v.x) < 1.0:
		return false
	var seconds := (x - ball.x) / v.x
	var reach := (1.0 - exp(-BALL_DRAG)) / BALL_DRAG
	return seconds > 0.0 and seconds < reach and absf(ball.y + v.y * seconds - r.get_center().y) < race.track_data.goal_h * 0.5 - BALL_R


func _award(car: Car, points: int, label: String) -> void:
	car.scoring.total += points
	car.scoring.popup.emit(label, points, "zone")


func _goal(team: int) -> void:
	score[team] += 1
	kickoff_team = 1 - team
	var who := last_touch
	var text := Lang.t("GOAL! BLUE") if team == 0 else Lang.t("GOAL! RED")
	if who and team_of(who) == team:
		goals[who] = int(goals[who]) + 1
		_award(who, GOAL_POINTS, Lang.t("GOAL!"))
		if previous_touch and previous_touch != who and team_of(previous_touch) == team:
			assists[previous_touch] += 1
			_award(previous_touch, ASSIST_POINTS, Lang.t("ASSIST"))
		text += " — " + race.short_name(who)
	elif who:
		text += " — " + Lang.t("own goal by %s") % race.short_name(who)
	race.views.message_all(text, Color("6aa0ff") if team == 0 else Color("ff6a6a"), 2.2)
	AudioManager.play("reward", 1.0, 0.0)
	for cam in race.views.cameras:
		(cam as CameraController).shake(5.0)
	ball_v *= 0.2
	_pause = 2.2


## Attackers go round behind the ball and push it at the other goal; the
## last bot of a team with three or more stays back as the keeper.
func _steer_bots() -> void:
	var r := race.track_data.arena_rect
	var cy := r.get_center().y
	for t in 2:
		var target := Vector2(r.end.x + 20.0, cy) if attacks_right(t) else Vector2(r.position.x - 20.0, cy)
		var own := Vector2(r.position.x + 30.0, cy) if attacks_right(t) else Vector2(r.end.x - 30.0, cy)
		var members: Array = teams[t]
		for k in members.size():
			var car := members[k] as Car
			var drv := car.controller as FieldDriver
			if drv == null:
				continue
			drv.want_speed = [130.0, 210.0, 9999.0][clampi(Game.bot_skill, 0, 2)]
			if members.size() >= 3 and k == members.size() - 1:
				# Keeper: between the ball and the own goal.
				drv.aim = own.lerp(ball, 0.25)
				continue
			var to_goal := (target - ball).normalized()
			var behind := ball - to_goal * 26.0
			var p := car.global_position
			var lined_up := (ball - p).normalized().dot(to_goal) > 0.6 and p.distance_to(ball) < 140.0
			if lined_up:
				drv.aim = ball + to_goal * 20.0 + ball_v * [0.0, 0.15, 0.28][clampi(Game.bot_skill, 0, 2)]
			else:
				# Drive round the ball, not through it the wrong way.
				var side := Vector2(-to_goal.y, to_goal.x)
				if (p - ball).dot(side) < 0.0:
					side = -side
				drv.aim = behind + side * 30.0 if (p - ball).dot(to_goal) > -10.0 else behind
				drv.aim = drv.aim.clamp(r.position + Vector2(12, 12), r.end - Vector2(12, 12))


func is_done() -> bool:
	return (Game.soccer_time > 0 and race.race_time >= Game.soccer_time) or (Game.soccer_goal_limit > 0 and maxi(score[0], score[1]) >= Game.soccer_goal_limit)


func mode_line(car: Car) -> String:
	var t := RaceHUD.format_time(maxf(Game.soccer_time - race.race_time, 0.0) if Game.soccer_time > 0 else race.race_time).substr(0, 5)
	var mine := Lang.t("BLUE" if team_of(car) == 0 else "RED") + (" →" if attacks_right(team_of(car)) else " ←")
	return Lang.t("BLUE %d : %d RED  H%d %s  %s") % [score[0], score[1], half, t, mine]


func title() -> String:
	if score[0] == score[1]:
		return Lang.t("DRAW %d : %d") % [score[0], score[1]]
	return (Lang.t("BLUE WINS %d : %d") if score[0] > score[1] else Lang.t("RED WINS %d : %d")) % [score[0], score[1]]


func cell(c: Car) -> String:
	return (Lang.t("BLUE") if team_of(c) == 0 else Lang.t("RED")) + " · " + Lang.t("%dG %dA %dS (%d super)") % [goals.get(c, 0), assists.get(c, 0), saves.get(c, 0), incredible_saves.get(c, 0)]


func draw_world(ci: CanvasItem) -> void:
	ci.draw_circle(ball + Vector2(2, 3), BALL_R, Color(0, 0, 0, 0.35))
	ci.draw_circle(ball, BALL_R, Color("f4f4f4"))
	# Spinning black patches.
	for k in 3:
		var a := _spin + TAU * k / 3.0
		ci.draw_circle(ball + Vector2.from_angle(a) * 4.0, 2.2, Color("1c1c22"))
	ci.draw_arc(ball, BALL_R, 0, TAU, 20, Color("1c1c22"), 1.0)
	for c in race.humans:
		var car := c as Car
		if car.global_position.distance_to(ball) > 120.0:
			Delivery._arrow(ci, car, ball, Color.WHITE)
