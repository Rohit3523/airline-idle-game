extends Control
## A cutaway terminal, driven by simulation events rather than cosmetic loops.

const INK := Color("#243849")
const STONE := Color("#fff3d8")
const WALL := Color("#f7e4bc")
const APRON := Color("#bed3cc")
const ROUTE := Color("#a9b4a1")
const ROAD := Color("#586f7c")
# Ramp, wall finish, room lining. Flight marks never change with the theme.
const PALETTES := [
	["#bed3cc", "#fff3d8", "#f7e4bc"],
	["#afcbd4", "#fcf1da", "#eadaba"],
	["#e0b9a4", "#fff1db", "#f5d1aa"],
	["#adc5ae", "#f2f3cd", "#dbe4b8"],
	["#c4d3dc", "#eaf3f4", "#d5e1ea"],
	["#afd9d1", "#fff3d7", "#e3e5bc"],
	["#c5b5ad", "#f8e6d3", "#edcdb3"],
	["#cbdce7", "#f8f8ee", "#dcebf2"],
	["#c3b8d1", "#f5ebed", "#e4d5ed"],
	["#d3c2a1", "#fff1d8", "#ecdbb0"],
]
const COLORS := [Color("#08699a"), Color("#be4938"), Color("#6c40a9"), Color("#805713"), Color("#006c4c"), Color("#a03479")]
const ENTRY := Vector2(124, 335)
const EXIT := Vector2(391, 334)
# Shared floor centerlines: paths and paint are built from the same landmarks.
const CONCOURSE_Y := 305.0
const CURB_DOOR := Vector2(124, 360)
const RAIL_DOOR := Vector2(414, 281)
const RAIL_WALK := Vector2(373, 281)
const BAG_ENDCAP_X := 165.0
const SECURITY_ENDCAP_X := 365.0
const SCANNER_X := 296.0
const SCANNER_EXIT := Vector2(SCANNER_X, 196)
const LOUNGE_AISLE_X := 218.0
const LOUNGE_DOOR := Vector2(LOUNGE_AISLE_X, 196)
const GATE_HALL_Y := 124.0
const ARRIVALS_HALL_Y := 104.0
const PLANE_DOOR_Y := 48.0
const GATE_DOOR_Y := 100.0
const LANE_INK := Color("#a7c4bf")

var sim
var page := 0
var frozen := true
var reduced_motion := false
# A flight color is not a passenger ID. Within each flight/station the simulation
# processes passengers FIFO, so each transfer can reuse one visual identity.
var _people: Dictionary = {}
var _logical_queues: Dictionary = {}
var _spots: Dictionary = {"bags": {}, "security": {}, "lounge": {}}
var _next_person := 0
var _entry_delay: Dictionary = {}
var _vehicles: Array[Dictionary] = []
var _trains: Array[Dictionary] = []
var _styles: Dictionary = {}
var _font: Font = ThemeDB.fallback_font

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

func clear_motion() -> void:
	_trains.clear()
	_people.clear()
	_logical_queues.clear()
	_entry_delay.clear()
	for occupied: Dictionary in _spots.values():
		occupied.clear()
	_next_person = 0
	_vehicles.clear()
	queue_redraw()

func _process(delta: float) -> void:
	if reduced_motion:
		_advance_people(0.0)
	elif not frozen:
		_advance_people(delta)
	if not frozen:
		for i in range(_vehicles.size() - 1, -1, -1):
			_vehicles[i]["age"] += delta
			if _vehicles[i]["age"] > float(_vehicles[i]["travel"]) + 1.8:
				_vehicles.remove_at(i)
		for i in range(_trains.size() - 1, -1, -1):
			_trains[i]["age"] += delta
			if _trains[i]["age"] >= float(_trains[i]["travel"]) + 2.0:
				_trains.remove_at(i)
	queue_redraw()

func train_arriving(passengers: Array[int], travel: float) -> void:
	if reduced_motion:
		return
	_trains.append({"age": 0.0, "travel": travel, "size": passengers.size()})

func vehicle_arriving(passengers: Array[int], travel: float) -> void:
	if reduced_motion:
		return
	_vehicles.append({"age": 0.0, "travel": travel, "size": passengers.size()})

