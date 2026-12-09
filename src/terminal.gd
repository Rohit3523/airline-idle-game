extends Control

const AudioFeedback = preload("res://src/audio_feedback.gd")
const FloorMap = preload("res://src/airport_map.gd")
const Campaign = preload("res://src/airports.gd")
const Model = preload("res://src/shift.gd")
const INK := Color("#183c47")
const MUTED := Color("#4e6770")
const PANEL := Color("#132e3c")
const DEEP := Color("#102733")
const LINE := Color("#c3d8d3")
const GOLD := Color("#795015")
const MINT := Color("#267360")
const FLIGHT_COLORS := [Color("#68b7ff"), Color("#ff998a"), Color("#b1a4f7"), Color("#e2ca78")]

var game := Model.new()
var floor_map := FloorMap.new()
var audio_feedback := AudioFeedback.new()
var sound_enabled := true
var reduced_motion := false
var options_dialog: AcceptDialog
var _last_departures := 0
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
var bag_level := 0
var security_level := 0
var gate_count := 2
var gate_page := 0
var selected_gate := 0
var paused := true
var show_help := true
var upgrades_open := false
var buttons: Dictionary = {}
var font: Font = ThemeDB.fallback_font
var layout := {"left": 0.0, "top": 0.0, "extra": 0.0, "bottom": 0.0}

static func layout_for(viewport_size: Vector2, safe_top := 0.0, safe_bottom := 0.0) -> Dictionary:
	var bottom := clampf(safe_bottom, 0.0, 70.0)
	var top := clampf(safe_top, 0.0, 70.0)
	return {"left": maxf(0.0, (viewport_size.x - 480.0) / 2.0), "top": top,
		"extra": viewport_size.y - 800.0 - top - bottom, "bottom": bottom}

func _safe_insets() -> Vector2:
	if not OS.has_feature("mobile"):
		return Vector2.ZERO
	var screen := DisplayServer.screen_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if screen.y <= 0 or safe.size.y <= 0:
		return Vector2.ZERO
	var ratio := size.y / screen.y
	return Vector2(maxi(safe.position.y, 0) * ratio, maxi(screen.y - safe.end.y, 0) * ratio)

func _layout_ui() -> void:
	if buttons.is_empty():
		return
	var insets := _safe_insets()
	layout = layout_for(size, insets.x, insets.y)
	var left := float(layout["left"])
	var top := float(layout["top"])
	var extra := float(layout["extra"])
	floor_map.position = Vector2(left + 12, top + 95)
	floor_map.scale = Vector2(456.0 / 436.0, maxf(342.0, 513.0 + extra) / 380.0)
	for key: String in buttons:
		var b: Button = buttons[key]
		var origin: Vector2 = b.get_meta("origin")
		b.position = origin + Vector2(left, top + (extra if origin.y > 500.0 else 0.0))

func _button_skin(color: Color, border: Color) -> StyleBoxFlat:
	var skin := StyleBoxFlat.new()
	skin.bg_color = color
	skin.border_color = border
	skin.set_border_width_all(1)
	skin.set_corner_radius_all(11)
	return skin

