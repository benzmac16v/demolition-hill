# SPDX-License-Identifier: GPL-3.0-or-later
# Career mode's page of the menu: the events on offer, the player's cars and
# the ones for sale. The car under discussion is parked behind the menu.
class_name CareerPage
extends VBoxContainer

## A different car should be on show (`shown`).
signal shown_changed

const TABS := ["Events", "Garage", "Tires", "Accessories", "Paint", "Buy a car"]
const LOT := 5
## Longest a second press may take to start the career over.
const SURE_SECONDS := 3.0

## The car on show, as MenuStage takes it; {} for none.
var shown := {}
var _career: Career
var _tab := 0
var _money: Label
var _standing: Label
var _news: Label
var _tab_buttons: Array[Button] = []
var _body: VBoxContainer


func _init() -> void:
	add_theme_constant_override("separation", 10)
	focus_mode = Control.FOCUS_ALL  # hands it on, see enter()
	var top := HBoxContainer.new()
	add_child(top)
	_money = Label.new()
	_money.theme_type_variation = &"Heading"
	_money.add_theme_color_override("font_color", FairTheme.GREEN)
	_money.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_money)
	_standing = Label.new()
	_standing.theme_type_variation = &"Strong"
	top.add_child(_standing)
	_news = _say(self, "")
	_news.add_theme_color_override("font_color", FairTheme.CREAM)
	var tabs := HBoxContainer.new()
	add_child(tabs)
	for i in TABS.size():
		var button := Button.new()
		button.text = TABS[i]
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(open_tab.bind(i))
		tabs.add_child(button)
		_tab_buttons.append(button)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	add_child(_body)
	focus_entered.connect(_focus_first)


## The page is opening: events if there's a car to enter, or else the lot.
func enter() -> void:
	_career = Game.get_career()
	open_tab(0 if not _career.cars.is_empty() else LOT)


func open_tab(tab: int) -> void:
	_tab = tab
	_refresh()
	_focus_first()


## Shows the books as they are now. The control in the same place keeps the
## focus, so a gamepad doesn't lose its way.
func _refresh() -> void:
	var held := _choices().find(get_viewport().gui_get_focus_owner()) if is_inside_tree() else -1
	_money.text = "$" + Career.commas(_career.money)
	var league: Dictionary = Career.LEAGUES[_career.league]
	_standing.text = "Champion, %d wins" % _career.wins if _career.champion else "%s: %d of %d wins" % [league.name, _career.league_wins, league.wins]
	_news.text = _career.news
	_news.visible = not _news.text.is_empty()
	for i in TABS.size():
		_tab_buttons[i].set_pressed_no_signal(i == _tab)
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	match _tab:
		0:
			_build_events()
		1:
			_build_garage()
		2:
			_build_tires()
		3:
			_build_accessories()
		4:
			_build_paint()
		LOT:
			_build_lot()
	if held >= 0:
		var now := _choices()
		# Repaired: that button is no use any more. On to the events, not to
		# whatever slid up into its place.
		(now[held] if held < now.size() else _tab_buttons[0]).grab_focus()


## Every button on the open tab that can be pressed.
func _choices() -> Array[Control]:
	var found: Array[Control] = []
	for node in _body.find_children("*", "Button", true, false):
		if not (node as Button).disabled:
			found.append(node)
	return found


func _focus_first() -> void:
	if not is_visible_in_tree():
		return
	var choices := _choices()
	# The garage opens on the car they drive, not the first in the row.
	var first := _career.current if _tab == 1 and _career.cars.size() > 1 else 0
	if _tab == 2:
		first = _career.fitted
	(choices[first] if first < choices.size() else _tab_buttons[_tab]).grab_focus()


func _show(car: Dictionary, wearing: Array = _career.worn, job = null) -> void:
	var next := {}
	if not car.is_empty():
		next = {"style": car.style, "paint": car.paint, "number": car.number, "health": car.health.duplicate(), "tires": _career.fitted,
			"accessories": wearing.duplicate(), "job": PaintCatalog.as_now(car.get("job", -1)) if job == null else job}
	if next != shown:
		shown = next
		shown_changed.emit()


# --- Events -------------------------------------------------------------------

func _build_events() -> void:
	_show(_career.car())
	if not _career.cars.is_empty():
		_say(_body, "Driving: %s, on %s" % [car_line(_career.car()), Tires.NAMES[_career.fitted].to_lower()])
	for i in _career.events.size():
		var event := _career.events[i]
		var hurdle := _career.hurdle(event)
		var button := _choice(_body, event_title(event), event_details(event) + "\n" + _tire_advice(event), func(): _enter(i))
		button.disabled = not hurdle.is_empty()
	var problem := _career.hurdle(_career.events[-1])
	if not problem.is_empty():
		_say(_body, problem)
	_say(_body, "Your rivals bring their own cars and habits: what you pick for the AI in Quick play doesn't count here.")