func passenger_moved(id: int, source: String, destination: String, gate: int) -> void:
	if source in ["entry", "rail", "arrival"]:
		var uid := _next_person
		_next_person += 1
		_people[uid] = {"id": id, "moves": [], "leg": {}, "station": "", "spot": -1,
			"position": Vector2.ZERO, "dwell": 0.0, "delay": float(_entry_delay.get(source, 0.0))}
		# The model may unload a whole vehicle in one tick; space people at its door.
		_entry_delay[source] = minf(float(_people[uid]["delay"]) + 0.075, 1.2)
		_enqueue_move(uid, source, destination, gate)
	else:
		var key := Vector2i(id, _station_index(source))
		var line: Array = _logical_queues.get(key, [])
		if not line.is_empty():
			var uid: int = line.pop_front()
			if line.is_empty():
				_logical_queues.erase(key)
			_enqueue_move(uid, source, destination, gate)

## Called by the shift before a full flight can begin its departure animation.
## An event is pending from its dispatch until the traveler reaches the bridge end.
func has_pending_boarding(flight_id: int) -> bool:
	for p: Dictionary in _people.values():
		if int(p["id"]) != flight_id:
			continue
		var active: Dictionary = p["leg"]
		if active.get("destination", "") == "boarding":
			return true
		for queued: Dictionary in p["moves"]:
			if queued["destination"] == "boarding":
				return true
	return false

## Model service may only select the first matching passenger when visually parked.
func station_front_present(station: String, flight_id: int) -> bool:
	var line: Array = _logical_queues.get(Vector2i(flight_id, _station_index(station)), [])
	if line.is_empty():
		return false
	var p: Dictionary = _people.get(int(line.front()), {})
	return p.get("station", "") == station and not station.is_empty()

func _station_index(station: String) -> int:
	return ["bags", "security", "lounge"].find(station)

func _enqueue_move(uid: int, source: String, destination: String, gate: int) -> void:
	var p: Dictionary = _people[uid]
	p["moves"].append({"source": source, "destination": destination, "gate": gate})
	var station := _station_index(destination)
	if station >= 0:
		var key := Vector2i(int(p["id"]), station)
		if not _logical_queues.has(key):
			_logical_queues[key] = []
		_logical_queues[key].append(uid)

func _reserve_spot(station: String, uid: int) -> int:
	var occupied: Dictionary = _spots[station]
	var slot := 0
	while occupied.has(slot):
		slot += 1
	occupied[slot] = uid
	return slot

func _seat_rect(slot: int) -> Rect2:
	var column := slot % 8
	return Rect2(136 + column * 17 + (18 if column >= 4 else 0), 149 + (slot >> 3) * 19, 14, 13 * _sprite_ratio())

func _station_spot(station: String, slot: int) -> Vector2:
	match station:
		"bags":
			return Vector2(43 + (slot % 7) * 15, 271 + mini(floori(slot / 7.0), 1) * 12)
		"security":
			return Vector2(252 + (slot % 7) * 15, 247 + mini(floori(slot / 7.0), 1) * 13)
		"lounge":
			if slot >= 16:
				return Vector2(129 + ((slot - 16) % 13) * 14, 185)
			return _seat_rect(slot).position + Vector2(7, 8 * _sprite_ratio())
	return Vector2.ZERO

func _seat_aisle_y(slot: int) -> float:
	return 165.5 if slot < 8 else (183.5 if slot < 16 else 191.5)

func _queue_approach(station: String, end: Vector2) -> Array[Vector2]:
	var entry_x := BAG_ENDCAP_X if station == "bags" else SECURITY_ENDCAP_X
	return [Vector2(entry_x, CONCOURSE_Y), Vector2(entry_x, end.y), end]