func _ready() -> void:
	_load_progress()
	add_child(audio_feedback)
	audio_feedback.muted = not sound_enabled
	floor_map.position = Vector2(22, 143)
	floor_map.size = Vector2(436, 380)
	floor_map.sim = game
	add_child(floor_map)
	game.passenger_moved.connect(floor_map.passenger_moved)
	game.boarding_pending = floor_map.has_pending_boarding
	game.station_front_present = floor_map.station_front_present
	game.vehicle_arriving.connect(floor_map.vehicle_arriving)
	game.train_arriving.connect(floor_map.train_arriving)
	game.train_arriving.connect(func(_group: Array[int], _time: float) -> void: audio_feedback.cue("train"))
	_start_airport()
	add_button("settings", Rect2(301, 23, 42, 42), "⚙", _show_settings)
	buttons["settings"].tooltip_text = "Settings"
	add_button("routes", Rect2(348, 23, 58, 42), "Routes", _choose_route)
	add_button("pause", Rect2(411, 23, 47, 42), "Pause", _pause_toggle)
	for slot in range(6):
		add_button("gate%d" % slot, Rect2(23 + slot * 73, 646, 66, 44), String.chr(65 + slot), _select_gate.bind(slot))
	add_button("upgrade_bags", Rect2(29, 700, 111, 44), "Upgrade", _buy.bind("bags"))
	add_button("upgrade_security", Rect2(247, 700, 111, 44), "Upgrade", _buy.bind("security"))
	add_button("bags", Rect2(146, 700, 87, 44), "Assign crew", func() -> void: game.set_worker("bags"))
	add_button("security", Rect2(364, 700, 87, 44), "Assign crew", func() -> void: game.set_worker("security"))
	add_button("shop", Rect2(23, 698, 210, 44), "Expand gates", _buy_from_shop)
	add_button("next", Rect2(245, 698, 212, 44), "Start airport", _advance)
	add_button("airport_tab", Rect2(23, 749, 214, 44), "Airport", _set_upgrades.bind(false))
	add_button("upgrade_tab", Rect2(243, 749, 214, 44), "Upgrades", _set_upgrades.bind(true))
	_set_upgrades(false)
	resized.connect(_layout_ui)
	_layout_ui()

func add_button(key: String, area: Rect2, caption: String, callback: Callable) -> void:
	var b := Button.new()
	b.set_meta("origin", area.position)
	var primary := key in ["next", "upgrade_bags", "upgrade_security"]
	var fill := Color("#1a655e") if primary else Color("#f9fcfb")
	var border := Color("#1a655e") if primary else Color("#cadbdc")
	var label_color := Color("#ffffff") if primary else INK
	b.add_theme_color_override("font_color", label_color)
	b.add_theme_color_override("font_hover_color", label_color)
	b.add_theme_color_override("font_pressed_color", label_color)
	b.add_theme_color_override("font_disabled_color", Color("#586d66"))
	b.add_theme_stylebox_override("normal", _button_skin(fill, border))
	b.add_theme_stylebox_override("hover", _button_skin(fill.lightened(0.08), border))
	b.add_theme_stylebox_override("pressed", _button_skin(fill.darkened(0.08), border))
	b.add_theme_stylebox_override("disabled", _button_skin(Color("#e6eded"), Color("#d9e4e6")))
	b.add_theme_font_size_override("font_size", 13 if key in ["routes", "pause", "bags", "security"] else 15)
	b.position = area.position
	b.size = area.size
	b.text = caption
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(func() -> void: audio_feedback.cue("click"))
	b.pressed.connect(callback)
	add_child(b)
	buttons[key] = b

func _process(delta: float) -> void:
	if not paused:
		game.step(delta)
	if game.flights_departed > _last_departures:
		var key := str(level)
		var before := int(record.get(key, 0))
		var total := before + game.flights_departed - _last_departures
		_last_departures = game.flights_departed
		record[key] = total
		bank += game.cash
		game.cash = 0
		best = maxi(best, total)
		audio_feedback.cue("depart")
		if before < game.goal and total >= game.goal:
			unlocked = maxi(unlocked, mini(level + 1, Campaign.STAGES.size()))
			campaign_complete = campaign_complete or level == Campaign.STAGES.size()
			audio_feedback.cue("clear")
		_save_progress()
	_refresh_ui()
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		paused = true

func _pause_toggle() -> void:
	paused = not paused
	show_help = false

func _start_airport() -> void:
	var profile := Campaign.stage(level - 1)
	gate_count = clampi(int(gate_upgrades.get(str(level), profile["start_gates"])), int(profile["start_gates"]), int(profile["max_gates"]))
	game.start(level, bag_level, security_level, gate_count)
	floor_map.clear_motion()
	selected_gate = 0
	gate_page = 0
	_last_departures = 0

