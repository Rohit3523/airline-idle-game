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
var bag_upgrade := false
var security_upgrade := false
var gate_count := 2
var gate_page := 0
var selected_gate := 0
var payout := 0
var paused := true
var settled := false
var show_help := true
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
	floor_map.position = Vector2(left + 12, top + 128)
	floor_map.scale = Vector2(456.0 / 436.0, maxf(258.0, 395.0 + extra) / 380.0)
	for key: String in buttons:
		var b: Button = buttons[key]
		var origin: Vector2 = b.get_meta("origin")
		var bottom_aligned := origin.y >= 550.0
		b.position = origin + Vector2(left, top + (extra if bottom_aligned else 0.0))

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
	game.vehicle_arriving.connect(floor_map.vehicle_arriving)
	game.train_arriving.connect(floor_map.train_arriving)
	game.train_arriving.connect(func(_group: Array[int], _time: float) -> void: audio_feedback.cue("train"))
	_start_airport()
	add_button("settings", Rect2(257, 35, 43, 43), "⚙", _show_settings)
	buttons["settings"].tooltip_text = "Settings"
	add_button("routes", Rect2(307, 35, 68, 43), "Routes", _choose_route)
	add_button("pause", Rect2(383, 35, 75, 43), "Pause", _pause_toggle)
	for slot in range(6):
		add_button("gate%d" % slot, Rect2(23 + slot * 74, 552, 65, 43), String.chr(65 + slot), _select_gate.bind(slot))
	add_button("dock", Rect2(23, 601, 435, 46), "No inbound aircraft", _dock_selected)
	add_button("bags", Rect2(23, 651, 211, 44), "Bag drop", func() -> void: game.set_worker("bags"))
	add_button("security", Rect2(246, 651, 212, 44), "Security", func() -> void: game.set_worker("security"))
	add_button("shop", Rect2(23, 719, 211, 44), "Expand gates", _buy_from_shop)
	add_button("next", Rect2(246, 719, 212, 44), "Start shift", _advance)
	_refresh_ui()
	resized.connect(_layout_ui)
	_layout_ui()

func add_button(key: String, area: Rect2, caption: String, callback: Callable) -> void:
	var b := Button.new()
	b.position = area.position
	b.set_meta("origin", area.position)
	var fill := Color("#165c62") if key in ["next", "shop", "dock"] else Color("#f7fbf7")
	var label_color := Color("#ffffff") if key in ["next", "shop", "dock"] else INK
	b.add_theme_color_override("font_color", label_color)
	b.add_theme_color_override("font_hover_color", label_color)
	b.add_theme_color_override("font_pressed_color", label_color)
	b.add_theme_color_override("font_disabled_color", Color("#657a81"))
	b.add_theme_stylebox_override("normal", _button_skin(fill, Color("#aaccc6")))
	b.add_theme_stylebox_override("hover", _button_skin(fill.lightened(0.09), Color("#79a99f")))
	b.add_theme_stylebox_override("pressed", _button_skin(fill.darkened(0.08), Color("#79a99f")))
	b.add_theme_stylebox_override("disabled", _button_skin(Color("#dfeae7"), Color("#c4d8d3")))
	b.size = area.size
	b.text = caption
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(func() -> void: audio_feedback.cue("click"))
	b.pressed.connect(callback)
	add_child(b)
	buttons[key] = b

func _process(delta: float) -> void:
	if not paused and not game.ended:
		game.step(delta)
	if game.flights_departed > _last_departures:
		_last_departures = game.flights_departed
		audio_feedback.cue("depart")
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
			audio_feedback.cue("clear")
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
	floor_map.clear_motion()
	selected_gate = 0
	gate_page = 0
	settled = false
	payout = 0
	_last_departures = 0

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

func _select_gate(slot: int) -> void:
	if slot < 0 or slot >= gate_count:
		return
	selected_gate = slot
	gate_page = selected_gate >> 1
	_refresh_ui()

