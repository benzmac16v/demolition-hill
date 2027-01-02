# SPDX-License-Identifier: GPL-3.0-or-later
# Career mode: buy a car, win money with it, and keep it (or the next one)
# running from the backyard to the national final. This is the book-keeping;
# CareerPage shows it and HillRound plays the events.
#
# A car is {"style", "paint", "number", "health", "job"}, job being its paint
# job (PaintCatalog, -1 for none) and health being one byte per
# Car.Zone (0-100) as DHVehicle.get_damage_state gives it. Damage stays until
# it's paid for.
class_name Career
extends RefCounted

const VERSION := 1
const START_MONEY := 1200
const MAX_CARS := 4
const LOT_SIZE := 5

## What a perfect one costs, about in line with how good it is.
const PRICES := {
	CarBodyBuilder.Style.ECONOBOX: 700, CarBodyBuilder.Style.COMPACT: 750, CarBodyBuilder.Style.HATCH: 800,
	CarBodyBuilder.Style.MINIVAN: 1100, CarBodyBuilder.Style.SEDAN: 1200, CarBodyBuilder.Style.COUPE: 1400,
	CarBodyBuilder.Style.WAGON: 1400, CarBodyBuilder.Style.WEDGE: 1500, CarBodyBuilder.Style.MIDSIZE: 1600,
	CarBodyBuilder.Style.FLEET: 1700, CarBodyBuilder.Style.VAN: 1900, CarBodyBuilder.Style.CRUISER: 2400,
	CarBodyBuilder.Style.SUV: 2800, CarBodyBuilder.Style.MUSCLE: 3600,
	CarBodyBuilder.Style.OFFROADER: 2200, CarBodyBuilder.Style.BACKWOODS: 2300,
}
## Share of the price left in a car that's completely wrecked.
const SCRAP := 0.2
## What the lot pays of a car's price. With REPAIR above 1 - SCRAP, doing up
## wrecks to sell them never pays; winning does.
const RESALE := 0.6
## Mending everything on a wreck, as a share of a perfect one's price.
const REPAIR := 0.9
## How much each Car.Zone counts, adding up to 1.
const WORTH: Array[float] = [0.1, 0.1, 0.1, 0.1, 0.3, 0.1, 0.05, 0.05, 0.05, 0.05]
## What the garage mends in one go: [name, zones].
const JOBS := [
	["Engine", [Car.Zone.ENGINE]],
	["Radiator", [Car.Zone.RADIATOR]],
	["Body", [Car.Zone.FRONT, Car.Zone.REAR, Car.Zone.LEFT, Car.Zone.RIGHT]],
	["Wheels", [Car.Zone.WHEEL_FL, Car.Zone.WHEEL_FR, Car.Zone.WHEEL_RL, Car.Zone.WHEEL_RR]],
]
## An engine worse than this won't get through the inspection.
const MIN_ENGINE := 15

## The leagues: first prize, entry fee, rivals, how good they are (0-1), and
## the wins it takes to be asked up.
const LEAGUES := [
	{"name": "Backyard", "purse": 500, "fee": 0, "rivals": 3, "skill": 0.0, "wins": 2, "story": "Your uncle's field, a borrowed trailer and forty people on hay bales. Everybody starts here."},
	{"name": "County fair", "purse": 900, "fee": 80, "rivals": 5, "skill": 0.25, "wins": 3, "story": "The county fair wants you between the pie contest and the tractor pull. There's a proper purse now, and a fee to go with it."},
	{"name": "Regional", "purse": 1500, "fee": 150, "rivals": 8, "skill": 0.5, "wins": 3, "story": "Word got round. These drivers do it every weekend, and they've seen your car."},
	{"name": "State", "purse": 2500, "fee": 250, "rivals": 11, "skill": 0.75, "wins": 4, "story": "State level: full stands, a packed grid, and nobody who's there by accident."},
	{"name": "National", "purse": 4000, "fee": 400, "rivals": 15, "skill": 1.0, "wins": 1, "story": "The national final. Fifteen of the best against whatever you drove here in. Win one and your name goes on the wall."},
]
const CHAMPION_STORY := "National champion! Your name's on the wall. The gate's still open if you want to do it again."
## Share of the purse by place, for each event (HILL_ROUND.Contest).
const SHARES := [[1.0, 0.5], [1.0, 0.5, 0.25], [1.0, 0.5, 0.25]]