func handled_ready_for_next() -> bool:
	return level < unlocked and int(record.get(str(level), 0)) >= game.goal

func _advance() -> void:
	if not paused:
		_choose_route()
		return
	paused = false
	show_help = false

func _choose_route() -> void:
	paused = true
	show_help = false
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
		var index := routes_list.add_item("%02d  %s  %s" % [i + 1, p["name"], "LOCKED" if closed else "%d handled" % score])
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

func _select_gate(slot: int) -> void:
	if slot < 0 or slot >= gate_count:
		return
	selected_gate = slot
	gate_page = selected_gate >> 1
	_refresh_ui()

func _buy_from_shop() -> void:
	var cost := _gate_cost()
	if gate_count >= game.max_gates or bank + game.cash < cost:
		return
	if not game.open_gate():
		return
	var from_bank := mini(bank, cost)
	bank -= from_bank
	game.cash -= cost - from_bank
	gate_count = game.count_open_gates()
	gate_upgrades[str(level)] = gate_count
	_select_gate(gate_count - 1)
	_save_progress()

func _gate_cost() -> int:
	return 24 + (gate_count - 2) * 22

func _upgrade_cost(station: String) -> int:
	var current := game.station_level(station)
	if current >= Model.MAX_STATION_LEVEL:
		return 0
	return 18 + 16 * current + 6 * current * current if station == "bags" else 22 + 18 * current + 6 * current * current

func _buy(item: String) -> void:
	var cost := _upgrade_cost(item)
	if cost <= 0 or bank + game.cash < cost or not game.upgrade_station(item):
		return
	var from_bank := mini(bank, cost)
	bank -= from_bank
	game.cash -= cost - from_bank
	bag_level = game.station_level("bags")
	security_level = game.station_level("security")
	_save_progress()

func _load_progress() -> void:
	var file := ConfigFile.new()
	if file.load(save_path) != OK:
		return
	bank = maxi(0, int(file.get_value("ops", "bank", 0)))
	unlocked = clampi(int(file.get_value("campaign", "unlocked", 1)), 1, Campaign.STAGES.size())
	level = clampi(int(file.get_value("campaign", "selected", 1)), 1, unlocked)
	var saved_gates: Variant = file.get_value("campaign", "gates", {"1": file.get_value("ops", "gates", 2)})
	if saved_gates is Dictionary:
		gate_upgrades = saved_gates
	var saved_scores: Variant = file.get_value("campaign", "scores", {})
	if saved_scores is Dictionary:
		record = saved_scores
	campaign_complete = file.get_value("campaign", "complete", false) == true
	sound_enabled = file.get_value("settings", "sound", true) == true
	reduced_motion = file.get_value("settings", "reduced_motion", false) == true
	best = maxi(0, int(file.get_value("ops", "best", 0)))
	bag_level = clampi(int(file.get_value("ops", "bag_level", file.get_value("ops", "bags", false))), 0, Model.MAX_STATION_LEVEL)
	security_level = clampi(int(file.get_value("ops", "security_level", file.get_value("ops", "security", false))), 0, Model.MAX_STATION_LEVEL)

func _save_progress() -> void:
	var file := ConfigFile.new()
	file.set_value("ops", "bank", bank)
	file.set_value("campaign", "selected", level)
	file.set_value("campaign", "unlocked", unlocked)
	file.set_value("campaign", "gates", gate_upgrades)
	file.set_value("campaign", "scores", record)
	file.set_value("campaign", "complete", campaign_complete)
	file.set_value("settings", "sound", sound_enabled)
	file.set_value("settings", "reduced_motion", reduced_motion)
	file.set_value("ops", "best", best)
	file.set_value("ops", "bag_level", bag_level)
	file.set_value("ops", "security_level", security_level)
	if file.save(save_path) != OK:
		push_warning("Could not save Meadowport progress.")

