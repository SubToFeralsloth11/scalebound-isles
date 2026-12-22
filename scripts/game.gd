extends Node
## Player state: currencies, dragons, eggs, farm, upgrades. Saved to user://save.json.

signal changed
signal toast(text: String, icon: String)

const SAVE := "user://save.json"
const LOOT := ["scales", "wood", "crystal"]

var scales := 150
var wood := 8
var crystal := 2
var food := {}
var dragons: Array = []
var eggs: Array = []        ## in nests: {breed, t0, dur, genes, warm}
var egg_bag: Array = []     ## waiting for a nest: {breed, luck}
var book := {}              ## breed -> times hatched
var seen := {}              ## breed -> true once met on a trip
var recipes := {}           ## "a+b" -> result
var up := {"plots": 0, "nest": 0, "barn": 0, "vault": 0, "walls": 0}
var plots: Array = []
var squad: Array = []
var trips := 0
var raids_won := 0
var defended := 0
var next_id := 1
var guide := 0               ## index of the current goal
var st := {}                ## lifetime counters for goals
var wild := {}              ## farm food source -> time its regrowth is counted from
var fish_log := {}          ## fish id -> {n, best}
var last_t := 0.0
var play_t := 0.0
var raid_at := 0.0
var settings := {"sfx": true, "music": true, "haptics": true, "shadows": true, "scale": 1.0}
var report := {}
var no_save := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_game()
	var t := Timer.new()
	t.wait_time = 8.0
	t.autostart = true
	t.timeout.connect(save_game)
	add_child(t)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		save_game()


func now() -> float:
	return Time.get_unix_time_from_system()


func fresh() -> bool:
	return dragons.is_empty() and eggs.is_empty()


func to_dict() -> Dictionary:
	return {"v": 2, "scales": scales, "wood": wood, "crystal": crystal, "food": food, "dragons": dragons, "eggs": eggs, "egg_bag": egg_bag, "book": book,
		"seen": seen, "recipes": recipes, "up": up, "plots": plots, "squad": squad, "trips": trips, "raids_won": raids_won, "defended": defended,
		"next_id": next_id, "guide": guide, "t": now(), "raid_at": raid_at, "settings": settings, "st": st, "wild": wild, "fish_log": fish_log}


func save_game() -> void:
	if no_save or fresh():
		return
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(to_dict()))


func load_game() -> void:
	reset()
	if FileAccess.file_exists(SAVE):
		var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
		if d is Dictionary and d.has("dragons"):
			from_dict(d)
			_offline()


func reset() -> void:
	scales = 150; wood = 8; crystal = 2
	food = {"berry": 6, "melon": 2, "pepper": 2, "root": 1, "nut": 0, "honey": 0, "shroom": 0, "fish": 1, "bigfish": 0, "goldfish": 0}
	dragons = []; eggs = []; egg_bag = []; book = {}; seen = {}; recipes = {}
	up = {"plots": 0, "nest": 0, "barn": 0, "vault": 0, "walls": 0}
	plots = []; squad = []
	trips = 0; raids_won = 0; defended = 0; next_id = 1; guide = 0
	raid_at = now() + 480
	st = {}
	wild = {}
	fish_log = {}
	_fit_plots()


func from_dict(d: Dictionary) -> void:
	scales = int(d.scales); wood = int(d.wood); crystal = int(d.crystal)
	food.merge(d.food, true)
	dragons = d.dragons; eggs = d.eggs; egg_bag = d.egg_bag
	book = d.book; seen = d.seen; recipes = d.recipes
	up.merge(d.up, true)
	plots = d.plots
	squad = []
	for i in d.squad:
		squad.append(int(i))
	trips = int(d.trips); raids_won = int(d.raids_won); defended = int(d.defended)
	next_id = int(d.next_id); guide = int(d.guide); last_t = float(d.t); raid_at = float(d.raid_at)
	settings.merge(d.settings, true)
	st = d.get("st", {})
	wild = d.get("wild", {})
	fish_log = d.get("fish_log", {})
	if int(d.get("v", 1)) < 2:
		# Version 2 slotted three goals into the list; keep older saves on the goal they were doing.
		var was := guide
		for at in [4, 8, 14]:
			if was > at:
				guide += 1
	var all := dragons.duplicate()
	for e in eggs:
		all.append(e.baby)
	for x in all:
		x.id = int(x.id)
		x.level = int(x.level)
		x.stars = int(x.stars)
	_fit_plots()


