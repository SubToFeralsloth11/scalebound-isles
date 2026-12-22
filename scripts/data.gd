extends Node
## Static game data: breeds, recipes, foods, crops, upgrades, personalities.

const RARITY := ["Common", "Uncommon", "Rare", "Epic", "Legendary"]
const RARITY_COL := [Color("#8fd16a"), Color("#4fb8ff"), Color("#b57bff"), Color("#ff6fb5"), Color("#ffb52e")]
const ELEMENTS := {
	"ember": {"name": "Ember", "col": Color("#ff7a3c"), "power": "Fire line", "help": "Burns through thorn walls"},
	"frost": {"name": "Frost", "col": Color("#5fd4ff"), "power": "Frost line", "help": "Freezes guards solid for longer"},
	"leaf": {"name": "Leaf", "col": Color("#7ed957"), "power": "Pollen line", "help": "Finds extra materials in bushes"},
	"storm": {"name": "Storm", "col": Color("#ffd63a"), "power": "Lightning line", "help": "Powers up rune gates"},
	"stone": {"name": "Stone", "col": Color("#d58bff"), "power": "Rumble line", "help": "Smashes boulders and carries more"},
	"moon": {"name": "Moon", "col": Color("#a98bff"), "power": "Dream line", "help": "Sneaks past guards unseen"},
}
const FOODS := {
	"berry": {"name": "Sunberries", "grow": 25, "cost": 2, "yield": 3, "food": 14, "col": Color("#ff4f7b")},
	"melon": {"name": "Glow Melon", "grow": 75, "cost": 6, "yield": 2, "food": 26, "col": Color("#7fe35c")},
	"pepper": {"name": "Blaze Pepper", "grow": 150, "cost": 12, "yield": 3, "food": 24, "col": Color("#ff6a2b")},
	"root": {"name": "Moonroot", "grow": 300, "cost": 20, "yield": 3, "food": 34, "col": Color("#a884ff")},
	"fish": {"name": "Small Fish", "grow": 0, "cost": 0, "yield": 1, "food": 32, "col": Color("#58c8ff")},
	"honey": {"name": "Honeycomb", "grow": 0, "cost": 0, "yield": 1, "food": 38, "col": Color("#ffc02e")},
	"nut": {"name": "Toasty Nuts", "grow": 0, "cost": 0, "yield": 1, "food": 18, "col": Color("#d8924a")},
	"shroom": {"name": "Glowcaps", "grow": 0, "cost": 0, "yield": 1, "food": 24, "col": Color("#5ff0ff")},
	"bigfish": {"name": "Big Fish", "grow": 0, "cost": 0, "yield": 1, "food": 50, "col": Color("#ff8a5c")},
	"goldfish": {"name": "Golden Fish", "grow": 0, "cost": 0, "yield": 1, "food": 80, "col": Color("#ffd23f")},
}
const FOOD_ORDER := ["berry", "melon", "pepper", "root", "nut", "honey", "shroom", "fish", "bigfish", "goldfish"]
## What a stolen sack can hold: everything but the prize catch.
const SACK_FOODS := ["berry", "melon", "pepper", "root", "nut", "honey", "shroom", "fish", "bigfish"]
## What a farm dragon digs up, by element.
const DIGS := {"ember": ["pepper", "nut"], "frost": ["fish", "melon"], "leaf": ["berry", "nut"], "storm": ["honey", "melon"], "stone": ["root", "nut"], "moon": ["shroom", "root"]}
## Wild food on the farm grows back one piece every `every` seconds, up to `max`.
const WILD := {"pond": {"every": 45.0, "max": 6}, "hive": {"every": 90.0, "max": 4}, "tree": {"every": 40.0, "max": 6}}
## where: home pond, sky ponds on trips. pull: how hard it fights the line. size in cm.
const FISH := {
	"minnow": {"name": "Silver Minnow", "food": "fish", "n": 1, "rarity": 0, "where": "home", "size": [5, 14], "pull": .15, "col": Color("#dfe7f7"), "desc": "Tiny, shiny and always in a hurry."},
	"cloudfish": {"name": "Cloudfish", "food": "fish", "n": 1, "rarity": 0, "where": "both", "size": [12, 30], "pull": .28, "col": Color("#58c8ff"), "desc": "Drinks clouds. Burps rain."},
	"carp": {"name": "Mossy Carp", "food": "fish", "n": 2, "rarity": 1, "where": "home", "size": [28, 60], "pull": .45, "col": Color("#86b85a"), "desc": "Has sat still so long that moss moved in."},
	"pike": {"name": "Frost Pike", "food": "bigfish", "n": 1, "rarity": 1, "where": "sky", "size": [40, 85], "pull": .5, "col": Color("#8fecff"), "desc": "Cold nose, colder stare."},
	"koi": {"name": "Ember Koi", "food": "bigfish", "n": 1, "rarity": 2, "where": "home", "size": [35, 75], "pull": .62, "col": Color("#ff8a4c"), "desc": "The water around it is warm like a bath."},
	"moonfin": {"name": "Moonfin", "food": "bigfish", "n": 2, "rarity": 2, "where": "sky", "size": [45, 95], "pull": .65, "col": Color("#a98bff"), "desc": "Glows when it thinks nobody is looking."},
	"starfin": {"name": "Starfin", "food": "goldfish", "n": 1, "rarity": 3, "where": "sky", "size": [50, 110], "pull": .8, "col": Color("#ffd23f"), "desc": "Jumps at falling stars. Caught one, once."},
	"whiskers": {"name": "Old Whiskers", "food": "goldfish", "n": 2, "rarity": 4, "where": "home", "size": [120, 190], "pull": .95, "col": Color("#7f88bb"), "desc": "Older than the barn. Has eaten nine fishing rods."},
}
const FISH_WEIGHT := [10.0, 6.0, 3.0, 1.2, .7]
## Bait eats one of that food each time a fish takes it.
const BAITS := {"": {"icon": "rod", "text": "Plain hook"}, "berry": {"icon": "berry", "text": "Fish spot it from far away"}, "honey": {"icon": "honey", "text": "Tempts rarer fish into the pond"}}
const SPOTS := {"head": "on top of the head", "chin": "under the chin", "back": "along the back", "belly": "on the belly", "tail": "at the base of the tail"}
const PERSONALITIES := {
	"sassy": {"name": "Sassy", "desc": "Pretends not to care. Cares a lot."},
	"goofy": {"name": "Goofy", "desc": "Trips over its own tail and loves it."},
	"shy": {"name": "Gentle", "desc": "Slow to trust, then never leaves your side."},
	"brave": {"name": "Bold", "desc": "Everything is an adventure, even dinner."},
}
const HABITS := ["Hums before falling asleep", "Collects shiny pebbles", "Sneezes at butterflies", "Sleeps with one eye open",
	"Counts the crates every morning", "Is scared of its own shadow", "Practises roaring at the pond", "Chases its tail when nobody looks",
	"Saves the last bite for later", "Likes to be told it is tall", "Steals the warmest spot", "Waves at clouds"]