func _dock_selected() -> void:
	if paused or game.ended:
		return
	game.dock(selected_gate)
	_refresh_ui()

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
	_select_gate(gate_count - 1)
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
	sound_enabled = file.get_value("settings", "sound", true) == true
	reduced_motion = file.get_value("settings", "reduced_motion", false) == true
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
	file.set_value("settings", "sound", sound_enabled)
	file.set_value("settings", "reduced_motion", reduced_motion)
	file.set_value("ops", "best", best)
	file.set_value("ops", "bags", bag_upgrade)
	file.set_value("ops", "security", security_upgrade)
	if file.save(save_path) != OK:
		push_warning("Could not save Meadowport progress.")

func _refresh_ui() -> void:
	floor_map.page = gate_page
	floor_map.frozen = paused or game.ended
	floor_map.reduced_motion = reduced_motion
	var pause_b: Button = buttons["pause"]
	buttons["routes"].disabled = not paused and not game.ended
	pause_b.disabled = game.ended
	pause_b.text = "Resume" if paused else "Pause"
	for slot in range(6):
		var tab: Button = buttons["gate%d" % slot]
		tab.visible = slot < gate_count
		if not tab.visible:
			continue
		var f := game.gates[slot]
		var name_text := String.chr(65 + slot)
		tab.text = ("▸ " if slot == selected_gate else "") + name_text + ("  •" if f != null else "  ○")
		tab.tooltip_text = "Gate " + name_text + (" occupied" if f != null else " available")
	var action: Button = buttons["dock"]
	var gate_name := "Gate " + String.chr(65 + selected_gate)
	var flight := game.gates[selected_gate]
	action.disabled = paused or game.ended or flight != null or game.inbound.is_empty()
	if flight != null:
		action.text = "%s  ·  FL %s  ·  %s" % [gate_name, Model.flight_label(flight.id), flight.phase.capitalize()]
	elif game.inbound.is_empty():
		action.text = gate_name + " open  ·  No inbound aircraft"
	else:
		action.text = "Dock FL %s at %s" % [Model.flight_label(game.inbound[0].id), gate_name]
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

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#e8f1ed"))
	var left := float(layout["left"])
	var top := float(layout["top"])
	var extra := float(layout["extra"])
	tile(Rect2(left + 12, top + 22, 456, 99), Color("#f7faf4"), 13)
	var accent := INK.lerp(Color.from_string(str(game.profile["accent"]), MINT), 0.25)
	label_at(left + 23, top + 49, "AIRPORT  %02d / 10" % level, 17, accent)
	label_at(left + 22, top + 86, str(game.profile["name"]), 34)
	label_at(left + 23, top + 111, "%s  •  %d sec  •  %d / %d to clear" % [game.profile["region"], ceili(maxf(game.time_limit - game.elapsed, 0.0)), game.flights_departed, game.goal], 16, MUTED)
	tile(Rect2(left + 23, top + 121, 434, 4), LINE, 2)
	if game.elapsed > 0.0:
		tile(Rect2(left + 23, top + 121, 434 * clampf(1.0 - game.elapsed / game.time_limit, 0, 1), 4), MINT, 2)
	var foot := top + extra
	var inbound_line := "No flight waiting to dock"
	if not game.inbound.is_empty():
		inbound_line = "Inbound FL " + Model.flight_label(game.inbound[0].id) + "  •  Choose a gate below"
	label_at(left + 26, foot + 547, inbound_line, 16, GOLD)
	var message := "Watch the queues and keep the gates moving."
	if game.bags.size() > game.security.size() + 2:
		message = "Bag drop is backing up."
	elif game.security.size() > game.bags.size() + 2:
		message = "Security is backing up."
	if show_help:
		message = str(game.profile["tip"])
	elif game.ended:
		if campaign_complete and level == Campaign.STAGES.size() and game.flights_departed >= game.goal:
			message = "CAMPAIGN COMPLETE  •  +%d credits" % payout
		else:
			message = ("Airport cleared" if game.flights_departed >= game.goal else "Target missed") + ("  •  +%d credits" % payout)
	elif paused:
		message = "Shift paused. Tap Resume when ready."
	label_at(left + 26, foot + 713, message, 14, GOLD)
	label_at(left + 26, foot + 786, "BANK %03d   •   BEST HERE %d / %d" % [bank + game.cash, int(record.get(str(level), 0)), game.manifest.size()], 15, MUTED)

func _show_settings() -> void:
	if not game.ended:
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
	if value:
		floor_map.clear_motion()
	_save_progress()