func _start_leg(uid: int, p: Dictionary) -> void:
	var move: Dictionary = p["moves"].pop_front()
	var source: String = move["source"]
	var destination: String = move["destination"]
	var gate: int = move["gate"]
	var x := gate_x(gate)
	var path: Array[Vector2] = []
	var start: Vector2 = p["position"]
	var previous_station: String = p["station"]
	var previous_spot: int = p["spot"]
	if not previous_station.is_empty():
		_spots[previous_station].erase(int(p["spot"]))
	p["station"] = ""
	p["spot"] = -1
	var slot := -1
	var end := Vector2.ZERO
	if _spots.has(destination):
		slot = _reserve_spot(destination, uid)
		end = _station_spot(destination, slot)
	match [source, destination]:
		["rail", "bags"], ["rail", "security"]:
			path = [RAIL_DOOR, RAIL_WALK, Vector2(RAIL_WALK.x, CONCOURSE_Y)]
			path.append_array(_queue_approach(destination, end))
		["entry", "bags"], ["entry", "security"]:
			path = [CURB_DOOR, ENTRY, Vector2(ENTRY.x, CONCOURSE_Y)]
			path.append_array(_queue_approach(destination, end))
		["bags", "security"]:
			path = [start, Vector2(BAG_ENDCAP_X, start.y), Vector2(BAG_ENDCAP_X, CONCOURSE_Y)]
			path.append_array(_queue_approach(destination, end))
		["security", "lounge"]:
			var aisle_y := _seat_aisle_y(slot)
			path = [start, Vector2(SCANNER_X, start.y), SCANNER_EXIT, LOUNGE_DOOR,
				Vector2(LOUNGE_AISLE_X, aisle_y), Vector2(end.x, aisle_y), end]
		["lounge", "boarding"]:
			var aisle_y := _seat_aisle_y(previous_spot)
			path = [start, Vector2(start.x, aisle_y), Vector2(LOUNGE_AISLE_X, aisle_y),
				Vector2(LOUNGE_AISLE_X, GATE_HALL_Y), Vector2(x, GATE_HALL_Y), Vector2(x, GATE_DOOR_Y),
				Vector2(x, PLANE_DOOR_Y)]
		["arrival", "exit"]:
			path = [Vector2(x, PLANE_DOOR_Y), Vector2(x, ARRIVALS_HALL_Y),
				Vector2(EXIT.x, ARRIVALS_HALL_Y), EXIT]
	if path.size() < 2:
		return
	var length := 0.0
	for i in range(path.size() - 1):
		length += path[i].distance_to(path[i + 1])
	var shared_progress := 0.0
	if destination == "boarding":
		for i in range(3):
			shared_progress += path[i].distance_to(path[i + 1])
	elif source == "arrival":
		shared_progress = path[0].distance_to(path[1])
	p["leg"] = {"points": path, "length": length, "age": 0.0,
		"duration": clampf(length / 185.0, 0.25, 2.0), "gate": gate,
		"arriving": source == "arrival", "destination": destination, "spot": slot,
		"shared_progress": shared_progress}

func _advance_people(delta: float) -> void:
	for source in _entry_delay.keys():
		_entry_delay[source] = maxf(0.0, float(_entry_delay[source]) - delta)
	for uid: int in _people.keys():
		var p: Dictionary = _people[uid]
		var remaining := delta
		var delay := float(p["delay"])
		if not reduced_motion and delay > remaining:
			p["delay"] = delay - remaining
			continue
		remaining = maxf(0.0, remaining - delay)
		p["delay"] = 0.0
		while true:
			var dwell := float(p["dwell"])
			if not reduced_motion and remaining < dwell:
				p["dwell"] = dwell - remaining
				break
			remaining = maxf(0.0, remaining - dwell)
			p["dwell"] = 0.0
			if p["leg"].is_empty():
				if p["moves"].is_empty():
					break
				_start_leg(uid, p)
			var leg: Dictionary = p["leg"]
			if leg.is_empty():
				break
			var needed := float(leg["duration"]) - float(leg["age"])
			if not reduced_motion and remaining < needed:
				leg["age"] = float(leg["age"]) + remaining
				break
			remaining = maxf(0.0, remaining - needed)
			p["leg"] = {}
			if int(leg["spot"]) < 0:
				_people.erase(uid)
				break
			p["station"] = leg["destination"]
			p["spot"] = leg["spot"]
			p["position"] = leg["points"].back()
			p["dwell"] = 0.16 if p["station"] == "lounge" else 0.0

func gate_x(gate: int) -> float:
	return 102.0 if posmod(gate, 2) == 0 else 327.0

func colour(id: int) -> Color:
	return COLORS[posmod(id, COLORS.size())]

func tile(rect: Rect2, fill: Color, radius := 8) -> void:
	var key := str(fill, "/", radius)
	if not _styles.has(key):
		var style := StyleBoxFlat.new()
		style.bg_color = fill
		style.set_corner_radius_all(radius)
		_styles[key] = style
	draw_style_box(_styles[key], rect)

func _sprite_ratio() -> float:
	return clampf(scale.x / maxf(scale.y, 0.01), 0.44, 1.4)

