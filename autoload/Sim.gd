## Sim.gd — Simulation Manager (Autoload)
## All simulation state and logic. Presentation layer reads from here.
extends Node

# ── SIGNALS ──────────────────────────────────────────────────────────────────
signal day_advanced(day: int)
signal mast_triggered(day: int)
signal kakapo_died(kname: String, cause: String)
signal chick_born(kname: String, kmother: String)
signal disease_outbreak(disease_name: String, kakapo_name: String)
signal report_ready(report: String)
signal event_fired(text: String)
@warning_ignore("unused_signal")
signal kakapo_selected(kname: String)

# ── CONSTANTS ─────────────────────────────────────────────────────────────────
const COLS := 22
const ROWS := 16
const TILE_SIZE := 36

const ISLAND_MAP := [
	"XXRRRRRRPPPPSSSSLLWWXX",
	"XRRRRRRPPPPPSSSSLWWWXX",
	"XRRRRRPPPPPSSSSSLLLWXX",
	"XRRRRPPPPPSSSSSLLLLWWX",
	"XRRRPPPPPSSSS.SLLLLWWX",
	"XRRPPPPP.SSSS..SLLLWWX",
	"XRRPPPP.SSSS...SLLLWWX",
	"XRPPPP.SSSS....SLLWWWX",
	"XRPPP.SSSSS....SLWWWWX",
	"XRPPP.SSSSS...SLWWWWXX",
	"XRRPP.SSSSS..SLLLWWWXX",
	"XRRRP.PSSSS.SLLLLLWWXX",
	"XRRRRPPPSSSSSLLLLWWWXX",
	"XXRRRPPPSSSSSLLLWWWXXX",
	"XXXRRPPPSSSSLLLLWWXXXX",
	"XXXXRPPPSSSSLLWWWXXXXX",
]

const TERRAIN_FOOD_MAX := {"R":90,"P":75,"S":40,"L":20,"W":30,".":35,"X":0}
const TERRAIN_COVER    := {"R":0.9,"P":0.8,"S":0.5,"L":0.25,"W":0.6,".":0.2,"X":0.0}
const TERRAIN_ELEV     := {"R":1,"P":1,"S":1,"L":3,"W":0,".":1,"X":2}
const TERRAIN_NUTRITION:= {"R":0.15,"P":0.72,"S":0.60,"L":0.30,"W":0.50,".":0.45,"X":0.0}

const SEASONS := ["Spring","Summer","Autumn","Winter"]
const CHICK_NAMES := [
	"Ao","Wiremu","Tui","Koru","Manaia","Aroha","Rewa","Tane",
	"Pounamu","Hine","Aotea","Rangi","Parata","Kiri","Ngata",
	"Moana","Hemi","Rata","Torea","Huia","Kea","Manu",
]

const B := {
	"ripeness_base":       0.00055,
	"ripeness_fertilize":  0.00090,
	"mast_threshold":      0.75,
	"female_breed_weight": 1.90,
	"male_breed_weight":   1.50,
	"female_weight_max":   4.2,
	"male_weight_max":     3.5,
	"weight_gain_full":    0.010,
	"weight_gain_ok":      0.004,
	"weight_loss_hungry":  -0.015,
	"weight_loss_crit":    -0.022,
	"weight_idle_decay":   0.002,
	"food_eat":            8.0,
	"food_regen_base":     1.2,
	"food_regen_rain":     2.0,
	"food_regen_drought":  0.3,
	"adult_weekly_mort":   0.003,
	"crit_weekly_mort":    0.10,
	"stoat_mast_spawn":    0.12,
	"rat_spawn":           0.04,
	"disease_spread_r":    2,
	"disease_infect":      0.10,
	"disease_mort":        0.008,
	"disease_recover":     0.04,
	"ibd_warn":            0.125,
	"ibd_severe":          0.25,
	"chick_independence":  90,
	"incubation_days":     30,
}

# ── TILE DATA ─────────────────────────────────────────────────────────────────
class KTile:
	var x: int
	var y: int
	var terrain: String
	var food: float
	var food_max: float
	var ripeness: float = 0.0
	var nutrition_mix: float = 0.5
	var has_trap: bool = false
	var trap_maint: float = 80.0
	var rat_pressure: float = 0.0
	var stoat_pressure: float = 0.0
	var supplement: float = 0.0
	var fertilized: bool = false

	func _init(px:int, py:int, t:String, rng:RandomNumberGenerator):
		x = px; y = py; terrain = t
		food_max = Sim.TERRAIN_FOOD_MAX.get(t, 0)
		food = food_max * rng.randf_range(0.5, 0.9)
		if t == "R":
			ripeness = rng.randf_range(0.18, 0.35)
		nutrition_mix = Sim.TERRAIN_NUTRITION.get(t, 0.5)
		has_trap = t in ["R","P","W","L"] and rng.randf() < 0.35
		trap_maint = rng.randf_range(60, 90)

	var passable: bool:
		get: return terrain != "X"

	var total_pressure: float:
		get: return rat_pressure + stoat_pressure

	var available_food: float:
		get: return food + supplement

# ── KAKAPO DATA ───────────────────────────────────────────────────────────────
enum KState {RESTING, FORAGING, TRAVELING, BOOMING, EVALUATING, NESTING, CHICK_CARE, ALERT, CRITICAL, SICK}
enum KSex   {MALE, FEMALE}
enum KPersonality {BOLD, CAUTIOUS, DOMINANT, SEDENTARY, CURIOUS}

