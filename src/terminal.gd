extends Control

const Campaign = preload("res://src/airports.gd")
const Model = preload("res://src/shift.gd")
const INK := Color("#eff5f1")
const MUTED := Color("#9cb3bb")
const PANEL := Color("#132e3c")
const DEEP := Color("#102733")
const LINE := Color("#29505a")
const GOLD := Color("#ffd384")
const MINT := Color("#92e2be")
const FLIGHT_COLORS := [Color("#68b7ff"), Color("#ff998a"), Color("#b1a4f7"), Color("#e2ca78")]

var game := Model.new()
var save_path := "user://meadowport.cfg"
var bank := 0
var best := 0
var level := 1
var unlocked := 1
var gate_upgrades: Dictionary = {}
var record: Dictionary = {}
var campaign_complete := false
var routes_dialog: AcceptDialog
var routes_list: ItemList
var bag_upgrade := false
var security_upgrade := false
var gate_count := 2
var gate_page := 0
var payout := 0
var paused := true
var settled := false
var show_help := true
var buttons: Dictionary = {}
var font: Font = ThemeDB.fallback_font

func _ready() -> void:
	_load_progress()
	_start_airport()
	add_button("routes", Rect2(295, 35, 78, 43), "Routes", _choose_route)
	add_button("pause", Rect2(383, 35, 75, 43), "Pause", _pause_toggle)
	add_button("page", Rect2(333, 141, 124, 35), "Gates 1–2", _next_gate_page)
	add_button("gate0", Rect2(31, 358, 193, 46), "Assign gate A", func() -> void: game.dock(gate_page * 2))
	add_button("gate1", Rect2(255, 358, 194, 46), "Assign gate B", func() -> void: game.dock(gate_page * 2 + 1))
	add_button("bags", Rect2(31, 587, 193, 48), "Staff: Bag drop", func() -> void: game.set_worker("bags"))
	add_button("security", Rect2(255, 587, 194, 48), "Staff: Security", func() -> void: game.set_worker("security"))
	add_button("shop", Rect2(31, 682, 193, 47), "Expand gates", _buy_from_shop)
	add_button("next", Rect2(255, 682, 194, 47), "Start shift", _advance)
	_refresh_ui()

func add_button(key: String, area: Rect2, caption: String, callback: Callable) -> void:
	var b := Button.new()
	b.position = area.position
	b.size = area.size
	b.text = caption
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(callback)
	add_child(b)
	buttons[key] = b

func _process(delta: float) -> void:
	if not paused and not game.ended:
		game.step(delta)
	if game.ended and not settled:
		settled = true
		payout = game.cash
		bank += payout
		game.cash = 0
		best = maxi(best, game.flights_departed)
		var key := str(level)
		record[key] = maxi(int(record.get(key, 0)), game.flights_departed)
		if game.flights_departed >= game.goal:
			unlocked = maxi(unlocked, mini(level + 1, Campaign.STAGES.size()))
			campaign_complete = campaign_complete or level == Campaign.STAGES.size()
		_save_progress()
	_refresh_ui()
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		paused = true

func _pause_toggle() -> void:
	if game.ended:
		return
	paused = not paused
	show_help = false

func _start_airport() -> void:
	var profile := Campaign.stage(level - 1)
	gate_count = clampi(int(gate_upgrades.get(str(level), profile["start_gates"])), int(profile["start_gates"]), int(profile["max_gates"]))
	game.start(level, bag_upgrade, security_upgrade, gate_count)
	gate_page = 0
	settled = false
	payout = 0

func _advance() -> void:
	if game.ended:
		if game.flights_departed >= game.goal:
			level = mini(level + 1, Campaign.STAGES.size())
		_start_airport()
		_save_progress()
	paused = false
	show_help = false