func caption(pos: Vector2, value: String, px := 12, colour_override := INK) -> void:
	draw_set_transform(pos, 0.0, Vector2(1.0, _sprite_ratio()))
	draw_string(_font, Vector2.ZERO, value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, colour_override)
	draw_set_transform(Vector2.ZERO)

func route(points: Array[Vector2], color: Color, width := 4.0) -> void:
	draw_polyline(PackedVector2Array(points), color, maxf(1.2, width * sqrt(_sprite_ratio())), true)

func mark(at: Vector2, id: int, r := 4.5) -> void:
	var fill := colour(id)
	draw_set_transform(at, 0.0, Vector2(1.0, _sprite_ratio()))
	at = Vector2.ZERO
	match posmod(id, 4):
		0:
			draw_colored_polygon(PackedVector2Array([at + Vector2(0,-r), at + Vector2(r,r), at + Vector2(-r,r)]), fill)
		1:
			draw_circle(at, r, fill, true, -1, true)
		2:
			draw_rect(Rect2(at - Vector2.ONE * r, Vector2.ONE * r * 2), fill)
		3:
			draw_colored_polygon(PackedVector2Array([at + Vector2(0,-r), at + Vector2(r,0), at + Vector2(0,r), at + Vector2(-r,0)]), fill)

	draw_set_transform(Vector2.ZERO)

func _plane(pos: Vector2, body: Color) -> void:
	# Original cutaway illustration: separate wings, turbines, fuselage, and livery.
	var wings := PackedVector2Array([Vector2(-7,-9), Vector2(-53,10), Vector2(-52,17),
		Vector2(-8,10), Vector2(8,10), Vector2(52,17), Vector2(53,10), Vector2(7,-9)])
	var tail := PackedVector2Array([Vector2(-5,20), Vector2(-23,29), Vector2(-23,34),
		Vector2(-5,31), Vector2(5,31), Vector2(23,34), Vector2(23,29), Vector2(5,20)])
	var cabin := PackedVector2Array([Vector2(0,-42), Vector2(5,-39), Vector2(8,-33),
		Vector2(9,-25), Vector2(8,10), Vector2(5,29), Vector2(2,38), Vector2(-2,38),
		Vector2(-5,29), Vector2(-8,10), Vector2(-9,-25), Vector2(-8,-33), Vector2(-5,-39)])
	var ratio := Vector2(1.0, _sprite_ratio())
	var border := Color("#527382")
	draw_set_transform(pos + Vector2(3, 4), 0.0, ratio)
	for layer in [wings, tail, cabin]:
		draw_colored_polygon(layer, Color("#20374538"))
	draw_set_transform(pos, 0.0, ratio)
	for layer in [wings, tail, cabin]:
		draw_colored_polygon(layer, Color("#cadce1") if layer == wings else (body if layer == tail else Color("#f5fbfc")))
		var contour: PackedVector2Array = layer.duplicate()
		contour.append(layer[0])
		draw_polyline(contour, border, 1.2, true)
	for side in [-1, 1]:
		tile(Rect2(side * 22.0 - 4.8, -4, 9.6, 16), border, 3)
		tile(Rect2(side * 22.0 - 3.5, -4, 7, 13), body, 3)
		draw_line(Vector2(side * 6.2, -20), Vector2(side * 5.4, 20), body, 1.5, true)
		for row in range(6):
			draw_circle(Vector2(side * 4.2, -17 + row * 5.7), 0.95, border, true, -1, true)
	draw_polyline(PackedVector2Array([Vector2(-5,-29), Vector2(0,-32), Vector2(5,-29)]), border, 3.0, true)
	draw_line(Vector2(0, 19), Vector2(0, 34), body, 3.0, true)
	draw_set_transform(Vector2.ZERO)

func _room(bounds: Rect2, accent: Color) -> void:
	tile(bounds.grow(1), accent.darkened(0.22), 9)
	tile(bounds, Color("#f6fcfb").lerp(accent, 0.23), 8)
	tile(Rect2(bounds.position + Vector2(8, 6), Vector2(3, 10)), accent.darkened(0.2), 2)