class KakapoData:
	var name: String
	var sex: KSex
	var age: int
	var weight: float
	var personality: KPersonality
	var genome: Array   # Array of 8 pairs [int,int]
	var pos: Vector2i
	var state: KState = KState.RESTING
	var hunger: float = 70.0
	var stress: float = 5.0
	var sick: bool = false
	var sick_days: int = 0
	var repro_state: String = "INACTIVE"
	var partner_name: String = ""
	var chicks: Array = []
	var history: Array = []
	var alive: bool = true
	var diet_log: Array = []
	var eggs: int = 0
	var egg_days: int = 0
	var moves_today: int = 0

	func _init(n:String, s:KSex, a:int, w:float, p:KPersonality, g:Array, position:Vector2i):
		name=n; sex=s; age=a; weight=w; personality=p; genome=g; pos=position

	func log_event(day:int, msg:String):
		history.append("Day %d: %s" % [day, msg])

	var weight_max: float:
		get: return Sim.B["female_weight_max"] if sex == KSex.FEMALE else Sim.B["male_weight_max"]

	var breed_ready: bool:
		get:
			var t = Sim.B["female_breed_weight"] if sex == KSex.FEMALE else Sim.B["male_breed_weight"]
			return weight >= t

	var critical_weight: float:
		get: return 0.95 if sex == KSex.FEMALE else 0.75

	var alert_threshold: float:
		get:
			var base = 60.0
			match personality:
				KPersonality.BOLD:     return base + 20
				KPersonality.CAUTIOUS: return base - 20
			return base

	var max_daily_moves: int:
		get:
			match personality:
				KPersonality.BOLD:      return 4
				KPersonality.CURIOUS:   return 4
				KPersonality.DOMINANT:  return 3
				KPersonality.SEDENTARY: return 1
			return 2

	func boom_score() -> float:
		var base = weight / weight_max
		var dom  = 1.2 if personality == KPersonality.DOMINANT else 1.0
		var hlth = 0.4 if state in [KState.CRITICAL, KState.SICK] else 1.0
		return base * dom * hlth

	func avg_nutrition() -> float:
		if diet_log.is_empty(): return 0.4
		var s = 0.0
		for v in diet_log: s += v
		return s / diet_log.size()

# ── PREDATOR DATA ─────────────────────────────────────────────────────────────
class PredatorData:
	var species: String
	var pos: Vector2i
	var hunger: float = 50.0
	var alive: bool = true
	var days_alive: int = 0
	var attacked_today: bool = false

	func _init(sp:String, p:Vector2i):
		species=sp; pos=p

	var hunt_radius: int:
		get:
			match species:
				"stoat": return 2
				"cat":   return 3
			return 1

	var move_speed: int:
		get:
			match species:
				"stoat": return 3
				"cat":   return 4
			return 2

	var lifespan: int:
		get:
			match species:
				"rat":  return 270
				"cat":  return 9999
			return 180

# ── GENOME HELPERS ────────────────────────────────────────────────────────────
static func make_genome(seed_val: int) -> Array:
	var srng = RandomNumberGenerator.new()
	srng.seed = seed_val
	var g = []
	for _i in 8:
		g.append([srng.randi() % 16, srng.randi() % 16])
	return g

static func calc_ibd(g1: Array, g2: Array) -> float:
	if g1.is_empty() or g2.is_empty(): return 0.5
	var shared = 0.0
	for i in 8:
		var a = g1[i]; var b = g2[i]
		var intersection = 0
		for v in a:
			if v in b: intersection += 1
		shared += float(intersection) / 2.0
	return shared / 8.0

static func compat_stars(ibd_val: float) -> int:
	if ibd_val < 0.05: return 5
	if ibd_val < 0.10: return 4
	if ibd_val < 0.15: return 3
	if ibd_val < 0.22: return 2
	return 1

static func child_genome(g1: Array, g2: Array, srng: RandomNumberGenerator) -> Array:
	var g = []
	for i in 8:
		g.append([g1[i][srng.randi() % 2], g2[i][srng.randi() % 2]])
	return g

# ── SIMULATION STATE ──────────────────────────────────────────────────────────
var rng := RandomNumberGenerator.new()
var grid: Array = []          # Array[Array[KTile]]
var kakapos: Array = []       # Array[KakapoData]
var predators: Array = []     # Array[PredatorData]
var disease_infected: Dictionary = {"Aspergillosis": [], "Sinusitis": []}
var disease_immune: Dictionary  = {"Aspergillosis": [], "Sinusitis": []}

var day: int = 0
var mast_active: bool = false
var mast_days_count: int = 0
var mast_log: Array = []
var weather: String = "clear"
var weather_days_left: int = 0
var collapsed: bool = false
var chick_name_idx: int = 0
var fertilized_tiles: Dictionary = {}   # Vector2i -> true
var scenario: String = "ATTENTIVE"
var day_events: Array = []

# ── BUDGET & PLAYER ACTIONS ───────────────────────────────────────────────────
const BUDGET_ANNUAL     := 15000.0
const COST_TRAP         := 500.0
const COST_TRAP_MAINT   := 50.0   # per month per trap
const COST_SUPPLEMENT   := 20.0   # per day per tile
const COST_VET          := 2000.0

var budget: float = 20000.0
var supplement_tiles: Dictionary = {}   # Vector2i -> true
signal budget_changed(amount: float)

# ── INIT ──────────────────────────────────────────────────────────────────────
func _ready():
	rng.seed = 42
	_build_grid()
	_build_population()

func _build_grid():
	grid = []
	for y in ROWS:
		var row = []
		for x in COLS:
			var ch = ISLAND_MAP[y].substr(x, 1)
			row.append(KTile.new(x, y, ch, rng))
		grid.append(row)