func _set_upgrades(value: bool) -> void:
	upgrades_open = value
	for key in ["upgrade_tab", "airport_tab"]:
		var tab: Button = buttons[key]
		var active: bool = (key == "upgrade_tab") == value
		tab.add_theme_stylebox_override("normal", _button_skin(Color("#d7eeeb") if active else Color("#f9fcfb"), Color("#bdd9d7")))
	_refresh_ui()

func _refresh_ui() -> void:
	floor_map.page = gate_page
	floor_map.frozen = paused
	floor_map.reduced_motion = reduced_motion
	var route: Button = buttons["routes"]
	route.text = "Routes"
	route.disabled = false
	var pause_b: Button = buttons["pause"]
	pause_b.disabled = false
	pause_b.text = "Pause" if not paused else "Play"
	for slot in range(6):
		var tab: Button = buttons["gate%d" % slot]
		tab.visible = not upgrades_open and slot < gate_count
		if not tab.visible:
			continue
		var flight := game.gates[slot]
		var gate_name := String.chr(65 + slot)
		tab.text = ("%s  •" if flight != null else "%s  ○") % gate_name
		tab.tooltip_text = "Gate " + gate_name + (" occupied" if flight != null else " available")
		var active := slot == selected_gate
		if tab.get_meta("selected_gate", 0) != int(active) + 1:
			tab.set_meta("selected_gate", int(active) + 1)
			var fill := Color("#ceeae7") if active else Color("#f9fcfb")
			tab.add_theme_stylebox_override("normal", _button_skin(fill, Color("#769990") if active else Color("#cfdbce")))
	for station: String in ["bags", "security"]:
		var staffing: Button = buttons[station]
		staffing.visible = upgrades_open
		staffing.text = "Staffed" if game.worker == station else "Add crew"
		staffing.disabled = paused or game.worker == station
		var upgrade: Button = buttons["upgrade_" + station]
		var cost := _upgrade_cost(station)
		upgrade.visible = upgrades_open
		upgrade.text = ("Upgrade %d" % cost) if cost > 0 else "Max level"
		upgrade.disabled = paused or cost <= 0 or bank + game.cash < cost
	var shop: Button = buttons["shop"]
	shop.visible = not upgrades_open
	shop.disabled = paused or gate_count >= game.max_gates or bank + game.cash < _gate_cost()
	shop.text = "All gates open" if gate_count >= game.max_gates else ("Open Gate %s  ·  %d" % [String.chr(65 + gate_count), _gate_cost()])
	var next_b: Button = buttons["next"]
	next_b.visible = not upgrades_open and (paused or handled_ready_for_next())
	next_b.disabled = false
	next_b.text = ("Start airport" if show_help else "Resume") if paused else "Next airport"

var _tiles: Dictionary = {}

func tile(box: Rect2, fill: Color, corner := 14) -> void:
	var key := [fill, corner]
	if not _tiles.has(key):
		var style := StyleBoxFlat.new()
		style.bg_color = fill
		style.set_corner_radius_all(corner)
		_tiles[key] = style
	draw_style_box(_tiles[key], box)