func _choose_route() -> void:
	if not paused and not game.ended:
		return
	if routes_dialog == null:
		routes_dialog = AcceptDialog.new()
		routes_dialog.title = "Airport routes"
		routes_dialog.ok_button_text = "Select airport"
		routes_dialog.min_size = Vector2i(330, 490)
		routes_list = ItemList.new()
		routes_list.custom_minimum_size = Vector2(300, 430)
		routes_list.add_theme_constant_override("v_separation", 12)
		routes_dialog.add_child(routes_list)
		routes_dialog.confirmed.connect(_apply_route)
		add_child(routes_dialog)
	routes_list.clear()
	for i in range(Campaign.STAGES.size()):
		var p := Campaign.stage(i)
		var closed := i >= unlocked
		var score := int(record.get(str(i + 1), 0))
		var index := routes_list.add_item("%02d  %s  %s" % [i + 1, p["name"], "LOCKED" if closed else "%d/%d" % [score, p["flights"]]])
		routes_list.set_item_disabled(index, closed)
	routes_list.select(level - 1)
	routes_dialog.popup_centered()

func _apply_route() -> void:
	var selection := routes_list.get_selected_items()
	if selection.is_empty() or selection[0] >= unlocked or selection[0] + 1 == level:
		return
	level = selection[0] + 1
	_start_airport()
	paused = true
	show_help = true
	_save_progress()

func _next_gate_page() -> void:
	var total_pages := ceili(gate_count / 2.0)
	gate_page = (gate_page + 1) % total_pages

func _buy_from_shop() -> void:
	if game.ended:
		_buy("security" if bag_upgrade else "bags")
		return
	var cost := _gate_cost()
	if paused or gate_count >= game.max_gates or bank + game.cash < cost:
		return
	if not game.open_gate():
		return
	var from_bank := mini(bank, cost)
	bank -= from_bank
	game.cash -= cost - from_bank
	gate_count = game.count_open_gates()
	gate_upgrades[str(level)] = gate_count
	gate_page = (gate_count - 1) >> 1
	_save_progress()

func _gate_cost() -> int:
	return 24 + (gate_count - 2) * 22

func _buy(item: String) -> void:
	if not game.ended:
		return
	match item:
		"bags":
			if bag_upgrade or bank < 70:
				return
			bank -= 70
			bag_upgrade = true
		"security":
			if security_upgrade or bank < 90:
				return
			bank -= 90
			security_upgrade = true
	_save_progress()

func _load_progress() -> void:
	var file := ConfigFile.new()
	if file.load(save_path) != OK:
		return
	bank = clampi(int(file.get_value("ops", "bank", 0)), 0, 999999)
	unlocked = clampi(int(file.get_value("campaign", "unlocked", 1)), 1, Campaign.STAGES.size())
	level = clampi(int(file.get_value("campaign", "selected", 1)), 1, unlocked)
	var saved_gates: Variant = file.get_value("campaign", "gates", {"1": file.get_value("ops", "gates", 2)})
	if saved_gates is Dictionary:
		gate_upgrades = saved_gates
	var saved_scores: Variant = file.get_value("campaign", "scores", {})
	if saved_scores is Dictionary:
		record = saved_scores
	campaign_complete = file.get_value("campaign", "complete", false) == true
	best = clampi(int(file.get_value("ops", "best", 0)), 0, 12)
	bag_upgrade = file.get_value("ops", "bags", false) == true
	security_upgrade = file.get_value("ops", "security", false) == true

func _save_progress() -> void:
	var file := ConfigFile.new()
	file.set_value("ops", "bank", bank)
	file.set_value("campaign", "selected", level)
	file.set_value("campaign", "unlocked", unlocked)
	file.set_value("campaign", "gates", gate_upgrades)
	file.set_value("campaign", "scores", record)
	file.set_value("campaign", "complete", campaign_complete)
	file.set_value("ops", "best", best)
	file.set_value("ops", "bags", bag_upgrade)
	file.set_value("ops", "security", security_upgrade)
	if file.save(save_path) != OK:
		push_warning("Could not save Meadowport progress.")