func _build_population():
	var configs = [
		["Sirocco",   KSex.MALE,    30, 1.72, KPersonality.BOLD,       101,  Vector2i(3,3)],
		["Sinbad",    KSex.MALE,    28, 1.85, KPersonality.DOMINANT,   347,  Vector2i(18,3)],
		["Lisa",      KSex.FEMALE,  22, 2.10, KPersonality.CAUTIOUS,   593,  Vector2i(2,5)],
		["Cyndy",     KSex.FEMALE,  19, 1.98, KPersonality.CAUTIOUS,   812,  Vector2i(4,7)],
		["Nora",      KSex.FEMALE,  17, 1.75, KPersonality.CURIOUS,    1204, Vector2i(8,4)],
		["Pura",      KSex.FEMALE,  15, 1.82, KPersonality.SEDENTARY,  1567, Vector2i(10,8)],
		["Trevor",    KSex.MALE,    24, 1.60, KPersonality.BOLD,       2089, Vector2i(7,6)],
		["Bluster",   KSex.MALE,    20, 1.55, KPersonality.DOMINANT,   2743, Vector2i(17,5)],
		["Esperanza", KSex.FEMALE,   5, 1.40, KPersonality.CURIOUS,    3301, Vector2i(9,9)],
		["Jake",      KSex.MALE,    26, 1.68, KPersonality.SEDENTARY,  4187, Vector2i(11,6)],
		["Demo",      KSex.MALE,    18, 1.52, KPersonality.BOLD,       5029, Vector2i(6,3)],
		["Marian",    KSex.FEMALE,  21, 2.05, KPersonality.BOLD,       6611, Vector2i(3,8)],
	]
	for c in configs:
		var k = KakapoData.new(c[0], c[1], c[2], c[3], c[4], make_genome(c[5]), c[6])
		kakapos.append(k)

# ── GRID HELPERS ──────────────────────────────────────────────────────────────
func get_tile(pos: Vector2i) -> KTile:
	if pos.x < 0 or pos.x >= COLS or pos.y < 0 or pos.y >= ROWS:
		return null
	return grid[pos.y][pos.x]

func alive_kakapos() -> Array:
	return kakapos.filter(func(k): return k.alive)

func alive_predators() -> Array:
	return predators.filter(func(p): return p.alive)

func tiles_of_type(t: String) -> Array:
	var result = []
	for y in ROWS:
		for x in COLS:
			if grid[y][x].terrain == t:
				result.append(Vector2i(x, y))
	return result

func avg_ripeness() -> float:
	var rimu = tiles_of_type("R")
	if rimu.is_empty(): return 0.0
	var s = 0.0
	for p in rimu: s += get_tile(p).ripeness
	return s / rimu.size()

func pop_ibd() -> float:
	var alive = alive_kakapos()
	if alive.size() < 2: return 0.0
	var total = 0.0; var count = 0
	for i in alive.size():
		for j in range(i+1, alive.size()):
			total += calc_ibd(alive[i].genome, alive[j].genome)
			count += 1
	return total / count if count > 0 else 0.0

func season() -> String:
	return SEASONS[mini(3, int((day % 365) / 91.0))]

func year_num() -> int:
	return int(day / 365.0)

func random_edge_pos() -> Vector2i:
	var edges = []
	for x in COLS:
		edges.append(Vector2i(x, 0))
		edges.append(Vector2i(x, ROWS-1))
	for y in ROWS:
		edges.append(Vector2i(0, y))
		edges.append(Vector2i(COLS-1, y))
	edges = edges.filter(func(p): return get_tile(p) and get_tile(p).passable)
	if edges.is_empty(): return Vector2i(1,1)
	return edges[rng.randi() % edges.size()]

# ── PATHFINDING (BFS) ─────────────────────────────────────────────────────────
func bfs_next_step(start: Vector2i, goal: Vector2i) -> Vector2i:
	if start == goal: return Vector2i(-1,-1)
	var visited = {}; visited[start] = true
	var queue = [[start, []]]
	var dirs = [Vector2i(-1,0), Vector2i(1,0), Vector2i(0,-1), Vector2i(0,1)]
	while not queue.is_empty():
		var item = queue.pop_front()
		var pos: Vector2i = item[0]
		var path: Array = item[1]
		for d in dirs:
			var nxt = pos + d
			if not visited.has(nxt):
				var t = get_tile(nxt)
				if t and t.passable:
					var new_path = path.duplicate()
					new_path.append(nxt)
					if nxt == goal:
						return new_path[0] if new_path.size() > 0 else Vector2i(-1,-1)
					visited[nxt] = true
					queue.append([nxt, new_path])
	return Vector2i(-1,-1)

func manhattan(a: Vector2i, b: Vector2i) -> int:
	return abs(a.x - b.x) + abs(a.y - b.y)

# ── MAIN TICK ─────────────────────────────────────────────────────────────────
func advance_day():
	day += 1
	day_events = []

	_update_weather()
	_tick_tiles()
	_check_mast()
	_tick_predators()
	_tick_kakapos()
	_tick_disease()
	_tick_budget()

	if mast_active and day % 14 == 0:
		_resolve_breeding()
	if day % 7 == 0:
		_mortality()

func _tick_budget():
	# Annual budget refill at start of each year (day 365, 730, etc.)
	if day > 0 and day % 365 == 0:
		budget += BUDGET_ANNUAL
		budget_changed.emit(budget)
		_add_event("💰 Annual budget +$%d  (total $%d)" % [int(BUDGET_ANNUAL), int(budget)])

	# Supplement cost: $20/day per active tile
	if not supplement_tiles.is_empty():
		var cost = supplement_tiles.size() * COST_SUPPLEMENT
		budget = maxf(0.0, budget - cost)
		budget_changed.emit(budget)

	# Trap maintenance: $50/month per trap (every 30 days)
	if day % 30 == 0:
		var trap_count = 0
		for row in grid:
			for t in row:
				if t.has_trap: trap_count += 1
		if trap_count > 0:
			var cost = trap_count * COST_TRAP_MAINT
			budget = maxf(0.0, budget - cost)
			budget_changed.emit(budget)

