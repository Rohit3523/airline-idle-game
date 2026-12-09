extends SceneTree

const AirportMap = preload("res://src/airport_map.gd")
const Shift = preload("res://src/shift.gd")
var _failures := 0

func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		push_error(what)

func _check_lanes(points: Array[Vector2], where: String) -> void:
	for i in range(1, points.size()):
		_check(is_equal_approx(points[i - 1].x, points[i].x)
			or is_equal_approx(points[i - 1].y, points[i].y), "route must not cut diagonally across " + where)

func _initialize() -> void:
	var view := AirportMap.new()
	for i in range(4):
		view.passenger_moved(0, "entry", "bags", -1)
		view.passenger_moved(0, "bags", "security", -1)
		view.passenger_moved(0, "security", "lounge", -1)
	_check(view._people.size() == 4, "same-flight transfers create only one identity per passenger")
	_check(not view.station_front_present("lounge", 0), "a logical transfer alone cannot make a passenger physically ready")
	view._advance_people(0.0)
	_check(view._people[0]["leg"]["destination"] == "bags", "first passenger walks to bag drop before subsequent routes")
	_check(view._people[1]["leg"].is_empty(), "same-batch passengers are staggered at the curb")
	_check_lanes(view._people[0]["leg"]["points"], "the main concourse")
	view._advance_people(10.0)
	_check(view._spots["lounge"].size() == 4, "each seated passenger holds a distinct seat")
	_check(view.station_front_present("lounge", 0), "physically seated passenger is ready at the station")
	var first_chair: Vector2 = view._people[0]["position"]
	var next_chair: Vector2 = view._people[1]["position"]
	view.passenger_moved(0, "lounge", "boarding", 3)
	_check(view.has_pending_boarding(0), "synchronous departure guard sees boarding before animation starts")
	_check(not view.has_pending_boarding(1), "boarding guard is scoped to the current flight")
	view._advance_people(0.0)
	var boarding: Dictionary = view._people[0]["leg"]
	_check(boarding["points"][0] == first_chair, "boarding starts at the chair previously reached")
	_check_lanes(boarding["points"], "seats and gate holdroom")
	_check(boarding["points"].back() == Vector2(view.gate_x(3), AirportMap.PLANE_DOOR_Y),
		"the last boarding point is the correct plane door")
	_check(view._visible_on_page(boarding), "passengers bound for another gate page remain visible in the shared lounge")
	_check(view.has_pending_boarding(0), "departure stays blocked during the boarding walk")
	_check(view._people[1]["position"] == next_chair, "boarding does not shift the next passenger")
	view.reduced_motion = true
	view._advance_people(0.0)
	_check(view._people.size() == 3, "reduced motion settles already-walking passengers")
	_check(not view.has_pending_boarding(0), "completed boarding releases the departure guard")
	view.passenger_moved(0, "lounge", "boarding", 0)
	view._advance_people(0.0)
	_check(not view._people.has(1), "same-flight boardings remain FIFO")
	view.clear_motion()
	_check(view._people.is_empty() and view._spots["lounge"].is_empty(), "airport changes discard old identities and chairs")
	_check(not view.has_pending_boarding(0), "new airport clears pending boarding")
	view.passenger_moved(1, "rail", "security", -1)
	view.passenger_moved(1, "security", "lounge", -1)
	view._advance_people(0.0)
	_check(view._people[0]["station"] == "lounge", "reduced motion still keeps the live station state")
	view.clear_motion()
	view.reduced_motion = false
	var shift := Shift.new()
	shift.passenger_moved.connect(view.passenger_moved)
	shift.boarding_pending = view.has_pending_boarding
	shift.station_front_present = view.station_front_present
	shift.start(10)
	var first_wave: Array = shift.manifest.duplicate()
	for _i in range(600 * 20):
		shift.set_worker("bags" if shift.bags.size() > shift.security.size() else "security")
		shift.step(0.05)
		view._advance_people(0.05)
		for flight in shift.gates:
			if flight != null and flight.phase == "departing":
				_check(not view.has_pending_boarding(flight.id), "no passenger can still be boarding a departing plane")
		if first_wave.all(func(flight) -> bool: return flight.phase == "done"):
			break
	view._advance_people(12.0)
	_check(first_wave.all(func(flight) -> bool: return flight.phase == "done"), "every initial flight departs in busy endless mode")
	for p: Dictionary in view._people.values():
		_check(int(p["id"]) >= first_wave.size(), "no ghost passengers remain from the departed first wave")
	# Simulated two-hour session, with the same animation barrier and arrivals as the game.
	while shift.elapsed < 7200.0:
		shift.step(0.25)
		view._advance_people(0.25)
	_check(shift.flights_departed > 150, "the busiest airport keeps operating for hours")
	_check(shift.manifest.size() == first_wave.size() and view._people.size() < 140,
		"endless play bounds flight and visual-passenger state")
	view.free()
	if _failures == 0:
		print("Passenger continuity passed")
	quit(1 if _failures else 0)