func _fit_plots() -> void:
	while plots.size() < plot_count():
		plots.append({"crop": "", "t0": 0.0})


func _offline() -> void:
	var gone := now() - last_t
	if gone > 60:
		for d in dragons:
			d.full = maxf(minf(d.full, 25.0), d.full - gone / 90.0)
			d.dirt = minf(maxf(d.dirt, .7), d.dirt + gone / 20000.0)
			d.happy = maxf(minf(d.happy, 35.0), d.happy - gone / 900.0)
	# Raiders may visit while you are away. Awake, happy dragons at home drive them off.
	if gone > 3600 and trips >= 3 and dragons.size() >= 2:
		var defence: float = up.walls * 14.0 + dragons.size() * 5.0
		for d in dragons:
			defence += d.level * 1.5
		var attack := randf_range(20, 60) + dragons.size() * 3.0
		if defence >= attack:
			var gift := 20 + randi() % 40
			scales += gift
			report = {"won": true, "scales": gift, "hero": dragons.pick_random().name}
		else:
			var lost := steal(.10)
			report = {"won": false, "lost": lost, "hero": dragons.pick_random().name}


## Removes a share of unprotected scales and wood; returns what was taken.
func steal(share: float) -> Dictionary:
	share *= 1.0 - up.walls * .15
	var s := int(maxf(0.0, scales - vault()) * share)
	var w := int(maxf(0.0, wood - vault() * .1) * share)
	scales -= s
	wood -= w
	changed.emit()
	return {"scales": s, "wood": w}


func vault() -> int:
	return [150, 400, 1000, 2500, 6000][int(up.vault)]


func plot_count() -> int:
	return 4 + int(up.plots) * 2


func nest_count() -> int:
	return 1 + int(up.nest)


func barn_count() -> int:
	return 6 + int(up.barn) * 4


# --- dragons ------------------------------------------------------------------------------------------

func make_dragon(breed: String, luck := 0.0, parents: Array = []) -> Dictionary:
	var stars := 1
	for i in 4:
		if randf() < .34 + luck * .12:
			stars += 1
	var pers: String = Data.PERSONALITIES.keys().pick_random()
	if parents.size() == 2 and randf() < .6:
		pers = parents.pick_random().personality
	var foods: Array = Data.FOOD_ORDER.duplicate()
	foods.shuffle()
	if parents.size() == 2 and randf() < .4:
		var f: String = parents.pick_random().love
		foods.erase(f)
		foods.push_front(f)
	var spots: Array = Data.SPOTS.keys()
	spots.shuffle()
	var names: Array = Data.NAMES.duplicate()
	for d in dragons:
		names.erase(d.name)
	var d := {"id": next_id, "breed": breed, "name": names.pick_random() if names.size() else "Dragon %d" % next_id, "personality": pers,
		"level": 1, "stars": stars, "size": snappedf(randf_range(.86, 1.10) + stars * .02, .01),
		"power": 8 + int(Data.by_id[breed].rarity) * 5 + stars * 2 + randi() % 4,
		"special": Data.POWERS.keys().pick_random() if randf() < .25 + stars * .13 else "",
		"love": foods[0], "like": foods[1], "hate": foods[-1], "spot": spots[0], "tickle": spots[1], "habit": Data.HABITS.pick_random(),
		"playful": snappedf(randf(), .01), "energy": snappedf(randf_range(.25, .95), .01), "voice": snappedf(_voice(breed), .01),
		"happy": 60.0, "full": 55.0, "dirt": 0.0, "grow": 0.0, "known": {}}
	next_id += 1
	return d


func _voice(breed: String) -> float:
	return {"chonk": 1.18, "drake": .86, "serpent": 1.02}[Data.rigs[breed].shape] * randf_range(.86, 1.16)


func add_dragon(d: Dictionary) -> bool:
	var first := not book.has(d.breed)
	dragons.append(d)
	book[d.breed] = int(book.get(d.breed, 0)) + 1
	if squad.size() < 3:
		squad.append(d.id)
	changed.emit()
	save_game()
	return first


