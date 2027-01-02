extends Node

enum LogLevel {
	TRACE,
	DEBUG,
	INFO,
	WARNING,
	ERROR,
	ALERT,
	PANIC,
	NONE
}

const FILE_BASE_NAME: String = "Kalulu_Log"
const LOG_PATH: String = "user://Logs/"
const LOG_MAX_SIZE_BYTES: int = 5 * 1024 * 1024
const MAX_LOG_ENTRIES_IN_RAM: int = 13985
const MAX_LOG_ENTRIES_THRESHOLD: int = 100
## What an authentication token is replaced with in a log line.
const REDACTED_TOKEN: String = "<token>"
## An email address, as found inside free text or a user:// path (account folders are
## named after the address). Deliberately loose: masking a false positive costs nothing.
const EMAIL_PATTERN: String = "[A-Za-z0-9._%+\\-]+@[A-Za-z0-9\\-]+(?:\\.[A-Za-z0-9\\-]+)*\\.[A-Za-z]{2,}"
## A JSON Web Token: three base64url segments, the first one a JSON header ("eyJ").
const JWT_PATTERN: String = "eyJ[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]*"
## A bearer authorization header, whatever the token looks like.
const BEARER_PATTERN: String = "(?i)bearer\\s+[^\\s\"',\\]]+"
## A phone number in international form (E.164): what the server stores and answers
## with, and what a number typed with its country code looks like. A national number
## typed by hand ("06 12 34 56 78") has no recognisable shape; call sites mask those
## with mask_phone() themselves.
const PHONE_PATTERN: String = "\\+[1-9][0-9]{6,14}"

var current_level: LogLevel = LogLevel.INFO
var log_file_base_path: String
var log_file_path: String
var log_file: FileAccess
var initialized: bool = false
var all_logs: PackedStringArray = []
var log_rotation_index: int = 1
var session_filename_regex: RegEx
var _email_regex: RegEx
var _jwt_regex: RegEx
var _bearer_regex: RegEx
var _phone_regex: RegEx


func _ready() -> void:
	session_filename_regex = RegEx.new()
	session_filename_regex.compile("^%s_(\\d{4}-\\d{2}-\\d{2}-\\d{2}-\\d{2}-\\d{2})(?:_(\\d+))?\\.txt$" % FILE_BASE_NAME)

	_init_log_file()
	if Engine.is_editor_hint() or OS.has_feature("editor"):
		current_level = LogLevel.TRACE # In-editor: full logs
	elif OS.has_feature("debug"):
		current_level = LogLevel.DEBUG # Exported: debug mode
	else:
		current_level = LogLevel.INFO # Exported: release mode
	initialized = true
	_log_internal(LogLevel.INFO, "--- Logging started at " + Time.get_datetime_string_from_system() + " ---")
	_log_internal(LogLevel.INFO, "--- Logging set at level " + str(current_level) + " ---")
	_delete_old_logs_after_first_frame()


## Every autoload's _ready runs before the app draws its first frame, and Android
## times a cold start up to that frame. Clearing out old logs is a scan of the whole
## folder that nothing at launch depends on, so it waits until a frame is on screen.
##
## The cleanup used to run before the session's file was opened, so a device whose
## storage old logs had filled got the space back first. Opened first instead, that
## file can fail to open, and is tried again once the cleanup has made room.
func _delete_old_logs_after_first_frame() -> void:
	await RenderingServer.frame_post_draw
	delete_old_logs()
	if log_file == null:
		_reopen_log_file()


## Opens the session's log file after an earlier attempt failed, and writes into it
## everything logged meanwhile, which all_logs has kept in memory.
func _reopen_log_file() -> void:
	_init_log_file()
	if log_file == null:
		return
	for line: String in all_logs:
		log_file.store_line(line)
	log_file.flush()
	_log_internal(LogLevel.INFO, "Log: Log file opened once old logs were cleared")


