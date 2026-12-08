extends RefCounted
## Deterministic airport simulation. Display and input live in terminal.gd.

signal passenger_moved(id: int, source: String, destination: String, gate: int)
signal vehicle_arriving(passengers: Array[int], travel: float)
signal train_arriving(passengers: Array[int], travel: float)

const Campaign = preload("res://src/airports.gd")
const IDS := ["21", "38", "52", "67"]

class Flight:
	var id: int
	var phase := "inbound"
	var remaining := 0.0
	var seats := 0
	var boarded := 0
	var released := 0
	var next_passenger := 0.0
	var arrived_off := 0

	func _init(key: int, capacity: int) -> void:
		id = key
		seats = capacity

var gates: Array[Flight] = [null, null]
var max_gates := 4
var inbound: Array[Flight] = []
var bags: Array[int] = []
var security: Array[int] = []
var ready: Array[int] = []
var manifest: Array[Flight] = []
var elapsed := 0.0
var cash := 0
var flights_departed := 0
var worker := "security"
var shift := 1
var profile := Campaign.stage(0)
var goal := 3
var time_limit := 100.0
var operations_scale := 1.0
var bag_upgrade := false
var security_upgrade := false
var ended := false
var _bag_clock := 0.0
var _security_clock := 0.0
var _board_clock := 0.0
var _entry: Array[Vector2i] = []
var _curb: Array[Vector2i] = []
var _curb_eta := 0.0
var _next_vehicle := 0.25
var _rail: Array[Vector2i] = []
var _rail_eta := 0.0
var _next_train := 0.0
var rail_interval := 0.0

func start(level := 1, upgraded_bags := false, upgraded_security := false, gate_count := 2) -> void:
	shift = clampi(level, 1, Campaign.STAGES.size())
	profile = Campaign.stage(shift - 1)
	goal = int(profile["goal"])
	time_limit = float(profile["duration"])
	rail_interval = float(profile.get("rail_interval", 0.0))
	_next_train = minf(13.0, rail_interval)
	_rail_eta = 0.0
	_rail.clear()
	max_gates = int(profile["max_gates"])
	operations_scale = 1.0 + (shift - 1) * 0.085
	bag_upgrade = upgraded_bags
	security_upgrade = upgraded_security
	gates.clear()
	gates.resize(clampi(gate_count, int(profile["start_gates"]), max_gates))
	inbound.clear()
	bags.clear()
	security.clear()
	ready.clear()
	manifest.clear()
	elapsed = 0.0
	cash = 0
	flights_departed = 0
	worker = "security"
	ended = false
	_bag_clock = 0.0
	_security_clock = 0.0
	_board_clock = 0.0
	_entry.clear()
	_curb.clear()
	_next_vehicle = 0.25
	_curb_eta = 0.0
	var initial := int(profile["start_gates"])
	for i in range(int(profile["flights"])):
		var f := Flight.new(i, int(profile["load"]) + i % 2)
		manifest.append(f)
		if i < initial:
			inbound.append(f)
	for i in range(initial):
		dock(i)

static func flight_label(id: int) -> String:
	return IDS[id] if id >= 0 and id < IDS.size() else str(70 + id)

func unl_seconds(slot: int) -> float:
	var weather_delay := 1.5 if shift in [5, 8] else 0.0
	return (3.0 if slot % 2 == 0 else 5.0) + weather_delay

func _arrival_seconds(id: int) -> float:
	var initial := int(profile["start_gates"])
	var index := id - initial
	var shift_gap := float(profile["spacing"])
	var pair_adjustment := shift_gap * -0.62 if shift in [3, 9] and index % 2 == 1 else 0.0
	return 10.0 + index * shift_gap + pair_adjustment

func set_worker(station: String) -> void:
	if not ended and station in ["bags", "security"]:
		worker = station

func count_open_gates() -> int:
	return gates.size()

func open_gate() -> bool:
	if gates.size() >= max_gates:
		return false
	gates.push_back(null)
	return true

func dock(slot: int) -> bool:
	if ended or slot < 0 or slot >= gates.size() or gates[slot] != null or inbound.is_empty():
		return false
	var f: Flight = inbound.pop_front()
	f.phase = "landing"
	f.remaining = 3.0
	gates[slot] = f
	return true