func _gate(world_slot: int) -> void:
	var x := gate_x(world_slot)
	var active: bool = world_slot < sim.gates.size()
	var flight = sim.gates[world_slot] if active else null
	var stand := Rect2(x - 78, 23, 156, 57)
	tile(stand, Color("#d8e8e8"), 10)
	for mark_y in [29.0, 73.0]:
		draw_dashed_line(Vector2(x - 63, mark_y), Vector2(x + 63, mark_y), Color("#fbf2d3"), 1.2, 7.0, true, true)
	draw_line(Vector2(x, PLANE_DOOR_Y), Vector2(x, GATE_DOOR_Y), Color("#839ea9"), 13, true)
	draw_line(Vector2(x, PLANE_DOOR_Y), Vector2(x, GATE_DOOR_Y), Color("#eef6f6"), 9, true)
	tile(Rect2(x - 26, 77, 52, 20), Color("#e6f7f5") if active else Color("#dddeda"), 5)
	caption(Vector2(x - 19, 91), "GATE " + String.chr(65 + world_slot), 11)
	if active:
		_podium(Vector2(x + 29, 113))
	if flight == null:
		if not active:
			caption(Vector2(x - 18, 50), "Locked", 11, INK.lightened(0.14))
		return
	var slide := 0.0
	if flight.phase == "landing":
		slide = clampf(float(flight.remaining) * -8.0, -24.0, 0.0)
	elif flight.phase == "departing":
		slide = (2.0 - float(flight.remaining)) * -22.0
	_plane(Vector2(x, 48 if reduced_motion else 48 + slide), colour(flight.id))
	tile(Rect2(x + 59, 46, 42, 24), Color("#eef7f7"), 4)
	mark(Vector2(x + 65, 52), flight.id, 3.1)
	caption(Vector2(x + 71, 55), sim.flight_label(flight.id), 10)
	caption(Vector2(x + 69, 63), "%d/%d" % [flight.boarded, flight.seats], 9)

func _draw() -> void:
	if sim == null:
		return
	var palette: Array = PALETTES[clampi(int(sim.shift) - 1, 0, PALETTES.size() - 1)]
	tile(Rect2(0, 0, 436, 380), Color("#c5dfe5").lerp(Color(palette[0]), 0.35), 15)
	_draw_region(int(sim.shift))
	tile(Rect2(8, 84, 421, 253), Color("#9fbbc1"), 13)
	tile(Rect2(7, 82, 422, 253), Color("#adc7ca"), 13)
	tile(Rect2(9, 84, 418, 249), Color("#f9fcf7").lerp(Color(palette[1]), 0.14), 12)
	for y in range(115, 332, 12):
		draw_line(Vector2(15, y), Vector2(421, y), Color("#c3d4ce36"), 0.55)
	for x in range(16, 425, 24):
		draw_line(Vector2(x, 114), Vector2(x, 329), Color("#c3d4ce36"), 0.55)
	tile(Rect2(14, 94, 408, 19), Color("#e7f0ec"), 6)
	route([Vector2(22, ARRIVALS_HALL_Y), Vector2(EXIT.x, ARRIVALS_HALL_Y), EXIT], Color("#80b3bc"), 4)
	caption(Vector2(20, 108), "ARRIVALS →", 10)
	_room(Rect2(119, 129, 197, 63), Color("#96c4bb"))
	_room(Rect2(27, 222, 132, 72), Color("#b3c9b1"))
	_room(Rect2(241, 196, 122, 78), Color("#9fbac8"))
	_draw_walking_lanes()
	caption(Vector2(135, 141), "LOUNGE", 12)
	caption(Vector2(43, 238), "CHECK-IN", 12)
	caption(Vector2(255, 208), "SECURITY", 10)
	_draw_facilities()
	_draw_seats()
	var staff := Vector2(139,241) if str(sim.worker) == "bags" else Vector2(345,216)
	draw_circle(staff, 5, Color("#07816f"), true, -1, true)
	for i in range(2):
		_gate(page * 2 + i)
	for i in range(sim.gates.size()):
		var f = sim.gates[i]
		draw_circle(Vector2(191 + i * 12, 12), 4, Color("#f6f4df") if f == null else colour(f.id))
	caption(Vector2(323, 15), str(sim.profile["weather"]).to_upper(), 10)
	for pos in [Vector2(32, 193), Vector2(375, 151), Vector2(358, 291), Vector2(174, 315)]:
		tile(Rect2(pos.x - 5, pos.y + 2, 10, 6), Color("#919790"), 2)
		draw_circle(pos, 7, Color("#518477"), true, -1, true)
		draw_circle(pos - Vector2(3, 3), 4.5, Color("#91b9a1"), true, -1, true)
	tile(Rect2(103,326,42,12), Color("#87c6c4"), 3)
	tile(Rect2(373,326,36,12), Color("#94c8d1"), 3)
	caption(Vector2(102, 322), "ENTRY", 10)
	caption(Vector2(374, 322), "EXIT", 10)
	tile(Rect2(0, 341, 436, 37), ROAD, 5)
	for i in range(13):
		var lane_x := 10.0 + i * 34.0
		if absf(lane_x - ENTRY.x) > 29.0:
			draw_line(Vector2(lane_x, 359), Vector2(lane_x + 15, 359), Color("#d9e7e9"), 1.1)
	for stripe in range(5):
		tile(Rect2(113, 343 + stripe * 4, 22, 1.5), Color("#e2eff0"), 0)
	caption(Vector2(158, 351), "PASSENGER DROP-OFF", 9, Color("#e5eff1"))
	if sim.rail_interval > 0:
		_draw_rail()
	for trip in _vehicles:
		_draw_vehicle(trip)
	var overflow := {"bags": 0, "security": 0, "lounge": 0}
	for p: Dictionary in _people.values():
		var leg: Dictionary = p["leg"]
		if not leg.is_empty():
			if _visible_on_page(leg):
				_draw_walker(leg, int(p["id"]))
		elif not str(p["station"]).is_empty():
			var station: String = p["station"]
			var limit := 29 if station == "lounge" else 14
			if int(p["spot"]) < limit:
				mark(p["position"], int(p["id"]), 4.1)
			else:
				overflow[station] += 1
	_draw_station_service("bags", sim.bags)
	_draw_station_service("security", sim.security)
	if overflow["bags"] > 0:
		caption(Vector2(117, 292), "+%d" % overflow["bags"], 10)
	if overflow["security"] > 0:
		caption(Vector2(328, 270), "+%d" % overflow["security"], 10)
	if overflow["lounge"] > 0:
		caption(Vector2(274, 141), "+%d" % overflow["lounge"], 10)