func dragon(id: int) -> Dictionary:
	for d in dragons:
		if int(d.id) == id:
			return d
	return {}


func squad_dragons() -> Array:
	var a := []
	for i in squad:
		var d := dragon(int(i))
		if not d.is_empty():
			a.append(d)
	return a


func grown(d: Dictionary) -> float:
	return clampf(d.grow, 0.0, 1.0)


func size_of(d: Dictionary) -> float:
	return float(d.size) * lerpf(.55, 1.0, grown(d)) * (1.0 + (d.level - 1) * .015)


func power_of(d: Dictionary) -> int:
	return int(d.power + (d.level - 1) * 4 + (3 if d.happy > 70 else 0))


func level_cost(d: Dictionary) -> Dictionary:
	var l: int = d.level
	return {"scales": int(35 * pow(1.45, l - 1) * (1 + Data.by_id[d.breed].rarity * .4)), "crystal": maxi(0, l - 2)}


func can_pay(c: Dictionary) -> bool:
	return scales >= int(c.get("scales", 0)) and wood >= int(c.get("wood", 0)) and crystal >= int(c.get("crystal", 0))


func pay(c: Dictionary) -> bool:
	if not can_pay(c):
		return false
	scales -= int(c.get("scales", 0))
	wood -= int(c.get("wood", 0))
	crystal -= int(c.get("crystal", 0))
	changed.emit()
	return true


func gain(what: String, n: int) -> void:
	match what:
		"scales": scales += n
		"wood": wood += n
		"crystal": crystal += n
		_: food[what] = int(food.get(what, 0)) + n
	changed.emit()


func delight(d: Dictionary, n: float) -> void:
	d.happy = clampf(d.happy + n, 0.0, 100.0)
	d.grow = minf(1.0, d.grow + maxf(0.0, n) * .012)
	changed.emit()


## Feeds one item. Returns love, like, ok, hate or full.
func feed(d: Dictionary, item: String) -> String:
	if int(food.get(item, 0)) <= 0:
		return "none"
	var res := "ok"
	if item == d.hate:
		res = "hate"
		d.known.hate = true
	elif d.full >= 98:
		return "full"
	else:
		if item == d.love:
			res = "love"
			d.known.love = true
		elif item == d.like:
			res = "like"
		d.full = minf(100.0, d.full + Data.FOODS[item].food)
		d.grow = minf(1.0, d.grow + (.16 if res == "love" else .09))
	food[item] -= 1
	delight(d, {"love": 14.0, "like": 7.0, "ok": 4.0, "hate": -3.0}[res])
	return res


# --- eggs ---------------------------------------------------------------------------------------------

func recipe_key(a: String, b: String) -> String:
	return a + "+" + b if a < b else b + "+" + a


func breed_cost(a: Dictionary, b: Dictionary) -> Dictionary:
	var r := maxi(int(Data.by_id[a.breed].rarity), int(Data.by_id[b.breed].rarity))
	return {"scales": [40, 80, 180, 420, 900][r]}


func free_nest() -> bool:
	return eggs.size() < nest_count()


func breed_pair(a: Dictionary, b: Dictionary) -> String:
	if not free_nest() or not pay(breed_cost(a, b)):
		return ""
	var res := Data.recipe(a.breed, b.breed)
	var luck: float = (a.happy + b.happy) / 200.0 + (a.stars + b.stars) * .08
	var child: String
	if res != "" and randf() < .62 + luck * .15:
		child = res
	else:
		child = [a.breed, b.breed].pick_random()
	var baby := make_dragon(child, luck, [a, b])
	if a.breed != b.breed and child == res:
		recipes[recipe_key(a.breed, b.breed)] = res
	add_egg(baby)
	return child


func add_egg(baby: Dictionary) -> void:
	eggs.append({"baby": baby, "breed": baby.breed, "t0": now(), "dur": float(Data.by_id[baby.breed].minutes) * 60.0, "warm": 0.0})
	changed.emit()
	save_game()


func egg_left(e: Dictionary) -> float:
	return maxf(0.0, e.t0 + e.dur - now() - e.warm)


