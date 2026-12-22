extends Node

## Measures how much research data a student produces on a device, before choosing
## what to sync and with what limits. Reports, per student folder:
##
## - the per-answer minigame logs of versions before the JSON Lines logs
##   (`logs/<minigame>.tres`, written by LessonLogger then),
##   as stored and gzip-compressed, and re-encoded as the JSON Lines a sync would
##   upload, raw and gzip-compressed;
## - the boss sessions (`boss.tres`), difficulty (`difficulty.tres`) and speeches
##   heard (`speeches.tres`), the other data that is local only today;
## - entry and answer counts, the dates the files were last written, and bytes per
##   day and per week over that span.
##
## It never prints anything a log holds, nor an account folder's name (account
## folders are named after the teacher's email): accounts are numbered instead.
## `--sizes-only` does not even parse the files, for a folder with real children's
## data in it: it reports bytes, raw and gzip, and nothing else.
##
##   godot --headless --path <project> res://tools/measure_log_volume.tscn -- [options]
##
##   --root <folder>      the user data folder to measure (default: user://)
##   --sizes-only         bytes only; do not parse any file
##   --synthetic <folder> first write a synthetic student into <folder>, in the
##                        old log format, then measure it
##   --days <n>           synthetic: active days (default 5, one school week)
##   --lessons <n>        synthetic: lessons played per active day (default 1)
##   --answers <n>        synthetic: answers per minigame session (default 8)

const DATA_FILES: PackedStringArray = ["boss.tres", "difficulty.tres", "speeches.tres", "progression.tres",
		"remediation.tres", "confusion_matrix.tres"]
const SECONDS_PER_DAY: float = 86400.0
## The minigames a lesson can hold, as the old logs named their files.
const SYNTHETIC_MINIGAMES: PackedStringArray = ["crabs", "parakeets", "monkey", "caterpillar", "frog",
		"turtles", "ants", "penguin", "jellyfish"]

var _account_numbers: Dictionary[String, int] = {}
var _sizes_only: bool = false


func _ready() -> void:
	var options: Dictionary = _parse_arguments(OS.get_cmdline_user_args())
	if options.has("error"):
		printerr(options["error"])
		get_tree().quit(1)
		return
	_sizes_only = options.get("sizes_only", false)
	var root: String = options.get("root", "user://")
	if options.has("synthetic"):
		root = options["synthetic"]
		_write_synthetic_student(root, options.get("days", 5), options.get("lessons", 1), options.get("answers", 8))
	var students: PackedStringArray = _find_student_folders(root)
	if students.is_empty():
		print("No student folder (one holding logs/ or progression.tres) under %s" % root)
		get_tree().quit(0)
		return
	var totals: Dictionary = {}
	for student_folder: String in students:
		var report: Dictionary = _measure_student(root, student_folder)
		_print_report(report)
		for key: String in report.keys():
			if report[key] is int:
				totals[key] = int(totals.get(key, 0)) + int(report[key])
	print("\n== %d student(s) in all: logs %s raw, %s gzip; other data %s raw, %s gzip"
			% [students.size(), _bytes(totals.get("logs_raw", 0)), _bytes(totals.get("logs_gzip", 0)),
			_bytes(totals.get("other_raw", 0)), _bytes(totals.get("other_gzip", 0))])
	get_tree().quit(0)


func _parse_arguments(args: PackedStringArray) -> Dictionary:
	var options: Dictionary = {}
	var index: int = 0
	while index < args.size():
		var arg: String = args[index]
		match arg:
			"--sizes-only":
				options["sizes_only"] = true
			"--root", "--synthetic":
				if index + 1 >= args.size():
					return {"error": "%s needs a folder" % arg}
				index += 1
				options[arg.substr(2)] = args[index]
			"--days", "--lessons", "--answers":
				if index + 1 >= args.size() or not args[index + 1].is_valid_int():
					return {"error": "%s needs a number" % arg}
				index += 1
				options[arg.substr(2)] = args[index].to_int()
			_:
				return {"error": "Unknown option %s" % arg}
		index += 1
	return options


#region Finding and measuring

## Every folder holding a student's data: <account>/<device>/<locale>/<code>/.
func _find_student_folders(root: String) -> PackedStringArray:
	var found: PackedStringArray = []
	_walk(root, 0, found)
	found.sort()
	return found