## How the fitted tires suit an event, and what would be better.
func _tire_advice(event: Dictionary) -> String:
	var best := Tires.best(event.paving, event.weather)
	if best == _career.fitted:
		return "You're on the right tires for it."
	var more := Tires.grip(best, event.paving, event.weather) / Tires.grip(_career.fitted, event.paving, event.weather)
	return "%s would give you %d%% more grip%s." % [Tires.NAMES[best], roundi((more - 1.0) * 100.0), ", and you have a set" if _career.tires.has(best) else ""]


func _enter(index: int) -> void:
	if not Game.start_career_event(index):
		_refresh()


static func event_title(event: Dictionary) -> String:
	return "%s %s" % [Career.LEAGUES[event.league].name, ["king of the hill", "race", "demo derby"][event.contest]]


static func event_details(event: Dictionary) -> String:
	var prizes := PackedStringArray()
	for place in Career.SHARES[event.contest].size():
		prizes.append("$" + Career.commas(Career.purse(event, place)))
	var where: String = "" if event.contest == 2 else (TrackCatalog.name_of(event.layout).to_lower() if TrackCatalog.is_ours(event.layout) else TrackCatalog.name_of(event.layout)) + ", "
	var fee := Career.fee(event)
	var line := "%s%s, %s, %d rivals\nPrizes %s.  %s" % [where, ["dirt", "paved", "snow"][event.paving], Conditions.describe(event.daytime, event.weather),
		Career.LEAGUES[event.league].rivals, " / ".join(prizes), "Entry $%s" % Career.commas(fee) if fee > 0 else "Free entry"]
	return line[0].to_upper() + line.substr(1)


# --- Garage -------------------------------------------------------------------

static func car_line(car: Dictionary) -> String:
	return "%s, #%d, %d%% condition" % [CarBodyBuilder.style_label(car.style), car.number, roundi(Career.condition(car.health) * 100.0)]


func _build_garage() -> void:
	_show(_career.car())
	if _career.cars.is_empty():
		_say(_body, "Nothing in here yet. Have a look at what's for sale.")
	else:
		if _career.cars.size() > 1:
			for i in _career.cars.size():
				var pick := _choice(_body, ("> " if i == _career.current else "") + car_line(_career.cars[i]), "", func():
					_career.select(i)
					_refresh())
				pick.focus_entered.connect(func(): _show(_career.cars[i]))
		else:
			_say(_body, car_line(_career.car()))
		_say(_body, CarSpecs.of(_career.car().style).about)
		_build_repairs()
	_build_start_over()


func _build_repairs() -> void:
	var index := _career.current
	var car := _career.car()
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	_body.add_child(grid)
	for job: Array in Career.JOBS:
		var label := Label.new()
		var bar := ProgressBar.new()
		var sum := 0.0
		for zone: int in job[1]:
			sum += car.health[zone]
		bar.value = sum / job[1].size()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 16)
		label.text = "%s %d%%" % [job[0], roundi(bar.value)]
		label.custom_minimum_size = Vector2(150, 0)
		grid.add_child(label)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		grid.add_child(bar)
		_repair_button(grid, "Repair", index, job[1])
	_repair_button(_body, "Repair everything", index, Career.all_zones())
	if car.health[Car.Zone.RADIATOR] < 15:
		_say(_body, "With the radiator this far gone, the engine may cook itself.")
	var worth := Career.resale(car)
	var sale := _choice(_body, "Sell it for $%s" % Career.commas(worth) if worth > 0 else "Send it to the crusher", "", Callable())
	sale.pressed.connect(func(): _if_sure(sale, func():
		_career.sell(index)
		_refresh()))


func _repair_button(parent: Node, text: String, index: int, zones: Array) -> void:
	var cost := Career.repair_cost(_career.cars[index], zones)
	var button := Button.new()
	button.text = "%s: $%s" % [text, Career.commas(cost)] if cost > 0 else "Good as new"
	button.disabled = cost == 0 or cost > _career.money
	button.custom_minimum_size = Vector2(170, 0)
	button.pressed.connect(func():
		_career.repair(index, zones)
		_refresh())
	parent.add_child(button)


func _build_start_over() -> void:
	var button := _choice(_body, "Start the career over", "", Callable())
	button.pressed.connect(func(): _if_sure(button, func():
		_career.start_over()
		open_tab(LOT)))


## Runs `action` on the second press.
func _if_sure(button: Button, action: Callable) -> void:
	if button.has_meta("asked") and Time.get_ticks_msec() < int(button.get_meta("asked")) + int(SURE_SECONDS * 1000.0):
		action.call()
		return
	button.set_meta("asked", Time.get_ticks_msec())
	var before := button.text
	button.text = "Sure? Press again"
	get_tree().create_timer(SURE_SECONDS).timeout.connect(func():
		if is_instance_valid(button):
			button.text = before)


# --- Tires --------------------------------------------------------------------

