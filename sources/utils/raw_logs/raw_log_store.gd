class_name RawLogStore
extends RefCounted
## A student's per-answer logs in one language, on the device, until the server has
## them.
##
## In `<student folder>/raw_logs/`, one file per local date and minigame, the unit
## the server keeps: `<YYYY-MM-DD>-<minigame>.jsonl`, appended to answer by answer and
## never rewritten. The old logs converted once go beside it, in
## `<YYYY-MM-DD>-<minigame>.legacy.jsonl`; the day's file as uploaded is the two
## together, the old lines first.
##
## `state.json` keeps the 8 characters that tell this device's files from those of
## another device the student plays on (`part`), what the server has of each file -- the SHA-256 of what was
## uploaded -- and what it refused. A day's file the server has as it stands is
## deleted here once that day is over: the device keeps only what it has not
## confirmed, today's, and a name per deleted file, so a line that would still land
## in a deleted day's file (a clock set back) is never uploaded over the server's
## whole copy.

const FOLDER: String = "raw_logs"
const LIVE_SUFFIX: String = ".jsonl"
const LEGACY_SUFFIX: String = ".legacy.jsonl"
const STATE_FILE: String = "state.json"
const CONVERTED_SUFFIX: String = ".converted"
## A confirmed day's file is deleted once it is this many days old: two, so a change
## of time zone cannot bring an answer back into a day already deleted.
const PRUNE_AFTER_DAYS: int = 2
## How long the name of a deleted day's file is kept, at least.
const DELETED_NAMES_DAYS: int = 60
const EARLIEST_DATE: String = "2020-01-01"

## The student's own folder, which holds `raw_logs/` and the old logs.
var folder: String
var dir: String
var _state: Dictionary = {}


func _init(student_folder: String) -> void:
	folder = student_folder
	dir = student_folder.path_join(FOLDER)
	_state = _load_state()


static func file_name(date: String, minigame: String) -> String:
	return "%s-%s" % [date, minigame]


## [date, minigame] of a day's file name, [] for a name that is not one.
static func split_name(name: String) -> Array[String]:
	if name.length() < 12 or name[10] != "-":
		return []
	var date: String = name.left(10)
	var minigame: String = name.substr(11)
	if not _is_date(date) or not RawLogFormat.is_valid_minigame(minigame):
		return []
	return [date, minigame]


static func _is_date(text: String) -> bool:
	return text.length() == 10 and text[4] == "-" and text[7] == "-" \
			and text.left(4).is_valid_int() and text.substr(5, 2).is_valid_int() and text.substr(8, 2).is_valid_int()


#region Writing

## Adds one answer's line to its day's file: the local date of its `at`.
func append(line: Dictionary) -> bool:
	var at: Variant = line.get("at")
	var minigame: String = str(line.get("minigame", ""))
	if not (at is String) or not _is_date((at as String).left(10)) or not RawLogFormat.is_valid_minigame(minigame):
		Log.error("RawLogStore: An answer without a date or a minigame was not logged")
		return false
	if not _ensure_dir():
		return false
	var path: String = dir.path_join(file_name((at as String).left(10), minigame) + LIVE_SUFFIX)
	var file: FileAccess
	if FileAccess.file_exists(path):
		file = FileAccess.open(path, FileAccess.READ_WRITE)
	else:
		file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		Log.error("RawLogStore: Cannot open %s. Error: %s" % [path, error_string(FileAccess.get_open_error())])
		return false
	var length: int = file.get_length()
	var text: String = JSON.stringify(line) + "\n"
	if length > 0:
		# A write cut short by the app dying leaves no newline: start a line of
		# its own rather than glue this one onto the broken one.
		file.seek(length - 1)
		if file.get_8() != 10:
			text = "\n" + text
	file.seek_end()
	file.store_string(text)
	file.close()
	return true


func _ensure_dir() -> bool:
	if DirAccess.dir_exists_absolute(dir):
		return true
	var error: Error = DirAccess.make_dir_recursive_absolute(dir)
	if error != OK:
		Log.error("RawLogStore: Cannot create %s. Error: %s" % [dir, error_string(error)])
		return false
	return true

#endregion

#region Reading

## Every day's file there is, oldest first.
func names() -> Array[String]:
	var found: Dictionary = {}
	if not DirAccess.dir_exists_absolute(dir):
		return []
	for file: String in DirAccess.get_files_at(dir):
		var name: String = ""
		if file.ends_with(LEGACY_SUFFIX):
			name = file.trim_suffix(LEGACY_SUFFIX)
		elif file.ends_with(LIVE_SUFFIX):
			name = file.trim_suffix(LIVE_SUFFIX)
		if not name.is_empty() and not split_name(name).is_empty():
			found[name] = true
	var result: Array[String] = []
	for name: String in found.keys():
		result.append(name)
	result.sort()
	return result