func _walk(folder: String, depth: int, found: PackedStringArray) -> void:
	if depth > 6:
		return
	# Never the root itself: its Logs/ folder is the app's own, and a case-insensitive
	# file system would take it for a student's logs/.
	if depth > 0 and (DirAccess.dir_exists_absolute(folder.path_join("logs"))
			or FileAccess.file_exists(folder.path_join("progression.tres"))):
		found.append(folder)
		return
	for child: String in DirAccess.get_directories_at(folder):
		# The app's own log folder and the language packs hold no student.
		if depth == 0 and child in ["Logs", "logs", "language_resources"]:
			continue
		_walk(folder.path_join(child), depth + 1, found)


func _measure_student(root: String, folder: String) -> Dictionary:
	var report: Dictionary = {
		"label": _label(root, folder),
		"log_files": 0, "logs_raw": 0, "logs_gzip": 0,
		"jsonl_raw": 0, "jsonl_gzip": 0,
		"sessions": 0, "lessons": 0, "answers": 0,
		"other_raw": 0, "other_gzip": 0,
		"boss_sessions": 0, "boss_answers": 0, "speeches": 0,
		"first_write": 0, "last_write": 0,
	}
	var lessons_seen: Dictionary = {}
	var logs_folder: String = folder.path_join("logs")
	if DirAccess.dir_exists_absolute(logs_folder):
		for file_name: String in DirAccess.get_files_at(logs_folder):
			if not file_name.ends_with(".tres"):
				continue
			var path: String = logs_folder.path_join(file_name)
			_add_file_sizes(report, path, "logs_raw", "logs_gzip")
			report["log_files"] += 1
			if not _sizes_only:
				_add_log_contents(report, path, file_name.get_basename(), lessons_seen)
	report["lessons"] = lessons_seen.size()
	for file_name: String in DATA_FILES:
		var path: String = folder.path_join(file_name)
		if FileAccess.file_exists(path):
			_add_file_sizes(report, path, "other_raw", "other_gzip")
	if not _sizes_only:
		_add_boss_contents(report, folder.path_join("boss.tres"))
		_add_speeches_contents(report, folder.path_join("speeches.tres"))
	return report


func _add_file_sizes(report: Dictionary, path: String, raw_key: String, gzip_key: String) -> void:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	report[raw_key] += bytes.size()
	report[gzip_key] += _gzip_size(bytes)
	var modified: int = FileAccess.get_modified_time(path)
	if modified > 0:
		if report["first_write"] == 0 or modified < report["first_write"]:
			report["first_write"] = modified
		report["last_write"] = maxi(report["last_write"], modified)


## The JSON Lines a sync would upload: one line per minigame session.
func _add_log_contents(report: Dictionary, path: String, minigame: String, lessons_seen: Dictionary) -> void:
	var resource: LogResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as LogResource
	if resource == null:
		return
	var lines: PackedStringArray = []
	for lesson_nb: int in resource.logs.keys():
		lessons_seen[lesson_nb] = true
		var by_time: Dictionary = resource.logs[lesson_nb]
		for time: Variant in by_time.keys():
			var entry: Dictionary = by_time[time]
			var answers: Array = entry.get("answers", []) as Array
			report["sessions"] += 1
			report["answers"] += answers.size()
			lines.append(JSON.stringify({"lesson": lesson_nb, "time": str(time), "minigame": minigame,
					"answers": answers}))
	var jsonl: PackedByteArray = ("\n".join(lines) + "\n").to_utf8_buffer()
	report["jsonl_raw"] += jsonl.size()
	report["jsonl_gzip"] += _gzip_size(jsonl)