# ── PLAYER ACTIONS ────────────────────────────────────────────────────────────
func place_trap(pos: Vector2i) -> bool:
	var t = get_tile(pos)
	if t == null or t.terrain in ["W", "X"] or t.has_trap:
		return false
	if budget < COST_TRAP:
		_add_event("❌ Not enough budget for trap ($%d needed)" % int(COST_TRAP))
		return false
	t.has_trap = true
	t.trap_maint = 80.0
	budget -= COST_TRAP
	budget_changed.emit(budget)
	_add_event("🪤 Trap placed at (%d,%d)  −$%d" % [pos.x, pos.y, int(COST_TRAP)])
	return true

func remove_trap(pos: Vector2i) -> bool:
	var t = get_tile(pos)
	if t == null or not t.has_trap: return false
	t.has_trap = false
	t.trap_maint = 0.0
	return true

func toggle_supplement(pos: Vector2i) -> bool:
	var t = get_tile(pos)
	if t == null or t.terrain in ["W", "X"]: return false
	if supplement_tiles.has(pos):
		supplement_tiles.erase(pos)
		t.supplement = 0.0
		_add_event("🌿 Supplement removed at (%d,%d)" % [pos.x, pos.y])
	else:
		if budget < COST_SUPPLEMENT:
			_add_event("❌ Not enough budget for supplement ($%d/day)" % int(COST_SUPPLEMENT))
			return false
		supplement_tiles[pos] = true
		t.supplement = 30.0
		_add_event("🌿 Supplement station at (%d,%d)  −$%d/day" % [pos.x, pos.y, int(COST_SUPPLEMENT)])
	return true

func call_vet(kname: String) -> bool:
	var k = get_kakapo(kname)
	if k == null or not k.alive: return false
	if budget < COST_VET:
		_add_event("❌ Not enough budget for vet ($%d needed)" % int(COST_VET))
		return false
	budget -= COST_VET
	budget_changed.emit(budget)
	k.weight = maxf(k.weight, k.critical_weight * 1.3)
	k.hunger = maxf(k.hunger, 60.0)
	k.stress = minf(k.stress, 40.0)
	if k.sick:
		k.sick = false
		k.sick_days = 0
	if k.state == KState.CRITICAL:
		k.state = KState.RESTING
	_add_event("🏥 Vet visit: %s stabilised  −$%d" % [kname, int(COST_VET)])
	return true

	_check_collapse()
	if scenario == "ATTENTIVE":
		_ranger_actions()

	day_advanced.emit(day)
	if day_events.size() > 0:
		var report = _build_report()
		report_ready.emit(report)

# ── WEATHER ──────────────────────────────────────────────────────────────────
func _update_weather():
	if weather_days_left > 0:
		weather_days_left -= 1
		return
	var roll = rng.randf()
	var conditions = ["clear","rain","hot","storm","drought"]
	var weights: Array
	match season():
		"Winter":  weights = [0.20, 0.35, 0.05, 0.25, 0.15]
		"Summer":  weights = [0.45, 0.20, 0.20, 0.05, 0.10]
		_:         weights = [0.35, 0.30, 0.05, 0.15, 0.15]
	var cumulative = 0.0
	var new_weather = "clear"
	for i in conditions.size():
		cumulative += weights[i]
		if roll < cumulative:
			new_weather = conditions[i]; break
	if new_weather != weather:
		weather = new_weather
		weather_days_left = rng.randi_range(2, 8)
		_add_event("Weather changed: %s" % weather.to_upper())

# ── TILE TICK ─────────────────────────────────────────────────────────────────
func _tick_tiles():
	# Reset pressure
	for y in ROWS:
		for x in COLS:
			grid[y][x].rat_pressure = 0.0
			grid[y][x].stoat_pressure = 0.0

	# Spread pressure from predator positions
	for pred in alive_predators():
		var r = pred.hunt_radius
		for dy in range(-r, r+1):
			for dx in range(-r, r+1):
				var nx = pred.pos.x + dx
				var ny = pred.pos.y + dy
				if nx >= 0 and nx < COLS and ny >= 0 and ny < ROWS:
					var decay = 1.0 - float(abs(dx)+abs(dy)) / float(r*2+1)
					match pred.species:
						"rat":   grid[ny][nx].rat_pressure   += 0.15 * decay
						"stoat": grid[ny][nx].stoat_pressure += 0.25 * decay
						"cat":   grid[ny][nx].stoat_pressure += 0.55 * decay

	# Tick each tile
	for y in ROWS:
		for x in COLS:
			var t: KTile = grid[y][x]
			if not t.passable: continue

			# Food regen
			var regen = B["food_regen_base"]
			match weather:
				"rain":    regen = B["food_regen_rain"]
				"drought": regen = B["food_regen_drought"]
				"storm":   regen *= 0.4
			if t.terrain == "R" and mast_active: regen *= 1.5
			t.food = minf(t.food_max, t.food + regen)

			# Ripeness (rimu only)
			if t.terrain == "R":
				var gain = B["ripeness_fertilize"] if t.fertilized else B["ripeness_base"]
				if weather == "hot": gain *= 1.35
				t.ripeness = minf(1.0, t.ripeness + gain)

			# Trap decay
			if t.has_trap:
				t.trap_maint = maxf(0.0, t.trap_maint - 3.5)

			# Supplement decay
			t.supplement = maxf(0.0, t.supplement - 1.5)

