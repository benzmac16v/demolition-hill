# SPDX-License-Identifier: GPL-3.0-or-later
# A list of mods to get, one row each, for the lobby (from the host) and the
# community page (from the internet).
class_name ModOffers
extends VBoxContainer

signal wanted(id: String)

var _shown := []
var _buttons := {}


## `coming` is the id of the one on its way. Rows are only made again when
## something other than the progress changed, so the gamepad keeps its place.
func show_offers(offers: Array, coming: String, share: float) -> void:
	var now := [offers.map(func(offer): return [offer.id, offer.mark, offer.state]), coming]
	if now != _shown:
		_shown = now
		var held := ""
		for id: String in _buttons:
			if _buttons[id].has_focus():
				held = id
		_buttons.clear()
		for child in get_children():
			remove_child(child)
			child.queue_free()
		for offer: Dictionary in offers:
			_row(offer, coming)
		if _buttons.has(held):
			_buttons[held].grab_focus()
	if _buttons.has(coming):
		_buttons[coming].text = "%d%%" % int(share * 100.0)


func _row(offer: Dictionary, coming: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	add_child(row)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(words)
	var title: String = offer.name + (" %s" % offer.version if offer.version != "" else "") + (", by %s" % offer.author if offer.author != "" else "")
	ModsPage._line(words, title, &"Strong")
	var facts: String = ModParcel.size_text(offer.size)
	if offer.about != "":
		facts += ". " + offer.about
	if offer.state == "other":
		facts += " You have another version, which is put aside, not deleted."
	ModsPage._line(words, facts, &"Small")
	var button := Button.new()
	button.text = {"new": "Get", "other": "Swap", "off": "Switched off", "have": "Got it"}[offer.state]
	button.custom_minimum_size = Vector2(110, 0)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(func():
		if offer.state in ["new", "other"] and coming == "":
			wanted.emit(offer.id))
	button.modulate.a = 1.0 if offer.state in ["new", "other"] and coming in ["", offer.id] else 0.55
	row.add_child(button)
	_buttons[offer.id] = button