func _draw_station_service(station: String, queue: Array[int]) -> void:
	if queue.is_empty():
		return
	var progress: float = sim.station_progress(station)
	if progress <= 0.0:
		return
	var line: Array = _logical_queues.get(Vector2i(queue[0], _station_index(station)), [])
	if line.is_empty():
		return
	var person: Dictionary = _people.get(int(line.front()), {})
	if person.get("station", "") != station or int(person.get("spot", -1)) >= 14:
		return
	draw_set_transform(person["position"], 0.0, Vector2(1.0, _sprite_ratio()))
	draw_arc(Vector2.ZERO, 6.6, -PI / 2.0, -PI / 2.0 + TAU, 24, Color("#ecede4"), 2, true)
	draw_arc(Vector2.ZERO, 6.6, -PI / 2.0, -PI / 2.0 + TAU * progress, 24, Color("#31775f"), 2, true)
	draw_set_transform(Vector2.ZERO)

func _draw_walking_lanes() -> void:
	route([CURB_DOOR, Vector2(ENTRY.x, CONCOURSE_Y)], LANE_INK, 5)
	route([Vector2(43, CONCOURSE_Y), Vector2(RAIL_WALK.x, CONCOURSE_Y)], LANE_INK, 5)
	for row_y in [271.0, 283.0]:
		route([Vector2(43, row_y), Vector2(BAG_ENDCAP_X, row_y)], LANE_INK, 3)
	for row_y in [247.0, 260.0]:
		route([Vector2(252, row_y), Vector2(SECURITY_ENDCAP_X, row_y)], LANE_INK, 3)
	route([Vector2(SECURITY_ENDCAP_X, 247), Vector2(SECURITY_ENDCAP_X, CONCOURSE_Y)], LANE_INK, 4)
	route([Vector2(BAG_ENDCAP_X, 271), Vector2(BAG_ENDCAP_X, CONCOURSE_Y)], LANE_INK, 5)
	if sim.rail_interval > 0:
		route([RAIL_DOOR, RAIL_WALK, Vector2(RAIL_WALK.x, CONCOURSE_Y)], LANE_INK, 5)
	route([Vector2(SCANNER_X, 260), SCANNER_EXIT, LOUNGE_DOOR,
		Vector2(LOUNGE_AISLE_X, GATE_HALL_Y)], LANE_INK, 5)
	for row in range(3):
		var aisle_y := _seat_aisle_y(row * 8)
		route([Vector2(143, aisle_y), Vector2(280, aisle_y)], LANE_INK, 3)
	for gate in [gate_x(0), gate_x(1)]:
		route([Vector2(gate, GATE_DOOR_Y), Vector2(gate, GATE_HALL_Y),
			Vector2(LOUNGE_AISLE_X, GATE_HALL_Y)], LANE_INK, 5)

