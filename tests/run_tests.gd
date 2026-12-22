extends Node3D
## Headless rules and rig checks. Run: ~/.agents/bin/gt test .
var fail := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		fail += 1
		printerr("FAIL " + what)
	else:
		print("ok " + what)

func _ready() -> void:
	G.no_save = true
	_breeding(); _save(); _old_save(); _theft(); _feeding(); _eggs(); _farm(); _wild(); _rigs(); _sounds()
	print("tests done, failed=%d" % fail)
	get_tree().quit(1 if fail else 0)

func _breeding() -> void:
	var have := {"emberpup": 1, "mossback": 1, "puddlepuff": 1}
	for i in 12:
		for r in Data.RECIPES:
			if have.has(r[0]) and have.has(r[1]): have[r[2]] = 1
	check(have.size() == Data.breeds.size(), "every breed can be bred starting from the three starters (%d/%d)" % [have.size(), Data.breeds.size()])
	check(Data.recipe("puddlepuff", "emberpup") == Data.recipe("emberpup", "puddlepuff"), "recipes work in either order")
	G.reset()
	var a := G.make_dragon("emberpup"); var b := G.make_dragon("puddlepuff")
	G.add_dragon(a); G.add_dragon(b)
	G.scales = 0
	check(G.breed_pair(a, b) == "" and G.eggs.is_empty(), "no scales, no egg")
	G.scales = 500
	var c := G.breed_pair(a, b)
	check(c in ["emberpup", "puddlepuff", "sparkwing"] and G.eggs.size() == 1, "a pair makes one egg")
	var s0 := G.scales
	check(G.breed_pair(a, b) == "" and G.scales == s0, "a full nest refuses and does not charge")
	var got := {}
	for i in 200:
		G.eggs = []; G.scales = 999
		got[G.breed_pair(a, b)] = true
	check(got.size() == 3, "recipe child and both parents all turn up")

func _save() -> void:
	G.reset()
	for b in ["emberpup", "moonwisp"]: G.add_dragon(G.make_dragon(b))
	G.add_egg(G.make_dragon("frostmane"))
	G.scales = 777; G.up.vault = 2; G.count("fed", 3)
	var code := G.export_code()
	var nm: String = G.dragons[1].name
	G.reset()
	check(not G.import_code("rubbish!!") and G.dragons.is_empty(), "a bad backup code changes nothing")
	check(G.import_code(code), "backup code loads")
	check(G.scales == 777 and G.dragons.size() == 2 and G.dragons[1].name == nm and G.up.vault == 2 and G.st.fed == 3, "backup restores everything")
	check(G.squad.has(G.dragons[0].id) and typeof(G.eggs[0].baby.id) == TYPE_INT, "ids stay whole numbers, squad survives")

func _old_save() -> void:
	# A version 1 save: six foods, no fish log, the old pond timer and the shorter goal list.
	for q in [[2, "planted"], [4, "caught"], [5, "breeds"], [8, "gathered"], [9, "breeds"], [14, "species"], [15, ""]]:
		G.reset()
		G.add_dragon(G.make_dragon("emberpup"))
		var d := G.to_dict()
		d.v = 1.0
		d.guide = float(q[0])
		d.fish_t = 12.0
		d.food = {"berry": 5.0, "melon": 0.0, "pepper": 0.0, "root": 0.0, "fish": 3.0, "honey": 2.0}
		for k in ["wild", "fish_log"]: d.erase(k)
		var code := Marshalls.raw_to_base64(JSON.stringify(d).to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))
		G.reset()
		check(G.import_code(code) and G.goal().get("key", "") == q[1], "older save on goal %d carries on at '%s'" % q)
	check(int(G.food.fish) == 3 and int(G.food.nut) == 0 and G.stock("pond") == 6 and G.fish_log.is_empty(), "older save keeps its food and gets a full pond")

func _theft() -> void:
	G.reset()
	for b in ["emberpup", "mossback", "puddlepuff"]: G.add_dragon(G.make_dragon(b))
	G.scales = 1000; G.wood = 100; G.trips = 5
	for i in 30: G.steal(.1)
	check(G.scales >= G.vault(), "raiders can never dig into the vault (%d left)" % G.scales)
	for i in 40:
		G.last_t = G.now() - 90000
		G._offline()
	check(G.dragons.size() == 3, "being away never costs a dragon")
	check(G.dragons[0].happy >= 0 and G.dragons[0].full >= 0, "being away never goes below zero")
	check(not G.report.is_empty(), "an absence report is made")
	G.report = {}

