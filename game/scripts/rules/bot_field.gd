# SPDX-License-Identifier: GPL-3.0-or-later
# Who the bots are in the next round: which cars they drive and what kind of
# driver each one is (BotPersonality), as the host picked them, or drawn from a
# hat where the host left it open. What's drawn stays the same until the round
# starts, so the lobby can show it.
#
# Cars are kept by name (CarCatalog.id_of): a mod's car has another number
# every time. One whose mod is gone counts as "Random" until it's back.
class_name BotField
extends RefCounted

signal changed

enum Cars { RANDOM, SAME, EACH, SOME }
enum Drivers { MIXED, SAME, EACH }
const CAR_PICKS := ["Random", "All the same", "Pick each", "Random from a set"]
const DRIVER_PICKS := ["Mixed", "All the same", "Pick each"]
const MOST := 15
## In place of a car's name: whatever the host drives, and whatever comes.
const MINE := "mine"
const ANY := ""
## In place of a BotPersonality.Kind: whoever comes.
const ANYBODY := -1
const SECTION := "bots"
const NAMES := ["Rusty", "Dent", "Bondo", "Hoss", "Junior", "Scrap", "Tex", "Moose",
	"Gravel", "Lugnut", "Sparky", "Cooter", "Duke", "Patch", "Boomer"]
const LONGEST_ID := 80

var cars: int = Cars.RANDOM
var same_car := MINE
var each_car: Array[String] = []
## The cars it may be, when drawing from a set; none ticked is any.
var some_cars: Array[String] = []
var drivers: int = Drivers.MIXED
var same_driver: int = BotPersonality.Kind.CLEAN
var each_driver: Array[int] = []
## How good they all are, whoever they are (BotPersonality.Level).
var level: int = BotPersonality.Level.NORMAL
var _seed := 0


func _init() -> void:
	each_car.resize(MOST)
	each_driver.resize(MOST)
	each_driver.fill(ANYBODY)
	draw_again()


## New cars and drivers for everyone that's left to chance. `seed_value` 0: any.
func draw_again(seed_value := 0) -> void:
	_seed = seed_value if seed_value != 0 else randi()


## A number below `count` for a seat, the same until the next draw_again().
## `what` it's for keeps one draw from following another.
func draw(what: String, seat: int, count: int) -> int:
	return posmod(hash([_seed, what, seat]), count)


## The bots of the next round, as picked: [{"name", "style", "driver"}], `mine` being the host's car.
func lineup(count: int, mine := 0) -> Array[Dictionary]:
	var styles := CarCatalog.choices()
	var hat := styles
	if cars == Cars.SOME:
		hat = styles.filter(func(style): return CarCatalog.id_of(style) in some_cars)
		if hat.is_empty():
			hat = styles
	var mix := mixed(_seed)
	var found: Array[Dictionary] = []
	for seat in clampi(count, 0, MOST):
		# A draw for each seat: changing one leaves the others be.
		var drawn: int = hat[draw("car", seat, hat.size())]
		var wanted := same_car if cars == Cars.SAME else (each_car[seat] if cars == Cars.EACH else ANY)
		var style := mine if wanted == MINE else CarCatalog.find(wanted)
		var driver := same_driver if drivers == Drivers.SAME else (each_driver[seat] if drivers == Drivers.EACH else ANYBODY)
		found.append({"name": NAMES[seat], "style": style if style >= 0 else drawn, "driver": driver if driver >= 0 else mix[seat]})
	return found


## A driver for every seat, no kind twice before each has been had once.
static func mixed(seed_value: int) -> Array[int]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var seats: Array[int] = []
	while seats.size() < MOST:
		var kinds := range(BotPersonality.NAMES.size())
		while not kinds.is_empty():
			seats.append(kinds.pop_at(rng.randi_range(0, kinds.size() - 1)))
	seats.resize(MOST)
	return seats


## The line-up as the guests' lobby shows it: [name, car, driver] for each.
static func describe(bots: Array[Dictionary]) -> Array:
	return bots.map(func(bot): return [bot.name, CarBodyBuilder.style_name(bot.style), bot.driver])