func delete_old_logs(days_threshold: float = 10) -> void:
	var dir: DirAccess = DirAccess.open(LOG_PATH)
	var err: Error = DirAccess.get_open_error()
	if err == ERR_DOES_NOT_EXIST:
		var create_err: Error = DirAccess.make_dir_recursive_absolute(LOG_PATH)
		if create_err != OK:
			push_error("Log: Could not create Logs directory for cleanup. Error: %s" % error_string(create_err))
			return
		dir = DirAccess.open(LOG_PATH)
		err = DirAccess.get_open_error()
	if err != OK:
		push_error("Log: Could not open Logs directory for cleanup. Error: %s" % error_string(err))
		return
	if not dir:
		push_warning("Log: Could not open Logs directory for cleanup.")
		return

	var now: float = Time.get_unix_time_from_system()
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		var base: String = file_name.get_basename()
		if base.begins_with(FILE_BASE_NAME + "_"):
			var date_part: String = base.substr(FILE_BASE_NAME.length() + 1)
			# Truncate at YYYY-MM-DD-HH-MM-SS (19 char)
			if date_part.length() >= 19:
				date_part = date_part.substr(0, 19)
				var parts: PackedStringArray = date_part.split("-")
				if parts.size() == 6:
					var date_dict: Dictionary[String, int] = {
						"year": int(parts[0]),
						"month": int(parts[1]),
						"day": int(parts[2]),
						"hour": int(parts[3]),
						"minute": int(parts[4]),
						"second": int(parts[5]),
					}
					var file_time: int = Time.get_unix_time_from_datetime_dict(date_dict)
					var age_days: float = float(now - file_time) / (60.0 * 60.0 * 24.0)
					if age_days > days_threshold:
						var full_path: String = LOG_PATH + file_name
						err = dir.remove(full_path)
						if err != OK:
							push_warning("Log: Failed to delete old log: " + full_path)
						else:
							print("Log: Deleted old log:", full_path)
		file_name = dir.get_next()
	dir.list_dir_end()


func _init_log_file(path_override: String = "") -> void:
	# Ensure Logs directory exists
	var logs_dir: DirAccess = DirAccess.open(LOG_PATH)
	if logs_dir == null:
		DirAccess.make_dir_recursive_absolute(LOG_PATH)

	if log_file_base_path == "":
		var now: Dictionary = Time.get_datetime_dict_from_system()
		var filename: String = "%s_%04d-%02d-%02d-%02d-%02d-%02d.txt" % [
			FILE_BASE_NAME,
			now.year, now.month, now.day,
			now.hour, now.minute, now.second
		]
		log_file_base_path = LOG_PATH + filename
		log_rotation_index = 1
	if path_override == "":
		log_file_path = _build_rotated_log_path()
	else:
		log_file_path = path_override

	log_file = FileAccess.open(log_file_path, FileAccess.WRITE)
	var err: Error = FileAccess.get_open_error()
	if err != OK:
		push_error("Log: Init Log File: Cannot open file %s. Error: %s" % [log_file_path, error_string(err)])
		return
	if log_file == null:
		push_error("Log: Init Log File: Could not open log file at " + log_file_path)
		return

	# Editor-only convenience so the logs folder can be opened straight from the
	# output panel. Printed rather than logged: it is of no use in the log file.
	if OS.has_feature("editor"):
		print("Log: writing logs to %s" % ProjectSettings.globalize_path(LOG_PATH))


## A short form of an email address that is enough to tell two accounts apart in a
## log, without the address itself: "jean.dupont@example.org" -> "j***@e***.org".
## Call sites that mean to name an account use this; redact() is the safety net
## under everything else.
func mask_email(email: String) -> String:
	var at: int = email.rfind("@")
	if at <= 0:
		return "***" if email != "" else ""
	var local_part: String = email.substr(0, at)
	var domain: String = email.substr(at + 1)
	var dot: int = domain.rfind(".")
	var top_level: String = domain.substr(dot) if dot > 0 else ""
	var domain_head: String = domain.substr(0, 1) if domain != "" else ""
	return "%s***@%s***%s" % [local_part.substr(0, 1), domain_head, top_level]


## A phone number with only its first two and last two digits left: "+33***78".
## Spaces, dots and dashes are dropped first, so a number typed by hand is masked too.
func mask_phone(phone: String) -> String:
	var digits: String = ""
	for character: String in phone:
		if character >= "0" and character <= "9":
			digits += character
	if digits.length() < 4:
		return "***" if phone != "" else ""
	var prefix: String = "+" if phone.strip_edges().begins_with("+") else ""
	return "%s%s***%s" % [prefix, digits.left(2), digits.right(2)]