# ── MAST ─────────────────────────────────────────────────────────────────────
func _check_mast():
	var ripe = avg_ripeness()
	if not mast_active and ripe >= B["mast_threshold"]:
		mast_active = true
		mast_log.append(day)
		_add_event("🌿 MAST TRIGGERED — ripeness %.2f" % ripe)
		mast_triggered.emit(day)
		for k in alive_kakapos():
			if k.breed_ready and k.age >= 4:
				k.repro_state = "READY"
				k.log_event(day, "Breeding readiness triggered.")

	if mast_active:
		mast_days_count += 1
		if mast_days_count > 180:
			mast_active = false
			mast_days_count = 0
			for y in ROWS:
				for x in COLS:
					if grid[y][x].terrain == "R":
						grid[y][x].ripeness *= 0.22
			_add_event("🍂 Mast season ended.")
			for k in alive_kakapos():
				if k.repro_state == "READY":
					k.repro_state = "INACTIVE"

# ── PREDATORS ────────────────────────────────────────────────────────────────
func _tick_predators():
	# Spawn
	if mast_active and rng.randf() < B["stoat_mast_spawn"]:
		predators.append(PredatorData.new("stoat", random_edge_pos()))
		_add_event("🐾 Stoat detected on island perimeter!")

	if rng.randf() < B["rat_spawn"]:
		var w_tiles = tiles_of_type("W")
		var pos = w_tiles[rng.randi() % w_tiles.size()] if not w_tiles.is_empty() else random_edge_pos()
		predators.append(PredatorData.new("rat", pos))

	if rng.randf() < 0.0008:
		predators.append(PredatorData.new("cat", random_edge_pos()))
		_add_event("🐱 CAT DETECTED! Urgent response needed.")

	# Reset attack flag
	for pred in predators: pred.attacked_today = false

	# Move and hunt
	for pred in alive_predators():
		pred.days_alive += 1
		pred.hunger = minf(100, pred.hunger + 3)

		# Die of age
		if pred.days_alive > pred.lifespan:
			pred.alive = false
			continue

		# Trap check
		var t = get_tile(pred.pos)
		if t and t.has_trap and t.trap_maint > 20 and rng.randf() < 0.35:
			pred.alive = false
			_add_event("🪤 %s caught in trap at (%d,%d)" % [pred.species.capitalize(), pred.pos.x, pred.pos.y])
			continue

		# Find nearest prey
		var prey_nearby = alive_kakapos().filter(func(k):
			return manhattan(pred.pos, k.pos) <= pred.hunt_radius)

		if not prey_nearby.is_empty():
			var target_k: KakapoData = prey_nearby[0]
			for _pk in prey_nearby:
				if manhattan(pred.pos, _pk.pos) < manhattan(pred.pos, target_k.pos):
					target_k = _pk

			# Move toward prey
			var step = bfs_next_step(pred.pos, target_k.pos)
			if step != Vector2i(-1,-1):
				pred.pos = step

			# Attack check
			var attack_dist = 0 if (target_k.state == KState.NESTING and target_k.eggs > 0) else 1
			if manhattan(pred.pos, target_k.pos) <= attack_dist and not pred.attacked_today:
				_predator_attack(pred, target_k)
				pred.attacked_today = true
		else:
			# Wander
			for _m in rng.randi_range(1, pred.move_speed):
				var dirs = [Vector2i(-1,0), Vector2i(1,0), Vector2i(0,-1), Vector2i(0,1)]
				dirs.shuffle()
				for d in dirs:
					var nxt = pred.pos + d
					var nt = get_tile(nxt)
					if nt and nt.passable:
						pred.pos = nxt
						break

	# Cleanup dead predators
	predators = predators.filter(func(p): return p.alive)

func _predator_attack(pred: PredatorData, k: KakapoData):
	var atk = {"rat":0.25,"stoat":0.55,"cat":0.85}.get(pred.species, 0.3)
	var cover = TERRAIN_COVER.get(get_tile(k.pos).terrain if get_tile(k.pos) else "S", 0.5)
	var dodge = 0.3 if k.state == KState.ALERT else 0.1
	if k.personality == KPersonality.CAUTIOUS: dodge += 0.15
	if k.personality == KPersonality.BOLD:     dodge -= 0.10
	var success = atk * (1.0 - cover) * (1.0 - dodge)

	# Nesting + eggs: require exact tile, "found nest" probability
	if k.sex == KSex.FEMALE and k.eggs > 0:
		if pred.pos != k.pos: return
		var found_prob = atk * (1.0 - cover * 0.8)
		if rng.randf() < found_prob:
			k.eggs = maxi(0, k.eggs - 1)
			pred.hunger = maxf(0, pred.hunger - 30)
			_add_event("🥚✗ %s lost an egg to %s!" % [k.name, pred.species])
		return

	# Direct attack
	if rng.randf() < success:
		var damage = atk * rng.randf_range(0.1, 0.4)
		k.weight = maxf(0.3, k.weight - damage)
		k.stress = minf(100, k.stress + 40)
		k.state = KState.ALERT
		pred.hunger = maxf(0, pred.hunger - 40)
		_add_event("⚠ %s attacked by %s (−%.2fkg)" % [k.name, pred.species, damage])
		k.log_event(day, "Attacked by %s, escaped (−%.2fkg)." % [pred.species, damage])

# ── KAKAPOS ───────────────────────────────────────────────────────────────────
func _tick_kakapos():
	for k in kakapos:
		if not k.alive: continue
		k.moves_today = 0

		# Stress from predators
		var tile_pressure = get_tile(k.pos).total_pressure if get_tile(k.pos) else 0.0
		k.stress += tile_pressure * 20.0
		k.stress -= 7.0
		k.stress = clampf(k.stress, 0.0, 100.0)

		# Hunger decay
		var hdecay = 5.5 if weather == "storm" else 4.0
		k.hunger = maxf(0.0, k.hunger - hdecay)

		# Weight update
		var delta = _weight_delta(k)
		if k.state == KState.BOOMING: delta -= 0.008
		k.weight = clampf(k.weight + delta, 0.3, k.weight_max)

		# Movement
		_move_kakapo(k)

		# State update
		_update_state(k)

		# Egg incubation
		if k.sex == KSex.FEMALE and k.eggs > 0:
			k.egg_days += 1
			if k.egg_days >= B["incubation_days"]:
				_hatch_eggs(k)

		# Chick aging
		var still_dependent = []
		for chick in k.chicks:
			chick["age"] = chick.get("age", 0) + 1
			if chick["age"] >= B["chick_independence"]:
				_graduate_chick(chick)
				k.log_event(day, "%s is independent!" % chick["name"])
			else:
				still_dependent.append(chick)
		k.chicks = still_dependent

