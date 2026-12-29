class_name UserDifficulty
extends Resource

signal difficulty_changed()

# Stores the user history for all the minigames
# Key -> minigame_name: String
# Value -> UserMinigameHistory
@export var minigames_histories: Dictionary = {}
## The latest change of any minigame's history, UTC; what the synchronization compares
## with the server's. "" on a file from before it was kept.
@export var last_modified: String = ""


# Gets the difficulty of the user for the given minigame
func get_difficulty(minigame_name: String) -> int:
	return minigames_histories.get(minigame_name, UserMinigameHistory.new()).difficulty


# Adds a game to the minigame history of the user and update difficulty if needed
func add_game(minigame_name: String, minigame_won: bool) -> void:
	Log.trace("UserDifficulty: %s difficulty updated: win ? %s" % [minigame_name, minigame_won])
	var history: UserMinigameHistory = minigames_histories.get(minigame_name, UserMinigameHistory.new())
	history.add_game(minigame_won)
	minigames_histories[minigame_name] = history
	last_modified = history.last_modified
	difficulty_changed.emit()


## The section the server takes: every minigame, each with its own time.
func payload(max_games: int) -> Dictionary:
	var minigames: Dictionary = {}
	for minigame_name: Variant in minigames_histories.keys():
		var history: UserMinigameHistory = minigames_histories[minigame_name] as UserMinigameHistory
		if history == null:
			continue
		var entry: Dictionary = {
			"difficulty": history.difficulty,
			"consecutive_wins": history.consecutives_wins,
			"consecutive_losses": history.consecutives_losses,
			"history": history.history_string(max_games),
		}
		if not history.last_modified.is_empty():
			entry["updated_at"] = history.last_modified
		minigames[str(minigame_name)] = entry
	return {"updated_at": last_modified, "minigames": minigames}


## Takes the server's minigames (its `need_update` answer) where they are at least as
## recent as this device's, and keeps this device's elsewhere. Returns whether this
## device still has something newer, for the next synchronization to push.
func merge_from_server(server_minigames: Dictionary, server_updated_at: String) -> bool:
	var local_newer: bool = false
	# The latest of the histories the server lacks, for the time they go up with.
	var to_push: UserMinigameHistory = null
	for minigame_name: Variant in server_minigames.keys():
		var entry: Variant = server_minigames[minigame_name]
		if not (minigame_name is String) or not (entry is Dictionary):
			continue
		var server_entry: Dictionary = entry
		var server_time: String = server_updated_at
		if server_entry.get("updated_at") is String:
			server_time = server_entry.updated_at
		var local: UserMinigameHistory = minigames_histories.get(minigame_name) as UserMinigameHistory
		if local != null and ClientTime.to_unix(local.last_modified) > ClientTime.to_unix(server_time):
			local_newer = true
			to_push = _latest(to_push, local)
			continue
		var history: UserMinigameHistory = UserMinigameHistory.new()
		history.difficulty = clampi(int(server_entry.get("difficulty", 0)), UserMinigameHistory.MIN_DIFFICULTY, UserMinigameHistory.MAX_DIFFICULTY)
		history.consecutives_wins = maxi(0, int(server_entry.get("consecutive_wins", 0)))
		history.consecutives_losses = maxi(0, int(server_entry.get("consecutive_losses", 0)))
		history.history = UserMinigameHistory.history_from_string(str(server_entry.get("history", "")))
		history.last_modified = server_time
		minigames_histories[minigame_name] = history
	for minigame_name: Variant in minigames_histories.keys():
		if not server_minigames.has(minigame_name):
			local_newer = true
			to_push = _latest(to_push, minigames_histories[minigame_name] as UserMinigameHistory)
	last_modified = server_updated_at
	if to_push != null:
		# The server tells the other devices one time, the latest of its minigames':
		# one played before that would go up without any of them hearing of it. A second
		# later is enough, and does not pass it off as newer than a game played since.
		var server_time: int = ClientTime.to_unix(server_updated_at)
		if ClientTime.to_unix(to_push.last_modified) <= server_time:
			to_push.last_modified = ClientTime.utc_string(server_time + 1)
		last_modified = to_push.last_modified
	difficulty_changed.emit()
	return local_newer


static func _latest(one: UserMinigameHistory, other: UserMinigameHistory) -> UserMinigameHistory:
	if one == null or other == null:
		return other if one == null else one
	return other if ClientTime.to_unix(other.last_modified) > ClientTime.to_unix(one.last_modified) else one