func step(dt: float) -> void:
	if ended:
		return
	dt = clampf(dt, 0.0, 0.25)
	elapsed += dt
	for i in range(int(profile["start_gates"]), manifest.size()):
		var f := manifest[i]
		if f.phase == "inbound" and not inbound.has(f) and elapsed >= _arrival_seconds(i):
			inbound.push_back(f)

	for f in manifest:
		if f.phase == "done" or f.released >= f.seats:
			continue
		if elapsed < f.id * 2.5 or elapsed < f.next_passenger:
			continue
		if bags.size() + security.size() + _entry.size() + _curb.size() + _rail.size() >= 11 + shift:
			continue
		f.next_passenger = elapsed + float(profile["wave"])
		f.released += 1
		var has_bag := (f.released + f.id + shift) % 4 < int(profile["bag_mix"])
		_entry.push_back(Vector2i(f.id, int(has_bag)))
	_update_rail()
	_update_curb()

	_bag_clock += dt
	_security_clock += dt
	_board_clock += dt
	var bag_time := (1.25 if worker == "bags" else 2.55) * (0.70 if bag_upgrade else 1.0) / operations_scale
	var security_time := (1.1 if worker == "security" else 2.05) * (0.70 if security_upgrade else 1.0) / operations_scale
	if _bag_clock >= bag_time:
		_bag_clock = 0.0
		if not bags.is_empty():
			var passenger: int = bags.pop_front()
			security.push_back(passenger)
			passenger_moved.emit(passenger, "bags", "security", -1)
	if _security_clock >= security_time:
		_security_clock = 0.0
		if not security.is_empty():
			var passenger: int = security.pop_front()
			ready.push_back(passenger)
			passenger_moved.emit(passenger, "security", "lounge", -1)
	var board_now := _board_clock >= 0.55
	if board_now:
		_board_clock = 0.0

	for slot in range(gates.size()):
		var f := gates[slot]
		if f == null:
			continue
		f.remaining -= dt
		match f.phase:
			"landing":
				if f.remaining <= 0.0:
					f.phase = "unloading"
					f.remaining = unl_seconds(slot)
			"unloading":
				var off_count := mini(f.seats, 5)
				var unload_fraction := 1.0 - clampf(f.remaining / unl_seconds(slot), 0.0, 1.0)
				while f.arrived_off < floori(unload_fraction * off_count):
					f.arrived_off += 1
					passenger_moved.emit(f.id, "arrival", "exit", slot)
				if f.remaining <= 0.0:
					f.phase = "boarding"
			"boarding":
				if board_now:
					for _seat in range(1 if slot % 2 == 0 else 2):
						if f.boarded < f.seats and ready.has(f.id):
							ready.erase(f.id)
							passenger_moved.emit(f.id, "lounge", "boarding", slot)
							f.boarded += 1
				if f.boarded >= f.seats:
					f.phase = "departing"
					f.remaining = 2.0
			"departing":
				if f.remaining <= 0.0:
					f.phase = "done"
					cash += 22 + f.seats * 3
					flights_departed += 1
					gates[slot] = null
	ended = flights_departed == manifest.size() or elapsed >= time_limit

func _update_curb() -> void:
	if not _curb.is_empty() and elapsed >= _curb_eta:
		for p in _curb:
			if p.y == 1:
				bags.append(p.x)
				passenger_moved.emit(p.x, "entry", "bags", -1)
			else:
				security.append(p.x)
				passenger_moved.emit(p.x, "entry", "security", -1)
		_curb.clear()
	if elapsed < _next_vehicle or not _curb.is_empty() or _entry.is_empty() or _reserving_for_train():
		return
	var batch_size := mini(_entry.size(), 4)
	var passengers: Array[int] = []
	for _i in range(batch_size):
		var p: Vector2i = _entry.pop_front()
		_curb.append(p)
		passengers.append(p.x)
	const TRAVEL := 1.35
	_curb_eta = elapsed + TRAVEL
	_next_vehicle = elapsed + 2.9
	vehicle_arriving.emit(passengers, TRAVEL)


func train_countdown() -> float:
	if rail_interval <= 0.0:
		return -1.0
	return maxf(0.0, (_rail_eta if not _rail.is_empty() else _next_train) - elapsed)

func _reserving_for_train() -> bool:
	return rail_interval > 0.0 and _rail.is_empty() and elapsed < _next_train and _next_train - elapsed <= 3.6 and _entry.size() <= 7

func _update_rail() -> void:
	if rail_interval <= 0.0:
		return
	if not _rail.is_empty() and elapsed >= _rail_eta:
		for p in _rail:
			if p.y == 1:
				bags.append(p.x)
				passenger_moved.emit(p.x, "rail", "bags", -1)
			else:
				security.append(p.x)
				passenger_moved.emit(p.x, "rail", "security", -1)
		_rail.clear()
	if elapsed < _next_train or not _rail.is_empty():
		return
	_next_train += rail_interval
	if _entry.is_empty():
		return
	var passengers: Array[int] = []
	for _i in range(mini(_entry.size(), 7)):
		var p: Vector2i = _entry.pop_front()
		_rail.append(p)
		passengers.append(p.x)
	const TRAVEL := 1.8
	_rail_eta = elapsed + TRAVEL
	train_arriving.emit(passengers, TRAVEL)