func _weight_delta(k: KakapoData) -> float:
	var food_scores = {"R":0.85,"P":0.75,"S":0.55,"L":0.45,"W":0.50,".":0.50}
	var t = get_tile(k.pos)
	var food_score = food_scores.get(t.terrain if t else "S", 0.6)
	food_score -= k.stress / 200.0
	if k.personality == KPersonality.SEDENTARY: food_score = minf(1.0, food_score * 1.15)
	food_score = maxf(0.0, food_score)

	if k.state == KState.CRITICAL: return B["weight_loss_crit"]
	elif food_score >= 0.70:
		var prox = k.weight / k.weight_max
		return maxf(0.0, B["weight_gain_full"] * (1.0 - prox * 0.7)) - B["weight_idle_decay"]
	elif food_score >= 0.50:
		return B["weight_gain_ok"] - B["weight_idle_decay"]
	else:
		return B["weight_loss_hungry"]

func _move_kakapo(k: KakapoData):
	if k.state == KState.CRITICAL: return

	# Nesting females: brief nocturnal forage when hungry
	if k.state == KState.NESTING:
		if k.hunger > 35: return
		var best_adj = Vector2i(-1,-1)
		var best_food = -1.0
		for d in [Vector2i(-1,0), Vector2i(1,0), Vector2i(0,-1), Vector2i(0,1)]:
			var nxt = k.pos + d
			var nt = get_tile(nxt)
			if nt and nt.passable and nt.available_food > best_food:
				best_food = nt.available_food
				best_adj = nxt
		if best_adj != Vector2i(-1,-1) and best_food > 3.0:
			var nt = get_tile(best_adj)
			var eaten = minf(B["food_eat"] * 1.5, minf(nt.available_food, 100.0 - k.hunger))
			nt.food = maxf(0, nt.food - eaten * 0.6)
			nt.supplement = maxf(0, nt.supplement - eaten * 0.4)
			k.hunger = minf(100, k.hunger + eaten)
			k.diet_log.append(nt.nutrition_mix)
			if k.diet_log.size() > 60: k.diet_log.pop_front()
		return

	if k.state == KState.ALERT:
		var neighbors = []
		for d in [Vector2i(-1,0),Vector2i(1,0),Vector2i(0,-1),Vector2i(0,1)]:
			var nt = get_tile(k.pos + d)
			if nt and nt.passable: neighbors.append(k.pos + d)
		if not neighbors.is_empty():
			neighbors.sort_custom(func(a,b):
				return TERRAIN_COVER.get(get_tile(a).terrain,"S") > TERRAIN_COVER.get(get_tile(b).terrain,"S"))
			k.pos = neighbors[0]
		return

	if k.moves_today >= k.max_daily_moves: return

	var target = _choose_target(k)
	if target == Vector2i(-1,-1): return

	var step = bfs_next_step(k.pos, target)
	if step != Vector2i(-1,-1):
		k.pos = step
		k.moves_today += 1
		# Eat at new tile
		var t = get_tile(k.pos)
		if t and t.available_food > 5.0 and k.hunger < 85.0:
			var eaten = minf(B["food_eat"], minf(t.available_food, 100.0 - k.hunger))
			t.food = maxf(0, t.food - eaten * 0.6)
			t.supplement = maxf(0, t.supplement - eaten * 0.4)
			k.hunger = minf(100, k.hunger + eaten)
			k.diet_log.append(t.nutrition_mix)
			if k.diet_log.size() > 60: k.diet_log.pop_front()

func _choose_target(k: KakapoData) -> Vector2i:
	# Mast: males to lek, females to lek to evaluate
	if mast_active and k.breed_ready and k.age >= 4:
		if k.repro_state == "READY":
			var lek = tiles_of_type("L")
			if not lek.is_empty(): return lek[rng.randi() % lek.size()]

	# Hungry: find best food nearby
	if k.hunger < 60:
		var radius = 6 if k.personality == KPersonality.BOLD else 3
		var best = Vector2i(-1,-1)
		var best_score = -999.0
		for dy in range(-radius, radius+1):
			for dx in range(-radius, radius+1):
				var p = Vector2i(k.pos.x + dx, k.pos.y + dy)
				var t = get_tile(p)
				if t and t.passable:
					var score = t.available_food - t.total_pressure * 20.0
					if score > best_score:
						best_score = score; best = p
		return best

	if k.personality == KPersonality.SEDENTARY: return Vector2i(-1,-1)

	# Wander
	if rng.randf() < 0.4:
		var wx = k.pos.x + rng.randi_range(-3, 3)
		var wy = k.pos.y + rng.randi_range(-3, 3)
		var wt = get_tile(Vector2i(wx, wy))
		if wt and wt.passable: return Vector2i(wx, wy)

	return Vector2i(-1,-1)