func _feeding() -> void:
	G.reset()
	var d := G.make_dragon("emberpup")
	G.add_dragon(d)
	for f in Data.FOOD_ORDER: G.food[f] = 3
	d.full = 20.0
	check(G.feed(d, d.love) == "love" and d.known.get("love", false), "favourite food is recognised and remembered")
	var h: float = d.happy
	check(G.feed(d, d.hate) == "hate" and d.happy < h, "hated food makes it grumpy")
	d.full = 100.0
	var n: int = G.food[d.like]
	check(G.feed(d, d.like) == "full" and G.food[d.like] == n, "a full dragon does not waste food")
	G.food[d.like] = 0
	d.full = 10.0
	check(G.feed(d, d.like) == "none", "cannot feed what you do not have")
	var set1 := {}
	for i in 40:
		var q := G.make_dragon("emberpup")
		set1["%s%s%s%s" % [q.love, q.spot, q.personality, q.habit]] = 1
		if q.love == q.hate or q.spot == q.tickle: check(false, "likes and dislikes clash")
	check(set1.size() > 30, "same-breed dragons still differ (%d of 40 unique)" % set1.size())

func _eggs() -> void:
	G.reset()
	G.add_egg(G.make_dragon("sunsovereign"))
	var e: Dictionary = G.eggs[0]
	check(absf(G.egg_left(e) - 900.0) < 2.0, "the best egg takes 15 minutes")
	for i in 5000: G.warm_egg(e, 5)
	check(G.egg_left(e) > 530.0, "warming skips at most 40%")
	e.t0 -= 2000
	check(G.egg_left(e) == 0.0, "eggs finish while you are away")
	G.hatch(e)
	check(G.dragons.size() == 1 and G.eggs.is_empty(), "hatching moves it from nest to farm")

func _farm() -> void:
	G.reset()
	var n := G.plots.size()
	G.scales = 9999; G.wood = 999
	check(G.buy_upgrade("plots") and G.plots.size() == n + 2, "plot upgrade adds two plots")
	G.plant(0, "berry")
	check(G.plot_progress(0) < .1, "crops start small")
	G.plots[0].t0 -= 60
	var b: int = G.food.berry
	check(G.plot_progress(0) == 1.0 and G.harvest(0) == 3 and G.food.berry == b + 3 and G.plot_progress(0) == -1.0, "harvest pays out and clears the plot")
	for k in Data.UPGRADES:
		for i in 9: G.scales = 99999; G.wood = 9999; G.buy_upgrade(k)
		check(int(G.up[k]) == Data.UPGRADES[k].max, "%s stops at its top level" % k)
	check(HomeWorld.PLOTS.size() >= G.plot_count() and HomeWorld.NESTS.size() >= G.nest_count(), "the farm has a place for every plot and nest")