var money := START_MONEY
var league := 0
## Wins in this league so far.
var league_wins := 0
var wins := 0
var played := 0
var champion := false
var cars: Array[Dictionary] = []
## Which of `cars` goes to the next event.
var current := 0
## The sets of tires (Tires.Kind) in the garage, and the one to race on. A set
## fits every car and never wears out.
var tires: Array[int] = [Tires.Kind.ALL_TERRAIN]
var fitted: int = Tires.Kind.ALL_TERRAIN
## The accessories (AccessoryCatalog numbers) on the shelf, and those bolted on.
## They go along to whichever car is raced, and what's knocked off is picked up
## again afterwards.
var accessories: Array[int] = []
var worn: Array[int] = []
## For sale, each with a "price".
var lot: Array[Dictionary] = []
## On offer: {"contest", "layout", "paving", "daytime", "weather", "league"}.
var events: Array[Dictionary] = []
## What happened last, for the page to say.
var news := ""
## Where it's kept; "" keeps it in memory only.
var path := ""
var rng := RandomNumberGenerator.new()


func _init(save_path := "", rng_seed := 0) -> void:
	path = save_path
	if rng_seed != 0:
		rng.seed = rng_seed
	else:
		rng.randomize()
	if not _load():
		start_over()


func start_over() -> void:
	money = START_MONEY
	league = 0
	league_wins = 0
	wins = 0
	played = 0
	champion = false
	cars.clear()
	current = 0
	tires = [Tires.Kind.ALL_TERRAIN]
	fitted = Tires.Kind.ALL_TERRAIN
	accessories.clear()
	worn.clear()
	news = LEAGUES[0].story
	_new_week()
	# The first car has to be one they can pay for.
	while not lot.any(func(offer): return offer.price > 0 and offer.price <= money):
		_new_week()
	save()


# --- Cars -------------------------------------------------------------------

## 0-1: how much of the car is left.
static func condition(health: PackedByteArray) -> float:
	var sum := 0.0
	for zone in WORTH.size():
		sum += health[zone] / 100.0 * WORTH[zone]
	return sum


## A perfect one's price.
static func list_price(style: int) -> int:
	return PRICES[style] if CarCatalog.is_ours(style) else int(CarCatalog.recipe(style).price)


static func price_of(style: int, health: PackedByteArray) -> int:
	return _round_off(list_price(style) * lerpf(SCRAP, 1.0, condition(health)))


## A present isn't for selling on.
static func resale(car: Dictionary) -> int:
	return 0 if car.get("gift", false) else _round_off(price_of(car.style, car.health) * RESALE)


## Cost of making these zones as good as new; 0 when they are.
static func repair_cost(car: Dictionary, zones: Array) -> int:
	var lost := 0.0
	for zone: int in zones:
		lost += (100 - car.health[zone]) / 100.0 * WORTH[zone]
	return maxi(5, _round_off(list_price(car.style) * REPAIR * lost)) if lost > 0.0 else 0


static func all_zones() -> Array:
	return range(WORTH.size())


static func can_race(car: Dictionary) -> bool:
	return car.health[Car.Zone.ENGINE] >= MIN_ENGINE


static func _round_off(amount: float) -> int:
	return roundi(amount / 5.0) * 5


func car() -> Dictionary:
	return cars[current] if current < cars.size() else {}


func select(index: int) -> void:
	if index >= 0 and index < cars.size():
		current = index
		save()


func buy(index: int) -> bool:
	if index < 0 or index >= lot.size() or cars.size() >= MAX_CARS or lot[index].price > money:
		return false
	var bought: Dictionary = lot.pop_at(index)
	money -= bought.price
	bought.erase("price")
	cars.append(bought)
	current = cars.size() - 1
	_help_out()
	save()
	return true