## That in words: "Rusty (Bully, Wagon), Dent (Rookie, Van)".
static func tell(bots: Array) -> String:
	var words := PackedStringArray()
	for bot: Array in bots:
		var who := BotPersonality.name_of(bot[2])
		words.append("%s (%s)" % [bot[0], bot[1] if who.is_empty() else "%s, %s" % [who, bot[1]]])
	return ", ".join(words)


## The same from the network: whatever isn't a bot is left out.
static func read(raw) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		return []
	var bots := []
	for entry in raw.slice(0, MOST):
		if typeof(entry) == TYPE_ARRAY and entry.size() == 3 and typeof(entry[0]) == TYPE_STRING and typeof(entry[1]) == TYPE_STRING:
			bots.append([_plain(entry[0]), _plain(entry[1]), BotPersonality.clean(entry[2])])
	return bots


static func _plain(text: String) -> String:
	return Net.sanitize_chat(text).left(CarCatalog.MAX_NAME)


func save(config: ConfigFile) -> void:
	config.set_value(SECTION, "cars", cars)
	config.set_value(SECTION, "same_car", same_car)
	config.set_value(SECTION, "each_car", each_car)
	config.set_value(SECTION, "some_cars", some_cars)
	config.set_value(SECTION, "drivers", drivers)
	config.set_value(SECTION, "same_driver", BotPersonality.id_of(same_driver))
	config.set_value(SECTION, "each_driver", each_driver.map(BotPersonality.id_of))
	config.set_value(SECTION, "level", level)


## Takes what makes sense from a settings file, where anything could be.
func load_from(config: ConfigFile) -> void:
	cars = _choice(config.get_value(SECTION, "cars", 0), CAR_PICKS.size())
	same_car = _id(config.get_value(SECTION, "same_car", MINE))
	var each = config.get_value(SECTION, "each_car", [])
	for seat in MOST:
		each_car[seat] = _id(each[seat]) if typeof(each) == TYPE_ARRAY and seat < each.size() else ANY
	some_cars.clear()
	var some = config.get_value(SECTION, "some_cars", [])
	if typeof(some) == TYPE_ARRAY:
		for raw in some.slice(0, CarCatalog.MAX_CARS):
			if _id(raw) != ANY and not _id(raw) in some_cars:
				some_cars.append(_id(raw))
	drivers = _choice(config.get_value(SECTION, "drivers", 0), DRIVER_PICKS.size())
	same_driver = maxi(BotPersonality.find(_id(config.get_value(SECTION, "same_driver", ""))), 0)
	var who = config.get_value(SECTION, "each_driver", [])
	for seat in MOST:
		each_driver[seat] = BotPersonality.find(_id(who[seat])) if typeof(who) == TYPE_ARRAY and seat < who.size() else ANYBODY
	level = _choice(config.get_value(SECTION, "level", BotPersonality.Level.NORMAL), BotPersonality.LEVEL_NAMES.size(), BotPersonality.Level.NORMAL)


## From the command line: one car for all, or a list with one each.
func ask_for_cars(names: String) -> void:
	var ids := Array(names.to_lower().split(",", false)).map(_id)
	cars = Cars.SAME if ids.size() == 1 else (Cars.EACH if ids.size() > 1 else Cars.RANDOM)
	for seat in mini(ids.size(), MOST):
		each_car[seat] = ids[seat]
	if ids.size() == 1:
		same_car = ids[0]
	changed.emit()


## The same for who drives: "bully", or "bully,old hand".
func ask_for_drivers(names: String) -> void:
	var kinds := Array(names.to_lower().split(",", false)).map(BotPersonality.find)
	drivers = Drivers.SAME if kinds.size() == 1 and kinds[0] >= 0 else (Drivers.EACH if kinds.size() > 1 else Drivers.MIXED)
	for seat in mini(kinds.size(), MOST):
		each_driver[seat] = kinds[seat]
	if drivers == Drivers.SAME:
		same_driver = kinds[0]
	changed.emit()


static func _choice(raw, count: int, otherwise := 0) -> int:
	return raw if typeof(raw) == TYPE_INT and raw >= 0 and raw < count else otherwise


static func _id(raw) -> String:
	return raw if typeof(raw) == TYPE_STRING and raw.length() <= LONGEST_ID else ANY