## An account's identifier, an email address or a phone number, masked as such.
func mask_identifier(identifier: String) -> String:
	if "@" in identifier:
		return mask_email(identifier)
	return mask_phone(identifier)


## Takes personal data and secrets out of a log line before it is kept anywhere:
## every email address is masked with mask_email(), every phone number in
## international form with mask_phone(), and authentication tokens are replaced. Names cannot be recognised in free text, so call sites must never log
## them; this only catches what has a recognisable shape.
func redact(message: String) -> String:
	if _email_regex == null:
		_compile_redaction_patterns()
	var result: String = message
	if "@" in result:
		var matches: Array[RegExMatch] = _email_regex.search_all(result)
		for index: int in range(matches.size() - 1, -1, -1):
			var found: RegExMatch = matches[index]
			result = result.substr(0, found.get_start()) + mask_email(found.get_string()) + result.substr(found.get_end())
	if "+" in result:
		var phones: Array[RegExMatch] = _phone_regex.search_all(result)
		for index: int in range(phones.size() - 1, -1, -1):
			var found: RegExMatch = phones[index]
			result = result.substr(0, found.get_start()) + mask_phone(found.get_string()) + result.substr(found.get_end())
	if "eyJ" in result:
		result = _jwt_regex.sub(result, REDACTED_TOKEN, true)
	if result.findn("bearer") != -1:
		result = _bearer_regex.sub(result, "Bearer " + REDACTED_TOKEN, true)
	return result


func _compile_redaction_patterns() -> void:
	_email_regex = RegEx.create_from_string(EMAIL_PATTERN)
	_jwt_regex = RegEx.create_from_string(JWT_PATTERN)
	_bearer_regex = RegEx.create_from_string(BEARER_PATTERN)
	_phone_regex = RegEx.create_from_string(PHONE_PATTERN)


# Internal log function (renamed to avoid conflict)
func _log_internal(level: LogLevel, raw_message: String) -> void:
	if initialized and level < current_level: # If not initialized, no logs are filtered
		return
	var message: String = redact(raw_message)

	var prefix: String = "[LOG]"
	match level:
		LogLevel.TRACE: prefix = "[TRACE]"
		LogLevel.DEBUG: prefix = "[DEBUG]"
		LogLevel.INFO: prefix = "[INFO]"
		LogLevel.WARNING: prefix = "[WARNING]"
		LogLevel.ERROR: prefix = "[ERROR]"
		LogLevel.ALERT: prefix = "[ALERT]"
		LogLevel.PANIC: prefix = "[PANIC]"

	var time_str: String = Time.get_time_string_from_system()
	var log_message: String = "%s %s %s" % [time_str, prefix, message]
	all_logs.append(log_message)
	if all_logs.size() > MAX_LOG_ENTRIES_IN_RAM + MAX_LOG_ENTRIES_THRESHOLD:
		# Delete old logs
		var overflow: int = all_logs.size() - MAX_LOG_ENTRIES_IN_RAM
		all_logs = all_logs.slice(overflow)
	_log_to_file(log_message)
	match level:
		LogLevel.DEBUG:
			print_debug(log_message)
		LogLevel.WARNING:
			push_warning(log_message)
		LogLevel.ERROR:
			push_error(log_message)
		LogLevel.ALERT:
			OS.alert(log_message)
		LogLevel.PANIC:
			OS.crash(log_message)
		_:
			print(log_message)


func _log_to_file(message: String) -> void:
	if log_file:
		_rotate_log_file_if_needed(message)
		log_file.store_line(message)
		log_file.flush()


func _rotate_log_file_if_needed(message: String) -> void:
	if log_file == null:
		return
	var current_size: int = log_file.get_length()
	var message_size: int = message.to_utf8_buffer().size() + 1
	if current_size + message_size <= LOG_MAX_SIZE_BYTES:
		return
	var previous_log_path: String = log_file_path
	_bump_rotation_index()
	var next_log_path: String = _build_rotated_log_path()
	log_file.store_line("Log rotation: next logs are in file \"%s\"." % next_log_path)
	log_file.flush()
	log_file.close()
	_init_log_file(next_log_path)
	if log_file:
		log_file.store_line("Log continuation from file \"%s\"." % previous_log_path)
		log_file.flush()