const NAMES := ["Biscuit", "Ziggy", "Pip", "Maple", "Nova", "Tofu", "Waffles", "Juno", "Pickle", "Echo", "Rumble", "Clover", "Sprout", "Mochi",
	"Fizz", "Atlas", "Poppy", "Onyx", "Taffy", "Comet", "Bramble", "Sunny", "Noodle", "Pepper", "Willow", "Dot", "Gizmo", "Olive", "Rocket", "Honey",
	"Beans", "Luna", "Toast", "Marble", "Sage", "Puddle", "Bolt", "Hazel", "Truffle", "Skye"]
const POWERS := {
	"magnet": {"name": "Scale Magnet", "desc": "+20% scales from trips"},
	"swift": {"name": "Swift Wings", "desc": "Flies 12% faster"},
	"deep": {"name": "Deep Breath", "desc": "Breath lasts 40% longer"},
	"soft": {"name": "Soft Paws", "desc": "Guards notice you slower"},
	"strong": {"name": "Big Backpack", "desc": "Carries 3 more"},
	"tough": {"name": "Thick Scales", "desc": "Takes one extra bump"},
	"lucky": {"name": "Lucky Nose", "desc": "Better eggs from nests"},
}
## Hidden recipes: element or breed pairs -> breed. Checked top to bottom.
const RECIPES := [
	["thornveil", "cinderdrake", "sunsovereign"], ["moonwisp", "sunsovereign", "geodewyrm"],
	["stormcoil", "pebblejaw", "geodewyrm"], ["stormcoil", "frostmane", "moonwisp"], ["frostmane", "thornveil", "moonwisp"],
	["sparkwing", "puddlepuff", "stormcoil"], ["sparkwing", "mossback", "thornveil"], ["sparkwing", "cinderdrake", "stormcoil"],
	["cinderdrake", "puddlepuff", "frostmane"], ["cinderdrake", "mossback", "thornveil"], ["pebblejaw", "puddlepuff", "frostmane"],
	["emberpup", "puddlepuff", "sparkwing"], ["emberpup", "pebblejaw", "cinderdrake"], ["emberpup", "mossback", "pebblejaw"],
	["mossback", "puddlepuff", "pebblejaw"], ["pebblejaw", "mossback", "sparkwing"],
]
const UPGRADES := {
	"plots": {"name": "Farm plots", "desc": "Grow more food at once", "max": 3, "cost": [150, 420, 1100], "wood": [6, 16, 36], "icon": "sprout"},
	"nest": {"name": "Nests", "desc": "Hatch more eggs at once", "max": 2, "cost": [400, 1500], "wood": [12, 40], "icon": "egg"},
	"barn": {"name": "Barn", "desc": "Room for 4 more dragons", "max": 3, "cost": [250, 800, 2400], "wood": [10, 28, 60], "icon": "home"},
	"vault": {"name": "Crate vault", "desc": "Protects more loot from raiders", "max": 4, "cost": [120, 380, 900, 2200], "wood": [6, 14, 30, 60], "icon": "crate"},
	"walls": {"name": "Walls", "desc": "Raiders come less often and steal less", "max": 3, "cost": [200, 700, 2000], "wood": [10, 30, 70], "icon": "shield"},
}

