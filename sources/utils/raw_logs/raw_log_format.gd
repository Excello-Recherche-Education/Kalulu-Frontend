class_name RawLogFormat
extends RefCounted
## The per-answer minigame logs, one JSON object per answer, one per line (version 1
## of the server's raw log format).
##
## A line names what was awaited and what was given by pack ids only: the locale's
## pack says what each id is, and no text -- no word, no whole pack row -- ever
## leaves the device. Which kind of id each minigame deals in is mapped here,
## minigame by minigame, from what the minigames hand to the log.
##
## The logs written before this format (LogResource, `logs/<minigame>.tres`) have a
## time of day and no date; legacy_lines() turns them into lines that say so.

const VERSION: int = 1
## What the server takes as a minigame's name, and a stimulus's keys.
const MINIGAME_PATTERN: String = "^[a-z][a-z0-9_]{0,31}$"
## The kind of pack id each minigame's answers are, by its name in MinigameTypes.
## The syllable minigames hand rows of Syllables written like GPs (their text comes
## as "Grapheme"), which is why the key cannot be guessed from the row.
const STIMULUS_KINDS: Dictionary[String, String] = {
	"jellyfish": "syllable",
	"crabs": "syllable",
	"parakeets": "pair",
	"monkey": "gp",
	"caterpillar": "gp",
	"frog": "gp",
	"turtles": "gp",
	"ants": "word",
	"penguin": "silent_gp",
	"boss": "real_word",
}

static var _minigame_regex: RegEx
static var _time_of_day_regex: RegEx


static func is_valid_minigame(minigame: String) -> bool:
	if _minigame_regex == null:
		_minigame_regex = RegEx.create_from_string(MINIGAME_PATTERN)
	return _minigame_regex.search(minigame) != null


## One answer's line. `expected` and `response` are what the minigame handed to the
## log; `at` is the answer's date and time with the device's offset.
static func answer_line(at: String, minigame: String, lesson: int, expected: Variant, response: Variant,
		correct: bool, counters: Dictionary = {}) -> Dictionary:
	var ids: Array[Dictionary] = answer_ids(minigame, response, expected)
	var line: Dictionary = {
		"v": VERSION,
		"at": at,
		"minigame": minigame,
		"lesson": maxi(0, lesson),
		"expected": ids[1],
		"response": ids[0],
		"correct": correct,
	}
	for key: String in counters.keys():
		var value: Variant = counters[key]
		if value is int or value is String:
			line[key] = value
	return line


## [response ids, expected ids] of one answer of `minigame`. The boss's answer is a
## word or a pseudoword and whether the child took it for a real word; which of the
## two it is comes from the expected side.
static func answer_ids(minigame: String, response: Variant, expected: Variant) -> Array[Dictionary]:
	var kind: String = STIMULUS_KINDS.get(minigame, "")
	if kind == "real_word":
		var real: bool = expected is Dictionary and bool((expected as Dictionary).get("is_real_answer", false))
		return [_boss_ids(response, real), _boss_ids(expected, real)]
	return [stimulus_ids(kind, response), stimulus_ids(kind, expected)]


## The pack ids of one stimulus of `kind` ("gp", "syllable", "word", "pair",
## "silent_gp"). {} for an empty one (a word minigame's empty answer) or one this
## cannot read: nothing else is ever written.
static func stimulus_ids(kind: String, value: Variant) -> Dictionary:
	match kind:
		"gp", "syllable":
			var id: int = _row_id(value)
			return {kind: id} if id >= 0 else {}
		"word":
			var word: Variant = value.get("Word") if value is Dictionary else value
			var id: int = _row_id(word)
			if id < 0 and word is String and Database.is_open:
				id = Database.get_word_id_from_text(word as String)
			return {"word": id} if id >= 0 else {}
		"pair":
			if value is Dictionary and (value as Dictionary).get("pair") is Array:
				var ids: Array = []
				for row: Variant in (value as Dictionary).pair as Array:
					var id: int = _row_id(row)
					if id >= 0:
						ids.append(id)
				return {"pair": ids.slice(0, 16)}
		"silent_gp":
			if value is Dictionary:
				var id: int = _row_id((value as Dictionary).get("gp"))
				if id >= 0:
					return {"gp": id, "silent": bool((value as Dictionary).get("is_silent", false))}
	return {}


