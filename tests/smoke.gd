extends SceneTree

const Model = preload("res://src/shift.gd")
var failures := 0
var motion: Dictionary = {}
var road_sizes: Array[int] = []
var train_sizes: Array[int] = []
var rail_walkers := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func advance(sim: Model, seconds: float) -> void:
	for _tick in range(roundi(seconds * 20.0)):
		sim.step(0.05)

func _initialize() -> void:
	call_deferred("_exercise")

func _exercise() -> void:
	var sim := Model.new()
	sim.start()
	check(sim.gates[0] != null and sim.gates[1] != null, "Two gates must start occupied.")
	check(not sim.dock(-1) and not sim.dock(0), "Invalid and occupied gates reject inbound flights.")
	check(sim.gates[0].phase == "landing", "Docking starts at landing.")
	advance(sim, 3.1)
	check(sim.gates[0].phase == "unloading", "Landing must be followed by unloading.")
	var seated := sim.gates[0].boarded
	advance(sim, 0.5)
	check(sim.gates[0].boarded == seated, "Departures cannot board before unloading ends.")
	sim.set_worker("bags")
	check(sim.worker == "bags", "A floater can be assigned to bags.")
	sim.set_worker("unknown")
	check(sim.worker == "bags", "An unknown worker station is ignored.")

	var f := sim.gates[0]
	f.phase = "boarding"
	var wrong_flight := sim.gates[1].id
	sim.ready.clear()
	sim.ready.append(wrong_flight)
	sim.bags.clear()
	sim.security.clear()
	for airplane in sim.manifest:
		airplane.released = airplane.seats
	advance(sim, 0.6)
	check(f.boarded == seated, "A passenger must not board a different flight.")
	sim.ready.append(f.id)
	advance(sim, 0.6)
	check(f.boarded == seated + 1, "A passenger boards the correct flight.")

	var held := Model.new()
	held.start()
	var held_flight := held.gates[0]
	held_flight.phase = "boarding"
	held_flight.boarded = held_flight.seats
	var completing_walk := [true]
	held.boarding_pending = func(id: int) -> bool: return id == held_flight.id and completing_walk[0]
	advance(held, 4.0)
	check(held_flight.phase == "boarding", "A boarding walk holds the aircraft at its gate.")
	completing_walk[0] = false
	advance(held, 0.1)
	check(held_flight.phase == "departing", "The aircraft departs when the final walk ends.")
	advance(held, 2.0)
	check(held.cash == 34, "A departure pays exactly once.")

	var counter := Model.new()
	counter.start()
	for airplane in counter.manifest:
		airplane.released = airplane.seats
	advance(counter, 8.0)
	counter.bags.append(0)
	var waiting_for_walk := [true]
	counter.station_front_present = func(_station: String, _id: int) -> bool: return not waiting_for_walk[0]
	advance(counter, 4.0)
	check(is_zero_approx(counter.station_progress("bags")), "No check-in work happens before the passenger gets to the counter.")
	waiting_for_walk[0] = false
	var base_duration := counter.station_duration("bags")
	advance(counter, base_duration - 0.10)
	check(counter.bags.size() == 1 and counter.station_progress("bags") > 0.8, "A station needs the full service interval.")
	advance(counter, 0.15)
	check(counter.bags.is_empty() and counter.security.size() == 1, "Completing check-in sends the passenger to security.")
	var security_time := counter.station_duration("security")
	check(counter.upgrade_station("security") and counter.station_duration("security") < security_time, "Upgrades shorten security service.")
	advance(counter, counter.station_duration("security") + 0.05)
	check(counter.security.is_empty(), "Security finishes at the upgraded speed.")

	sim.start()
	for _i in range(12000):
		sim.set_worker("bags" if sim.bags.size() > sim.security.size() else "security")
		sim.step(0.05)
	check(sim.flights_departed > 20 and sim.elapsed >= 599.0, "Flights automatically dock and continue long beyond the old countdown.")
	check(sim.manifest.size() == 4 and sim.cash > 142, "Endless play keeps the flight pool bounded while earning more.")

	var animated := Model.new()
	animated.passenger_moved.connect(func(_id: int, from: String, to: String, _gate: int) -> void:
		var leg := from + ":" + to
		motion[leg] = int(motion.get(leg, 0)) + 1)
	animated.vehicle_arriving.connect(func(group: Array[int], _travel: float) -> void:
		road_sizes.append(group.size()))
	animated.start()
	advance(animated, 1.0)
	check(not road_sizes.is_empty() and motion.get("entry:bags", 0) + motion.get("entry:security", 0) == 0, "A car must travel before its passengers enter the terminal.")
	advance(animated, 30.0)
	check(road_sizes.has(1) and road_sizes.any(func(n: int) -> bool: return n >= 3), "Both cars and bus-sized groups bring actual passengers.")
	for leg in ["entry:bags", "bags:security", "security:lounge", "lounge:boarding", "arrival:exit"]:
		check(int(motion.get(leg, 0)) > 0, "Expected a real animation event for " + leg)

	check(animated.rail_interval == 0.0, "Early airports remain road-only.")
	var rail := Model.new()
	rail.train_arriving.connect(func(group: Array[int], _travel: float) -> void: train_sizes.append(group.size()))
	rail.passenger_moved.connect(func(_id: int, from: String, _to: String, _gate: int) -> void:
		if from == "rail":
			rail_walkers += 1)
	rail.start(6)
	advance(rail, 13.5)
	check(not train_sizes.is_empty() and train_sizes.max() >= 4 and rail_walkers == 0, "The express takes a larger batch and has a travel time.")
	advance(rail, 2.0)
	check(rail_walkers == train_sizes[0], "Only arrived trains release their actual passengers into the terminal.")

	for stage in range(1, 11):
		sim.start(stage, 0, 0)
		for _i in range(8000):
			sim.set_worker("bags" if sim.bags.size() > sim.security.size() else "security")
			sim.step(0.05)
			if sim.flights_departed >= sim.goal:
				break
		print("%02d: %s - target %d reached at %.1fs" % [stage, sim.profile["name"], sim.flights_departed, sim.elapsed])
		check(sim.flights_departed >= sim.goal, "Airport %d must be clearable with its starting gates and no upgrades." % stage)
	check(sim.manifest.size() == 12 and sim.gates.size() == 4 and sim.max_gates == 6, "The finale is the busiest, with six possible gates.")

	var terminal: Control = preload("res://src/terminal.tscn").instantiate()
	terminal.save_path = "user://smoke-%d.cfg" % Time.get_ticks_usec()
	root.add_child(terminal)
	var tall: Dictionary = terminal.layout_for(Vector2(480, 1066), 28, 22)
	check(is_equal_approx(float(tall["extra"]), 216.0), "Tall phones extend the terminal and reserve safe areas.")
	var standard: Dictionary = terminal.layout_for(Vector2(480, 800))
	check(is_zero_approx(float(standard["extra"])), "The original viewport baseline stays aligned.")
	await process_frame
	check(terminal.paused and not terminal.buttons.has("dock"), "Mobile controls wait for the player without a manual docking action.")
	var start_button: Button = terminal.buttons["next"]
	start_button.pressed.emit()
	check(not terminal.paused, "Start responds to the player button.")
	var map_top: Vector2 = terminal.floor_map.position
	var map_scale: Vector2 = terminal.floor_map.scale
	check(terminal.buttons["gate0"].visible and not terminal.buttons["upgrade_bags"].visible, "Airport view shows only gate controls.")
	terminal.buttons["upgrade_tab"].pressed.emit()
	check(terminal.buttons["upgrade_bags"].visible and not terminal.buttons["gate0"].visible, "Upgrades replaces gate controls without covering the terminal.")
	check(terminal.floor_map.position == map_top and terminal.floor_map.scale == map_scale, "Switching panels leaves the live map in place.")
	terminal.buttons["bags"].pressed.emit()
	check(terminal.game.worker == "bags", "Staff control moves the floater.")
	terminal.buttons["airport_tab"].pressed.emit()
	terminal.game.cash = 24
	var shop_button: Button = terminal.buttons["shop"]
	var arriving: Model.Flight = terminal.game.manifest[2]
	terminal.game.inbound.append(arriving)
	shop_button.pressed.emit()
	check(terminal.gate_count == 3 and terminal.game.gates.size() == 3, "The first airport can unlock a third gate.")
	check(terminal.game.gates[2] == arriving, "An incoming flight automatically takes the newly opened gate.")
	check(terminal.game.cash == 0 and terminal.gate_page == 1, "Gate purchase costs credits and reveals the new gate.")
	shop_button.pressed.emit()
	check(terminal.gate_count == 3, "The first airport caps the gate count at three.")
	terminal.game.flights_departed = terminal.game.goal
	terminal.game.cash = 34
	await process_frame
	check(terminal.unlocked == 2 and terminal.record["1"] == terminal.game.goal and not terminal.paused, "Reaching the goal unlocks another airport without stopping this one.")
	var base_speed: float = terminal.game.station_duration("bags")
	terminal.buttons["upgrade_tab"].pressed.emit()
	terminal.buttons["upgrade_bags"].pressed.emit()
	check(terminal.game.station_level("bags") == 1 and terminal.game.station_duration("bags") < base_speed, "An in-session upgrade affects the running station.")
	var routes_button: Button = terminal.buttons["routes"]
	routes_button.pressed.emit()
	check(terminal.routes_list != null and terminal.routes_list.item_count == 10, "Routes screen exposes all ten airports.")
	terminal.routes_list.select(1)
	terminal.routes_dialog.confirmed.emit()
	check(terminal.level == 2 and terminal.gate_count == 2, "A new airport has independent gate capacity.")
	terminal.routes_list.select(0)
	terminal.routes_dialog.confirmed.emit()
	check(terminal.level == 1 and terminal.gate_count == 3, "Replaying the first airport restores its gate expansion.")
	terminal.routes_dialog.hide()
	terminal.buttons["settings"].pressed.emit()
	check(terminal.paused and terminal.options_dialog.visible, "Settings must pause the shift and open.")
	terminal._set_sound(false)
	terminal._set_motion(true)
	await process_frame
	check(terminal.audio_feedback.muted and terminal.floor_map.reduced_motion, "Accessibility switches apply immediately.")
	var prefs := ConfigFile.new()
	check(prefs.load(terminal.save_path) == OK and not prefs.get_value("settings", "sound", true) and prefs.get_value("settings", "reduced_motion", false), "Audio and motion choices persist.")
	terminal.options_dialog.hide()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(terminal.save_path))
	terminal.queue_free()
	await process_frame

	if failures == 0:
		print("Airport smoke checks passed.")
	quit(0 if failures == 0 else 1)