## Rubbing an egg warms it: up to 40% of its time can be skipped.
func warm_egg(e: Dictionary, sec: float) -> bool:
	if e.warm >= e.dur * .4:
		return false
	e.warm = minf(e.dur * .4, e.warm + sec)
	return true


func hatch(e: Dictionary) -> Dictionary:
	eggs.erase(e)
	var d: Dictionary = e.baby
	d.first = add_dragon(d)
	return d


# --- farm ---------------------------------------------------------------------------------------------

func plant(i: int, crop: String) -> bool:
	if not pay({"scales": Data.FOODS[crop].cost}):
		return false
	plots[i] = {"crop": crop, "t0": now()}
	return true


func plot_progress(i: int) -> float:
	var p: Dictionary = plots[i]
	if p.crop == "":
		return -1.0
	return clampf((now() - p.t0) / float(Data.FOODS[p.crop].grow), 0.0, 1.0)


func harvest(i: int) -> int:
	var crop: String = plots[i].crop
	var n: int = Data.FOODS[crop].yield
	plots[i] = {"crop": "", "t0": 0.0}
	gain(crop, n)
	return n


## Pieces of wild food ready at a farm source: pond, hive or tree.
func stock(k: String) -> int:
	var q: Dictionary = Data.WILD[k]
	return clampi(int((now() - float(wild.get(k, 0.0))) / q.every + .001), 0, q.max)


func take_wild(k: String, n := 1) -> int:
	n = mini(n, stock(k))
	var q: Dictionary = Data.WILD[k]
	wild[k] = maxf(float(wild.get(k, 0.0)), now() - q.every * q.max) + q.every * n
	return n


## Logs a caught fish. Returns {id, cm, first, record, food, n}; the caller hands out the food.
func catch_fish(id: String) -> Dictionary:
	var f: Dictionary = Data.FISH[id]
	var cm := int(lerpf(f.size[0], f.size[1], pow(randf(), 1.5)))
	var old: Dictionary = fish_log.get(id, {})
	var res := {"id": id, "cm": cm, "first": old.is_empty(), "record": not old.is_empty() and cm > int(old.best), "food": f.food, "n": int(f.n)}
	fish_log[id] = {"n": int(old.get("n", 0)) + 1, "best": maxi(cm, int(old.get("best", 0)))}
	count("caught")
	return res


func buy_upgrade(k: String) -> bool:
	var l: int = int(up[k])
	var u: Dictionary = Data.UPGRADES[k]
	if l >= u.max or not pay({"scales": u.cost[l], "wood": u.wood[l]}):
		return false
	up[k] = l + 1
	_fit_plots()
	changed.emit()
	save_game()
	return true


func _process(dt: float) -> void:
	play_t += dt
	for d in dragons:
		d.full = maxf(0.0, d.full - dt / 28.0)
		d.dirt = minf(1.0, d.dirt + dt / 1800.0)
		d.happy = maxf(0.0, d.happy - dt / (90.0 if d.full > 15 else 40.0))
		d.grow = minf(1.0, d.grow + dt / 900.0)


func count(k: String, n := 1) -> void:
	st[k] = int(st.get(k, 0)) + n
	changed.emit()


func goal() -> Dictionary:
	return Data.GOALS[guide] if guide < Data.GOALS.size() else {}


func goal_progress() -> int:
	var g := goal()
	if g.is_empty():
		return 0
	if g.key == "breeds":
		return book.size()
	if g.key == "species":
		return fish_log.size()
	return int(st.get(g.key, 0))


func goal_done() -> bool:
	return not goal().is_empty() and goal_progress() >= int(goal().n)


func export_code() -> String:
	return Marshalls.raw_to_base64(JSON.stringify(to_dict()).to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))


func import_code(code: String) -> bool:
	var raw := Marshalls.base64_to_raw(code.strip_edges())
	if raw.is_empty():
		return false
	var txt := raw.decompress_dynamic(4000000, FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8()
	var d = JSON.parse_string(txt)
	if not (d is Dictionary and d.has("dragons") and d.has("settings")):
		return false
	from_dict(d)
	save_game()
	changed.emit()
	return true
