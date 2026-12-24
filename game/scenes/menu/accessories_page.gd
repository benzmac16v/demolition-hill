# SPDX-License-Identifier: GPL-3.0-or-later
# What the player's car wears: one accessory on each mount, or none.
class_name AccessoriesPage
extends VBoxContainer

signal changed

var first_control: Control
var _lists: Array[OptionButton] = []
var _about: Label


func _init() -> void:
	add_theme_constant_override("separation", 10)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	add_child(grid)
	for i in AccessoryCatalog.MOUNTS.size():
		var label := Label.new()
		label.text = AccessoryCatalog.MOUNT_NAMES[i]
		grid.add_child(label)
		var list := OptionButton.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.item_selected.connect(_pick.bind(list))
		list.focus_entered.connect(_say_about.bind(list))
		grid.add_child(list)
		_lists.append(list)
	first_control = _lists[0]
	_about = ModsPage._line(self, "", &"Small")
	_about.custom_minimum_size = Vector2(0, 62)
	ModsPage._line(self, "They can be knocked off, and then no longer help or weigh you down. Career mode doesn't have them yet.", &"Small")
	show_choices()


## Fills the lists again: mods come and go.
func show_choices() -> void:
	for i in _lists.size():
		var list := _lists[i]
		list.clear()
		list.add_item("Nothing", 0)
		for number in AccessoryCatalog.choices(AccessoryCatalog.MOUNTS[i]):
			var effect := AccessoryCatalog.effect_text(number)
			list.add_item(AccessoryCatalog.recipe(number).name + (" (%s)" % effect if effect != "" else ""), number + 1)
			if Net.local_look.accessories.has(number):
				list.select(list.item_count - 1)
	_say_about(_lists[0])


func _pick(_index: int, list: OptionButton) -> void:
	var numbers := []
	for each in _lists:
		if each.get_selected_id() > 0:
			numbers.append(each.get_selected_id() - 1)
	Net.local_look.accessories = AccessoryCatalog.clean(numbers)
	_say_about(list)
	changed.emit()


func _say_about(list: OptionButton) -> void:
	_about.text = AccessoryCatalog.recipe(list.get_selected_id() - 1).get("about", "")
