## HUD.gd — Time controls, report panel, alerts, kakapo info
extends Control

# Speed: 0=pause, 1=1x, 2=3x, 3=10x, 4=skip-to-event
const SPEEDS := [0.0, 1.0, 3.0, 10.0, 0.0]
const SPEED_LABELS := ["⏸", "▶", "⏩", "⏭", "⚡"]

var speed_idx: int = 1
var time_accum: float = 0.0
var DAY_DURATION := 0.8   # seconds per sim day at 1x

var report_text := ""
var selected_kakapo_name := ""
var alert_queue: Array = []
var alert_timer: float = 0.0
const ALERT_DURATION := 4.0

var _skip_event_fired: bool = false
var _game_world: Control = null

const TOOL_LABELS := ["🐦", "🪤", "🌿"]
const TOOL_TIPS   := ["Select", "Trap $500", "Supplement $20/d"]

func _ready():
	mouse_filter = Control.MOUSE_FILTER_PASS
	Sim.day_advanced.connect(_on_day_advanced)
	Sim.report_ready.connect(_on_report_ready)
	Sim.event_fired.connect(_on_event_fired)
	Sim.kakapo_died.connect(func(n, c): _push_alert("💀 %s died — %s" % [n, c]))
	Sim.chick_born.connect(func(n, m): _push_alert("🐣 %s hatched! (♀%s)" % [n, m]))
	Sim.mast_triggered.connect(func(_d): _push_alert("🌿 MAST SEASON — breeding begins!"))
	Sim.kakapo_selected.connect(_on_kakapo_selected)
	# Get reference to GameWorld for tool_mode
	_game_world = get_parent().get_node("GameWorld")

func _process(delta):
	if speed_idx == 0:
		return

	if speed_idx == 4:
		# Skip to next event: advance up to 200 days per frame until event fires
		_skip_event_fired = false
		var max_ticks = 200
		while max_ticks > 0 and not _skip_event_fired and not Sim.collapsed:
			Sim.advance_day()
			max_ticks -= 1
		if _skip_event_fired or Sim.collapsed:
			speed_idx = 0
			if Sim.collapsed:
				_push_alert("💔 POPULATION COLLAPSED")
	else:
		time_accum += delta * SPEEDS[speed_idx]
		var ticks = int(time_accum / DAY_DURATION)
		time_accum = fmod(time_accum, DAY_DURATION)
		for _i in ticks:
			Sim.advance_day()
			if Sim.collapsed:
				speed_idx = 0
				_push_alert("💔 POPULATION COLLAPSED")
				break

	# Alert timer
	if alert_timer > 0:
		alert_timer -= delta
	elif not alert_queue.is_empty():
		alert_queue.pop_front()
		alert_timer = ALERT_DURATION

	queue_redraw()

func _on_day_advanced(_d): pass
func _on_report_ready(r: String): report_text = r
func _on_event_fired(e: String):
	# Only stop skip-to-event on significant events (not weather)
	var significant = ["💀", "🐣", "🌿", "🐾", "🐱", "🥚", "🦠", "💚", "🌱"]
	for marker in significant:
		if marker in e:
			_skip_event_fired = true
			break
	_push_alert(e)

func _on_kakapo_selected(kname: String):
	selected_kakapo_name = kname
	queue_redraw()

func _push_alert(msg: String):
	if alert_queue.size() < 6:
		alert_queue.append(msg)
	if alert_timer <= 0:
		alert_timer = ALERT_DURATION

func _draw():
	_draw_bottom_bar()
	_draw_alerts()
	_draw_report_panel()
	_draw_kakapo_panel()
	_draw_eco_bar()

