class_name UserMinigameHistory
extends Resource

const MIN_DIFFICULTY: int = 0
const MAX_DIFFICULTY: int = 4
const CONSECUTIVE_WINS_TO_PROMOTE: int = 2
const CONSECUTIVE_LOSSES_TO_DEMOTE: int = 2

@export var difficulty: int = MIN_DIFFICULTY
@export var consecutives_losses: int = 0
@export var consecutives_wins: int = 0
@export var history: Array[bool] = []
## When this minigame's history last changed, UTC. The server keeps the latest write,
## minigame by minigame. "" on a history recorded before it was kept.
@export var last_modified: String = ""


func add_game(is_won: bool) -> void:
	history.append(is_won)
	last_modified = ClientTime.now_utc()
	if is_won:
		consecutives_losses = 0
		consecutives_wins += 1
		if consecutives_wins >= CONSECUTIVE_WINS_TO_PROMOTE:
			consecutives_wins = 0
			difficulty = mini(MAX_DIFFICULTY, difficulty + 1)
	else:
		consecutives_wins = 0
		consecutives_losses += 1
		if consecutives_losses >= CONSECUTIVE_LOSSES_TO_DEMOTE:
			consecutives_losses = 0
			difficulty = maxi(MIN_DIFFICULTY, difficulty - 1)


## The history as the server takes it: one character per game, oldest first, "1" won,
## "0" lost. At most the last `max_games` games.
func history_string(max_games: int) -> String:
	var games: Array[bool] = history.slice(maxi(0, history.size() - max_games))
	var text: String = ""
	for won: bool in games:
		text += "1" if won else "0"
	return text


static func history_from_string(text: String) -> Array[bool]:
	var games: Array[bool] = []
	for character: String in text:
		games.append(character == "1")
	return games
