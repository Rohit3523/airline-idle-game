extends Control
## A cutaway terminal, driven by simulation events rather than cosmetic loops.

const INK := Color("#243849")
const STONE := Color("#fff3d8")
const WALL := Color("#f7e4bc")
const APRON := Color("#bed3cc")
const ROUTE := Color("#a9b4a1")
const ROAD := Color("#425260")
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
const BAG := Vector2(93, 248)
const SCAN := Vector2(294, 221)
const LOUNGE := Vector2(219, 156)

var sim
var page := 0
var frozen := true
var reduced_motion := false
var _walkers: Array[Dictionary] = []
var _vehicles: Array[Dictionary] = []
var _trains: Array[Dictionary] = []
var _styles: Dictionary = {}
var _font: Font = ThemeDB.fallback_font

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

func clear_motion() -> void:
	_trains.clear()
	_walkers.clear()
	_vehicles.clear()
	queue_redraw()

func _process(delta: float) -> void:
	if not frozen:
		for i in range(_walkers.size() - 1, -1, -1):
			_walkers[i]["age"] += delta
			if _walkers[i]["age"] >= _walkers[i]["duration"]:
				_walkers.remove_at(i)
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
	if reduced_motion:
		return
	var x := gate_x(gate)
	var path: Array[Vector2] = []
	match [source, destination]:
		["rail", "bags"]:
			path = [Vector2(414, 281), Vector2(368, 281), Vector2(340, 302), Vector2(93, 302), BAG]
		["rail", "security"]:
			path = [Vector2(414, 281), Vector2(368, 281), Vector2(340, 302), Vector2(294, 302), SCAN]
		["entry", "bags"]:
			path = [Vector2(124, 360), ENTRY, Vector2(124, 302), Vector2(93, 302), BAG]
		["entry", "security"]:
			path = [Vector2(124, 360), ENTRY, Vector2(124, 302), Vector2(294, 302), SCAN]
		["bags", "security"]:
			path = [BAG, Vector2(93, 196), Vector2(294, 196), SCAN]
		["security", "lounge"]:
			path = [SCAN, Vector2(294, 184), Vector2(219, 184), LOUNGE]
		["lounge", "boarding"]:
			path = [LOUNGE, Vector2(219, 127), Vector2(x, 127), Vector2(x, 78), Vector2(x, 47)]
		["arrival", "exit"]:
			path = [Vector2(x, 47), Vector2(x, 104), Vector2(391, 104), Vector2(391, 289), EXIT]
	if path.size() < 2:
		return
	var length := 0.0
	for i in range(path.size() - 1):
		length += path[i].distance_to(path[i + 1])
	if _walkers.size() >= 160:
		_walkers.pop_front()
	_walkers.append({"id":id,"points":path,"length":length,"age":0.0,"duration":clampf(length / 175.0, 0.35, 2.0),"gate":gate,"arriving":source == "arrival","destination":destination})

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

func caption(pos: Vector2, value: String, px := 12, colour_override := INK) -> void:
	draw_string(_font, pos, value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, colour_override)

func route(points: Array[Vector2], color: Color, width := 4.0) -> void:
	draw_polyline(PackedVector2Array(points), color, width, true)

func mark(at: Vector2, id: int, r := 4.5) -> void:
	var fill := colour(id)
	match posmod(id, 4):
		0:
			draw_colored_polygon(PackedVector2Array([at + Vector2(0,-r), at + Vector2(r,r), at + Vector2(-r,r)]), fill)
		1:
			draw_circle(at, r, fill, true, -1, true)
		2:
			draw_rect(Rect2(at - Vector2.ONE * r, Vector2.ONE * r * 2), fill)
		3:
			draw_colored_polygon(PackedVector2Array([at + Vector2(0,-r), at + Vector2(r,0), at + Vector2(0,r), at + Vector2(-r,0)]), fill)

func _queue(data: Array, origin: Vector2, columns: int) -> void:
	for i in range(mini(data.size(), columns * 2)):
		mark(origin + Vector2((i % columns) * 15, floorf(i / float(columns)) * 13), data[i], 4.1)
	if data.size() > columns * 2:
		caption(origin + Vector2(0, 30), "+%d more" % (data.size() - columns * 2), 10)