func _refresh_ui() -> void:
	var pause_b: Button = buttons["pause"]
	buttons["routes"].disabled = not paused and not game.ended
	pause_b.disabled = game.ended
	pause_b.text = "Resume" if paused else "Pause"
	var page: Button = buttons["page"]
	page.visible = gate_count > 2
	page.text = "Gates %d / %d" % [gate_page + 1, ceili(gate_count / 2.0)]
	for i in range(2):
		var b: Button = buttons["gate%d" % i]
		var slot := gate_page * 2 + i
		b.visible = slot < gate_count
		if not b.visible:
			continue
		var f := game.gates[slot]
		b.disabled = paused or game.ended or f != null or game.inbound.is_empty()
		if f != null:
			b.text = "Stand occupied"
		elif not game.inbound.is_empty():
			b.text = "Dock FL " + Model.flight_label(game.inbound[0].id)
		else:
			b.text = "No inbound flight"
	for station: String in ["bags", "security"]:
		var b: Button = buttons[station]
		var name_text := "Bag drop" if station == "bags" else "Security"
		b.text = name_text + ("  •  staffed" if game.worker == station else "  +  Staff")
		b.disabled = paused or game.ended or game.worker == station
	var shop: Button = buttons["shop"]
	if game.ended:
		shop.disabled = security_upgrade or (not bag_upgrade and bank < 70) or (bag_upgrade and bank < 90)
		shop.text = "Upgrades installed" if security_upgrade else ("Scanner  ·  90" if bag_upgrade else "Bag scale  ·  70")
	else:
		shop.disabled = paused or gate_count >= game.max_gates or bank + game.cash < _gate_cost()
		shop.text = "All gates open" if gate_count >= game.max_gates else ("Open Gate %s  ·  %d" % ["ABCDEF".substr(gate_count, 1), _gate_cost()])
	var next_b: Button = buttons["next"]
	next_b.disabled = not paused and not game.ended
	if game.ended:
		next_b.text = "Next airport" if game.flights_departed >= game.goal and level < Campaign.STAGES.size() else "Replay shift"
	else:
		next_b.text = "Start shift" if show_help else ("Resume shift" if paused else "Shift running")

func tile(box: Rect2, fill: Color, corner := 14) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(corner)
	draw_style_box(style, box)

func label_at(x: float, y: float, value: String, px: int, ink: Color = INK) -> void:
	draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink)

func mark(at: Vector2, id: int, radius: float) -> void:
	var group := id % FLIGHT_COLORS.size()
	var color: Color = FLIGHT_COLORS[group]
	match group:
		0:
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -radius), at + Vector2(radius, radius), at + Vector2(-radius, radius)]), color)
		1:
			draw_circle(at, radius, color, true, -1, true)
		2:
			draw_rect(Rect2(at - Vector2(radius, radius), Vector2(radius * 2, radius * 2)), color)
		3:
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -radius), at + Vector2(radius, 0), at + Vector2(0, radius), at + Vector2(-radius, 0)]), color)

