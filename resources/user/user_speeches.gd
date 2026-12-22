class_name UserSpeeches
extends Resource

signal speeches_changed()

# Contains the list of speeches already played
@export var speeches_played: Array[String] = []
## When the last speech was added, UTC; what the synchronization compares with the
## server's. "" on a file from before it was kept.
@export var last_modified: String = ""


func add_speech(speech: String) -> void:
	if not speeches_played.has(speech):
		speeches_played.append(speech)
		last_modified = ClientTime.now_utc()
		speeches_changed.emit()


func is_speech_played(speech: String) -> bool:
	return speeches_played.has(speech)


## Adds what the server heard (its `need_update` answer) to this device's: a set, so
## nothing is removed. Returns whether this device has speeches the server lacks, for
## the next synchronization to push.
func merge_from_server(heard: Array, server_updated_at: String) -> bool:
	var server_set: Dictionary = {}
	for speech: Variant in heard:
		if speech is String:
			server_set[speech] = true
			if not speeches_played.has(speech as String):
				speeches_played.append(speech as String)
	var local_extra: bool = false
	for speech: String in speeches_played:
		if not server_set.has(speech):
			local_extra = true
			break
	last_modified = ClientTime.now_utc() if local_extra else server_updated_at
	speeches_changed.emit()
	return local_extra
