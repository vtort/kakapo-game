extends Control

const TILE_SIZE := 36
const BOTTOM_BAR := 52

const TERRAIN_COLORS := {
	"R": Color(0.12, 0.32, 0.10),
	"P": Color(0.18, 0.45, 0.14),
	"S": Color(0.25, 0.52, 0.20),
	"L": Color(0.72, 0.62, 0.35),
	"W": Color(0.22, 0.55, 0.62),
	".": Color(0.45, 0.55, 0.30),
	"X": Color(0.08, 0.08, 0.08),
}

var selected_name: String = ""
var tool_mode: int = 0   # 0=select  1=trap  2=supplement
var cam_zoom: float = 1.0
var cam_offset: Vector2 = Vector2.ZERO
var _drag_origin: Vector2 = Vector2.ZERO
var _cam_at_drag: Vector2 = Vector2.ZERO
var _dragging: bool = false

func _ready():
	mouse_filter = Control.MOUSE_FILTER_PASS
	_center_camera()
	Sim.day_advanced.connect(func(_d): queue_redraw())

func _center_camera():
	var map_w = Sim.COLS * TILE_SIZE
	var map_h = Sim.ROWS * TILE_SIZE
	var vp_w = 1280.0
	var vp_h = 800.0 - BOTTOM_BAR
	cam_offset = Vector2((vp_w - map_w) / 2.0, (vp_h - map_h) / 2.0)

func _world_to_screen(wx: float, wy: float) -> Vector2:
	return Vector2(wx, wy) * cam_zoom + cam_offset

func _screen_to_tile(sp: Vector2) -> Vector2i:
	var w = (sp - cam_offset) / cam_zoom
	return Vector2i(int(w.x / TILE_SIZE), int(w.y / TILE_SIZE))

func _process(_delta):
	queue_redraw()

