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
	var arrive_at := 0.0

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
var operations_scale := 1.0
const MAX_STATION_LEVEL := 5
var bag_level := 0
var security_level := 0
# Optional view barriers so the pure simulation remains deterministic without a map.
var boarding_pending: Callable
var station_front_present: Callable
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
var _next_flight_id := 0
var _next_arrival := 0.0
var rail_interval := 0.0

func start(level := 1, upgraded_bags: Variant = 0, upgraded_security: Variant = 0, gate_count := 2) -> void:
	shift = clampi(level, 1, Campaign.STAGES.size())
	profile = Campaign.stage(shift - 1)
	goal = int(profile["goal"])
	rail_interval = float(profile.get("rail_interval", 0.0))
	_next_train = minf(13.0, rail_interval)
	_rail_eta = 0.0
	_rail.clear()
	max_gates = int(profile["max_gates"])
	operations_scale = 1.0 + (shift - 1) * 0.085
	bag_level = clampi(int(upgraded_bags), 0, MAX_STATION_LEVEL)
	security_level = clampi(int(upgraded_security), 0, MAX_STATION_LEVEL)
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
	_bag_clock = 0.0
	_security_clock = 0.0
	_board_clock = 0.0
	_entry.clear()
	_curb.clear()
	_next_vehicle = 0.25
	_curb_eta = 0.0
	var initial := int(profile["start_gates"])
	for i in range(int(profile["flights"])):
		var f := _make_flight(i, 0.0 if i < initial else _arrival_seconds(i), i * 2.5)
		if i < initial:
			inbound.append(f)
	_next_flight_id = manifest.size()
	_next_arrival = _arrival_seconds(_next_flight_id - 1) + float(profile["spacing"])
	_dock_waiting()

static func flight_label(id: int) -> String:
	return IDS[id] if id >= 0 and id < IDS.size() else str(70 + id)

func unl_seconds(slot: int) -> float:
	var weather_delay := 1.5 if shift in [5, 8] else 0.0
	return (3.0 if slot % 2 == 0 else 5.0) + weather_delay

func _make_flight(id: int, arrive_at: float, first_passenger_at: float) -> Flight:
	var f := Flight.new(id, int(profile["load"]) + id % 2)
	f.arrive_at = arrive_at
	f.next_passenger = first_passenger_at
	manifest.append(f)
	return f

func _schedule_next_flight() -> void:
	var arrival := maxf(elapsed + 2.0, _next_arrival)
	_make_flight(_next_flight_id, arrival, maxf(elapsed, arrival - 6.0))
	_next_flight_id += 1
	_next_arrival = arrival + float(profile["spacing"])

func _arrival_seconds(id: int) -> float:
	var initial := int(profile["start_gates"])
	var index := id - initial
	var shift_gap := float(profile["spacing"])
	var pair_adjustment := shift_gap * -0.62 if shift in [3, 9] and index % 2 == 1 else 0.0
	return 10.0 + index * shift_gap + pair_adjustment

func set_worker(station: String) -> void:
	if station in ["bags", "security"]:
		worker = station

func count_open_gates() -> int:
	return gates.size()

func open_gate() -> bool:
	if gates.size() >= max_gates:
		return false
	gates.push_back(null)
	_dock_waiting()
	return true

func dock(slot: int) -> bool:
	if slot < 0 or slot >= gates.size() or gates[slot] != null or inbound.is_empty():
		return false
	var f: Flight = inbound.pop_front()
	f.phase = "landing"
	f.remaining = 3.0
	gates[slot] = f
	return true

func _dock_waiting() -> void:
	for slot in range(gates.size()):
		if inbound.is_empty():
			break
		if gates[slot] == null:
			dock(slot)

func station_level(station: String) -> int:
	return bag_level if station == "bags" else security_level

func station_duration(station: String, level_offset := 0) -> float:
	var base := 2.75 if station == "bags" else 2.35
	var staffing := 0.72 if worker == station else 1.0
	var upgrades := pow(0.84, clampi(station_level(station) + level_offset, 0, MAX_STATION_LEVEL))
	return base * staffing * upgrades / operations_scale

func station_progress(station: String) -> float:
	return _bag_clock if station == "bags" else _security_clock

func upgrade_station(station: String) -> bool:
	if station not in ["bags", "security"] or station_level(station) >= MAX_STATION_LEVEL:
		return false
	if station == "bags":
		bag_level += 1
	else:
		security_level += 1
	return true

func _service_station(station: String, queue: Array[int], next_queue: Array[int], destination: String, progress: float, dt: float) -> float:
	if queue.is_empty():
		return 0.0
	if station_front_present.is_valid() and not station_front_present.call(station, queue[0]):
		return 0.0
	# Time belongs to the person at the counter, not a global phase while empty.
	progress += dt / station_duration(station)
	if progress >= 0.999999:
		var passenger: int = queue.pop_front()
		next_queue.push_back(passenger)
		passenger_moved.emit(passenger, station, destination, -1)
		return 0.0
	return progress

func step(dt: float) -> void:
	dt = clampf(dt, 0.0, 0.25)
	elapsed += dt
	for f in manifest:
		if f.phase == "inbound" and not inbound.has(f) and elapsed >= f.arrive_at:
			inbound.push_back(f)
	_dock_waiting()

	for f in manifest:
		if f.phase == "done" or f.released >= f.seats:
			continue
		if elapsed < f.next_passenger:
			continue
		if bags.size() + security.size() + _entry.size() + _curb.size() + _rail.size() >= 11 + shift:
			continue
		f.next_passenger = elapsed + float(profile["wave"])
		f.released += 1
		var has_bag := (f.released + f.id + shift) % 4 < int(profile["bag_mix"])
		_entry.push_back(Vector2i(f.id, int(has_bag)))
	_update_rail()
	_update_curb()

	# Process downstream first so a bag drop completion never counts as time
	# already spent at security in the same frame.
	_security_clock = _service_station("security", security, ready, "lounge", _security_clock, dt)
	_bag_clock = _service_station("bags", bags, security, "security", _bag_clock, dt)
	_board_clock += dt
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
				if f.boarded >= f.seats and (not boarding_pending.is_valid() or not boarding_pending.call(f.id)):
					f.phase = "departing"
					f.remaining = 2.0
			"departing":
				if f.remaining <= 0.0:
					f.phase = "done"
					cash += 22 + f.seats * 3
					flights_departed += 1
					gates[slot] = null
					manifest.erase(f)
					_schedule_next_flight()
	_dock_waiting()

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
