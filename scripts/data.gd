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
	"fish": {"name": "Cloudfish", "grow": 0, "cost": 0, "yield": 1, "food": 32, "col": Color("#58c8ff")},
	"honey": {"name": "Honeycomb", "grow": 0, "cost": 0, "yield": 1, "food": 38, "col": Color("#ffc02e")},
}
const FOOD_ORDER := ["berry", "melon", "pepper", "root", "fish", "honey"]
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
	{"key": "bred", "n": 1, "text": "Pair two dragons for an egg", "icon": "egg", "scales": 60},
	{"key": "breeds", "n": 3, "text": "Discover 3 breeds", "icon": "book", "scales": 120},
	{"key": "raids", "n": 1, "text": "Loot a rival camp and escape", "icon": "crate", "scales": 150},
	{"key": "fetched", "n": 3, "text": "Play fetch 3 times", "icon": "ball", "scales": 80},
	{"key": "levels", "n": 3, "text": "Level up dragons 3 times", "icon": "up", "scales": 150},
	{"key": "breeds", "n": 6, "text": "Discover 6 breeds", "icon": "book", "scales": 400},
	{"key": "defended", "n": 1, "text": "Chase raiders off your farm", "icon": "shield", "scales": 200},
	{"key": "washed", "n": 3, "text": "Wash 3 muddy dragons", "icon": "sponge", "scales": 120},
	{"key": "raids", "n": 5, "text": "Loot 5 rival camps", "icon": "crate", "scales": 600},
	{"key": "breeds", "n": 9, "text": "Discover 9 breeds", "icon": "book", "scales": 1000},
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


func color(breed: String, key: String) -> Color:
	return Color(by_id[breed].pal[key])


func breed_name(id: String) -> String:
	return by_id[id].name