func plane(at: Vector2, color: Color) -> void:
	var body := PackedVector2Array([Vector2(-59, 0), Vector2(-46, -8), Vector2(-14, -8), Vector2(13, -30), Vector2(24, -30), Vector2(14, -8), Vector2(43, -8), Vector2(56, -16), Vector2(64, -16), Vector2(60, 0), Vector2(64, 16), Vector2(56, 16), Vector2(43, 8), Vector2(14, 8), Vector2(24, 30), Vector2(13, 30), Vector2(-14, 8), Vector2(-46, 8)])
	for i in range(body.size()):
		body[i] += at
	draw_colored_polygon(body, color)
	draw_line(at + Vector2(-41, 0), at + Vector2(49, 0), DEEP, 2, true)
	draw_line(at + Vector2(-46, -4), at + Vector2(-46, 4), DEEP, 2, true)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0d202b"))
	var accent := Color.from_string(str(game.profile["accent"]), MINT)
	label_at(23, 49, "AIRPORT  %02d / 10" % level, 17, accent)
	label_at(22, 86, str(game.profile["name"]), 34)
	label_at(23, 111, "%s  •  %d sec  •  %d / %d to clear" % [game.profile["region"], ceili(maxf(game.time_limit - game.elapsed, 0.0)), game.flights_departed, game.goal], 17, MUTED)
	tile(Rect2(23, 124, 434, 8), LINE, 4)
	if game.elapsed > 0.0:
		tile(Rect2(23, 124, 434 * clampf(1.0 - game.elapsed / game.time_limit, 0, 1), 8), GOLD, 4)
	label_at(23, 163, "01   APRON", 17, MINT)
	label_at(154, 163, "%d gates open" % gate_count, 15, MUTED)
	_draw_gate(gate_page * 2, 21.0)
	_draw_gate(gate_page * 2 + 1, 245.0)
	var inbound_line: String = "Next inbound: FL " + Model.flight_label(game.inbound[0].id) if not game.inbound.is_empty() else "No aircraft waiting for a gate"
	label_at(25, 430, inbound_line, 17, GOLD)
	label_at(23, 468, "02   PASSENGER FLOW", 17, MINT)
	var offset := 23.0
	for row: Array in [["Bag drop", game.bags], ["Security", game.security], ["Gate lounge", game.ready]]:
		tile(Rect2(offset, 481, 136, 93), PANEL)
		label_at(offset + 11, 507, row[0], 16)
		var queue: Array = row[1]
		for i in range(mini(queue.size(), 8)):
			mark(Vector2(offset + 16 + (i % 4) * 23, 524 + (i / 4) * 15), queue[i], 5)
		label_at(offset + 11, 564, "%d waiting" % queue.size(), 14, MUTED)
		offset += 148.0
	var message := "Move your floater to the growing line."
	if show_help:
		message = str(game.profile["tip"])
	elif game.ended:
		if campaign_complete and level == Campaign.STAGES.size() and game.flights_departed >= game.goal:
			message = "CAMPAIGN COMPLETE  •  +%d credits" % payout
		else:
			message = ("Airport cleared" if game.flights_departed >= game.goal else "Target missed") + ("  •  +%d credits" % payout)
	elif paused:
		message = "Shift paused. Tap Resume when ready."
	label_at(24, 662, message, 17, GOLD)
	label_at(24, 758, "BANK %03d   •   BEST HERE %d / %d" % [bank + game.cash, int(record.get(str(level), 0)), game.manifest.size()], 15, MUTED)

func _draw_gate(slot: int, x: float) -> void:
	tile(Rect2(x, 178, 214, 238), PANEL)
	tile(Rect2(x + 10, 218, 194, 68), DEEP, 10)
	for side in range(6):
		draw_line(Vector2(x + 16 + side * 31, 251), Vector2(x + 29 + side * 31, 251), LINE, 2, true)
	label_at(x + 12, 207, "GATE " + "ABCDEF".substr(slot, 1), 19)
	if slot >= gate_count:
		label_at(x + 12, 207, "FUTURE GATE", 17, MUTED)
		label_at(x + 12, 314, "Expansion available", 16, MINT)
		return
	var f := game.gates[slot]
	if f == null:
		label_at(x + 12, 314, "Open stand", 21, MINT)
		label_at(x + 12, 340, "Quick unload" if slot % 2 == 0 else "Faster boarding", 14, MUTED)
		return
	var color: Color = FLIGHT_COLORS[f.id % FLIGHT_COLORS.size()]
	mark(Vector2(x + 135, 200), f.id, 6)
	label_at(x + 148, 205, "FL " + Model.flight_label(f.id), 15, color)
	var slide := 0.0
	if f.phase == "landing":
		slide = f.remaining * 9.0
	elif f.phase == "departing":
		slide = -(2.0 - f.remaining) * 14.0
	plane(Vector2(x + 107 + slide, 252), color)
	var state: String = f.phase.capitalize()
	if f.phase in ["landing", "unloading", "departing"]:
		state += "  %ds" % ceili(maxf(f.remaining, 0.0))
	label_at(x + 12, 312, state, 20, color)
	label_at(x + 12, 339, "%d / %d boarded • %d ready" % [f.boarded, f.seats, game.ready.count(f.id)], 14, MUTED)
	if f.phase == "unloading":
		for i in range(3):
			var t := fmod((game.unl_seconds(slot) - f.remaining) * 19.0 + i * 17.0, 48.0)
			draw_circle(Vector2(x + 188, 224 + t), 3, MINT)