## The day's file as the server takes it: the old lines, then the new, complete
## JSON lines only. A line the app could not finish writing is left out, since the
## server would refuse the whole file for it.
func content(name: String) -> PackedByteArray:
	var text: String = ""
	var dropped: int = 0
	for suffix: String in [LEGACY_SUFFIX, LIVE_SUFFIX]:
		var path: String = dir.path_join(name + suffix)
		if not FileAccess.file_exists(path):
			continue
		for line: String in FileAccess.get_file_as_string(path).split("\n", false):
			var parser: JSON = JSON.new()
			if parser.parse(line) == OK and parser.data is Dictionary:
				text += line + "\n"
			else:
				dropped += 1
	if dropped > 0:
		Log.warn("RawLogStore: %d unreadable line(s) left out of %s" % [dropped, name])
	return text.to_utf8_buffer()


static func sha256(bytes: PackedByteArray) -> PackedByteArray:
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty():
		context.update(bytes)
	return context.finish()

#endregion

#region What the server has

## What tells this device's files of this student and language from another device's:
## 8 random hexadecimal characters, drawn once. Without it, a student who plays on two
## tablets the same day would have one's file replace the other's on the server.
## "" when it cannot be kept: drawn again each time, it would leave a copy per pass.
func part() -> String:
	if _is_part(_state.get("part")):
		return str(_state["part"])
	_state["part"] = Crypto.new().generate_random_bytes(4).hex_encode()
	if not _save_state():
		_state.erase("part")
		return ""
	return str(_state["part"])


static func _is_part(value: Variant) -> bool:
	return value is String and (value as String).length() == 8 and (value as String).is_valid_hex_number() \
			and value == (value as String).to_lower()


## The SHA-256 (hex) of what the server has of `name`, "" for nothing.
func uploaded_sha(name: String) -> String:
	var entry: Variant = (_state.get("uploaded", {}) as Dictionary).get(name)
	return str((entry as Dictionary).get("sha256", "")) if entry is Dictionary else ""


func set_uploaded(name: String, plain: PackedByteArray) -> void:
	var uploaded: Dictionary = _state.get_or_add("uploaded", {})
	uploaded[name] = {"sha256": sha256(plain).hex_encode(), "size": plain.size()}
	(_state.get_or_add("refused", {}) as Dictionary).erase(name)
	_save_state()


## The server's refusal of `name` as it stands now, {} for none. A refusal of an
## earlier content, or by an earlier version of the app, no longer counts: the file
## changed, or the app may write it right now.
func refusal(name: String, plain_sha: String, app_version: String) -> Dictionary:
	var entry: Variant = (_state.get("refused", {}) as Dictionary).get(name)
	if not (entry is Dictionary):
		return {}
	var refused: Dictionary = entry
	if str(refused.get("sha256", "")) != plain_sha or str(refused.get("app_version", "")) != app_version:
		return {}
	return refused


func set_refused(name: String, plain_sha: String, app_version: String, error_code: String) -> void:
	var refused: Dictionary = _state.get_or_add("refused", {})
	refused[name] = {"sha256": plain_sha, "app_version": app_version, "error_code": error_code}
	_save_state()


## Whether `name` was deleted here after the server confirmed it: anything in it
## now is only part of the day, and must not replace the server's copy.
func is_deleted(name: String) -> bool:
	return (_state.get("deleted", {}) as Dictionary).has(name)

#endregion

#region Keeping it small

## Deletes the day's files the server has as they stand, from days at least
## PRUNE_AFTER_DAYS old, with the old logs they were converted from. Returns how many.
func prune(now_unix: float = Time.get_unix_time_from_system()) -> int:
	var cutoff: String = ClientTime.local_date(now_unix - PRUNE_AFTER_DAYS * 86400)
	var uploaded: Dictionary = _state.get_or_add("uploaded", {})
	var deleted: Dictionary = _state.get_or_add("deleted", {})
	var sources: Dictionary = _state.get_or_add("legacy_sources", {})
	var count: int = 0
	for name: Variant in uploaded.keys():
		var parts: Array[String] = split_name(str(name))
		if parts.is_empty() or parts[0] > cutoff:
			continue
		if sha256(content(str(name))).hex_encode() != uploaded_sha(str(name)):
			continue
		for suffix: String in [LEGACY_SUFFIX, LIVE_SUFFIX]:
			var path: String = dir.path_join(str(name) + suffix)
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
		for relative: Variant in sources.get(name, []) as Array:
			var source: String = folder.path_join(str(relative))
			if FileAccess.file_exists(source):
				DirAccess.remove_absolute(source)
		sources.erase(name)
		uploaded.erase(name)
		deleted[name] = true
		count += 1
	var oldest_kept: String = ClientTime.local_date(now_unix - DELETED_NAMES_DAYS * 86400)
	var still_here: Array[String] = names()
	for name: Variant in deleted.keys():
		# Not while a late line of that day is still here: its file would then go up,
		# in the place of the whole day.
		if str(name).left(10) < oldest_kept and not still_here.has(str(name)):
			deleted.erase(name)
	if count > 0:
		_save_state()
	return count

#endregion

#region The old logs

