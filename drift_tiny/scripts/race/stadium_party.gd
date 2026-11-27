extends RefCounted
## Stadium party modes: collect moving targets or chase the leader.
var race: RaceManager
var cars: Array = []
var points: Dictionary = {}
var target := Vector2.ZERO
var holder: Car
var cooldown := 0.0
var rng := RandomNumberGenerator.new()

func setup(the_race: RaceManager, all: Array) -> void:
	race = the_race
	cars = all
	rng.randomize()
	var center := race.track_data.arena_rect.get_center()
	for i in cars.size():
		var car := cars[i] as Car
		points[car] = 0.0
		var offset := Vector2.from_angle(TAU * i / cars.size()) * 130.0
		car.place(center + offset, (-offset).angle())
		car.bumped.connect(_bump.bind(car))
	holder = cars[0]
	_move_target()

func _move_target() -> void:
	var r := race.track_data.arena_rect.grow(-45.0)
	target = Vector2(rng.randf_range(r.position.x, r.end.x), rng.randf_range(r.position.y, r.end.y))

func _bump(other: Car, impact: float, me: Car) -> void:
	if race.mode != "tag" or cooldown > 0.0 or impact < 25.0 or race.state != "racing":
		return
	if holder == me or holder == other:
		holder = other if holder == me else me
		cooldown = 1.5
		race.views.message_all("NEW CROWN: " + race.short_name(holder), Color("ffd84a"), 1.0)

func tick(dt: float) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	if race.mode == "tag":
		points[holder] += dt
		holder.scoring.total = int(points[holder] * 10.0)
	for c in cars:
		var car := c as Car
		car.badge = "CROWN" if race.mode == "tag" and car == holder else ""
		if race.mode == "collector" and car.global_position.distance_to(target) < 20.0:
			points[car] += 1.0
			car.scoring.total = int(points[car])
			car.add_float("+1", Color("ffd84a"))
			_move_target()
		var drv := car.controller as FieldDriver
		if drv:
			drv.aim = target if race.mode == "collector" else (holder.global_position + holder.velocity * 0.2)
			if race.mode == "tag" and car == holder:
				var nearest: Car = null
				for rival in cars:
					if rival != car and (nearest == null or car.global_position.distance_to(rival.global_position) < car.global_position.distance_to(nearest.global_position)):
						nearest = rival
				if nearest:
					var away := (car.global_position - nearest.global_position).normalized()
					var r := race.track_data.arena_rect.grow(-35.0)
					drv.aim = (car.global_position + away * 180.0).clamp(r.position, r.end)

func is_done() -> bool:
	return race.race_time >= 90.0

func mode_line(car: Car) -> String:
	return "%s  %.0fs  %s" % ["CROWN" if race.mode == "tag" else "COLLECT", maxf(0.0, 90.0 - race.race_time), cell(car)]

func cell(car: Car) -> String:
	return "%.1fs with crown" % float(points[car]) if race.mode == "tag" else "%d pickups" % int(points[car])

func ranked() -> Array:
	var order := cars.duplicate()
	order.sort_custom(func(a, b): return float(points[a]) > float(points[b]))
	return order

func title() -> String:
	return race.short_name(ranked()[0]) + " WINS!"

func draw_world(ci: CanvasItem) -> void:
	var p := holder.global_position if race.mode == "tag" else target
	ci.draw_arc(p, 17.0, 0, TAU, 32, Color("ffd84a"), 2.0)
	if race.mode == "collector":
		ci.draw_circle(p, 6.0, Color("ffd84a"))
	for c in race.humans:
		if c != holder or race.mode == "collector":
			Delivery._arrow(ci, c, p, Color("ffd84a"))
