# SPDX-License-Identifier: GPL-3.0-or-later
# The bots of the next round, on every page that sets one up: how good they
# are, what they drive, how they drive it, and the list of who that makes. The
# choices are Game.field's; all the pages show the same ones.
class_name FieldOptions
extends VBoxContainer

const LIST_HEIGHT := 150.0
const FREESTYLE := "In freestyle every bot brings a monster truck, and they all drive alike. What you picked for them is kept for the other events."
const SET_HEIGHT := 150.0
## "Random" in a list of cars; the cars' own numbers start from 0.
const ANY_ID := 100000
const MINE_ID := 100001
const GONE_ID := 100002

var _level: OptionButton
var _cars: OptionButton
var _same_car: OptionButton
var _set_scroll: ScrollContainer
var _set: GridContainer
var _drivers: OptionButton
var _same_driver: OptionButton
var _about: Label
## Everyone in a few lines, when there's nothing to pick one by one: a gamepad
## couldn't scroll a list with nothing in it to select.
var _told: Label
var _list_scroll: ScrollContainer
## A row for every bot there could be: [row, car label, car list,
## driver label, driver list].
var _rows: Array[Array] = []
var _stale := true


func setup(label_width := 150.0) -> void:
	add_theme_constant_override("separation", 8)
	_level = _list(_row("AI skill", label_width), BotPersonality.LEVEL_NAMES)
	_level.item_selected.connect(func(index): _pick(func(field): field.level = index))
	_cars = _list(_row("AI cars", label_width), BotField.CAR_PICKS)
	_cars.item_selected.connect(func(index): _pick(func(field): field.cars = index))
	_same_car = _list(_cars.get_parent(), [])
	_same_car.item_selected.connect(func(index): _pick(func(field): field.same_car = _id_at(_same_car, index)))
	_set_scroll = _scroller()
	_set = GridContainer.new()
	_set.columns = 3
	_set.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_scroll.add_child(_set)
	_drivers = _list(_row("AI drivers", label_width), BotField.DRIVER_PICKS)
	_drivers.item_selected.connect(func(index): _pick(func(field): field.drivers = index))
	_same_driver = _list(_drivers.get_parent(), BotPersonality.NAMES)
	_same_driver.item_selected.connect(func(index): _pick(func(field): field.same_driver = index))
	_about = Label.new()
	_about.theme_type_variation = &"Small"
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD
	add_child(_about)
	_told = _about.duplicate()
	add_child(_told)
	_list_scroll = _scroller()
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.add_child(rows)
	for seat in BotField.MOST:
		_rows.append(_bot_row(rows, seat))
	Game.field.changed.connect(_on_changed)
	visibility_changed.connect(refresh)


func _bot_row(parent: Node, seat: int) -> Array:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var who := Label.new()
	who.text = BotField.NAMES[seat]
	who.theme_type_variation = &"Strong"
	who.custom_minimum_size = Vector2(90, 0)
	row.add_child(who)
	var car := Label.new()
	car.theme_type_variation = &"Small"
	car.clip_text = true
	car.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(car)
	var cars := _list(row, [])
	cars.item_selected.connect(func(index): _pick(func(field): field.each_car[seat] = _id_at(cars, index)))
	var driver := car.duplicate() as Label
	row.add_child(driver)
	var drivers := _list(row, ["Random"] + BotPersonality.NAMES)
	drivers.item_selected.connect(func(index): _pick(func(field): field.each_driver[seat] = index - 1))
	return [row, car, cars, driver, drivers]


func _pick(change: Callable) -> void:
	change.call(Game.field)
	Game.field.changed.emit()
	Game.save_field()


func _on_changed() -> void:
	_stale = true
	refresh()


## Mods came or went, or somebody took another car.
func start_over() -> void:
	_stale = true
	refresh()


