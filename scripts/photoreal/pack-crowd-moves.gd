# SPDX-License-Identifier: GPL-3.0-or-later
# Puts what build-crowd.py worked out of how everybody moves into one picture
# for each cast, for the card to read. After build-crowd.py (--moves) and
# paint-crowd.py (--told):
#   godot --headless --path game --script <this file> -- --from=<work folder>
# Two dots a bone (a quaternion, then a place and a size), a row a frame, PhotorealCrowd.ABREAST people side by side.
extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var from := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--from="):
			from = argument.trim_prefix("--from=")
	var crowds: GDScript = load("res://scripts/track/photoreal_crowd.gd")
	var abreast: int = crowds.ABREAST
	for which: int in crowds.CASTS.size():
		var crowd: Dictionary = crowds.told(which)
		var wide := int(crowd.bones) * 16
		var rows: int = crowds.rows_of(crowd)
		var whole: Array[PackedByteArray] = []
		for person: Dictionary in crowd.people:
			var bytes := FileAccess.get_file_as_bytes("%s/person_%d_moves.bin" % [from, int(person.number)])
			if bytes.size() != rows * wide:
				printerr("person %d has %d bytes of moves, not %d" % [int(person.number), bytes.size(), rows * wide])
				quit(1)
				return
			whole.append(bytes)
		var blank := PackedByteArray()
		blank.resize(wide)
		var all := PackedByteArray()
		for first in range(0, whole.size(), abreast):
			for row in rows:
				for i in range(first, first + abreast):
					all.append_array(whole[i].slice(row * wide, (row + 1) * wide) if i < whole.size() else blank)
		var image := Image.create_from_data(int(crowd.bones) * 2 * abreast, all.size() / (wide * abreast), false, Image.FORMAT_RGBAH, all)
		var path: String = crowds.FOLDER + "moves_%s.res" % crowds.CASTS[which]
		print("PACKED ", path, " ", image.get_size(), " ", error_string(ResourceSaver.save(image, path, ResourceSaver.FLAG_COMPRESS)))
	quit()