func sell(index: int) -> bool:
	if index < 0 or index >= cars.size():
		return false
	money += resale(cars[index])
	cars.remove_at(index)
	current = clampi(current if index >= current else current - 1, 0, maxi(cars.size() - 1, 0))
	_help_out()
	save()
	return true


func repair(index: int, zones: Array) -> bool:
	if index < 0 or index >= cars.size():
		return false
	var cost := repair_cost(cars[index], zones)
	if cost == 0 or cost > money:
		return false
	money -= cost
	var health: PackedByteArray = cars[index].health.duplicate()
	for zone: int in zones:
		health[zone] = 100
	cars[index].health = health
	_help_out()
	save()
	return true


## Buys a set and fits it.
func buy_tires(kind: int) -> bool:
	if kind < 0 or kind >= Tires.NAMES.size() or tires.has(kind) or Tires.PRICES[kind] > money:
		return false
	money -= Tires.PRICES[kind]
	tires.append(kind)
	fitted = kind
	_help_out()
	save()
	return true


func fit_tires(kind: int) -> bool:
	if not tires.has(kind):
		return false
	fitted = kind
	save()
	return true


## Everything to show in the shop: what's for sale, and what they own from mods
## that are gone or switched off.
func accessory_shelf() -> Array[int]:
	_follow_mods()
	var shelf: Array[int] = []
	for mount: String in AccessoryCatalog.MOUNTS:
		shelf.append_array(AccessoryCatalog.choices(mount))
		for number in accessories:
			if AccessoryCatalog.recipe(number).mount == mount and not shelf.has(number):
				shelf.append(number)
	return shelf


## Buys one and bolts it on, in place of whatever was there.
func buy_accessory(number: int) -> bool:
	_follow_mods()
	var recipe := AccessoryCatalog.recipe(number)
	if recipe.is_empty() or accessories.has(number) or recipe.price > money:
		return false
	money -= recipe.price
	accessories.append(number)
	_help_out()
	return wear(number, true)


func wear(number: int, on: bool) -> bool:
	if not accessories.has(number):
		return false
	worn.erase(number)
	# The last one on a mount is the one that stays.
	worn.assign(AccessoryCatalog.clean(worn + ([number] if on else [])))
	save()
	return true


## Has the car they drive painted, for good or until the next time. Going back
## to plain (-1) is free.
func paint_car(job: int) -> bool:
	var price: int = PaintCatalog.recipe(job).get("price", 0)
	if cars.is_empty() or PaintCatalog.as_now(car().get("job", -1)) == job or price > money or (job >= 0 and PaintCatalog.clean(job) < 0):
		return false
	money -= price
	cars[current].job = job
	_help_out()
	save()
	return true


## A mod's accessory gets another number when its file changes. What they
## bought is still theirs, as the mod has it now.
func _follow_mods() -> void:
	accessories.assign(_as_now(accessories))
	worn.assign(AccessoryCatalog.clean(_as_now(worn)))


static func _as_now(numbers: Array) -> Array:
	var now := []
	for number: int in numbers:
		var found := number if AccessoryCatalog.recipe(number).listed else AccessoryCatalog.find(AccessoryCatalog.recipe(number).id)
		if found < 0:
			found = number
		if not now.has(found):
			now.append(found)
	return now


# --- Events -----------------------------------------------------------------

static func purse(event: Dictionary, place: int) -> int:
	var shares: Array = SHARES[event.contest]
	if place < 0 or place >= shares.size():
		return 0
	return _round_off(LEAGUES[event.league].purse * shares[place])


static func fee(event: Dictionary) -> int:
	return LEAGUES[event.league].fee


## Why the player can't enter; "" when they can.
func hurdle(event: Dictionary) -> String:
	if cars.is_empty():
		return "You need a car first."
	if not can_race(car()):
		return "That engine won't pass inspection. Repair it, or take another car."
	if fee(event) > money:
		return "You can't cover the entry fee."
	return ""