func _update_state(k: KakapoData):
	if k.weight <= k.critical_weight:
		if k.state != KState.CRITICAL:
			k.log_event(day, "CRITICAL weight (%.2fkg)" % k.weight)
		k.state = KState.CRITICAL; return
	if k.sick and k.sick_days > 3:
		k.state = KState.SICK; return
	if k.stress >= k.alert_threshold:
		k.state = KState.ALERT; return
	if k.repro_state == "NESTING":
		k.state = KState.NESTING; return
	if k.repro_state == "REARING":
		k.state = KState.CHICK_CARE; return
	if mast_active and k.breed_ready and k.age >= 4:
		if k.sex == KSex.MALE and k.repro_state == "READY":
			k.state = KState.BOOMING; return
		if k.sex == KSex.FEMALE and k.repro_state == "READY":
			k.state = KState.EVALUATING; return
	if k.hunger < 55:
		k.state = KState.FORAGING
	else:
		k.state = KState.RESTING

# ── EGGS & CHICKS ─────────────────────────────────────────────────────────────
func _hatch_eggs(k: KakapoData):
	var t = get_tile(k.pos)
	var survived = 0
	for _e in k.eggs:
		var base = 0.94
		var penalty = (t.rat_pressure * 0.12 + t.stoat_pressure * 0.28) if t else 0.0
		if rng.randf() < maxf(0.05, base - penalty):
			survived += 1
	for _s in survived:
		var male_prob = 0.72 - k.avg_nutrition() * 0.44
		var chick_sex = KSex.MALE if rng.randf() < male_prob else KSex.FEMALE
		var cname = CHICK_NAMES[chick_name_idx % CHICK_NAMES.size()]
		chick_name_idx += 1
		var partner = _find_kakapo(k.partner_name)
		var fg = partner.genome if partner else make_genome(rng.randi())
		k.chicks.append({
			"name": cname, "sex": chick_sex,
			"mother": k.name, "father": k.partner_name,
			"age": 0, "pos": k.pos,
			"mg": k.genome, "fg": fg
		})
		k.log_event(day, "Chick %s (%s) hatched!" % [cname, "M" if chick_sex == KSex.MALE else "F"])
		_add_event("🐣 %s hatched! (♀%s × ♂%s)" % [cname, k.name, k.partner_name])
		chick_born.emit(cname, k.name)
	var lost = k.eggs - survived
	if lost > 0:
		_add_event("🥚✗ %s lost %d egg(s)" % [k.name, lost])
		k.log_event(day, "%d egg(s) lost (pressure %.2f)" % [lost, t.total_pressure if t else 0])
	k.eggs = 0; k.egg_days = 0
	k.repro_state = "REARING" if survived > 0 else "INACTIVE"
	if survived == 0: k.partner_name = ""

func _graduate_chick(chick: Dictionary):
	var weight_start = (B["female_breed_weight"] if chick["sex"] == KSex.FEMALE else B["male_breed_weight"]) * 0.72
	var genome = child_genome(chick["mg"], chick["fg"], rng)
	var personalities = [KPersonality.BOLD, KPersonality.CAUTIOUS, KPersonality.DOMINANT,
						 KPersonality.SEDENTARY, KPersonality.CURIOUS]
	var agent = KakapoData.new(
		chick["name"], chick["sex"], 0, weight_start,
		personalities[rng.randi() % personalities.size()],
		genome, chick.get("pos", Vector2i(4,4))
	)
	agent.log_event(day, "Independent (♀%s × ♂%s)" % [chick["mother"], chick["father"]])
	kakapos.append(agent)
	_add_event("🌱 %s (%s) joined population!" % [chick["name"], "M" if chick["sex"] == KSex.MALE else "F"])

func _find_kakapo(n: String) -> KakapoData:
	for k in kakapos:
		if k.name == n: return k
	return null

# ── BREEDING ─────────────────────────────────────────────────────────────────
func _resolve_breeding():
	var lek_set = {}
	for p in tiles_of_type("L"): lek_set[p] = true

	var females = alive_kakapos().filter(func(k):
		return k.sex == KSex.FEMALE and k.repro_state == "READY" and lek_set.has(k.pos))
	var males = alive_kakapos().filter(func(k):
		return k.sex == KSex.MALE and k.repro_state == "READY" and lek_set.has(k.pos))

	if females.is_empty() or males.is_empty(): return

	for f: KakapoData in females:
		var best_m: KakapoData = null
		var best_score = -1.0
		for m: KakapoData in males:
			var t = get_tile(m.pos)
			var sc = (m.boom_score() * 0.35
				+ (1.0 - calc_ibd(f.genome, m.genome)) * 0.30
				+ (float(TERRAIN_ELEV.get(t.terrain if t else "S", 1)) / 3.0) * 0.25
				+ maxf(0.0, 1.0 - (t.total_pressure if t else 0) * 2.0) * 0.10)
			if sc > best_score:
				best_score = sc; best_m = m

		if best_m == null or best_score < 0.28: continue

		var ibd_val = calc_ibd(f.genome, best_m.genome)
		var clutch = [1,2,2,3][rng.randi() % 4]
		f.partner_name = best_m.name
		f.repro_state = "NESTING"
		f.eggs = clutch; f.egg_days = 0
		best_m.repro_state = "PAIRED"
		f.log_event(day, "Paired with %s (%d★, IBD %.0f%%). Clutch: %d" % [
			best_m.name, compat_stars(ibd_val), ibd_val * 100, clutch])
		_add_event("💚 %s × %s — %d egg(s) [%d★]" % [f.name, best_m.name, clutch, compat_stars(ibd_val)])