func _visible_on_page(leg: Dictionary) -> bool:
	var gate: int = leg["gate"]
	if gate < 0 or (gate >> 1) == page:
		return true
	var distance := float(leg["length"]) * float(leg["age"]) / float(leg["duration"])
	if leg["arriving"]:
		return distance >= float(leg["shared_progress"])
	return distance < float(leg["shared_progress"])

func _draw_vehicle(trip: Dictionary) -> void:
	var t := float(trip["age"])
	var travel := float(trip["travel"])
	var x := lerpf(-36.0, 124.0, clampf(t / travel, 0.0, 1.0))
	if t > travel + 0.4:
		x = lerpf(124.0, 474.0, clampf((t - travel - 0.4) / 1.4, 0.0, 1.0))
	var bus := int(trip["size"]) >= 3
	var width := 43.0 if bus else 23.0
	tile(Rect2(x - width / 2, 363, width, 11 * _sprite_ratio()), Color("#ffca66") if bus else Color("#dc997d"), 4)
	tile(Rect2(x - width * 0.23, 365, width * 0.54, 6 * _sprite_ratio()), ROAD, 2)

func _draw_walker(w: Dictionary, id: int) -> void:
	var points: Array[Vector2] = w["points"]
	var left := float(w["length"]) * float(w["age"]) / float(w["duration"])
	for i in range(points.size() - 1):
		var len := points[i].distance_to(points[i + 1])
		if left <= len and len > 0:
			var at := points[i].lerp(points[i + 1], left / len)
			var progress := float(w["age"]) / float(w["duration"])
			at.y += sin(float(w["age"]) * TAU * 6.0) * sin(progress * PI) * 1.2
			draw_set_transform(at, 0.0, Vector2(1.0, _sprite_ratio()))
			draw_circle(Vector2.ZERO, 6.4, STONE, true, -1, true)
			if w["arriving"]:
				draw_arc(Vector2.ZERO, 4.6, 0.0, TAU, 18, colour(id), 2, true)
			draw_set_transform(Vector2.ZERO)
			if not w["arriving"]:
				mark(at, id)
			return
		left -= len

func _draw_rail() -> void:
	tile(Rect2(402,168,29,162), Color("#7f8790"), 5)
	for y in range(175, 328, 9):
		draw_line(Vector2(406,y), Vector2(426,y), Color("#aab5b4"), 1)
	draw_line(Vector2(409,173),Vector2(409,324),STONE,2)
	draw_line(Vector2(423,173),Vector2(423,324),STONE,2)
	tile(Rect2(354,266,51,23), Color("#c9b9e3"), 4)
	caption(Vector2(359, 281), "EXPRESS", 9)
	for train in _trains:
		var t := float(train["age"])
		var travel := float(train["travel"])
		var y := lerpf(170.0, 279.0, clampf(t / travel, 0.0, 1.0))
		if t > travel + 0.55:
			y = lerpf(279.0, 334.0, clampf((t - travel - 0.55) / 1.45, 0.0, 1.0))
		var length := minf(48.0, 2.0 * (330.0 - y))
		if length < 6.0:
			continue
		tile(Rect2(406,y-length/2,20,length), Color("#7470c6"), 5)
		for i in range(3):
			var pane := y - length / 2 + 4.0 + i * 12.0
			if pane + 7 <= y + length / 2:
				tile(Rect2(410,pane,12,7), Color("#f7e8bd"), 2)