## Pays the fee. Returns the event, or {} if it can't be entered. Whatever
## happens next, it's off the board.
func enter(index: int) -> Dictionary:
	if index < 0 or index >= events.size() or not hurdle(events[index]).is_empty():
		return {}
	var event := events[index]
	money -= fee(event)
	save()
	return event


## The round is over for the player: `place` counts from 0, -1 for no place.
## `health` is what's left of the car.
func settle(event: Dictionary, place: int, health: PackedByteArray, gave_up := false) -> void:
	played += 1
	if health.size() == WORTH.size() and not cars.is_empty():
		cars[current].health = health.duplicate()
	var prize := purse(event, place)
	money += prize
	if gave_up:
		news = "You left early: no prize."
	elif prize > 0:
		news = "%s place: you won $%s." % [["First", "Second", "Third"][place], commas(prize)]
	else:
		news = "No prize this time."
	if place == 0:
		wins += 1
		if event.league == league:
			_win_in_league()
	if not cars.is_empty() and not can_race(car()):
		news += " The car won't run again without a new engine."
	_new_week()
	save()


func _win_in_league() -> void:
	league_wins += 1
	if league_wins < LEAGUES[league].wins:
		return
	if league + 1 < LEAGUES.size():
		league += 1
		league_wins = 0
		news += "\n" + LEAGUES[league].story
	elif not champion:
		champion = true
		news += "\n" + CHAMPION_STORY


## The round's config for an event: the player's car as it is, and rivals to
## suit the league.
func round_config(event: Dictionary) -> Dictionary:
	var about: Dictionary = LEAGUES[event.league]
	var mine := car()
	_follow_mods()
	var grid: Array = [{"kind": "human", "peer": 1, "name": "You", "paint": mine.paint, "style": mine.style, "number": mine.number,
		"health": mine.health.duplicate(), "tires": fitted, "accessories": worn.duplicate(), "job": PaintCatalog.as_now(mine.get("job", -1)), "horn": Net.local_look.get("horn", -1)}]
	var taken := {mine.number: true}
	# The better the league, the more of them turn up on the right tires.
	var right := Tires.best(event.paving, event.weather)
	var drivers := BotField.mixed(hash([event, played, money]))
	for i: int in about.rivals:
		var rival := _used_car(rng.randf_range(lerpf(0.45, 0.85, about.skill), 1.0))
		while taken.has(rival.number):
			rival.number = rng.randi_range(1, 99)
		taken[rival.number] = true
		# Theirs starts, whatever the rest is like.
		rival.health[Car.Zone.ENGINE] = maxi(rival.health[Car.Zone.ENGINE], 50)
		rival.health[Car.Zone.RADIATOR] = maxi(rival.health[Car.Zone.RADIATOR], 40)
		rival.merge({"kind": "bot", "peer": 0, "name": BotField.NAMES[i % BotField.NAMES.size()], "driver": drivers[i]})
		rival.tires = right if rng.randf() < lerpf(0.15, 0.95, about.skill) else Tires.Kind.ALL_TERRAIN
		rival.accessories = AccessoryCatalog.pick(hash([rival.number, rival.style]))
		rival.job = PaintCatalog.pick(hash([rival.style, rival.number]))
		grid.append(rival)
	return {"seed": rng.randi() | 1, "cars": grid, "career_event": event, "skill": about.skill,
		"contest": event.contest, "paving": event.paving, "daytime": event.daytime, "weather": event.weather}.merged(TrackCatalog.pack({"layout": event.layout}))


# --- What's on offer ----------------------------------------------------------

func _new_week() -> void:
	events.clear()
	for contest in SHARES.size():
		events.append(_new_event(contest, league))
	if league > 0:
		# No fee, so nobody is ever too broke to race.
		events.append(_new_event(rng.randi_range(0, SHARES.size() - 1), 0))
	lot.clear()
	for i in LOT_SIZE:
		# From worn out to nearly new.
		var shape := lerpf(0.3, 0.95, (i + rng.randf()) / LOT_SIZE)
		var offer := _used_car(shape)
		offer.price = price_of(offer.style, offer.health)
		lot.append(offer)
	lot.sort_custom(func(a, b): return a.price < b.price)
	_help_out()


