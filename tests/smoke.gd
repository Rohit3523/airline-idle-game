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

	sim.start()
	for _i in range(ceili(sim.time_limit) * 20):
		for g in range(2):
			if sim.gates[g] == null:
				sim.dock(g)
		sim.set_worker("bags" if sim.bags.size() > sim.security.size() else "security")
		sim.step(0.05)
		if sim.ended:
			break
	check(sim.flights_departed == 4, "A balanced first shift must be winnable.")
	check(sim.cash == 142, "A departure must settle each flight reward once.")
	check(not sim.dock(0), "An ended shift rejects a new inbound flight.")
	advance(sim, 10)
	check(sim.cash == 142, "An ended shift must not pay extra rewards.")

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
		sim.start(stage, false, false)
		for _i in range(ceili(sim.time_limit) * 20):
			for g in range(sim.gates.size()):
				if sim.gates[g] == null:
					sim.dock(g)
			sim.set_worker("bags" if sim.bags.size() > sim.security.size() else "security")
			sim.step(0.05)
			if sim.ended:
				break
		print("%02d: %s - %d/%d departed, target %d" % [stage, sim.profile["name"], sim.flights_departed, sim.manifest.size(), sim.goal])
		check(sim.flights_departed >= sim.goal, "Airport %d must be clearable with its starting gates and no upgrades." % stage)
	check(sim.manifest.size() == 12 and sim.gates.size() == 4 and sim.max_gates == 6, "The finale is the busiest, with six possible gates.")

	var terminal: Control = preload("res://src/terminal.tscn").instantiate()
	terminal.save_path = "user://smoke-%d.cfg" % Time.get_ticks_usec()
	root.add_child(terminal)
	var tall: Dictionary = terminal.layout_for(Vector2(480, 1066), 28, 22)
	check(is_equal_approx(float(tall["extra"]), 216.0), "Tall phones extend the terminal and reserve safe areas.")
	check(is_equal_approx(float(tall["top"]) + float(tall["extra"]) + 777.0, 1021.0), "Bottom controls stay above the tall phone inset.")
	var standard: Dictionary = terminal.layout_for(Vector2(480, 800))
	check(is_zero_approx(float(standard["extra"])), "The original viewport baseline stays aligned.")
	await process_frame
	check(terminal.buttons.size() == 14 and terminal.paused, "Mobile controls mount and wait for the player.")
	var start_button: Button = terminal.buttons["next"]
	start_button.pressed.emit()
	check(not terminal.paused, "Start responds to the player button.")
	var staff_button: Button = terminal.buttons["bags"]
	staff_button.pressed.emit()
	check(terminal.game.worker == "bags", "Staff control moves the floater.")
	terminal.game.cash = 24
	var shop_button: Button = terminal.buttons["shop"]
	shop_button.pressed.emit()
	check(terminal.gate_count == 3 and terminal.game.gates.size() == 3, "The first airport can unlock a third gate before shift end.")
	check(terminal.selected_gate == 2 and terminal.buttons["gate2"].visible, "Opening a gate selects it and exposes its named control.")
	terminal.game.inbound.append(terminal.game.manifest[2])
	terminal.buttons["gate0"].pressed.emit()
	check(terminal.selected_gate == 0 and terminal.buttons["dock"].disabled, "An occupied gate cannot receive an incoming aircraft.")
	terminal.buttons["gate2"].pressed.emit()
	check(terminal.buttons["dock"].text.contains("Gate C"), "The dock action identifies the selected gate.")
	terminal.buttons["dock"].pressed.emit()
	check(terminal.game.gates[2] == terminal.game.manifest[2], "The plane docks only at the explicitly selected gate.")

	check(terminal.game.cash == 0 and terminal.gate_page == 1, "Gate purchase costs credits and reveals the new gate.")
	shop_button.pressed.emit()
	check(terminal.gate_count == 3, "The first airport caps the gate count at three.")
	terminal.game.ended = true
	terminal.game.flights_departed = terminal.game.goal
	await process_frame
	check(terminal.unlocked == 2 and terminal.record["1"] == terminal.game.goal, "Clearing an airport persists the score and unlocks the next route.")
	start_button.pressed.emit()
	check(terminal.level == 2 and terminal.gate_count == 2, "A new airport has independent gate capacity.")
	terminal.paused = true
	var routes_button: Button = terminal.buttons["routes"]
	routes_button.pressed.emit()
	check(terminal.routes_list != null and terminal.routes_list.item_count == 10, "Routes screen exposes all ten airports.")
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