func _draw_bottom_bar():
	var sw = 1280
	var bh = 52
	var by_ = 800 - bh
	draw_rect(Rect2(0, by_, sw, bh), Color(0.06, 0.06, 0.06, 0.92))

	# Speed buttons
	var font = ThemeDB.fallback_font
	for i in SPEEDS.size():
		var bx = 20 + i * 72
		var active = (i == speed_idx)
		var bcol = Color(0.25, 0.55, 0.30) if active else Color(0.18, 0.18, 0.18)
		draw_rect(Rect2(bx, by_ + 8, 64, 36), bcol)
		draw_rect(Rect2(bx, by_ + 8, 64, 36), Color(0.4, 0.4, 0.4), false, 1.0)
		draw_string(font, Vector2(bx + 18, by_ + 31), SPEED_LABELS[i],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1,1,1,0.95))

	# Day / Year / Season
	var info = "Day %d  |  Year %d  |  %s  |  %s" % [
		Sim.day, Sim.year_num()+1, Sim.season(), Sim.weather.to_upper()]
	draw_string(font, Vector2(420, by_ + 30), info,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.9, 0.9))

	# Population info
	var alive = Sim.alive_kakapos()
	var males = alive.filter(func(k): return k.sex == Sim.KSex.MALE).size()
	var females = alive.filter(func(k): return k.sex == Sim.KSex.FEMALE).size()
	var chicks = 0
	for k in alive: chicks += k.chicks.size()
	var pop_info = "Pop: %d  (♂%d ♀%d)  Chicks: %d  Pred: %d" % [
		alive.size(), males, females, chicks, Sim.alive_predators().size()]
	draw_string(font, Vector2(820, by_ + 30), pop_info,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.9, 0.9))

	# Budget display
	var budget_col = Color(0.4, 1.0, 0.5) if Sim.budget > 5000 else Color(1.0, 0.4, 0.2)
	draw_string(font, Vector2(820, by_ + 18), "$%d" % int(Sim.budget),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, budget_col)
	draw_string(font, Vector2(820, by_ + 36), "budget",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.5, 0.5, 0.5))

	# Tool buttons
	var tool_mode = _game_world.tool_mode if _game_world else 0
	for i in TOOL_LABELS.size():
		var bx = 1280 - 200 + i * 64
		var active = (i == tool_mode)
		var bcol = Color(0.20, 0.45, 0.55) if active else Color(0.18, 0.18, 0.18)
		draw_rect(Rect2(bx, by_ + 8, 56, 36), bcol)
		draw_rect(Rect2(bx, by_ + 8, 56, 36), Color(0.4, 0.4, 0.4), false, 1.0)
		draw_string(font, Vector2(bx + 14, by_ + 31), TOOL_LABELS[i],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.95))

func _draw_alerts():
	if alert_queue.is_empty(): return
	var font = ThemeDB.fallback_font
	var msg = alert_queue[0]
	var alpha = minf(1.0, alert_timer / 0.5) * minf(1.0, (alert_timer) / ALERT_DURATION * 3.0)
	var aw = 480
	var ax = int((1280 - aw) / 2.0)
	draw_rect(Rect2(ax, 8, aw, 34), Color(0.1, 0.1, 0.1, 0.85 * alpha))
	draw_string(font, Vector2(ax + 10, 30), msg,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.95, 0.6, alpha))

func _draw_eco_bar():
	var font = ThemeDB.fallback_font
	var ibd = Sim.pop_ibd()
	var alive = Sim.alive_kakapos()
	if alive.is_empty(): return

	# IBD warning bar at top-right
	if ibd >= Sim.B["ibd_warn"]:
		var col = Color(1.0, 0.2, 0.2) if ibd >= Sim.B["ibd_severe"] else Color(1.0, 0.7, 0.1)
		draw_string(font, Vector2(1060, 22),
			"⚠ IBD %.0f%%" % (ibd * 100),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)

func _draw_kakapo_panel():
	if selected_kakapo_name == "": return
	var k = Sim.get_kakapo(selected_kakapo_name)
	if k == null or not k.alive:
		selected_kakapo_name = ""; return

	var font = ThemeDB.fallback_font
	var px = 1280 - 240
	var py = 10
	var pw = 230
	var ph = 320
	draw_rect(Rect2(px, py, pw, ph), Color(0.05, 0.05, 0.08, 0.93))
	draw_rect(Rect2(px, py, pw, ph), Color(0.3, 0.3, 0.4, 0.7), false, 1.0)

	var fy = py + 22
	var lh = 20

	var sex_icon = "♂" if k.sex == Sim.KSex.MALE else "♀"
	draw_string(font, Vector2(px+10, fy), "%s %s  Age %d" % [k.name, sex_icon, k.age],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1,1,1))
	fy += lh + 4
	draw_string(font, Vector2(px+10, fy), Sim.get_personality_name(k.personality),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.7, 0.85, 1.0))
	fy += lh

	draw_string(font, Vector2(px+10, fy), "State: %s" % Sim.get_state_name(k.state),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.9, 0.9, 0.7))
	fy += lh

	draw_string(font, Vector2(px+10, fy), "Pos: (%d, %d)" % [k.pos.x, k.pos.y],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.7, 0.9, 0.7))
	fy += lh + 4

	# Weight bar
	draw_string(font, Vector2(px+10, fy), "Weight %.2f / %.1f kg" % [k.weight, k.weight_max],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85,0.85,0.85))
	fy += lh - 4
	_draw_bar(px+10, fy, pw-20, 8, k.weight / k.weight_max, Color(0.3, 0.9, 0.4), Color(0.15,0.15,0.15))
	fy += 14

	# Hunger bar
	draw_string(font, Vector2(px+10, fy), "Hunger %.0f%%" % k.hunger,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85,0.85,0.85))
	fy += lh - 4
	_draw_bar(px+10, fy, pw-20, 8, k.hunger / 100.0, Color(0.9, 0.75, 0.2), Color(0.15,0.15,0.15))
	fy += 14

	# Stress bar
	draw_string(font, Vector2(px+10, fy), "Stress %.0f%%" % k.stress,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85,0.85,0.85))
	fy += lh - 4
	_draw_bar(px+10, fy, pw-20, 8, k.stress / 100.0, Color(0.95, 0.35, 0.2), Color(0.15,0.15,0.15))
	fy += 14

	if k.sick:
		draw_string(font, Vector2(px+10, fy), "🦠 SICK (%d days)" % k.sick_days,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.8, 0.3, 1.0))
		fy += lh

	if k.sex == Sim.KSex.FEMALE:
		if k.eggs > 0:
			draw_string(font, Vector2(px+10, fy), "🥚 Eggs: %d (day %d/%d)" % [k.eggs, k.egg_days, int(Sim.B["incubation_days"])],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.95, 0.6))
			fy += lh
		if k.chicks.size() > 0:
			draw_string(font, Vector2(px+10, fy), "🐥 Chicks: %d" % k.chicks.size(),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.85, 0.4))
			fy += lh

	if k.partner_name != "":
		draw_string(font, Vector2(px+10, fy), "Partner: %s" % k.partner_name,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.7, 0.85))
		fy += lh

	if not k.history.is_empty():
		fy += 4
		draw_string(font, Vector2(px+10, fy), k.history[-1],
			HORIZONTAL_ALIGNMENT_LEFT, pw-20, 11, Color(0.65, 0.65, 0.65))

	# Vet button (shown when sick or critical)
	if k.sick or k.state == Sim.KState.CRITICAL:
		var vet_y = 800 - 52 - 30
		var vet_col = Color(0.7, 0.2, 0.2) if Sim.budget < Sim.COST_VET else Color(0.2, 0.6, 0.35)
		draw_rect(Rect2(px, vet_y, pw, 24), vet_col)
		draw_string(font, Vector2(px + 10, vet_y + 17),
			"🏥 Call Vet  −$%d" % int(Sim.COST_VET),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1))