func _plane(pos: Vector2, body: Color) -> void:
	var outline := PackedVector2Array([Vector2(0,-26), Vector2(5,-19), Vector2(5,-8), Vector2(24,8), Vector2(22,13), Vector2(5,6), Vector2(4,20), Vector2(11,25), Vector2(0,22), Vector2(-11,25), Vector2(-4,20), Vector2(-5,6), Vector2(-22,13), Vector2(-24,8), Vector2(-5,-8), Vector2(-5,-19)])
	for i in range(outline.size()):
		outline[i] += pos
	draw_colored_polygon(outline, body)
	draw_line(pos + Vector2(0,-16), pos + Vector2(0,16), Color("#f6f3df"), 2, true)

func _gate(world_slot: int) -> void:
	var x := gate_x(world_slot)
	var active: bool = world_slot < sim.gates.size()
	var flight = sim.gates[world_slot] if active else null
	draw_line(Vector2(x - 30, 48), Vector2(x + 30, 48), STONE, 2, true)
	draw_line(Vector2(x, 73), Vector2(x, 100), ROUTE, 8, true)
	tile(Rect2(x - 26, 77, 52, 20), Color("#d0e8da") if active else Color("#d9d4c7"), 5)
	caption(Vector2(x - 19, 91), "GATE " + String.chr(65 + world_slot), 11)
	if active:
		_podium(Vector2(x + 29, 113))
	if flight == null:
		if not active:
			caption(Vector2(x - 20, 47), "locked", 11)
		return
	var slide := 0.0
	if flight.phase == "landing":
		slide = clampf(float(flight.remaining) * -8.0, -24.0, 0.0)
	elif flight.phase == "departing":
		slide = (2.0 - float(flight.remaining)) * -22.0
	_plane(Vector2(x, 48 if reduced_motion else 48 + slide), colour(flight.id))
	mark(Vector2(x + 29, 39), flight.id)
	caption(Vector2(x + 39, 43), sim.flight_label(flight.id), 14)
	caption(Vector2(x + 33, 59), "%d/%d" % [flight.boarded, flight.seats], 11)

func _draw() -> void:
	if sim == null:
		return
	var palette: Array = PALETTES[clampi(int(sim.shift) - 1, 0, PALETTES.size() - 1)]
	tile(Rect2(0, 0, 436, 380), Color(palette[0]), 15)
	_draw_region(int(sim.shift))
	tile(Rect2(9, 84, 418, 249), Color(palette[1]), 13)
	tile(Rect2(14, 94, 408, 19), Color("#d6e6df"), 6)
	route([Vector2(22,103), Vector2(391,103), Vector2(391,289), EXIT], Color("#80b3bc"), 3)
	caption(Vector2(20, 108), "ARRIVALS →", 10)
	tile(Rect2(119, 124, 197, 67), Color(palette[2]))
	caption(Vector2(132, 142), "GATE LOUNGE", 12)
	tile(Rect2(27, 222, 132, 72), Color(palette[2]))
	caption(Vector2(38, 239), "BAG DROP", 12)
	tile(Rect2(241, 196, 122, 78), Color("#eadeb4"))
	caption(Vector2(250, 213), "SECURITY", 12)
	route([ENTRY,Vector2(124,302),Vector2(93,302),BAG,Vector2(93,196),Vector2(294,196),SCAN], ROUTE, 3)
	route([Vector2(124,302),Vector2(294,302),SCAN,Vector2(294,184),Vector2(219,184),LOUNGE], ROUTE, 3)
	route([Vector2(gate_x(0), 109),Vector2(gate_x(0),127),Vector2(gate_x(1),127),Vector2(gate_x(1),109)], ROUTE, 3)
	_draw_facilities()
	_queue(_queued(sim.bags, "bags"), Vector2(43, 272), 6)
	_queue(_queued(sim.security, "security"), Vector2(251, 249), 6)
	_draw_seats(_queued(sim.ready, "lounge"))
	var staff := Vector2(139,241) if str(sim.worker) == "bags" else Vector2(345,216)
	draw_circle(staff, 5, Color("#07816f"), true, -1, true)
	for i in range(2):
		_gate(page * 2 + i)
	for i in range(sim.gates.size()):
		var f = sim.gates[i]
		draw_circle(Vector2(191 + i * 12, 12), 4, Color("#f6f4df") if f == null else colour(f.id))
	caption(Vector2(15, 19), str(sim.profile["weather"]).to_upper(), 11)
	for pos in [Vector2(22, 191),Vector2(360, 292),Vector2(171, 309)]:
		draw_circle(pos, 7, Color("#779f73"), true, -1, true)
		draw_circle(pos - Vector2(3, 4), 5, Color("#91b484"), true, -1, true)
	tile(Rect2(103,326,42,12), Color("#87c6c4"), 3)
	tile(Rect2(373,326,36,12), Color("#94c8d1"), 3)
	caption(Vector2(102, 322), "ENTRY", 10)
	caption(Vector2(374, 322), "EXIT", 10)
	tile(Rect2(0, 341, 436, 37), ROAD, 5)
	for i in range(13):
		draw_line(Vector2(10 + i * 34, 359), Vector2(25 + i * 34, 359), Color("#a9b5bc"), 1)
	caption(Vector2(161, 352), "CURBSIDE", 10, Color("#f2eccc"))
	if sim.rail_interval > 0:
		_draw_rail()
	for trip in _vehicles:
		_draw_vehicle(trip)
	for walker in _walkers:
		if int(walker["gate"]) >= 0 and (int(walker["gate"]) >> 1) != page:
			continue
		_draw_walker(walker)

