extends RefCounted
## Deterministic airport simulation. Display and input live in terminal.gd.

const IDS := ["21", "38", "52", "67"]
const CITIES := ["Lakeview", "Coral Bay", "Cedar Port", "Moonhaven"]
const LIMIT := 95.0

class Flight:
	var id: int
	var phase := "inbound"
	var remaining := 0.0
	var seats := 0
	var boarded := 0
	var released := 0
	var next_passenger := 0.0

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
var bag_upgrade := false
var security_upgrade := false
var ended := false
var _bag_clock := 0.0
var _security_clock := 0.0
var _board_clock := 0.0

func start(level := 1, upgraded_bags := false, upgraded_security := false, gate_count := 2) -> void:
	shift = clampi(level, 1, 9999)
	bag_upgrade = upgraded_bags
	security_upgrade = upgraded_security
	gates.clear()
	gates.resize(clampi(gate_count, 2, max_gates))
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
	for i in range(4):
		var f := Flight.new(i, 5 + i % 2 + mini(shift - 1, 2))
		manifest.append(f)
		if i < 2:
			inbound.append(f)
	dock(0)
	dock(1)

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
	for i in range(2, manifest.size()):
		var f := manifest[i]
		if f.phase == "inbound" and not inbound.has(f) and elapsed >= 11.0 + (i - 2) * 15.0:
			inbound.push_back(f)

	for f in manifest:
		if f.phase == "done" or f.released >= f.seats:
			continue
		if elapsed < f.id * 4.0 or elapsed < f.next_passenger:
			continue
		if bags.size() + security.size() >= 8:
			continue
		f.next_passenger = elapsed + (1.35 if shift == 1 else 1.05)
		f.released += 1
		if (f.released + f.id + shift) % 3 != 0:
			bags.push_back(f.id)
		else:
			security.push_back(f.id)

	_bag_clock += dt
	_security_clock += dt
	_board_clock += dt
	var bag_time := (1.25 if worker == "bags" else 2.55) * (0.70 if bag_upgrade else 1.0)
	var security_time := (1.1 if worker == "security" else 2.05) * (0.70 if security_upgrade else 1.0)
	if _bag_clock >= bag_time:
		_bag_clock = 0.0
		if not bags.is_empty():
			var passenger: int = bags.pop_front()
			security.push_back(passenger)
	if _security_clock >= security_time:
		_security_clock = 0.0
		if not security.is_empty():
			var passenger: int = security.pop_front()
			ready.push_back(passenger)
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
					f.remaining = 3.0 if slot % 2 == 0 else 5.0
			"unloading":
				if f.remaining <= 0.0:
					f.phase = "boarding"
			"boarding":
				if board_now:
					for _seat in range(1 if slot % 2 == 0 else 2):
						if f.boarded < f.seats and ready.has(f.id):
							ready.erase(f.id)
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
	ended = flights_departed == manifest.size() or elapsed >= LIMIT