func _draw():
	if Sim.grid.is_empty(): return
	var ts = TILE_SIZE * cam_zoom

	for y in Sim.ROWS:
		for x in Sim.COLS:
			var t = Sim.grid[y][x]
			var base = TERRAIN_COLORS.get(t.terrain, Color(0.2, 0.2, 0.2))
			var food_ratio = t.food / t.food_max if t.food_max > 0 else 0.0
			var col = base.lerp(base * 0.5, 1.0 - food_ratio)
			if t.terrain == "R" and t.ripeness > 0.3:
				col = col.lerp(Color(0.6, 0.9, 0.2), (t.ripeness - 0.3) * 0.8)
			var sp = _world_to_screen(x * TILE_SIZE, y * TILE_SIZE)
			draw_rect(Rect2(sp, Vector2(ts, ts)), col)
			draw_rect(Rect2(sp, Vector2(ts, ts)), Color(0, 0, 0, 0.15), false, 0.5)
			var pressure = t.rat_pressure + t.stoat_pressure
			if pressure > 0.05:
				draw_rect(Rect2(sp, Vector2(ts, ts)),
					Color(0.9, 0.1, 0.1, minf(0.4, pressure * 0.7)))
			# Food dots — 3 dots max, appear as food fills up
			if t.food_max > 0 and food_ratio > 0.15:
				var dot_col = Color(0.55, 0.95, 0.3, 0.75) if t.terrain != "L" else Color(0.85, 0.75, 0.2, 0.75)
				var dot_r = maxf(2.0, 2.5 * cam_zoom)
				var offsets = [Vector2(ts*0.25, ts*0.25), Vector2(ts*0.65, ts*0.45), Vector2(ts*0.40, ts*0.70)]
				var dots_to_show = 1 if food_ratio < 0.45 else (2 if food_ratio < 0.75 else 3)
				for d in dots_to_show:
					draw_circle(sp + offsets[d], dot_r, dot_col)

			if t.has_trap:
				var tc = Color(0.9, 0.85, 0.0, 0.8) if t.trap_maint > 40 else Color(0.5, 0.5, 0.5, 0.5)
				var dot = _world_to_screen(x * TILE_SIZE + 6, y * TILE_SIZE + 6)
				draw_circle(dot, maxf(3.0, 4.0 * cam_zoom), tc)

	# Supplement tile overlays
	for pos in Sim.supplement_tiles:
		var sp2 = _world_to_screen(pos.x * TILE_SIZE, pos.y * TILE_SIZE)
		draw_rect(Rect2(sp2, Vector2(ts, ts)), Color(0.3, 1.0, 0.4, 0.25))
		draw_rect(Rect2(sp2, Vector2(ts, ts)), Color(0.3, 1.0, 0.4, 0.6), false, 1.5)

	# Hover tile highlight when tool active
	if tool_mode > 0:
		var hover_tile = _screen_to_tile(get_local_mouse_position())
		var hsp = _world_to_screen(hover_tile.x * TILE_SIZE, hover_tile.y * TILE_SIZE)
		var hcol = Color(0.9, 0.85, 0.1, 0.35) if tool_mode == 1 else Color(0.3, 1.0, 0.4, 0.35)
		draw_rect(Rect2(hsp, Vector2(ts, ts)), hcol)

	for pred in Sim.alive_predators():
		var cx = pred.pos.x * TILE_SIZE + TILE_SIZE * 0.5
		var cy = pred.pos.y * TILE_SIZE + TILE_SIZE * 0.5
		var c = _world_to_screen(cx, cy)
		var col = Color(1.0, 0.1, 0.1) if pred.species == "cat" \
			else Color(0.9, 0.6, 0.1) if pred.species == "stoat" \
			else Color(0.7, 0.5, 0.3)
		var s = ts * 0.25
		draw_line(Vector2(c.x - s, c.y - s), Vector2(c.x + s, c.y + s), col, 2.5)
		draw_line(Vector2(c.x + s, c.y - s), Vector2(c.x - s, c.y + s), col, 2.5)

	for k in Sim.kakapos:
		if not k.alive: continue
		var cx = k.pos.x * TILE_SIZE + TILE_SIZE * 0.5
		var cy = k.pos.y * TILE_SIZE + TILE_SIZE * 0.5
		var c = _world_to_screen(cx, cy)
		var r = ts * 0.30

		var ring_col = Color(0, 0, 0, 0)
		match k.state:
			Sim.KState.BOOMING:    ring_col = Color(1.0, 0.9, 0.0)
			Sim.KState.NESTING:    ring_col = Color(0.5, 1.0, 0.3)
			Sim.KState.ALERT:      ring_col = Color(1.0, 0.4, 0.0)
			Sim.KState.CRITICAL:   ring_col = Color(1.0, 0.0, 0.0)
			Sim.KState.SICK:       ring_col = Color(0.8, 0.2, 1.0)
			Sim.KState.CHICK_CARE: ring_col = Color(1.0, 0.8, 0.2)
		if ring_col.a > 0:
			draw_circle(c, r + 4.0, ring_col)

		var body_col: Color
		if k.state == Sim.KState.CRITICAL:   body_col = Color(1.0, 0.2, 0.2)
		elif k.sick:                          body_col = Color(0.7, 0.2, 0.9)
		elif k.sex == Sim.KSex.MALE:          body_col = Color(0.35, 0.65, 0.95)
		else:                                 body_col = Color(0.95, 0.55, 0.75)
		draw_circle(c, r, body_col)

		if k.eggs > 0:
			var egg_pos = _world_to_screen(cx + TILE_SIZE * 0.24, cy - TILE_SIZE * 0.24)
			draw_circle(egg_pos, maxf(3.0, 4.0 * cam_zoom), Color(1.0, 0.98, 0.75))

		if k.name == selected_name:
			draw_circle(c, r + 7.0, Color(1, 1, 1, 0.9), false, 2.0)
			draw_string(ThemeDB.fallback_font, Vector2(c.x - 18, c.y - r - 10),
				k.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1))

func _unhandled_input(event):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(get_local_mouse_position(), 1.15)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(get_local_mouse_position(), 1.0 / 1.15)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var tile = _screen_to_tile(get_local_mouse_position())
			match tool_mode:
				0:  # Select kakapo
					selected_name = ""
					for k in Sim.kakapos:
						if k.alive and k.pos == tile:
							selected_name = k.name
							break
					Sim.kakapo_selected.emit(selected_name)
				1:  # Place / remove trap
					if Sim.get_tile(tile) and Sim.get_tile(tile).has_trap:
						Sim.remove_trap(tile)
					else:
						Sim.place_trap(tile)
				2:  # Toggle supplement
					Sim.toggle_supplement(tile)
			get_viewport().set_input_as_handled()
		elif event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed:
				_dragging = true
				_drag_origin = get_local_mouse_position()
				_cam_at_drag = cam_offset
			else:
				_dragging = false
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.position, 1.0 + (event.factor - 1.0) * 2.0)
		get_viewport().set_input_as_handled()
	elif event is InputEventPanGesture:
		cam_offset -= event.delta * 2.0
		queue_redraw()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _dragging:
		cam_offset = _cam_at_drag + (get_local_mouse_position() - _drag_origin)
		queue_redraw()

func _gui_input(_event):
	pass

func _zoom_at(screen_pos: Vector2, factor: float):
	var new_zoom = clampf(cam_zoom * factor, 0.5, 4.0)
	# Keep point under cursor fixed
	cam_offset = screen_pos - (screen_pos - cam_offset) * (new_zoom / cam_zoom)
	cam_zoom = new_zoom
	queue_redraw()
