# SPDX-License-Identifier: GPL-3.0-or-later
# Community mods, to browse and get from inside the game.
class_name LibraryPage
extends VBoxContainer

## There's a new mod to pick from.
signal changed

var first_control: Control
var library := ModLibrary.new()
var _hint: Label
var _offers := ModOffers.new()


func _init() -> void:
	add_theme_constant_override("separation", 10)
	add_child(library)
	_hint = ModsPage._line(self, "", &"Small")
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 380)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	_offers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offers.add_theme_constant_override("separation", 8)
	scroll.add_child(_offers)
	first_control = ModsPage.MENU._button(self, "Look again", look)
	_offers.wanted.connect(func(id):
		library.fetch(id)
		_show(0.0))
	library.listed.connect(func():
		_hint.text = "Made by players, looked over by us. They're only data: a mod can't run anything on your computer." if not library.offers.is_empty() else "The list is empty so far."
		_show(0.0))
	library.progress.connect(_show)
	library.arrived.connect(func(title):
		_hint.text = "%s is in." % title
		_show(0.0)
		changed.emit())
	library.failed.connect(func(reason):
		_hint.text = reason
		_show(0.0))


func look() -> void:
	_hint.text = "Getting the list..."
	library.look()


func _show(share: float) -> void:
	_offers.show_offers(library.offers, library.fetching(), share)