func _draw_report_panel():
	if report_text == "": return
	var font = ThemeDB.fallback_font
	var px = 8
	var py = 10
	var pw = 350
	var lines = report_text.split("\n")
	var max_lines = mini(lines.size(), 24)
	var ph = max_lines * 16 + 12
	draw_rect(Rect2(px, py, pw, ph), Color(0.04, 0.04, 0.06, 0.88))
	var fy = py + 14
	for i in max_lines:
		var line = lines[i]
		var col = Color(0.9, 0.9, 0.9)
		if line.begins_with("═") or line.begins_with("─"):  col = Color(0.5, 0.6, 0.5)
		elif "CRITICAL" in line: col = Color(1.0, 0.3, 0.3)
		elif "sick" in line:     col = Color(0.8, 0.3, 1.0)
		elif "MAST" in line:     col = Color(0.4, 1.0, 0.4)
		elif "booming" in line:  col = Color(1.0, 0.9, 0.2)
		elif "nest" in line.to_lower(): col = Color(0.6, 1.0, 0.5)
		elif "💀" in line:       col = Color(1.0, 0.4, 0.4)
		draw_string(font, Vector2(px+8, fy), line,
			HORIZONTAL_ALIGNMENT_LEFT, pw-16, 11, col)
		fy += 16

func _draw_bar(x, y, w, h, ratio:float, fill:Color, bg:Color):
	draw_rect(Rect2(x, y, w, h), bg, true, 0, 2.0)
	if ratio > 0:
		draw_rect(Rect2(x, y, int(w * clampf(ratio, 0.0, 1.0)), h), fill, true, 0, 2.0)

func _gui_input(event):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var by_ = 800 - 52
		if event.position.y >= by_:
			# Speed buttons
			for i in SPEEDS.size():
				var bx = 20 + i * 72
				if event.position.x >= bx and event.position.x <= bx + 64:
					speed_idx = i
					queue_redraw()
					accept_event()
					return
			# Tool buttons (right side of bottom bar)
			if _game_world:
				for i in TOOL_LABELS.size():
					var bx = 1280 - 200 + i * 64
					if event.position.x >= bx and event.position.x <= bx + 56:
						_game_world.tool_mode = i
						queue_redraw()
						accept_event()
						return
		# Vet button in kakapo panel
		if selected_kakapo_name != "" and event.position.x >= 1280 - 230 and event.position.x <= 1280 - 10:
			var vet_y = 800 - 52 - 30
			if event.position.y >= vet_y and event.position.y <= vet_y + 24:
				Sim.call_vet(selected_kakapo_name)
				accept_event()
				return

func _unhandled_input(event):
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_SPACE: speed_idx = 0 if speed_idx > 0 else 1
			KEY_1:     speed_idx = 1
			KEY_2:     speed_idx = 2
			KEY_3:     speed_idx = 3
			KEY_4:     speed_idx = 4
			KEY_ESCAPE: selected_kakapo_name = ""
		queue_redraw()