## Converts the old logs of this student -- `logs/<minigame>.tres`, and before them
## `<minigame>.tres` in the student folder itself -- into day's files, once. Each goes
## into the file of the date it was last written, the last day that minigame was
## played (an upper bound: the old logs have no date). The old file is kept, renamed,
## until the server has the day's file it went into. Returns how many were converted.
##
## Safe to stop at any point: the day's file is written whole beside itself first,
## and what it should hold recorded, before either file is renamed.
func convert_legacy(now_unix: float = Time.get_unix_time_from_system()) -> int:
	_finish_pending()
	var today: String = ClientTime.local_date(now_unix)
	var converted: int = 0
	for minigame: String in MinigameTypes.NAMES:
		for relative: String in ["logs".path_join(minigame + ".tres"), minigame + ".tres"]:
			if _convert_one(relative, minigame, today):
				converted += 1
	return converted


func _convert_one(relative: String, minigame: String, today: String) -> bool:
	var path: String = folder.path_join(relative)
	if not FileAccess.file_exists(path):
		return false
	# boss.tres in the student folder is the boss sessions, not a log: it does not
	# load as one, and stays where it is.
	var old_log: LogResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as LogResource
	if old_log == null:
		return false
	var lines: Array[Dictionary] = RawLogFormat.legacy_lines(old_log, minigame)
	if lines.is_empty():
		DirAccess.remove_absolute(path)
		return false
	if not _ensure_dir():
		return false
	var name: String = file_name(_legacy_date(path, today), minigame)
	var part: String = dir.path_join(name + LEGACY_SUFFIX)
	var bytes: PackedByteArray = PackedByteArray()
	if FileAccess.file_exists(part):
		bytes = FileAccess.get_file_as_bytes(part)
	bytes.append_array(RawLogFormat.to_jsonl(lines).to_utf8_buffer())
	var temporary: String = part + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		Log.error("RawLogStore: Cannot write %s. Error: %s" % [temporary, error_string(FileAccess.get_open_error())])
		return false
	file.store_buffer(bytes)
	file.close()
	var pending: Dictionary = _state.get_or_add("legacy_pending", {})
	pending[relative] = {"name": name, "sha256": sha256(bytes).hex_encode()}
	_save_state()
	if not _replace(temporary, part):
		return false
	_finish_conversion(relative)
	Log.info("RawLogStore: Converted the old %s log (%d answer(s))" % [minigame, lines.size()])
	return true


## The conversions a stopped run left halfway: finished where the day's file holds
## them, forgotten (and done again) where it does not.
func _finish_pending() -> void:
	var pending: Dictionary = _state.get("legacy_pending", {})
	for relative: Variant in pending.keys():
		var entry: Dictionary = pending[relative]
		var source: String = folder.path_join(str(relative))
		var part: String = dir.path_join(str(entry.get("name", "")) + LEGACY_SUFFIX)
		if not FileAccess.file_exists(source) \
				or (FileAccess.file_exists(part) and sha256(FileAccess.get_file_as_bytes(part)).hex_encode() == str(entry.get("sha256", ""))):
			_finish_conversion(str(relative))
		else:
			pending.erase(relative)
			_save_state()


func _finish_conversion(relative: String) -> void:
	var pending: Dictionary = _state.get_or_add("legacy_pending", {})
	var entry: Dictionary = pending.get(relative, {})
	var source: String = folder.path_join(relative)
	if FileAccess.file_exists(source) and not _replace(source, source + CONVERTED_SUFFIX):
		return
	var sources: Dictionary = _state.get_or_add("legacy_sources", {})
	var name: String = str(entry.get("name", ""))
	var list: Array = sources.get_or_add(name, [])
	if not list.has(relative + CONVERTED_SUFFIX):
		list.append(relative + CONVERTED_SUFFIX)
	pending.erase(relative)
	_save_state()


## The local date `path` was last written, as a day's file date: today for a clock
## that said something impossible.
func _legacy_date(path: String, today: String) -> String:
	var date: String = ClientTime.local_date(FileAccess.get_modified_time(path))
	if date < EARLIEST_DATE or date > today:
		return today
	return date

#endregion

#region State

func _state_path() -> String:
	return dir.path_join(STATE_FILE)


func _load_state() -> Dictionary:
	for path: String in [_state_path(), _state_path() + ".tmp"]:
		if not FileAccess.file_exists(path):
			continue
		var parser: JSON = JSON.new()
		if parser.parse(FileAccess.get_file_as_string(path)) == OK and parser.data is Dictionary:
			return parser.data
		Log.warn("RawLogStore: %s cannot be read" % path.get_file())
	return {}


func _save_state() -> bool:
	if not _ensure_dir():
		return false
	var temporary: String = _state_path() + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		Log.error("RawLogStore: Cannot write %s. Error: %s" % [temporary, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify(_state))
	file.close()
	return _replace(temporary, _state_path())


## Moves `from` onto `to`, replacing it.
static func _replace(from: String, to: String) -> bool:
	var error: Error = DirAccess.rename_absolute(from, to)
	if error != OK and FileAccess.file_exists(to):
		DirAccess.remove_absolute(to)
		error = DirAccess.rename_absolute(from, to)
	if error != OK:
		Log.error("RawLogStore: Cannot move %s into place. Error: %s" % [to.get_file(), error_string(error)])
		return false
	return true

#endregion