func _draw_vehicle(trip: Dictionary) -> void:
	var t := float(trip["age"])
	var travel := float(trip["travel"])
	var x := lerpf(-36.0, 124.0, clampf(t / travel, 0.0, 1.0))
	if t > travel + 0.4:
		x = lerpf(124.0, 474.0, clampf((t - travel - 0.4) / 1.4, 0.0, 1.0))
	var bus := int(trip["size"]) >= 3
	var width := 43.0 if bus else 23.0
	tile(Rect2(x - width / 2, 363, width, 11), Color("#ffca66") if bus else Color("#dc997d"), 4)
	tile(Rect2(x - width * 0.23, 365, width * 0.54, 6), ROAD, 2)

func _draw_walker(w: Dictionary) -> void:
	var points: Array[Vector2] = w["points"]
	var left := float(w["length"]) * float(w["age"]) / float(w["duration"])
	for i in range(points.size() - 1):
		var len := points[i].distance_to(points[i + 1])
		if left <= len and len > 0:
			var at := points[i].lerp(points[i + 1], left / len)
			draw_circle(at, 6.4, STONE, true, -1, true)
			if w["arriving"]:
				draw_arc(at, 4.6, 0.0, TAU, 18, colour(w["id"]), 2, true)
			else:
				mark(at, w["id"])
			return
		left -= len

func _draw_rail() -> void:
	tile(Rect2(402,168,29,162), Color("#7f8790"), 5)
	for y in range(175, 328, 9):
		draw_line(Vector2(406,y), Vector2(426,y), Color("#aab5b4"), 1)
	draw_line(Vector2(409,173),Vector2(409,324),STONE,2)
	draw_line(Vector2(423,173),Vector2(423,324),STONE,2)
	tile(Rect2(354,266,51,23), Color("#c9b9e3"), 4)
	caption(Vector2(359, 281), "RAIL", 11)
	caption(Vector2(333, 254), "Train %ds" % ceili(sim.train_countdown()), 11)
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


func _queued(ids: Array, destination: String) -> Array:
	var visible := ids.duplicate()
	for walker in _walkers:
		if str(walker["destination"]) == destination:
			visible.erase(int(walker["id"]))
	return visible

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
	tile(Rect2(286, 218, 18, 23), Color("#526f81"), 4)
	tile(Rect2(290, 222, 10, 15), Color("#ccdfd6"), 2)
	for i in range(2):
		tile(Rect2(320 + i * 13, 224, 11, 9), Color("#af9171"), 2)
		draw_rect(Rect2(322 + i * 13, 226, 7, 5), STONE)

func _podium(pos: Vector2) -> void:
	tile(Rect2(pos - Vector2(6, 4), Vector2(15, 11)), Color("#4d8e88"), 3)
	tile(Rect2(pos - Vector2(3, 3), Vector2(8, 6)), Color("#2d4c57"), 2)
	draw_line(pos + Vector2(-1, 1), pos + Vector2(4, 1), Color("#9edcbf"), 1)

func _draw_seats(waiting: Array) -> void:
	# Two four-chair banks face an aisle; each visible seat is backed by the real queue.
	for i in range(16):
		var row_index := i >> 3
		var column := i % 8
		var x := 136 + column * 18 + (18 if column >= 4 else 0)
		var y := 149 + row_index * 20
		tile(Rect2(x, y, 14, 14), Color("#8eb6a7"), 3)
		tile(Rect2(x, y, 14, 4), Color("#507d76"), 2)
		if i < waiting.size():
			mark(Vector2(x + 7, y + 9), int(waiting[i]), 4.1)
	if waiting.size() > 16:
		caption(Vector2(263, 185), "+%d standing" % (waiting.size() - 16), 10)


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