# ── DISEASE ───────────────────────────────────────────────────────────────────
func _tick_disease():
	var alive = alive_kakapos()
	for disease_name in disease_infected.keys():
		var infected_names: Array = disease_infected[disease_name]
		var immune_names: Array = disease_immune[disease_name]

		# Spread
		for sick_name in infected_names.duplicate():
			var sick_k = _find_kakapo(sick_name)
			if sick_k == null or not sick_k.alive: continue
			for other in alive:
				if other.name in infected_names or other.name in immune_names: continue
				if manhattan(sick_k.pos, other.pos) <= B["disease_spread_r"]:
					var suscept = 1.0
					if other.stress > 50: suscept *= 1.4
					if other.weight < other.weight_max * 0.6: suscept *= 1.3
					if rng.randf() < B["disease_infect"] * suscept:
						infected_names.append(other.name)
						other.sick = true
						other.log_event(day, "Contracted %s." % disease_name)
						_add_event("🦠 %s infected with %s!" % [other.name, disease_name])
						disease_outbreak.emit(disease_name, other.name)

		# Progression
		for k in alive:
			if not k.name in infected_names: continue
			k.sick = true; k.sick_days += 1
			k.weight = maxf(0.3, k.weight - B["disease_mort"])
			if rng.randf() < B["disease_recover"]:
				infected_names.erase(k.name)
				immune_names.append(k.name)
				k.sick = k.name in infected_names
				if not k.sick:
					k.sick_days = 0
					k.log_event(day, "Recovered from %s." % disease_name)
					_add_event("💊 %s recovered from %s." % [k.name, disease_name])

	# Random outbreak
	if rng.randf() < 0.0015 and not alive.is_empty():
		var dnames = disease_infected.keys()
		var dname = dnames[rng.randi() % dnames.size()]
		var candidates = alive.filter(func(k):
			return not k.name in disease_infected[dname] and not k.name in disease_immune[dname])
		if not candidates.is_empty():
			var pz: KakapoData = candidates[rng.randi() % candidates.size()]
			disease_infected[dname].append(pz.name)
			pz.sick = true
			_add_event("🦠 %s outbreak! Patient zero: %s" % [dname, pz.name])

# ── MORTALITY ─────────────────────────────────────────────────────────────────
func _mortality():
	for k in alive_kakapos():
		var total = B["adult_weekly_mort"]
		var t = get_tile(k.pos)
		total += (t.stoat_pressure * 0.03) if t else 0.0
		if k.state == KState.CRITICAL: total += B["crit_weekly_mort"]
		if k.sick and k.sick_days > 14: total += 0.015
		if k.age > 55: total += 0.006
		if rng.randf() < total:
			var cause = "critical weight" if k.state == KState.CRITICAL \
				else "disease" if k.sick \
				else "old age" if k.age > 55 \
				else "natural causes"
			k.alive = false
			k.log_event(day, "Died — %s (%.2fkg, age %d)" % [cause, k.weight, k.age])
			_add_event("💀 %s — %s (%.2fkg)" % [k.name, cause, k.weight])
			kakapo_died.emit(k.name, cause)

# ── RANGER ACTIONS ────────────────────────────────────────────────────────────
func _ranger_actions():
	var ripe = avg_ripeness()
	for y in ROWS:
		for x in COLS:
			var t: KTile = grid[y][x]
			if t.has_trap and t.trap_maint < 40:
				t.trap_maint = 90.0
			if t.terrain == "R" and ripe > 0.45:
				t.fertilized = true
			if t.terrain in ["R","P"] and mast_active:
				t.nutrition_mix = minf(t.nutrition_mix + 0.005, 0.55)
				t.supplement = minf(t.supplement + 2.0, 20.0)

# ── COLLAPSE ─────────────────────────────────────────────────────────────────
func _check_collapse():
	var alive = alive_kakapos()
	if alive.size() < 4:
		var males = alive.filter(func(k): return k.sex == KSex.MALE)
		var females = alive.filter(func(k): return k.sex == KSex.FEMALE)
		if males.is_empty() or females.is_empty():
			collapsed = true

# ── EVENTS ───────────────────────────────────────────────────────────────────
func _add_event(text: String):
	day_events.append(text)
	event_fired.emit(text)

# ── REPORT ────────────────────────────────────────────────────────────────────
func _build_report() -> String:
	var alive = alive_kakapos()
	var lines = []
	lines.append("═══ Day %d | %s Y%d | %s | Pop: %d ═══" % [
		day, season(), year_num()+1, weather.to_upper(), alive.size()])
	lines.append("Ripeness: %.2f | %s | IBD: %.0f%% | Predators: %d" % [
		avg_ripeness(),
		"🌿 MAST ACTIVE" if mast_active else "No mast",
		pop_ibd() * 100,
		alive_predators().size()
	])
	lines.append("─────────────────────────────────────")
	for k in alive:
		var tags = []
		if k.state == KState.CRITICAL:   tags.append("⚠ CRITICAL")
		if k.sick:                        tags.append("🦠 sick")
		if k.state == KState.BOOMING:    tags.append("🔊 booming")
		if k.state == KState.NESTING:    tags.append("🥚 %de" % k.eggs)
		if k.state == KState.CHICK_CARE: tags.append("🐥 %d" % k.chicks.size())
		lines.append("%s %s %.2fkg H:%.0f%% [%s] %s" % [
			k.name, "M" if k.sex == KSex.MALE else "F",
			k.weight, k.hunger,
			["REST","FORG","TRAV","BOOM","EVAL","NEST","CHIK","ALRT","CRIT","SICK"][k.state],
			" ".join(tags)
		])
	if not day_events.is_empty():
		lines.append("─────────────────────────────────────")
		for e in day_events.slice(0, 8):
			lines.append(e)
	return "\n".join(lines)

# ── PUBLIC HELPERS ────────────────────────────────────────────────────────────
func get_kakapo(kname: String) -> KakapoData:
	return _find_kakapo(kname)

func get_state_name(state: KState) -> String:
	return ["Resting","Foraging","Traveling","Booming","Evaluating",
			"Nesting","Chick care","Alert","Critical","Sick"][state]

func get_personality_name(p: KPersonality) -> String:
	return ["Bold","Cautious","Dominant","Sedentary","Curious"][p]