## Out of cars that run, and too broke to buy or mend one: somebody has an
## old one they want rid of.
func _help_out() -> void:
	if cars.size() >= MAX_CARS:
		return  # no room for another: sell one first
	if cars.any(can_race) or lot.any(func(offer): return offer.price <= money and can_race(offer)):
		return
	if cars.any(func(owned): return repair_cost(owned, [Car.Zone.ENGINE]) <= money):
		return
	var gift := _used_car(0.45)
	gift.style = [CarBodyBuilder.Style.ECONOBOX, CarBodyBuilder.Style.COMPACT, CarBodyBuilder.Style.HATCH][rng.randi_range(0, 2)]
	gift.health[Car.Zone.ENGINE] = maxi(gift.health[Car.Zone.ENGINE], 60)
	gift.health[Car.Zone.RADIATOR] = maxi(gift.health[Car.Zone.RADIATOR], 50)
	gift.price = 0
	gift.gift = true
	lot.push_front(gift)


func _new_event(contest: int, in_league: int) -> Dictionary:
	# The early ones are plain; the weather and the tracks get worse.
	var wild: float = LEAGUES[in_league].skill
	var tracks := TrackCatalog.choices()
	return {"contest": contest, "league": in_league,
		"layout": tracks[rng.randi_range(0, tracks.size() - 1)] if rng.randf() < 0.2 + wild else 0,
		"paving": rng.randi_range(0, RaceTrack.PAVING_NAMES.size() - 1) if rng.randf() < 0.15 + wild * 0.5 else 0,
		"daytime": rng.randi_range(0, Conditions.DAYTIME_NAMES.size() - 1),
		"weather": rng.randi_range(1, Conditions.WEATHER_NAMES.size() - 1) if rng.randf() < 0.15 + wild * 0.3 else 0}


## A car in about the given condition (0-1), worn unevenly.
func _used_car(shape: float) -> Dictionary:
	var styles := CarCatalog.choices()
	var style: int = styles[rng.randi_range(0, styles.size() - 1)]
	var health := PackedByteArray()
	for zone in WORTH.size():
		health.append(clampi(roundi((shape + rng.randf_range(-0.22, 0.22)) * 100.0), 5, 100))
	# Nobody sells one that won't start.
	health[Car.Zone.ENGINE] = maxi(health[Car.Zone.ENGINE], MIN_ENGINE + 10)
	return {"style": style, "paint": CarBodyBuilder.period_paint(style, rng), "number": rng.randi_range(1, 99), "health": health, "job": -1}


static func commas(amount: int) -> String:
	var text := str(absi(amount))
	for at in range(text.length() - 3, 0, -3):
		text = text.insert(at, ",")
	return text if amount >= 0 else "-" + text


# --- Saving -------------------------------------------------------------------

func save() -> void:
	if path.is_empty():
		return
	# Written beside the old one first: a crash half way loses nothing.
	var file := FileAccess.open(path + ".new", FileAccess.WRITE)
	if file == null:
		push_warning("can't save the career: %s" % error_string(FileAccess.get_open_error()))
		return
	var written := file.store_string(JSON.stringify(to_dict(), "\t"))
	file.close()
	if written:
		DirAccess.rename_absolute(path + ".new", path)


func to_dict() -> Dictionary:
	return {"version": VERSION, "money": money, "league": league, "league_wins": league_wins, "wins": wins, "played": played,
		"champion": champion, "current": current, "tires": tires.duplicate(), "fitted": fitted, "accessories": AccessoryCatalog.pack(accessories),
		"worn": AccessoryCatalog.pack(worn), "news": news, "events": events.map(TrackCatalog.pack),
		"cars": cars.map(_car_to_dict), "lot": lot.map(_car_to_dict)}


static func _car_to_dict(from: Dictionary) -> Dictionary:
	var to := CarCatalog.pack(from)
	to.paint = (from.paint as Color).to_html(false)
	to.health = Array(from.health)
	return to