func _draw_facilities() -> void:
	# Two check-in desks and a recessed baggage scale.
	for i in range(2):
		var x := 43 + i * 47
		tile(Rect2(x, 244, 41, 17), Color("#478d83"), 4)
		tile(Rect2(x, 244, 41, 5), Color("#9ad5c0"), 3)
		tile(Rect2(x + 7, 248, 11, 8), Color("#284c57"), 2)
		draw_line(Vector2(x + 9, 251), Vector2(x + 16, 251), STONE, 1)
	tile(Rect2(136, 245, 16, 15), Color("#65787a"), 3)
	draw_rect(Rect2(140, 248, 7, 4), Color("#b4d6ba"))
	# Conveyor slats, body scanner, and two sorting trays.
	tile(Rect2(262, 220, 51, 19), Color("#82969a"), 4)
	for i in range(7):
		var x := 265 + i * 6
		draw_line(Vector2(x, 222), Vector2(x, 237), Color("#a8b8ab"), 1)
	tile(Rect2(SCANNER_X - 8, 215, 16, 25), Color("#a9c4be"), 3)
	tile(Rect2(SCANNER_X - 9, 217, 4, 20), Color("#526f81"), 2)
	tile(Rect2(SCANNER_X + 5, 217, 4, 20), Color("#526f81"), 2)
	for i in range(2):
		tile(Rect2(320 + i * 13, 224, 11, 9), Color("#af9171"), 2)
		draw_rect(Rect2(322 + i * 13, 226, 7, 5), STONE)

func _podium(pos: Vector2) -> void:
	tile(Rect2(pos - Vector2(6, 4), Vector2(15, 11)), Color("#4d8e88"), 3)
	tile(Rect2(pos - Vector2(3, 3), Vector2(8, 6)), Color("#2d4c57"), 2)
	draw_line(pos + Vector2(-1, 1), pos + Vector2(4, 1), Color("#9edcbf"), 1)

func _draw_seats() -> void:
	# Two banks of backed chairs with visible armrests and a central aisle.
	for row_index in range(2):
		for bank in range(2):
			var first := _seat_rect(row_index * 8 + bank * 4)
			tile(Rect2(first.position - Vector2(2, 2), Vector2(69, (13 * _sprite_ratio()) + 3)), Color("#c4c6a9"), 3)
	for i in range(16):
		var chair := _seat_rect(i)
		tile(chair, Color("#8eb6a7"), 3)
		tile(Rect2(chair.position, Vector2(14, 4 * _sprite_ratio())), Color("#507d76"), 2)
		draw_line(chair.position + Vector2(1, 5 * _sprite_ratio()), chair.position + Vector2(1, 11 * _sprite_ratio()), Color("#618983"), 1)
		draw_line(chair.position + Vector2(13, 5 * _sprite_ratio()), chair.position + Vector2(13, 11 * _sprite_ratio()), Color("#618983"), 1)

func _draw_region(region: int) -> void:
	# Silhouettes stay outside the terminal walkways and the approach stands.
	match region:
		1:
			draw_circle(Vector2(390, 39), 14, Color("#90b68f"))
			draw_circle(Vector2(410, 57), 12, Color("#80a984"))
		2:
			for i in range(3):
				draw_arc(Vector2(410, 34 + i * 12), 23, 1.55, 3.05, 18, Color("#eef6f3"), 2, true)
		3:
			for i in range(3):
				draw_line(Vector2(371 + i * 12, 23), Vector2(398 + i * 12, 64), Color("#c18464"), 3, true)
		4:
			for i in range(3):
				var x := 375.0 + i * 17.0
				draw_colored_polygon(PackedVector2Array([Vector2(x,36),Vector2(x+10,12),Vector2(x+20,36)]), Color("#608c72"))
		5:
			draw_colored_polygon(PackedVector2Array([Vector2(373,65),Vector2(398,18),Vector2(427,65)]), Color("#859fad"))
			draw_colored_polygon(PackedVector2Array([Vector2(389,36),Vector2(398,18),Vector2(408,36)]), Color("#f4f6ed"))
		6:
			for i in range(3):
				tile(Rect2(373 + i * 15, 42 - i * 6, 13, 22), Color("#6daa9e"), 2)
		7:
			for i in range(2):
				tile(Rect2(373 + i * 26, 29, 22, 38), Color("#977b69"), 3)
				draw_rect(Rect2(378 + i * 26, 36, 12, 10), Color("#dbc5a5"))
		8:
			for i in range(8):
				draw_circle(Vector2(370 + i * 8, 25 + (i % 3) * 15), 3.4, Color("#f9ffff"), true, -1, true)
		9:
			for i in range(3):
				tile(Rect2(370 + i * 17, 32 - i * 6, 14, 31 + i * 6), Color("#857897"), 2)
				draw_rect(Rect2(374 + i * 17, 44, 6, 8), Color("#ffd881"))
		10:
			tile(Rect2(384, 33, 18, 35), Color("#7e877e"), 3)
			tile(Rect2(373, 24, 40, 18), Color("#658b8d"), 6)
			draw_line(Vector2(393, 12), Vector2(393, 24), INK, 2, true)