func _build_rotated_log_path() -> String:
	var base_name: String = log_file_base_path.get_basename()
	var extension: String = log_file_base_path.get_extension()
	var suffix: String = _rotation_suffix(log_rotation_index)
	var path: String = base_name + suffix
	if extension != "":
		path += "." + extension
	while FileAccess.file_exists(path):
		_bump_rotation_index()
		suffix = _rotation_suffix(log_rotation_index)
		path = base_name + suffix
		if extension != "":
			path += "." + extension
	return path


func _rotation_suffix(index: int) -> String:
	if index <= 1:
		return ""
	if index <= 999:
		return "_%s" % str(index).pad_zeros(3)
	return "_%d" % index


func _bump_rotation_index() -> void:
	if log_rotation_index < 999:
		log_rotation_index += 1
	elif log_rotation_index == 999:
		log_rotation_index = 1000
		alert(tr("LOG_TOO_MUCH_ROTATION"))
	else:
		log_rotation_index += 1


func get_previous_session_logs() -> PackedStringArray:
	if session_filename_regex == null:
		return PackedStringArray()

	var dir: DirAccess = DirAccess.open(LOG_PATH)
	if dir == null:
		return PackedStringArray()

	var sessions: Dictionary[String, Array] = {}
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir():
			var parsed_data: Dictionary = _parse_log_file_name(file_name)
			if not parsed_data.is_empty():
				var session_key: String = parsed_data.get("session", "")
				if not sessions.has(session_key):
					sessions[session_key] = []
				sessions[session_key].append({"file_name": file_name, "rotation": parsed_data.get("rotation", 1)})
		file_name = dir.get_next()
	dir.list_dir_end()

	if sessions.is_empty():
		return PackedStringArray()

	var session_keys: Array[String] = []
	for key: String in sessions.keys():
		session_keys.append(key)
	session_keys.sort()

	var current_session_key: String = _get_current_session_key()
	for index: int in range(session_keys.size() - 1, -1, -1):
		var candidate_key: String = session_keys[index]
		if candidate_key == current_session_key:
			continue
		return _read_session_logs(sessions[candidate_key])

	return PackedStringArray()


func _parse_log_file_name(file_name: String) -> Dictionary:
	if session_filename_regex == null:
		return {}
	var match: RegExMatch = session_filename_regex.search(file_name)
	if match == null:
		return {}
	var rotation_text: String = match.get_string(2)
	var rotation_index: int = 1
	if rotation_text != "":
		rotation_index = int(rotation_text)
	return {
		"session": match.get_string(1),
		"rotation": rotation_index,
	}


func _get_current_session_key() -> String:
	if log_file_base_path == "":
		return ""
	var parsed_data: Dictionary = _parse_log_file_name(log_file_base_path.get_file())
	if parsed_data.is_empty():
		return ""
	return parsed_data.get("session", "")


func _read_session_logs(session_files: Array) -> PackedStringArray:
	session_files.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["rotation"] < b["rotation"])
	var session_lines: PackedStringArray = []
	for file_info: Dictionary in session_files:
		var path: String = LOG_PATH + String(file_info["file_name"] as String)
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		if file == null:
			continue
		while not file.eof_reached():
			session_lines.append(file.get_line())
		file.close()
	return session_lines


# trace can be used everywhere to log everything that is happening.
func trace(msg: String) -> void: _log_internal(LogLevel.TRACE, msg)


# debug should only be used in a dev environment to track a specific bug.
func debug(msg: String) -> void: _log_internal(LogLevel.DEBUG, msg)


# info can carry important information that should always be logged but that is not problematic.
func info(msg: String) -> void: _log_internal(LogLevel.INFO, msg)


# warning should be used when a behavior is not normal, but it is not blocking and can be ignored.
func warn(msg: String) -> void: _log_internal(LogLevel.WARNING, msg)


# error should be used every time the program does something problematic that could harm the user experience.
func error(msg: String) -> void: _log_internal(LogLevel.ERROR, msg)


# alert will display a modal dialog box using the host platform's implementation. The engine execution is blocked until the dialog is closed.
func alert(msg: String) -> void: _log_internal(LogLevel.ALERT, msg)


# panic will crash the app and should only be used for testing the system's crash handler, not for any other purpose.
func panic(msg: String) -> void: _log_internal(LogLevel.PANIC, msg)