func _add_boss_contents(report: Dictionary, path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var boss: UserBossData = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as UserBossData
	if boss == null:
		return
	report["boss_sessions"] += boss.sessions.size()
	for session: Dictionary in boss.sessions:
		report["boss_answers"] += (session.get("answers", []) as Array).size()


func _add_speeches_contents(report: Dictionary, path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var speeches: UserSpeeches = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as UserSpeeches
	if speeches:
		report["speeches"] += speeches.speeches_played.size()


func _gzip_size(bytes: PackedByteArray) -> int:
	if bytes.is_empty():
		return 0
	return bytes.compress(FileAccess.COMPRESSION_GZIP).size()


## "account 1 / device 2 / fr_FR / student 123": the account folder's name is the
## teacher's email, so it is replaced by a number. Any other part is printed only if
## it is a number or a locale: an older or hand-made folder may be named after the
## child, and that name must not reach the report.
func _label(root: String, folder: String) -> String:
	var relative: String = folder.trim_prefix(root).trim_prefix("/")
	var parts: PackedStringArray = relative.split("/", false)
	if parts.is_empty():
		return "student"
	var account: String = parts[0]
	if not _account_numbers.has(account):
		_account_numbers[account] = _account_numbers.size() + 1
	var shown: PackedStringArray = ["account %d" % _account_numbers[account]]
	var locale: RegEx = RegEx.create_from_string("^[a-z]{2}_[A-Z]{2}$")
	for index: int in range(1, parts.size()):
		var part: String = parts[index]
		var safe: String = part if part.is_valid_int() or locale.search(part) != null else "(folder not shown)"
		if parts.size() == 4 and index == 1:
			safe = "device " + safe
		elif index == parts.size() - 1:
			safe = "student " + safe
		shown.append(safe)
	return " / ".join(shown)

#endregion

#region Report

func _print_report(report: Dictionary) -> void:
	print("\n== %s" % report["label"])
	print("  minigame logs: %d file(s), %s as stored (.tres text), %s gzip"
			% [report["log_files"], _bytes(report["logs_raw"]), _bytes(report["logs_gzip"])])
	print("  other local-only data: %s raw, %s gzip" % [_bytes(report["other_raw"]), _bytes(report["other_gzip"])])
	if report["last_write"] > 0:
		var span_days: float = maxf(1.0, ceilf((report["last_write"] - report["first_write"]) / SECONDS_PER_DAY))
		print("  files written between %s and %s (modification times; a log entry holds a time of day only)"
				% [_date(report["first_write"]), _date(report["last_write"])])
		print("  over that span (%d day(s)): logs %s/day, %s/week as stored; %s/day, %s/week gzip"
				% [span_days, _bytes(report["logs_raw"] / span_days), _bytes(report["logs_raw"] / span_days * 7),
				_bytes(report["logs_gzip"] / span_days), _bytes(report["logs_gzip"] / span_days * 7)])
	if _sizes_only:
		return
	print("  entries: %d minigame session(s) over %d lesson(s), %d answer(s); boss: %d session(s), %d answer(s); %d speech(es) heard"
			% [report["sessions"], report["lessons"], report["answers"], report["boss_sessions"],
			report["boss_answers"], report["speeches"]])
	print("  as JSON Lines (what a sync would upload): %s raw, %s gzip"
			% [_bytes(report["jsonl_raw"]), _bytes(report["jsonl_gzip"])])
	if report["answers"] > 0:
		print("  per answer: %s as stored, %s JSONL, %s JSONL gzip"
				% [_bytes(report["logs_raw"] / float(report["answers"])),
				_bytes(report["jsonl_raw"] / float(report["answers"])),
				_bytes(report["jsonl_gzip"] / float(report["answers"]))])
	if report["sessions"] > 0:
		print("  per minigame session: %s as stored, %s JSONL, %s JSONL gzip"
				% [_bytes(report["logs_raw"] / float(report["sessions"])),
				_bytes(report["jsonl_raw"] / float(report["sessions"])),
				_bytes(report["jsonl_gzip"] / float(report["sessions"]))])


func _bytes(value: float) -> String:
	if value >= 1024.0 * 1024.0:
		return "%.2f MiB" % (value / 1024.0 / 1024.0)
	if value >= 1024.0:
		return "%.1f KiB" % (value / 1024.0)
	return "%d B" % roundi(value)


func _date(unix_time: int) -> String:
	return Time.get_date_string_from_unix_time(unix_time)

#endregion

#region Synthetic student

## A student who plays `days` days, `lessons` lessons a day, each lesson its three
## minigames and, every fourth lesson, a boss. The answers have the shapes the
## minigames really log: a GP row, a syllable row, or a word row, as response and
## as awaited response, with the base minigame's seven counters beside them.
func _write_synthetic_student(root: String, days: int, lessons: int, answers: int) -> void:
	var folder: String = root.path_join("synthetic_account").path_join("1").path_join("fr_FR").path_join("101")
	DirAccess.make_dir_recursive_absolute(folder)
	var boss: UserBossData = UserBossData.new()
	var speeches: UserSpeeches = UserSpeeches.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var lesson_nb: int = 1
	var minigame_index: int = 0
	for day: int in days:
		for lesson: int in lessons:
			for game: int in 3:
				var minigame: String = SYNTHETIC_MINIGAMES[minigame_index % SYNTHETIC_MINIGAMES.size()]
				minigame_index += 1
				var time: String = "%02d:%02d:%02d" % [9 + lesson, 10 * game + day % 10, rng.randi_range(0, 59)]
				_write_old_log(folder, minigame, _synthetic_logs(minigame, answers, lesson_nb, rng), lesson_nb, time)
			for speech: int in 2:
				speeches.add_speech("lesson_%d_speech_%d" % [lesson_nb, speech])
			if lesson_nb % 4 == 0:
				var session: int = boss.start_session(int(Time.get_unix_time_from_system()) - (days - day) * 86400)
				for answer: int in 20:
					boss.add_answer(session, rng.randf() < 0.5, rng.randi_range(3, 8), rng.randi_range(600, 4000), rng.randf() < 0.8)
				boss.finish_session(session, true)
				_write_old_log(folder, "boss", _synthetic_logs("boss", 20, lesson_nb, rng), lesson_nb,
						"%02d:45:%02d" % [9 + lesson, day])
			lesson_nb += 1
	ResourceSaver.save(boss, folder.path_join("boss.tres"))
	ResourceSaver.save(speeches, folder.path_join("speeches.tres"))
	print("Synthetic student written: %d day(s), %d lesson(s) a day, %d answer(s) per minigame session"
			% [days, lessons, answers])


## Adds an entry to `logs/<minigame>.tres` as versions before the JSON Lines logs wrote
## it, the format this tool measures: the whole file rewritten each time.
func _write_old_log(folder: String, minigame: String, entry: Dictionary, lesson_nb: int, time: String) -> void:
	var logs_folder: String = folder.path_join("logs")
	DirAccess.make_dir_recursive_absolute(logs_folder)
	var path: String = logs_folder.path_join(minigame + ".tres")
	var log_resource: LogResource = null
	if FileAccess.file_exists(path):
		log_resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as LogResource
	if log_resource == null:
		log_resource = LogResource.new()
	log_resource.add_log(lesson_nb, entry, time)
	ResourceSaver.save(log_resource, path, ResourceSaver.FLAG_COMPRESS)


func _synthetic_logs(minigame: String, count: int, lesson_nb: int, rng: RandomNumberGenerator) -> Dictionary:
	var answers: Array = []
	var lives: int = 3
	for index: int in count:
		var awaited: Dictionary = _synthetic_stimulus(minigame, lesson_nb, rng)
		var right: bool = rng.randf() < 0.75
		var response: Dictionary = awaited if right else _synthetic_stimulus(minigame, lesson_nb, rng)
		if not right:
			lives = maxi(0, lives - 1)
		answers.append({
			"reponse": response,
			"awaited_response": awaited,
			"is_right": right,
			"minigame": minigame,
			"number_of_hints": rng.randi_range(0, 2),
			"current_progression": index,
			"max_progression": count,
			"current_lives": lives,
			"max_number_of_lives": 3,
		})
	return {"answers": answers}


func _synthetic_stimulus(minigame: String, lesson_nb: int, rng: RandomNumberGenerator) -> Dictionary:
	var gp: Dictionary = {"ID": rng.randi_range(1, 200), "Grapheme": ["ou", "ch", "a", "on", "eau"][rng.randi() % 5],
			"Phoneme": ["u", "S", "a", "o~", "o"][rng.randi() % 5], "Type": rng.randi_range(0, 2), "LessonNb": lesson_nb}
	match minigame:
		"ants", "boss":
			return {"Word": {"ID": rng.randi_range(1, 3000), "Word": "chapeau", "Exception": 0, "GPsCount": 4,
					"LessonNb": lesson_nb, "GPs_IDs": "12,40,7,33"}}
		"parakeets":
			return {"pair": [gp, gp]}
		"monkey", "caterpillar", "turtles":
			return {"ID": rng.randi_range(1, 900), "Grapheme": "cha", "LessonNb": lesson_nb}
		"penguin":
			return {"gp": gp, "is_silent": rng.randf() < 0.5}
		_:
			return gp

#endregion