func _wild() -> void:
	G.reset()
	for k in Data.WILD:
		var q: Dictionary = Data.WILD[k]
		check(G.stock(k) == q.max, "%s starts full" % k)
		check(G.take_wild(k) == 1 and G.stock(k) == q.max - 1, "%s gives one piece at a time" % k)
		check(G.take_wild(k, 99) == q.max - 1 and G.stock(k) == 0 and G.take_wild(k) == 0, "%s runs out and never goes below zero" % k)
		G.wild[k] -= q.every
		check(G.stock(k) == 1, "%s grows one piece back" % k)
		G.wild[k] -= q.every * 100
		check(G.stock(k) == q.max and G.take_wild(k) == 1 and G.stock(k) == q.max - 1, "%s stops growing when full" % k)
	for where in ["home", "sky"]:
		var got := {}
		var rare := [0, 0]
		for i in 3000:
			for l in 2:
				var id := Data.roll_fish(where, l == 1)
				got[id] = 1
				if Data.FISH[id].rarity >= 2: rare[l] += 1
		var want := Data.FISH.keys().filter(func(id): return Data.FISH[id].where in [where, "both"])
		check(got.size() == want.size(), "every %s fish turns up, and no others" % where)
		check(rare[1] > rare[0] * 1.5, "lucky picks find more rare fish in the %s pond (%s)" % [where, rare])
	var a := G.catch_fish("carp")
	check(a.first and not a.record and a.food == "fish" and a.n == 2 and a.cm >= 28 and a.cm <= 60, "first catch is logged")
	G.fish_log.carp.best = 10
	var b := G.catch_fish("carp")
	check(not b.first and b.record and G.fish_log.carp.n == 2 and G.fish_log.carp.best == b.cm, "a bigger one sets a record")
	G.fish_log.carp.best = 999
	check(not G.catch_fish("carp").record and G.fish_log.carp.best == 999, "a smaller one does not")
	var bad := []
	for f in Data.FOOD_ORDER:
		if not Data.FOODS.has(f) or not Props.has("food_" + f) or not ResourceLoader.exists("res://assets/icons/%s.svg" % f): bad.append(f)
	for id in Data.FISH:
		if not Data.FOODS.has(Data.FISH[id].food) or not ResourceLoader.exists("res://assets/icons/fish_%s.svg" % id): bad.append(id)
	for e in Data.ELEMENTS:
		if not Data.DIGS.has(e) or Data.DIGS[e].any(func(f): return not Data.FOODS.has(f)): bad.append(e)
	check(bad.is_empty() and Data.FOOD_ORDER.size() == Data.FOODS.size(), "every food and fish has a model and icon %s" % str(bad))

func _rigs() -> void:
	var acts := []
	for m in (load("res://scripts/dragon_rig.gd") as GDScript).get_script_method_list():
		if m.name.begins_with("_a_"): acts.append(m.name.substr(3))
	var bad := {}
	for b in Data.breeds:
		var r := DragonRig.create(b.id)
		add_child(r)
		r.set_process(false)
		for s in ["idle", "sit", "lie", "sleep", "fly", "dazed"]:
			r.state = s
			for i in 20: r._time += .033; r.step(.033)
			if not _sane(r): bad[b.id + ":" + s] = 1
		r.state = "idle"
		for a in acts:
			r.play(a, .8)
			for i in 26: r._time += .033; r.step(.033)
			if not _sane(r) or r.action != "": bad[b.id + ":" + a] = 1
		for sp in [.5, 1.5, 4.0]:
			r.speed = sp
			for i in 20: r._time += .033; r.step(.033)
			if not _sane(r): bad[b.id + ":walk"] = 1
		r.speed = 0.0
		for i in 60: r._time += .033; r.step(.033)
		for q in ["hind_c_l", "hind_c_r", "front_c_l", "front_c_r"]:
			var y: float = r.bone_pos(q).y - r._rest[q].y
			if absf(y) > .07: bad["%s paw %s off ground by %.2f" % [b.id, q, y]] = 1
		r.queue_free()
	check(bad.is_empty(), "%d actions on %d breeds stay stable and paws rest on the ground %s" % [acts.size(), Data.breeds.size(), str(bad.keys())])

func _sane(r: DragonRig) -> bool:
	for n in ["head", "tail6", "wing_3_l", "front_c_l", "hind_c_r"]:
		var p := r.bone_pos(n)
		if not p.is_finite() or p.length() > 9.0: return false
	return true

func _sounds() -> void:
	var miss := []
	for n in ["chirp","coo","purr","grumble","huff","whine","giggle","yawn","snore","sneeze","roar_big","baby_squeak","yelp","flap","whoosh_dive","step","land","roll","shake","sniff",
		"bite_soft","bite_crunch","gulp","lick","scrub","splash","ball_bounce","ball_throw","ball_catch","rub","egg_wobble","egg_crack","egg_hatch","egg_lay","dig","pluck","crate_open",
		"crate_break","build","gate_open","horn","breath_fire","breath_frost","breath_leaf","breath_storm","breath_stone","breath_moon","thorns_burn","rock_smash","rune_charge","freeze_crack","reel","line_snap","bees","bubble_pop",
		"daze","grab","alert","alarm","hit","loot","ui_tap","ui_back","ui_open","ui_close","ui_error","ui_swipe","scales","heart","level_up","discover","success","amb_farm","amb_sky","music_home","music_trip"]:
		if Sfx.takes(n).is_empty(): miss.append(n)
	check(miss.is_empty(), "every sound the game plays exists %s" % str(miss))