func _build_tires() -> void:
	_show(_career.car())
	_say(_body, "One set does for every car you own. Grip is against the all-terrains.")
	var about := _say(_body, "")
	about.add_theme_color_override("font_color", FairTheme.MUSTARD)
	for kind in Tires.NAMES.size():
		var owned := _career.tires.has(kind)
		var title: String = Tires.NAMES[kind]
		if kind == _career.fitted:
			title = "> %s: on the car" % title
		elif owned:
			title += ": put them on"
		else:
			title = "$%s: %s" % [Career.commas(Tires.PRICES[kind]), title]
		var details := Tires.summary(kind) if kind > 0 else "What the others are measured against"
		var button := _choice(_body, title, details, func():
			if _career.fit_tires(kind) if owned else _career.buy_tires(kind):
				_refresh())
		var look := func(): about.text = Tires.ABOUT[kind]
		button.focus_entered.connect(look)
		button.mouse_entered.connect(look)
		button.modulate.a = 1.0 if owned or Tires.PRICES[kind] <= _career.money else 0.55


# --- Accessories --------------------------------------------------------------

func _build_accessories() -> void:
	_show(_career.car())
	_say(_body, "One on each place. They fit every car you own, and you pick up what gets knocked off.")
	var mount := ""
	for number in _career.accessory_shelf():
		var recipe := AccessoryCatalog.recipe(number)
		if recipe.mount != mount:
			mount = recipe.mount
			var heading := _say(_body, AccessoryCatalog.MOUNT_NAMES[AccessoryCatalog.MOUNTS.find(mount)])
			heading.add_theme_color_override("font_color", FairTheme.MUSTARD)
		var owned := _career.accessories.has(number)
		var on := _career.worn.has(number)
		var title: String = recipe.name
		if on:
			title = "> %s: on the car" % title
		elif owned:
			title += ": put it on"
		else:
			title = "%s: %s" % ["$" + Career.commas(recipe.price) if recipe.price > 0 else "Free", title]
		var effect := AccessoryCatalog.effect_text(number)
		var button := _choice(_body, title + (" (%s)" % effect if effect != "" else ""), recipe.about, func():
			if _career.wear(number, not on) if owned else _career.buy_accessory(number):
				_refresh())
		# Trying one on is free.
		var look := func(): _show(_career.car(), _career.worn if owned else AccessoryCatalog.clean(_career.worn + [number]))
		button.focus_entered.connect(look)
		button.mouse_entered.connect(look)
		button.modulate.a = 1.0 if owned or recipe.price <= _career.money else 0.55


# --- Paint ----------------------------------------------------------------------

func _build_paint() -> void:
	_show(_career.car())
	if _career.cars.is_empty():
		_say(_body, "You need a car to paint first.")
		return
	_say(_body, "For the car you drive. Another job goes over the last one.")
	var worn := PaintCatalog.as_now(_career.car().get("job", -1))
	var jobs: Array = [-1] + PaintCatalog.choices()
	if not jobs.has(worn):
		jobs.append(worn)
	for job: int in jobs:
		var recipe := PaintCatalog.recipe(job)
		var title := PaintCatalog.name_of(job)
		var price: int = recipe.get("price", 0)
		title = "> %s: on the car" % title if job == worn else "%s: %s" % ["$" + Career.commas(price) if price > 0 else "Free", title]
		var button := _choice(_body, title, recipe.get("about", "Just the paint it came in."), func():
			if _career.paint_car(job):
				_refresh())
		var look := func(): _show(_career.car(), _career.worn, job)
		button.focus_entered.connect(look)
		button.mouse_entered.connect(look)
		button.modulate.a = 1.0 if job == worn or price <= _career.money else 0.55


# --- The lot --------------------------------------------------------------------

func _build_lot() -> void:
	_show(_career.lot[0] if not _career.lot.is_empty() else {}, [])
	var full := _career.cars.size() >= Career.MAX_CARS
	_say(_body, "Your garage is full: sell one first." if full else "Better condition costs more. New ones come in after every event.")
	var about := _say(_body, "")
	about.add_theme_color_override("font_color", FairTheme.MUSTARD)
	for i in _career.lot.size():
		var offer := _career.lot[i]
		var price: String = "$" + Career.commas(offer.price) if offer.price > 0 else "Free, just take it away"
		var details := "Engine %d%%, radiator %d%%" % [offer.health[Car.Zone.ENGINE], offer.health[Car.Zone.RADIATOR]]
		var button := _choice(_body, "%s: %s" % [price, car_line(offer)], details, func(): _buy(i))
		# Not disabled when it's too dear: looking is free.
		button.modulate.a = 1.0 if offer.price <= _career.money and not full else 0.55
		var look := func():
			about.text = CarSpecs.of(offer.style).about
			_show(offer, [])
		button.focus_entered.connect(look)
		button.mouse_entered.connect(look)


func _buy(index: int) -> void:
	if _career.buy(index):
		open_tab(1)


# --- Bits -----------------------------------------------------------------------

func _choice(parent: Node, title: String, details: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title if details.is_empty() else title + "\n" + details
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if action.is_valid():
		button.pressed.connect(action)
	parent.add_child(button)
	return button


static func _say(parent: Node, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"Small"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	parent.add_child(label)
	return label