func _load() -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		return false
	if from_dict(JSON.parse_string(FileAccess.get_file_as_string(path))):
		return true
	# Not ours to throw away: keep it to look at.
	DirAccess.rename_absolute(path, path + ".broken")
	push_warning("the saved career couldn't be read; it's kept as %s.broken" % path)
	return false


## False if `raw` isn't a saved career. Numbers out of range are put right.
func from_dict(raw) -> bool:
	if typeof(raw) != TYPE_DICTIONARY or int(_number(raw.get("version"))) != VERSION:
		return false
	for key in ["cars", "lot", "events"]:
		if typeof(raw.get(key)) != TYPE_ARRAY:
			return false
	money = maxi(0, int(_number(raw.get("money"))))
	league = clampi(int(_number(raw.get("league"))), 0, LEAGUES.size() - 1)
	league_wins = maxi(0, int(_number(raw.get("league_wins"))))
	wins = maxi(0, int(_number(raw.get("wins"))))
	played = maxi(0, int(_number(raw.get("played"))))
	champion = raw.get("champion") == true
	news = str(raw.get("news", ""))
	cars.clear()
	lot.clear()
	events.clear()
	for entry in raw.cars.slice(0, MAX_CARS):
		var owned := _car_from(entry)
		if not owned.is_empty():
			cars.append(owned)
	for entry in raw.lot.slice(0, LOT_SIZE + 1):
		var offer := _car_from(entry)
		if not offer.is_empty():
			offer.price = maxi(0, int(_number(entry.get("price"))))
			lot.append(offer)
	for entry in raw.events:
		if typeof(entry) == TYPE_DICTIONARY and events.size() < SHARES.size() + 1:
			events.append({"contest": _choice(entry, "contest", SHARES), "league": _choice(entry, "league", LEAGUES),
				"layout": TrackCatalog.unpack_layout(entry), "paving": _choice(entry, "paving", RaceTrack.PAVING_NAMES),
				"daytime": _choice(entry, "daytime", Conditions.DAYTIME_NAMES), "weather": _choice(entry, "weather", Conditions.WEATHER_NAMES)})
	current = clampi(int(_number(raw.get("current"))), 0, maxi(cars.size() - 1, 0))
	# Careers from before there were tires to buy have none saved.
	tires = [Tires.Kind.ALL_TERRAIN]
	if typeof(raw.get("tires")) == TYPE_ARRAY:
		for value in raw.tires:
			var kind := int(_number(value))
			if kind > 0 and kind < Tires.NAMES.size() and not tires.has(kind):
				tires.append(kind)
	fitted = _choice(raw, "fitted", Tires.NAMES)
	if not tires.has(fitted):
		fitted = Tires.Kind.ALL_TERRAIN
	accessories.assign(_as_now(AccessoryCatalog.unpack_all(raw.get("accessories"), AccessoryCatalog.MAX_ACCESSORIES)))
	worn.assign(AccessoryCatalog.clean(_as_now(AccessoryCatalog.unpack(raw.get("worn"))).filter(accessories.has)))
	if events.is_empty():
		_new_week()
	_help_out()
	return true


static func _car_from(raw) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY or typeof(raw.get("health")) != TYPE_ARRAY or raw.health.size() != WORTH.size():
		return {}
	var health := PackedByteArray()
	for value in raw.health:
		health.append(clampi(int(_number(value)), 0, 100))
	var found := {"style": CarCatalog.unpack_style(raw), "paint": Color.from_string(str(raw.get("paint", "")), Color.GRAY),
		"number": clampi(int(_number(raw.get("number"))), 0, 99), "health": health, "job": PaintCatalog.unpack(raw.get("job"))}
	if raw.get("gift") == true:
		found.gift = true
	return found


## JSON has no whole numbers, and a file can hold anything.
static func _number(value) -> float:
	return float(value) if typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value) else 0.0


static func _choice(from: Dictionary, key: String, names: Array) -> int:
	return clampi(int(_number(from.get(key))), 0, names.size() - 1)