## Shows the choices as they are now; while hidden, it waits.
func refresh() -> void:
	if not _stale or not is_visible_in_tree():
		return
	_stale = false
	var field := Game.field
	# Nothing to pick where it makes no difference.
	var freestyle: bool = Game.contest == Game.HILL_ROUND.Contest.MONSTER
	for list: OptionButton in [_level, _cars, _drivers]:
		(list.get_parent() as Control).visible = not freestyle
	_level.select(field.level)
	_cars.select(field.cars)
	_same_car.visible = field.cars == BotField.Cars.SAME
	if _same_car.visible:
		_list_cars(_same_car, field.same_car)
	_set_scroll.visible = field.cars == BotField.Cars.SOME and not freestyle
	if _set_scroll.visible:
		_show_set()
	_drivers.select(field.drivers)
	_same_driver.visible = field.drivers == BotField.Drivers.SAME
	_same_driver.select(field.same_driver)
	_about.visible = _same_driver.visible or freestyle
	_about.text = FREESTYLE if freestyle else BotPersonality.ABOUT[field.same_driver]
	var bots := Game.next_bots()
	for seat in _rows.size():
		var row: Array = _rows[seat]
		row[0].visible = seat < bots.size()
		if seat >= bots.size():
			continue
		var each_car := field.cars == BotField.Cars.EACH
		row[1].visible = not each_car
		row[1].text = CarBodyBuilder.style_label(bots[seat].style)
		row[2].visible = each_car
		if each_car:
			_list_cars(row[2], field.each_car[seat], bots[seat].style)
		var each_driver := field.drivers == BotField.Drivers.EACH
		row[3].visible = not each_driver
		row[3].text = BotPersonality.name_of(bots[seat].driver)
		row[4].visible = each_driver
		row[4].select(field.each_driver[seat] + 1)
		row[4].set_item_text(0, "Random" if field.each_driver[seat] >= 0 else "Random: %s" % BotPersonality.name_of(bots[seat].driver))
		row[4].tooltip_text = "" if freestyle else BotPersonality.ABOUT[bots[seat].driver]
	var one_by_one := not freestyle and (field.cars == BotField.Cars.EACH or field.drivers == BotField.Drivers.EACH)
	_told.visible = not one_by_one and not bots.is_empty()
	_told.text = BotField.tell(BotField.describe(bots))
	_list_scroll.visible = one_by_one and not bots.is_empty()
	_list_scroll.custom_minimum_size.y = minf(bots.size() * 46.0, LIST_HEIGHT)
	_link_focus()


## Every car on offer. `drawn`: what "Random" has come to for this one.
func _list_cars(list: OptionButton, chosen: String, drawn := -1) -> void:
	list.clear()
	list.add_item("Random" if drawn < 0 or chosen != BotField.ANY else "Random: %s" % CarBodyBuilder.style_name(drawn), ANY_ID)
	list.add_item("Same as mine", MINE_ID)
	for style in CarCatalog.choices():
		list.add_item(CarBodyBuilder.style_label(style), style)
	var id := ANY_ID if chosen == BotField.ANY else (MINE_ID if chosen == BotField.MINE else CarCatalog.find(chosen))
	if id < 0:
		# Kept, in case its mod comes back.
		id = GONE_ID
		list.add_item("%s (gone: random)" % chosen.get_file(), GONE_ID)
		list.set_item_metadata(list.item_count - 1, chosen)
	list.select(list.get_item_index(id))


static func _id_at(list: OptionButton, index: int) -> String:
	match list.get_item_id(index):
		ANY_ID:
			return BotField.ANY
		MINE_ID:
			return BotField.MINE
		GONE_ID:
			return list.get_item_metadata(index)
	return CarCatalog.id_of(list.get_item_id(index))


## A box to tick for each car. They stay put when one is ticked, or the focus
## would be lost.
func _show_set() -> void:
	var styles := CarCatalog.choices()
	if _set.get_meta("styles", []) != styles:
		_set.set_meta("styles", styles)
		for box in _set.get_children():
			box.free()
		for style in styles:
			var box := CheckBox.new()
			box.text = CarBodyBuilder.style_name(style)
			box.clip_text = true
			box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			box.toggled.connect(func(on): _pick(func(field):
				field.some_cars.erase(CarCatalog.id_of(style))
				if on:
					field.some_cars.append(CarCatalog.id_of(style))))
			_set.add_child(box)
	for i in styles.size():
		(_set.get_child(i) as CheckBox).set_pressed_no_signal(CarCatalog.id_of(styles[i]) in Game.field.some_cars)
	_set_scroll.custom_minimum_size.y = minf(ceili(styles.size() / 3.0) * 42.0, SET_HEIGHT)


## On a gamepad left and right change a list, so up and down have to reach
## the ones beside each other as well.
func _link_focus() -> void:
	var before: Control = null
	for control: Control in find_children("*", "OptionButton", true, false):
		control.focus_neighbor_top = NodePath()
		control.focus_neighbor_bottom = NodePath()
		if not control.is_visible_in_tree():
			continue
		if before != null and not (_set_scroll.visible and _list_scroll.is_ancestor_of(control) != _list_scroll.is_ancestor_of(before)):
			before.focus_neighbor_bottom = before.get_path_to(control)
			control.focus_neighbor_top = control.get_path_to(before)
		before = control


func _row(text: String, label_width: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(label_width, 0)
	row.add_child(label)
	add_child(row)
	return row


func _list(parent: Node, names: Array) -> OptionButton:
	var list := OptionButton.new()
	list.fit_to_longest_item = false
	list.clip_text = true
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for name in names:
		list.add_item(name)
	parent.add_child(list)
	return list


func _scroller() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	return scroll