const GOALS := [
	{"key": "fed", "n": 2, "text": "Drag food to a dragon's mouth", "icon": "food", "scales": 40},
	{"key": "petted", "n": 1, "text": "Find a scratch spot it loves", "icon": "hand", "scales": 40},
	{"key": "planted", "n": 2, "text": "Plant 2 plots", "icon": "sprout", "scales": 40},
	{"key": "trips", "n": 1, "text": "Fly a trip and bring loot home", "icon": "fly", "scales": 60},
	{"key": "caught", "n": 1, "text": "Tap the pond and catch a fish", "icon": "rod", "scales": 60},
	{"key": "bred", "n": 1, "text": "Pair two dragons for an egg", "icon": "egg", "scales": 60},
	{"key": "breeds", "n": 3, "text": "Discover 3 breeds", "icon": "book", "scales": 120},
	{"key": "raids", "n": 1, "text": "Loot a rival camp and escape", "icon": "crate", "scales": 150},
	{"key": "fetched", "n": 3, "text": "Play fetch 3 times", "icon": "ball", "scales": 80},
	{"key": "gathered", "n": 8, "text": "Gather nuts, honey, glowcaps", "icon": "nut", "scales": 100},
	{"key": "levels", "n": 3, "text": "Level up dragons 3 times", "icon": "up", "scales": 150},
	{"key": "breeds", "n": 6, "text": "Discover 6 breeds", "icon": "book", "scales": 400},
	{"key": "defended", "n": 1, "text": "Chase raiders off your farm", "icon": "shield", "scales": 200},
	{"key": "washed", "n": 3, "text": "Wash 3 muddy dragons", "icon": "sponge", "scales": 120},
	{"key": "raids", "n": 5, "text": "Loot 5 rival camps", "icon": "crate", "scales": 600},
	{"key": "breeds", "n": 9, "text": "Discover 9 breeds", "icon": "book", "scales": 1000},
	{"key": "species", "n": 5, "text": "Catch 5 kinds of fish", "icon": "fish", "scales": 400},
	{"key": "breeds", "n": 12, "text": "Hatch every breed", "icon": "star", "scales": 5000},
]

var breeds: Array = []
var by_id: Dictionary = {}
var rigs: Dictionary = {}


func _enter_tree() -> void:
	breeds = JSON.parse_string(FileAccess.get_file_as_string("res://data/breeds.json"))
	for b in breeds:
		by_id[b.id] = b
	rigs = JSON.parse_string(FileAccess.get_file_as_string("res://data/rigs.json"))


func recipe(a: String, b: String) -> String:
	if a == b:
		return a
	for r in RECIPES:
		if (r[0] == a and r[1] == b) or (r[0] == b and r[1] == a):
			return r[2]
	return ""


## Picks a fish for the home pond or a sky pond. Lucky picks lean towards rare ones.
func roll_fish(where: String, lucky := false) -> String:
	var ids: Array = []
	var w := PackedFloat32Array()
	for id in FISH:
		var f: Dictionary = FISH[id]
		if f.where == where or f.where == "both":
			ids.append(id)
			w.append(FISH_WEIGHT[f.rarity] * (1.0 if not lucky else .3 if f.rarity == 0 else 2.5 if f.rarity >= 2 else 1.0))
	var r := RandomNumberGenerator.new()
	return ids[r.rand_weighted(w)]


func color(breed: String, key: String) -> Color:
	return Color(by_id[breed].pal[key])


func breed_name(id: String) -> String:
	return by_id[id].name