func label_at(x: float, y: float, value: String, px: int, ink: Color = INK) -> void:
	draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#dcebed"))
	if game.profile.is_empty() or buttons.is_empty():
		return
	var left := float(layout["left"])
	var top := float(layout["top"])
	var footer := top + float(layout["extra"])
	tile(Rect2(left + 12, top + 14, 456, 76), Color("#f9fcfb"), 13)
	draw_circle(Vector2(left + 28, top + 32), 6.0, Color("#d9a144"), true, -1, true)
	draw_arc(Vector2(left + 28, top + 32), 3.1, 0.0, TAU, 14, Color("#fce2a7"), 1.0, true)
	label_at(left + 39, top + 37, "%s credits" % str(bank + game.cash), 14, MINT)
	label_at(left + 23, top + 66, str(game.profile["name"]), 26)
	var handled := int(record.get(str(level), 0))
	var detail := "%02d / 10   ·   %d to unlock next" % [level, maxi(0, game.goal - handled)]
	if handled >= game.goal:
		detail = "%02d / 10   ·   %d departures" % [level, handled]
	label_at(left + 24, top + 83, detail, 12, MUTED)
	tile(Rect2(left + 12, footer + 618, 456, 180), Color("#f9fcfb"), 13)
	if upgrades_open:
		_draw_station_card(left + 23, footer + 625, "Check-in", "bags", game.bags.size())
		_draw_station_card(left + 241, footer + 625, "Security", "security", game.security.size())
	else:
		var state := "Available"
		if selected_gate < game.gates.size():
			var flight := game.gates[selected_gate]
			if flight != null:
				state = "FL %s  ·  %s" % [Model.flight_label(flight.id), flight.phase.capitalize()]
		label_at(left + 24, footer + 638, "GATE %s" % String.chr(65 + selected_gate), 13, MINT)
		label_at(left + 95, footer + 638, state, 14)
		if not paused and not handled_ready_for_next():
			label_at(left + 250, footer + 725, "Flights dock automatically", 13, MUTED)
	var active_tab: Button = buttons["upgrade_tab" if upgrades_open else "airport_tab"]
	tile(Rect2(active_tab.position.x, footer + 791, active_tab.size.x, 4), Color("#2d8d7a"), 3)

func _draw_station_card(x: float, y: float, title: String, station: String, waiting: int) -> void:
	tile(Rect2(x, y, 214, 119), Color("#e9f3f0"), 10)
	label_at(x + 9, y + 23, title, 18)
	var station_level := game.station_level(station)
	var level_text := "Lv %d  ·  %.1fs" % [station_level + 1, game.station_duration(station)]
	if station_level < Model.MAX_STATION_LEVEL:
		level_text += " → %.1fs" % game.station_duration(station, 1)
	label_at(x + 9, y + 44, level_text, 13, MUTED)
	var waiting_text := "%d in line" % waiting
	var waiting_width := font.get_string_size(waiting_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	label_at(x + 204 - waiting_width, y + 23, waiting_text, 12, MUTED)
	var progress := clampf(game.station_progress(station), 0.0, 1.0)
	tile(Rect2(x + 9, y + 54, 196, 6), Color("#cdded9"), 3)
	if waiting > 0 and progress > 0.0:
		tile(Rect2(x + 9, y + 54, 196 * progress, 6), Color("#34937e"), 3)

func _show_settings() -> void:
	paused = true
	show_help = false
	if options_dialog == null:
		options_dialog = AcceptDialog.new()
		options_dialog.title = "Meadowport settings"
		options_dialog.ok_button_text = "Done"
		options_dialog.min_size = Vector2i(325, 205)
		var panel := VBoxContainer.new()
		panel.custom_minimum_size = Vector2(290, 145)
		panel.add_theme_constant_override("separation", 10)
		var mute_button := CheckButton.new()
		mute_button.custom_minimum_size.y = 44
		mute_button.text = "Sound effects"
		mute_button.button_pressed = sound_enabled
		mute_button.toggled.connect(_set_sound)
		panel.add_child(mute_button)
		var motion_button := CheckButton.new()
		motion_button.custom_minimum_size.y = 44
		motion_button.text = "Reduce motion"
		motion_button.button_pressed = reduced_motion
		motion_button.toggled.connect(_set_motion)
		panel.add_child(motion_button)
		var hint := Label.new()
		hint.text = "Flight symbols stay visible without motion."
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		panel.add_child(hint)
		options_dialog.add_child(panel)
		add_child(options_dialog)
	options_dialog.popup_centered()

func _set_sound(value: bool) -> void:
	sound_enabled = value
	audio_feedback.muted = not value
	if not value:
		audio_feedback.stop()
	_save_progress()

func _set_motion(value: bool) -> void:
	reduced_motion = value
	floor_map.reduced_motion = value
	_save_progress()