## {"word": id} or {"pseudoword": id}, and "real": what was said about it.
static func _boss_ids(value: Variant, is_real_word: bool) -> Dictionary:
	if not (value is Dictionary):
		return {}
	var answer: Dictionary = value
	var ids: Dictionary = {"real": bool(answer.get("is_real_answer", false))}
	var word: Variant = answer.get("word")
	var id: int = _row_id(word)
	if id < 0 and word is String and Database.is_open:
		id = Database.get_word_id_from_text(word as String) if is_real_word \
				else Database.get_pseudoword_id_from_text(word as String)
	if id >= 0:
		ids["word" if is_real_word else "pseudoword"] = id
	return ids


## The pack id of a row the minigames hand over, -1 for anything that is not one.
static func _row_id(row: Variant) -> int:
	if not (row is Dictionary):
		return -1
	var id: Variant = (row as Dictionary).get("ID")
	if (id is int or id is float) and int(id) >= 0:
		return int(id)
	return -1


## The lines of an old log of `minigame`, one per answer: the old logs have a time of
## day and no date, so each line says `legacy` and keeps that time instead of `at`.
static func legacy_lines(log_resource: LogResource, minigame: String) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	for lesson: Variant in log_resource.logs.keys():
		var entries: Variant = log_resource.logs[lesson]
		if not (entries is Dictionary) or not (lesson is int):
			continue
		for time_of_day: Variant in (entries as Dictionary).keys():
			var entry: Variant = (entries as Dictionary)[time_of_day]
			if not (entry is Dictionary) or not ((entry as Dictionary).get("answers") is Array):
				continue
			if not is_valid_time_of_day(str(time_of_day)):
				# The server refuses the whole file for one such line. Every version
				# wrote these keys the same way, so none is expected.
				Log.warn("RawLogFormat: Skipping an old %s entry whose time of day cannot be read" % minigame)
				continue
			var answers: Array = (entry as Dictionary).answers
			for index: int in answers.size():
				if not (answers[index] is Dictionary):
					continue
				var answer: Dictionary = answers[index]
				var expected: Variant = answer.get("awaited_response", {})
				var response: Variant = answer.get("reponse", answer.get("response", {}))
				var correct: Variant = answer.get("is_right")
				var line: Dictionary = answer_line("", minigame, int(lesson), expected, response,
						bool(correct) if correct is bool else response == expected, _legacy_counters(answer, index))
				line["at"] = null
				line["legacy"] = true
				line["time_of_day"] = str(time_of_day)
				lines.append(line)
	return lines


## Whether `time_of_day` is written as the old logs keyed their entries, "14:03:22" or
## "14:03:22_2" for a second entry in the same second: what the server takes.
static func is_valid_time_of_day(time_of_day: String) -> bool:
	if _time_of_day_regex == null:
		_time_of_day_regex = RegEx.create_from_string("^\\d{2}:\\d{2}:\\d{2}(_\\d+)?$")
	return _time_of_day_regex.search(time_of_day) != null


static func _legacy_counters(answer: Dictionary, index: int) -> Dictionary:
	var counters: Dictionary = {"index": index}
	for pair: Array in [["hints", "number_of_hints"], ["progression", "current_progression"],
			["max_progression", "max_progression"], ["lives", "current_lives"], ["max_lives", "max_number_of_lives"]]:
		var value: Variant = answer.get(pair[1])
		if value is int or value is float:
			counters[pair[0]] = int(value)
	return counters


## The JSON Lines text of `lines`.
static func to_jsonl(lines: Array[Dictionary]) -> String:
	var text: String = ""
	for line: Dictionary in lines:
		text += JSON.stringify(line) + "\n"
	return text
