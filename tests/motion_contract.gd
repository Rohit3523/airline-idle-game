extends SceneTree

const AirportMap = preload("res://src/airport_map.gd")
const Shift = preload("res://src/shift.gd")
var _failures := 0

func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		push_error(what)

func _initialize() -> void:
	var view := AirportMap.new()
	for i in range(4):
		view.passenger_moved(0, "entry", "bags", -1)
		view.passenger_moved(0, "bags", "security", -1)
		view.passenger_moved(0, "security", "lounge", -1)
	_check(view._people.size() == 4, "same-flight transfers create only one identity per passenger")
	view._advance_people(0.0)
	_check(view._people[0]["leg"]["destination"] == "bags", "first passenger walks to bag drop before subsequent routes")
	_check(view._people[1]["leg"].is_empty(), "same-batch passengers are staggered at the curb")
	view._advance_people(10.0)
	_check(view._spots["lounge"].size() == 4, "each seated passenger holds a distinct seat")
	var first_chair: Vector2 = view._people[0]["position"]
	var next_chair: Vector2 = view._people[1]["position"]
	view.passenger_moved(0, "lounge", "boarding", 0)
	view._advance_people(0.0)
	_check(view._people[0]["leg"]["points"][0] == first_chair, "boarding starts at the chair previously reached")
	_check(view._people[1]["position"] == next_chair, "boarding does not shift the next passenger")
	view.reduced_motion = true
	view._advance_people(0.0)
	_check(view._people.size() == 3, "reduced motion settles already-walking passengers")
	view.passenger_moved(0, "lounge", "boarding", 0)
	view._advance_people(0.0)
	_check(not view._people.has(1), "same-flight boardings remain FIFO")
	view.clear_motion()
	_check(view._people.is_empty() and view._spots["lounge"].is_empty(), "airport changes discard old identities and chairs")
	view.passenger_moved(1, "rail", "security", -1)
	view.passenger_moved(1, "security", "lounge", -1)
	view._advance_people(0.0)
	_check(view._people[0]["station"] == "lounge", "reduced motion still keeps the live station state")
	view.clear_motion()
	view.reduced_motion = false
	var shift := Shift.new()
	shift.passenger_moved.connect(view.passenger_moved)
	shift.start(10)
	for _i in range(ceili(shift.time_limit) * 20):
		for gate in range(shift.gates.size()):
			if shift.gates[gate] == null:
				shift.dock(gate)
		shift.set_worker("bags" if shift.bags.size() > shift.security.size() else "security")
		shift.step(0.05)
		view._advance_people(0.05)
		if shift.ended:
			break
	view._advance_people(12.0)
	_check(shift.flights_departed == shift.manifest.size(), "final shift departed all flights")
	_check(view._people.is_empty() and view._logical_queues.is_empty(), "a complete busy shift has no ghost passengers")
	view.free()
	if _failures == 0:
		print("Passenger continuity passed")
	quit(1 if _failures else 0)
