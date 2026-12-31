class_name UserDatabaseSynchronizer
extends Node

enum UpdateNeeded {
	NOTHING,
	FROM_LOCAL,
	FROM_SERVER,
	DELETE_LOCAL,
	DELETE_SERVER,
	## Neither side is the whole story: the server keeps the furthest of both.
	MERGE
}

## The kinds of a student's state the server keeps per language, by the name of their
## section in /pull_sync_status, with the field /pull_timestamps gives their last
## change in. Each is pushed when this device's is newer and pulled when the server's
## is.
const SECTION_TIMESTAMP_FIELDS: Dictionary[String, String] = {
	"progression": "progression_last_modified",
	"remediation_gp": "gp_remediation_last_modified",
	"remediation_syllables": "syllables_remediation_last_modified",
	"remediation_words": "words_remediation_last_modified",
	"confusion_matrix_gp": "confusion_matrix_gp_last_modified",
	"difficulty": "difficulty_last_modified",
	"speeches": "speeches_last_modified",
	"level": "level_last_modified",
}
## The records: history for research, pushed until the server has them and never
## pulled back. The most of each one synchronization carries per student and
## language, the server's own limits; a 413 naming one lowers it.
const RECORD_LIMITS: Dictionary[String, int] = {"sessions": 500, "boss_sessions": 200}
## The most answers of a boss session, and games of a minigame's history, the server
## takes.
const MAX_BOSS_ANSWERS: int = 1000
const MAX_DIFFICULTY_GAMES: int = 20000
const MAX_SPEECHES: int = 500
## How many times a synchronization refused as too large (413) is sent again, smaller.
const TOO_LARGE_ATTEMPTS: int = 4
## The fewest records of each kind a synchronization is cut down to by a 413 that
## names no section. A batch this small is never what made a request too large.
const MIN_RECORD_LIMIT: int = 10
## Speech names the server takes; others it would skip.
const SPEECH_NAME_PATTERN: String = "^[A-Za-z0-9_.-]{1,64}$"

var synchronizing: bool = false
# Set when synchronize() gave up because the language pack was not installed yet.
# The login screen picks this up once the pack is in place, so a teacher who has
# just logged in on a fresh device does not sit in front of blank students.
var postponed: bool = false
var loading_popup: LoadingPopup
## The records each synchronization carries at most, per student and language: the
## server's limits at first, lowered by a 413 that names one.
var record_limits: Dictionary[String, int] = RECORD_LIMITS.duplicate()
## The level stamps to keep once the server has taken the levels pushed without one:
## code -> [locale, time].
var _level_stamps: Dictionary[int, Array] = {}


func start_sync() -> void:
	synchronizing = true
	Log.info("UserDatabaseSynchronizer: Starting synchronization")
	if is_instance_valid(loading_popup):
		loading_popup.set_finished(false)
		set_loading_bar_text("SYNCHRONIZATION_INITIALISATION")
		await set_loading_bar_progression(0.0)
		# Checked again: the settings screen can leave during that wait.
		if is_instance_valid(loading_popup):
			loading_popup.show()


func stop_sync(success: bool = false) -> void:
	synchronizing = false
	Log.info("UserDatabaseSynchronizer: Synchronization finished (success=%s)" % str(success))
	if success:
		await set_loading_bar_progression(100.0, 1.0)
		set_loading_bar_text("SYNCHRONIZATION_SUCCESS")
	if is_instance_valid(loading_popup):
		loading_popup.set_finished(true)


func _check_internet() -> bool:
	await set_loading_bar_progression(1.0)
	set_loading_bar_text("SYNCHRONIZATION_CHECK_INTERNET_ACCESS")
	if await (ServerManager as ServerManagerClass).check_internet_access():
		return true
	Log.warn("UserDatabaseSynchronizer: Internet check failed during synchronization")
	set_loading_bar_text("SYNCHRONIZATION_ERROR_NO_INTERNET")
	stop_sync()
	return false


## Sends the language of each student of a guest that has just become an account,
## once. Returns false when the synchronization must stop: reading the server's
## languages back before they reached it would put every student on the account's.
##
## A refusal of the language itself is not retried: the student then takes the server's language, and
## their saves in this one stay on the device for when the educator puts them back.
func _send_student_languages() -> bool:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if not settings.student_languages_to_send:
		return true
	for student_data: StudentData in settings.get_all_students_data():
		var locale: String = settings.locale_of(student_data)
		if locale == settings.language:
			continue
		var res: Dictionary = await (ServerManager as ServerManagerClass).set_student_language(student_data.code, locale)
		if res.code == 200:
			continue
		if is_to_try_again(res.code as int):
			Log.warn("UserDatabaseSynchronizer: Cannot send student %d's language yet (code %d). Canceling synchronization." % [student_data.code, res.code])
			set_loading_bar_text(refusal_text(res))
			stop_sync()
			return false
		Log.error("UserDatabaseSynchronizer: The server refused %s for student %d (code %d)" % [locale, student_data.code, res.code])
	settings.student_languages_to_send = false
	UserDataManager.save_teacher_settings()
	return true


## Whether `code` says nothing about what was sent, only that now is not the time: no
## answer, a session to sign in again, too many requests, or a server in trouble.
static func is_to_try_again(code: int) -> bool:
	return code in [0, 401, 408, 426, 429] or code >= 500


## What to tell the reader when the server did not take a request.
static func refusal_text(response: Dictionary) -> String:
	return "APP_UPDATE_REQUIRED" if ServerManagerClass.is_update_required(response) else "SYNCHRONIZATION_ERROR_NO_SERVER"


func _pull_timestamps() -> Dictionary:
	set_loading_bar_text("SYNCHRONIZATION_ASK_SERVER_TIMESTAMP")
	var res: Dictionary = await (ServerManager as ServerManagerClass).pull_timestamps()
	if not res.success:
		Log.trace("UserDatabaseSynchronizer: Cannot get all timestamps from server. Canceling synchronization.")
		set_loading_bar_text(refusal_text(res))
		stop_sync()
		return {}
	await set_loading_bar_progression(20.0)
	return res.body


func _determine_user_update(response_body: Dictionary) -> UpdateNeeded:
	set_loading_bar_text("SYNCHRONIZATION_COMPARE_SERVER_TIMESTAMP")
	if not response_body.has("user"):
		Log.trace("UserDatabaseSynchronizer: Cannot get user from body. Canceling synchronization.")
		set_loading_bar_text("SYNCHRONIZATION_ERROR_NO_BODY_FROM_SERVER")
		stop_sync()
		return UpdateNeeded.NOTHING
	var user: Dictionary = response_body.user
	if not user.has("last_modified"):
		Log.trace("UserDatabaseSynchronizer: Cannot get last_modified from user. Canceling synchronization.")
		set_loading_bar_text("SYNCHRONIZATION_ERROR")
		stop_sync()
		return UpdateNeeded.NOTHING
	var server_unix_time_user: int = Time.get_unix_time_from_datetime_string(user.last_modified as String)
	var local_user_string_time: String = UserDataManager.teacher_settings.last_modified
	var local_unix_time_user: int = 0
	if local_user_string_time != "":
		local_unix_time_user = Time.get_unix_time_from_datetime_string(local_user_string_time)
	return _compute_update_needed(local_unix_time_user, server_unix_time_user)


func _compute_update_needed(local_unix_time: int, server_unix_time: int) -> UpdateNeeded:
	if local_unix_time == server_unix_time:
		return UpdateNeeded.NOTHING
	if local_unix_time > server_unix_time:
		return UpdateNeeded.FROM_LOCAL
	return UpdateNeeded.FROM_SERVER


## What /pull_timestamps says the server holds of each student, per language: locale
## -> section -> unix time of its last change, 0 when it has no data of that kind.
##
## Each student lists every language they have data in on the server, plus their
## current one. A student with no `languages` -- a server from before languages were
## per student -- gets their top-level timestamps, which are their current language's.
func _server_language_timestamps(student_dic: Dictionary) -> Dictionary[String, Dictionary]:
	var result: Dictionary[String, Dictionary] = {}
	var languages: Variant = student_dic.get("languages")
	if languages is Dictionary:
		for locale: Variant in (languages as Dictionary).keys():
			var sections: Variant = (languages as Dictionary)[locale]
			if not (locale is String) or not _is_known_locale(locale as String) or not (sections is Dictionary):
				Log.warn("UserDatabaseSynchronizer: Skipping the server's timestamps for an unknown language: %s" % str(locale).left(16))
				continue
			result[locale as String] = _section_timestamps(sections as Dictionary)
		return result
	var code: int = int(student_dic.get("code", 0))
	var current: String = TeacherSettings._valid_locale(student_dic.get("locale"))
	if current.is_empty():
		current = UserDataManager.teacher_settings.get_student_locale(code)
	if current.is_empty():
		return result
	Log.warn("UserDatabaseSynchronizer: The server gave no languages for student %d, reading its timestamps as %s's" % [code, current])
	result[current] = _section_timestamps(student_dic)
	return result


## section -> unix time of the field naming its last change in `fields`, 0 when it is
## null or missing.
func _section_timestamps(fields: Dictionary) -> Dictionary:
	var times: Dictionary = {}
	for section: String in SECTION_TIMESTAMP_FIELDS.keys():
		var value: Variant = fields.get(SECTION_TIMESTAMP_FIELDS[section])
		times[section] = _unix_time(value as String) if value is String else 0
	return times


static func _unix_time(datetime: String) -> int:
	if datetime.is_empty():
		return 0
	return Time.get_unix_time_from_datetime_string(datetime)


## Whether `locale` is written as the server writes a language's key, `ll_CC`.
## Anything else the server would skip, and so does this side.
static func _is_known_locale(locale: String) -> bool:
	return UserDataManagerClass.is_locale_code(locale)


## Gives each student of this device the language and the "shared with researchers" box
## the server has for them.
##
## The server's are the only ones that count: each changes through a route of its own,
## which the settings call before changing it here, and which leaves the time of the
## profile alone. Returns whether anything changed, so the settings get saved.
func _adopt_server_settings(response_body: Dictionary) -> bool:
	var changed: bool = false
	var students: Variant = response_body.get("students")
	if not (students is Array):
		return false
	for item: Variant in students as Array:
		if not (item is Dictionary):
			continue
		var student_dic: Dictionary = item
		if not student_dic.has("code"):
			continue
		var student_data: StudentData = UserDataManager.teacher_settings.get_student_with_code(int(student_dic.code))
		if student_data == null:
			continue
		if student_dic.get("research_shared") is bool and student_data.research_shared != student_dic.research_shared:
			student_data.research_shared = student_dic.research_shared
			changed = true
		var locale: String = TeacherSettings._valid_locale(student_dic.get("locale"))
		if not locale.is_empty() and student_data.locale != locale:
			Log.info("UserDatabaseSynchronizer: Student %d plays in %s, from the server" % [student_data.code, locale])
			student_data.locale = locale
			changed = true
	return changed


## What each student needs, compared with what the server holds.
##
## code -> {"data": UpdateNeeded for the profile, "languages": {locale -> {section ->
## UpdateNeeded}}}. The languages compared are the ones the server lists for the
## student, the ones this device has saves in, and the student's current one; a
## language the server does not list holds nothing there, so whatever this device has
## in it goes up.
func _determine_students_update(response_body: Dictionary, need_update_user: UpdateNeeded) -> Dictionary:
	var need_update_students: Dictionary[int, Dictionary] = {}
	if not (response_body.get("students") is Array):
		Log.trace("UserDatabaseSynchronizer: Cannot get the students from the server's timestamps. Canceling synchronization.")
		set_loading_bar_text("SYNCHRONIZATION_ERROR")
		stop_sync()
		return {}
	for item: Variant in response_body.students as Array:
		if not (item is Dictionary) or not (item as Dictionary).has("code"):
			continue
		var student_dic: Dictionary = item
		var code_to_check: int = int(student_dic.code)
		var server_student_unix_time: int = -1
		if student_dic.get("updated_at") is String:
			server_student_unix_time = _unix_time(student_dic.updated_at as String)
		else:
			Log.warn("UserDatabaseSynchronizer: Student %d received from server has no timestamp" % code_to_check)
		var server_languages: Dictionary[String, Dictionary] = _server_language_timestamps(student_dic)

		var student_updates: Dictionary = {}
		need_update_students[code_to_check] = student_updates
		var student_data: StudentData = UserDataManager.teacher_settings.get_student_with_code(code_to_check)
		if student_data == null:
			if need_update_user == UpdateNeeded.FROM_SERVER:
				# New on this device: its profile, and everything the server has of it.
				student_updates["data"] = UpdateNeeded.FROM_SERVER
				student_updates["languages"] = _new_student_language_updates(server_languages)
			elif need_update_user == UpdateNeeded.FROM_LOCAL:
				student_updates["data"] = UpdateNeeded.DELETE_SERVER
			else:
				Log.warn("UserDatabaseSynchronizer: Student %d not found in local, but user doesn't need to be updated...this is theoretically not possible" % code_to_check)
			continue

		var device: int = UserDataManager.teacher_settings.get_student_device(code_to_check)
		student_updates["data"] = _compute_update_needed(_unix_time(student_data.last_modified), server_student_unix_time)
		if student_updates["data"] == UpdateNeeded.NOTHING:
			Log.trace("UserDatabaseSynchronizer: Student %d data timestamp is the same in local and on server. No synchronization necessary" % code_to_check)

		var locales: Array[String] = []
		for locale: String in server_languages.keys():
			locales.append(locale)
		for locale: String in UserDataManager.get_student_locales_on_disk(code_to_check):
			if not locales.has(locale):
				locales.append(locale)
		var current_locale: String = UserDataManager.teacher_settings.locale_of(student_data)
		if _is_known_locale(current_locale) and not locales.has(current_locale):
			locales.append(current_locale)
		var language_updates: Dictionary[String, Dictionary] = {}
		for locale: String in locales:
			var server_times: Dictionary = server_languages.get(locale, _section_timestamps({}))
			var updates: Dictionary = _language_updates(device, code_to_check, locale, server_times)
			if not updates.is_empty():
				language_updates[locale] = updates
		student_updates["languages"] = language_updates

	for student_data: StudentData in UserDataManager.teacher_settings.get_all_students_data():
		if not need_update_students.has(student_data.code):
			if need_update_user == UpdateNeeded.FROM_SERVER:
				need_update_students[student_data.code] = {"data": UpdateNeeded.DELETE_LOCAL}
			elif need_update_user == UpdateNeeded.FROM_LOCAL:
				need_update_students[student_data.code] = {"data": UpdateNeeded.FROM_LOCAL}
			else:
				Log.warn("UserDatabaseSynchronizer: Student %d not found in server, but user doesn't need to be updated...this is theoretically not possible" % student_data.code)
	return need_update_students


## For a student this device does not have yet: every section the server has data in.
func _new_student_language_updates(server_languages: Dictionary[String, Dictionary]) -> Dictionary[String, Dictionary]:
	var language_updates: Dictionary[String, Dictionary] = {}
	for locale: String in server_languages.keys():
		var updates: Dictionary = {}
		for section: String in SECTION_TIMESTAMP_FIELDS.keys():
			if int(server_languages[locale].get(section, 0)) > 0:
				updates[section] = UpdateNeeded.FROM_SERVER
		if not updates.is_empty():
			language_updates[locale] = updates
	return language_updates


## section -> UpdateNeeded for `code`'s data in `locale`, against the server's times.
## Only the sections where something has to move are in it.
func _language_updates(device: int, code: int, locale: String, server_times: Dictionary) -> Dictionary:
	var updates: Dictionary = {}
	var student_progression: StudentProgression = UserDataManager.get_student_progression_for_code(device, code, locale)
	if student_progression == null:
		Log.warn("UserDatabaseSynchronizer: No progression of student %d in %s to compare" % [code, locale])
	elif student_progression.to_merge and not student_progression.last_modified.is_empty():
		updates["progression"] = UpdateNeeded.MERGE
	else:
		updates["progression"] = _compute_update_needed(_unix_time(student_progression.last_modified), int(server_times.progression))

	var student_remediation: UserRemediation = UserDataManager.get_student_remediation_data(code, locale)
	for section: String in ["remediation_gp", "remediation_syllables", "remediation_words"]:
		if student_remediation != null:
			updates[section] = _compute_update_needed(_unix_time(_remediation_last_modified(student_remediation, section)), int(server_times[section]))
		elif int(server_times[section]) > 0:
			# No local remediation file (fresh install): pull whatever the server has.
			# Without this the remediation scores are never restored after a wipe.
			updates[section] = UpdateNeeded.FROM_SERVER

	var student_confusion_matrix: UserConfusionMatrix = UserDataManager.get_student_confusion_matrix_data(code, locale)
	if student_confusion_matrix != null:
		updates["confusion_matrix_gp"] = _compute_update_needed(_unix_time(student_confusion_matrix.gp_last_modified), int(server_times.confusion_matrix_gp))
	elif int(server_times.confusion_matrix_gp) > 0:
		updates["confusion_matrix_gp"] = UpdateNeeded.FROM_SERVER

	var server_difficulty: int = int(server_times.get("difficulty", 0))
	var student_difficulty: UserDifficulty = UserDataManager.get_student_difficulty_data(code, locale)
	if student_difficulty != null and not student_difficulty.minigames_histories.is_empty():
		updates["difficulty"] = _compute_update_needed(ClientTime.to_unix(student_difficulty.last_modified), server_difficulty)
	elif server_difficulty > 0:
		updates["difficulty"] = UpdateNeeded.FROM_SERVER

	var server_speeches: int = int(server_times.get("speeches", 0))
	var student_speeches: UserSpeeches = UserDataManager.get_student_speeches_data(code, locale)
	if student_speeches != null and not student_speeches.speeches_played.is_empty():
		updates["speeches"] = _compute_update_needed(ClientTime.to_unix(student_speeches.last_modified), server_speeches)
	elif server_speeches > 0:
		updates["speeches"] = UpdateNeeded.FROM_SERVER

	var level_update: UpdateNeeded = _level_update(code, locale, int(server_times.get("level", 0)))
	if level_update != UpdateNeeded.NOTHING:
		updates["level"] = level_update

	for section: String in updates.keys():
		if updates[section] == UpdateNeeded.NOTHING:
			updates.erase(section)
	if updates.is_empty():
		Log.trace("UserDatabaseSynchronizer: Student %d data in %s is the same in local and on server" % [code, locale])
	return updates


## The level of `code` in `locale` against the server's, whose last change was at
## `server_time` (0 for none). Only the student's current language: `level` is that
## one's, and nothing on this device says what it is in another. A level this device
## never exchanged with the server goes up when the server has none, which is how the
## level a student was registered with becomes their first language's.
func _level_update(code: int, locale: String, server_time: int) -> UpdateNeeded:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	var student_data: StudentData = settings.get_student_with_code(code)
	if student_data == null or settings.locale_of(student_data) != locale:
		return UpdateNeeded.NOTHING
	var local_time: int = 0
	if student_data.level_locale == locale:
		local_time = ClientTime.to_unix(student_data.level_last_modified)
	if local_time == 0 and server_time == 0:
		return UpdateNeeded.FROM_LOCAL
	return _compute_update_needed(local_time, server_time)


static func _remediation_last_modified(remediation: UserRemediation, section: String) -> String:
	match section:
		"remediation_syllables":
			return remediation.syllables_last_modified
		"remediation_words":
			return remediation.words_last_modified
	return remediation.gp_last_modified


func _build_message_to_server(need_update_user: UpdateNeeded, need_update_students: Dictionary[int, Dictionary]) -> Dictionary:
	var message_to_server: Dictionary = {}

	if need_update_user == UpdateNeeded.FROM_LOCAL:
		message_to_server["user"] = {
			"account_type": UserDataManager.teacher_settings.account_type,
			"education_method": UserDataManager.teacher_settings.education_method,
			"last_modified": UserDataManager.teacher_settings.last_modified
		}
	elif need_update_user == UpdateNeeded.FROM_SERVER:
		message_to_server["user"] = {"need_update": true}

	message_to_server["students"] = {}

	for student_code: int in need_update_students.keys():
		var student_entry: Dictionary = need_update_students[student_code]
		var student_block: Dictionary = {}

		if student_entry.has("data"):
			var student_update: UpdateNeeded = student_entry["data"]

			if student_update == UpdateNeeded.DELETE_LOCAL:
				UserDataManager.delete_student(student_code)
				continue

			elif student_update == UpdateNeeded.DELETE_SERVER:
				student_block["delete"] = true

			elif student_update == UpdateNeeded.FROM_LOCAL:
				var device_id: int = UserDataManager.teacher_settings.get_student_device(student_code)
				if device_id == -1:
					Log.error("UserDatabaseSynchronizer: Student code %s has no device ID" % student_code)
					continue
				var student_data: StudentData = UserDataManager.teacher_settings.get_student_with_code(student_code)
				if not student_data:
					Log.warn("UserDatabaseSynchronizer: Cannot find student with code %d" % student_code)
					continue
				student_block.merge({
					"device_id": device_id,
					"name": student_data.name,
					"age": student_data.age,
					"updated_at": student_data.last_modified
				})

			elif student_update == UpdateNeeded.FROM_SERVER:
				student_block["need_update"] = true

		# Every data section goes under languages.<locale>, never at the top level,
		# where the server would read it as the student's current language's.
		var languages_block: Dictionary = {}
		var language_updates: Dictionary = student_entry.get("languages", {})
		for locale: String in language_updates.keys():
			var language_block: Dictionary = _build_language_block(student_code, locale, language_updates[locale] as Dictionary)
			if not language_block.is_empty():
				languages_block[locale] = language_block
		if not languages_block.is_empty():
			student_block["languages"] = languages_block

		if student_block.size() > 0:
			message_to_server["students"][student_code] = student_block

	if (message_to_server["students"] as Dictionary).is_empty():
		message_to_server.erase("students")

	return message_to_server


## The sections of `student_code` in `locale` for /pull_sync_status: this device's
## data where it is newer, a request for the server's where that one is.
func _build_language_block(student_code: int, locale: String, updates: Dictionary) -> Dictionary:
	var block: Dictionary = {}
	for section: String in updates.keys():
		var update: UpdateNeeded = updates[section]
		if update == UpdateNeeded.FROM_SERVER:
			block[section] = {"need_update": true}
		elif update == UpdateNeeded.DELETE_SERVER:
			block[section] = {"delete": true}
		elif update == UpdateNeeded.FROM_LOCAL or update == UpdateNeeded.MERGE:
			var pushed: Dictionary = _local_section(student_code, locale, section)
			if update == UpdateNeeded.MERGE and not pushed.is_empty():
				pushed["merge"] = true
			if not pushed.is_empty():
				block[section] = pushed
	return block


## This device's `section` of `student_code` in `locale`, as the server takes it.
func _local_section(student_code: int, locale: String, section: String) -> Dictionary:
	match section:
		"progression":
			var student_progression: StudentProgression = UserDataManager.get_student_progression_for_code(0, student_code, locale)
			if student_progression == null:
				return {}
			return {
				"version": student_progression.version,
				"unlocked": student_progression.unlocks,
				"highest_boss_defeated": student_progression.highest_boss_defeated,
				"updated_at": student_progression.last_modified
			}
		"remediation_gp", "remediation_syllables", "remediation_words":
			var student_remediation: UserRemediation = UserDataManager.get_student_remediation_data(student_code, locale)
			if student_remediation == null:
				return {}
			var scores: Dictionary = student_remediation.gps_scores
			if section == "remediation_syllables":
				scores = student_remediation.syllables_scores
			elif section == "remediation_words":
				scores = student_remediation.words_scores
			var tuple_list: Array = []
			for key: int in scores.keys():
				tuple_list.append([key, scores[key]])
			return {"score_remediation": tuple_list, "updated_at": _remediation_last_modified(student_remediation, section)}
		"confusion_matrix_gp":
			var student_confusion_matrix: UserConfusionMatrix = UserDataManager.get_student_confusion_matrix_data(student_code, locale)
			if student_confusion_matrix == null:
				return {}
			var tuple_list: Array = []
			for key: int in student_confusion_matrix.gp_scores.keys():
				tuple_list.append([key, student_confusion_matrix.gp_scores[key]])
			return {"confusion_matrix": tuple_list, "updated_at": student_confusion_matrix.gp_last_modified}
		"difficulty":
			var student_difficulty: UserDifficulty = UserDataManager.get_student_difficulty_data(student_code, locale)
			if student_difficulty == null or student_difficulty.last_modified.is_empty():
				return {}
			return student_difficulty.payload(MAX_DIFFICULTY_GAMES)
		"speeches":
			var student_speeches: UserSpeeches = UserDataManager.get_student_speeches_data(student_code, locale)
			if student_speeches == null or student_speeches.last_modified.is_empty():
				return {}
			return {"heard": _valid_speeches(student_speeches.speeches_played), "updated_at": student_speeches.last_modified}
		"level":
			var student_data: StudentData = UserDataManager.teacher_settings.get_student_with_code(student_code)
			if student_data == null:
				return {}
			var updated_at: String = student_data.level_last_modified
			if student_data.level_locale != locale or updated_at.is_empty():
				# Never exchanged in this language: stamped now, and kept once the
				# server has it.
				updated_at = ClientTime.now_utc()
				_level_stamps[student_code] = [locale, updated_at]
			return {"level": int(student_data.level), "updated_at": updated_at}
	return {}


## The speeches the server takes, at most MAX_SPEECHES.
static func _valid_speeches(speeches: Array[String]) -> Array[String]:
	var pattern: RegEx = RegEx.create_from_string(SPEECH_NAME_PATTERN)
	var valid: Array[String] = []
	for speech: String in speeches:
		if valid.size() >= MAX_SPEECHES:
			break
		if pattern.search(speech):
			valid.append(speech)
	return valid


## Sends `message_to_server` with the records the server is missing of
## `record_codes`' students, and returns the server's answer. A 200 is the server's
## acknowledgement of every record sent, which are then marked synchronised. A 413
## naming a record section sends that section again in smaller batches; what is left
## goes in the next synchronization.
func _send_instructions(message_to_server: Dictionary, record_codes: Array[int] = []) -> Dictionary:
	await set_loading_bar_progression(60.0)
	set_loading_bar_text("SYNCHRONIZATION_SEND_SERVER_INSTRUCTIONS")
	var refusal: Dictionary = {}
	for attempt: int in range(TOO_LARGE_ATTEMPTS):
		var records: Array[Dictionary] = _collect_records(record_codes)
		var message: Dictionary = message_to_server.duplicate(true)
		_add_records(message, records)
		if message.keys().size() == 0:
			Log.trace("UserDatabaseSynchronizer: No instruction to send to server")
			return {}
		var res_get_server_instructions: Dictionary = await (ServerManager as ServerManagerClass).send_server_synchronization_instructions(message)
		if res_get_server_instructions.success:
			_mark_records_synced(records)
			_mark_profile_sent(message)
			_keep_level_stamps()
			await set_loading_bar_progression(80.0)
			set_loading_bar_text("SYNCHRONIZATION_APPLY_LOCAL_INSTRUCTIONS")
			var body: Variant = res_get_server_instructions.body
			return body if body is Dictionary else {}
		refusal = res_get_server_instructions
		if int(res_get_server_instructions.code) == 413:
			if not names_a_section(res_get_server_instructions.body):
				# Refused before the server read it -- the gateway's limit on a request's
				# size -- so nothing says what to cut: every kind of record goes in
				# smaller batches from the next synchronization on.
				if halve_record_limits():
					Log.info("UserDatabaseSynchronizer: The synchronization was too large for the gateway; the next one sends fewer records (%s)" % str(record_limits))
				break
			if _lower_record_limit(res_get_server_instructions.body):
				Log.warn("UserDatabaseSynchronizer: The server found the synchronization too large; sending it again, smaller (attempt %d)" % (attempt + 2))
				continue
		break
	_level_stamps.clear()
	Log.trace("UserDatabaseSynchronizer: Cannot send instructions to server. Canceling synchronization.")
	set_loading_bar_text(refusal_text(refusal))
	stop_sync()
	return {}


## The server has the teaching method `message` carried: from now on its own counts.
static func _mark_profile_sent(message: Dictionary) -> void:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	var user: Dictionary = message.user if message.get("user") is Dictionary else {}
	if settings and settings.education_method_to_send \
			and user.get("education_method") == settings.education_method:
		settings.education_method_to_send = false
		UserDataManager.save_teacher_settings()


## Whether a 413's body names the section the server found too large: its own
## SYNC_TOO_LARGE does, the gateway's limit on a request's size does not.
static func names_a_section(body: Variant) -> bool:
	return body is Dictionary and (body as Dictionary).get("section") is String \
			and not ((body as Dictionary).section as String).is_empty()


## Halves the limit of every kind of record, down to MIN_RECORD_LIMIT. Returns false
## when every one is there already, so there is nothing smaller to send.
func halve_record_limits() -> bool:
	var lowered: bool = false
	for section: String in record_limits.keys():
		var halved: int = maxi(MIN_RECORD_LIMIT, floori(record_limits[section] / 2.0))
		if halved < record_limits[section]:
			record_limits[section] = halved
			lowered = true
	return lowered


## Lowers the limit of the record section a 413 (SYNC_TOO_LARGE) names, to the
## server's `max` or to half. Returns false when there is nothing smaller to send.
func _lower_record_limit(body: Variant) -> bool:
	if not (body is Dictionary):
		return false
	var answer: Dictionary = body
	var section: String = str(answer.get("section", ""))
	if not record_limits.has(section):
		Log.error("UserDatabaseSynchronizer: The server found '%s' too large, which nothing here batches" % section.left(32))
		return false
	var current: int = record_limits[section]
	var lowered: int = floori(current / 2.0)
	var server_max: Variant = answer.get("max")
	if (server_max is int or server_max is float) and int(server_max) < current:
		lowered = int(server_max)
	if lowered < 1 or lowered >= current:
		return false
	record_limits[section] = lowered
	return true


## The records the server is missing, per student and language: [{code, locale,
## sessions: [payloads], boss_sessions: [payloads], boss_up_to: unix time}], at most
## record_limits of each. Only for students the server knows: it would skip the rest.
func _collect_records(record_codes: Array[int]) -> Array[Dictionary]:
	var collected: Array[Dictionary] = []
	for code: int in record_codes:
		for locale: String in UserDataManager.get_student_locales_on_disk(code):
			var entry: Dictionary = {"code": code, "locale": locale}
			var sessions: UserSessions = UserDataManager.get_student_sessions(code, locale)
			if sessions != null:
				var items: Array = []
				for session: Dictionary in sessions.unsynced(record_limits["sessions"]):
					items.append(UserSessions.payload(session))
				if not items.is_empty():
					entry["sessions"] = items
			var boss_data: UserBossData = UserDataManager.get_student_boss_data(code, locale)
			if boss_data != null:
				var boss_items: Array = []
				var up_to: int = 0
				for boss_session: Dictionary in boss_data.unsynced(record_limits["boss_sessions"]):
					boss_items.append(UserBossData.payload(boss_session, MAX_BOSS_ANSWERS))
					up_to = maxi(up_to, int(boss_session.get("timestamp", 0)))
				if not boss_items.is_empty():
					entry["boss_sessions"] = boss_items
					entry["boss_up_to"] = up_to
			if entry.has("sessions") or entry.has("boss_sessions"):
				collected.append(entry)
	return collected


## Puts `records` under each student's languages.<locale> in `message`.
static func _add_records(message: Dictionary, records: Array[Dictionary]) -> void:
	if records.is_empty():
		return
	if not (message.get("students") is Dictionary):
		message["students"] = {}
	var students: Dictionary = message["students"]
	for entry: Dictionary in records:
		var code: int = entry["code"]
		if not (students.get(code) is Dictionary):
			students[code] = {}
		var student_block: Dictionary = students[code]
		if not (student_block.get("languages") is Dictionary):
			student_block["languages"] = {}
		var languages: Dictionary = student_block["languages"]
		if not (languages.get(entry["locale"]) is Dictionary):
			languages[entry["locale"]] = {}
		var language_block: Dictionary = languages[entry["locale"]]
		for section: String in RECORD_LIMITS.keys():
			if entry.has(section):
				language_block[section] = {"items": entry[section]}


## The server has `records`: what they carried is synchronised.
func _mark_records_synced(records: Array[Dictionary]) -> void:
	for entry: Dictionary in records:
		var code: int = entry["code"]
		var locale: String = entry["locale"]
		if entry.has("sessions"):
			var sessions: UserSessions = UserDataManager.get_student_sessions(code, locale)
			if sessions != null:
				var current: String = UserDataManager.student_session_id if UserDataManager._is_current_student(code, locale) else ""
				sessions.mark_synced(entry["sessions"] as Array, current)
				UserDataManager.save_student_sessions(code, locale, sessions)
		if entry.has("boss_sessions"):
			var boss_data: UserBossData = UserDataManager.get_student_boss_data(code, locale)
			if boss_data != null:
				boss_data.mark_synced(int(entry["boss_up_to"]))
				UserDataManager.save_student_boss_data_for(code, locale, boss_data)


## The levels pushed without a stamp are the server's now: they keep the time they
## were sent with, in their language.
func _keep_level_stamps() -> void:
	for code: int in _level_stamps.keys():
		var student_data: StudentData = UserDataManager.teacher_settings.get_student_with_code(code)
		if student_data != null:
			student_data.level_locale = _level_stamps[code][0]
			student_data.level_last_modified = _level_stamps[code][1]
	_level_stamps.clear()


func _apply_server_response(response_body: Dictionary) -> void:
	if response_body.has("user"):
		var response_user: Dictionary = response_body.user
		Log.trace("UserDatabaseSynchronizer: Updating user")
		if not response_user.has("account_type"):
			Log.warn("UserDatabaseSynchronizer: While updating user, no account_type found")
		else:
			UserDataManager.teacher_settings.account_type = response_user.account_type
		if not response_user.has("education_method"):
			Log.warn("UserDatabaseSynchronizer: While updating user, no education_method found")
		else:
			UserDataManager.teacher_settings.take_education_method(int(response_user.education_method) as TeacherSettings.EducationMethod)
		if not response_user.has("last_modified"):
			Log.warn("UserDatabaseSynchronizer: While updating user, no last_modified found")
		else:
			UserDataManager.teacher_settings.take_server_time(response_user.last_modified as String)
		# The identifiers too: another device can have changed them (/change_identifier
		# moves last_modified, which is what brings this block).
		if UserDataManager.teacher_settings.refresh_identifiers(response_user):
			Log.info("UserDatabaseSynchronizer: The account's identifier changed on another device")
	if response_body.has("students"):
		Log.trace("UserDatabaseSynchronizer: Updating students")
		var response_students: Dictionary = response_body.students
		for response_student_code: String in response_students.keys():
			var response_student_data: Dictionary = response_students[response_student_code]
			var student_code: int = int(response_student_code)
			# The profile first: a student new to this device has to exist before its
			# data can be filed under one of its devices.
			if validate_student_data(response_student_data):
				UserDataManager.teacher_settings.set_data_student_with_code(student_code, int(response_student_data.device_id as float), response_student_data.name as String, int(response_student_data.age as float), response_student_data.updated_at as String, str(response_student_data.get("locale", "")), response_student_data.get("research_shared"))
			for section: String in SECTION_TIMESTAMP_FIELDS.keys():
				# The profile carries "level" too: the current language's, which the
				# level section of that language is the one to bring.
				if section != "level" and response_student_data.has(section):
					Log.warn("UserDatabaseSynchronizer: Ignoring a top-level %s for student %d: each language's data comes under its own locale" % [section, student_code])
			var languages: Variant = response_student_data.get("languages")
			if not (languages is Dictionary):
				continue
			for locale: Variant in (languages as Dictionary).keys():
				var sections: Variant = (languages as Dictionary)[locale]
				if not (locale is String) or not _is_known_locale(locale as String) or not (sections is Dictionary):
					Log.warn("UserDatabaseSynchronizer: Skipping data in an unknown language for student %d" % student_code)
					continue
				_apply_language_data(student_code, locale as String, sections as Dictionary)


## Stores what the server sent of `student_code` in `locale`, in that language's saves.
func _apply_language_data(student_code: int, locale: String, sections: Dictionary) -> void:
	if sections.has("progression") and _is_valid_progression_payload(sections.progression):
		var progression: Dictionary = sections.progression
		if not (progression.updated_at is String):
			# What the server answers for a language it has no progression in.
			Log.trace("UserDatabaseSynchronizer: No progression of student %d in %s on the server" % [student_code, locale])
		else:
			# Cleaning data because of JSON parsing changing types int / float / string
			var received_unlock_data: Dictionary = progression.unlocked as Dictionary
			var new_unlock_data: Dictionary[int, Dictionary] = {}
			for key_lesson: Variant in received_unlock_data.keys():
				var key_lesson_int: int = int(str(key_lesson)) if str(key_lesson).is_valid_int() else -1
				if key_lesson_int == -1:
					Log.error("UserDatabaseSynchronizer: Received invalid key for lesson: %s" % str(key_lesson))
					continue
				var lesson_data: Variant = received_unlock_data[key_lesson]
				if not _is_valid_unlock_entry(lesson_data):
					Log.error("UserDatabaseSynchronizer: Skipping malformed unlock data received from server for lesson %d" % key_lesson_int)
					continue
				var lesson_dict: Dictionary = lesson_data
				new_unlock_data[key_lesson_int] = {"games": [], "look_and_learn": int(lesson_dict.look_and_learn as float)}
				for game_result: Variant in lesson_dict.games as Array:
					(new_unlock_data[key_lesson_int]["games"] as Array).push_back(int(game_result as float))
				new_unlock_data[key_lesson_int].merge({"last_duration": PackedInt32Array(lesson_dict.last_duration as Array)})
				new_unlock_data[key_lesson_int].merge({"total_duration": PackedInt32Array(lesson_dict.total_duration as Array)})
			var highest_boss_defeated: int = -1
			if progression.has("highest_boss_defeated"):
				highest_boss_defeated = int(progression.highest_boss_defeated as float)
			UserDataManager.set_student_progression_data(student_code, locale, str(progression.version), new_unlock_data, progression.updated_at as String, highest_boss_defeated)
	if _has_section_data(sections, "remediation_gp", "score_remediation"):
		var new_gp_scores: Dictionary[int, int] = {}
		if _parse_score_remediation(sections.remediation_gp.score_remediation, "GP", new_gp_scores):
			UserDataManager.set_student_remediation_gp_data(student_code, locale, new_gp_scores, sections.remediation_gp.updated_at as String)
	if _has_section_data(sections, "remediation_syllables", "score_remediation"):
		var new_syllables_scores: Dictionary[int, int] = {}
		if _parse_score_remediation(sections.remediation_syllables.score_remediation, "syllables", new_syllables_scores):
			UserDataManager.set_student_remediation_syllables_data(student_code, locale, new_syllables_scores, sections.remediation_syllables.updated_at as String)
	if _has_section_data(sections, "remediation_words", "score_remediation"):
		var new_words_scores: Dictionary[int, int] = {}
		if _parse_score_remediation(sections.remediation_words.score_remediation, "words", new_words_scores):
			UserDataManager.set_student_remediation_words_data(student_code, locale, new_words_scores, sections.remediation_words.updated_at as String)
	if _has_section_data(sections, "confusion_matrix_gp", "confusion_matrix"):
		var received_matrix: Variant = sections.confusion_matrix_gp.confusion_matrix
		if not (received_matrix is Array):
			Log.warn("UserDatabaseSynchronizer: Received GP confusion matrix is not an array")
		else:
			var new_confusion_matrix_gp: Dictionary[int, PackedInt32Array] = {}
			for entry: Variant in received_matrix as Array:
				if not _is_valid_confusion_entry(entry):
					Log.warn("UserDatabaseSynchronizer: Skipping malformed GP confusion matrix entry received from server")
					continue
				var pair: Array = entry
				new_confusion_matrix_gp[int(pair[0] as float)] = PackedInt32Array(pair[1] as Array)
			UserDataManager.set_student_confusion_matrix_gp_data(student_code, locale, new_confusion_matrix_gp, sections.confusion_matrix_gp.updated_at as String)
	if _has_section_data(sections, "difficulty", "minigames") and sections.difficulty.minigames is Dictionary:
		var difficulty: UserDifficulty = UserDataManager.get_student_difficulty_data(student_code, locale)
		if difficulty == null:
			difficulty = UserDifficulty.new()
		difficulty.merge_from_server(sections.difficulty.minigames as Dictionary, sections.difficulty.updated_at as String)
		UserDataManager.save_student_difficulty_for(student_code, locale, difficulty)
	if _has_section_data(sections, "speeches", "heard") and sections.speeches.heard is Array:
		var speeches: UserSpeeches = UserDataManager.get_student_speeches_data(student_code, locale)
		if speeches == null:
			speeches = UserSpeeches.new()
		speeches.merge_from_server(sections.speeches.heard as Array, sections.speeches.updated_at as String)
		UserDataManager.save_student_speeches_for(student_code, locale, speeches)
	if sections.get("level") is Dictionary:
		_apply_level(student_code, locale, sections.level as Dictionary)


## The server's level of `student_code` in `locale`, kept when it is their current
## language's: `level` is that one's.
func _apply_level(student_code: int, locale: String, section: Dictionary) -> void:
	var level: Variant = section.get("level")
	var student_data: StudentData = UserDataManager.teacher_settings.get_student_with_code(student_code)
	if not _is_number(level) or student_data == null or UserDataManager.teacher_settings.locale_of(student_data) != locale:
		return
	student_data.level = clampi(int(level), StudentData.Level.BEGINNER, StudentData.Level.ADULT) as StudentData.Level
	if section.get("updated_at") is String:
		student_data.level_last_modified = section.updated_at
		student_data.level_locale = locale


## Whether `sections` has a `section` carrying `field` and a timestamp. One the server
## has no data for comes back with `"updated_at": null`: storing it would only stamp
## nothing on an empty file.
static func _has_section_data(sections: Dictionary, section: String, field: String) -> bool:
	var value: Variant = sections.get(section)
	if not (value is Dictionary):
		return false
	var dictionary: Dictionary = value
	return dictionary.has(field) and dictionary.get("updated_at") is String


func synchronize() -> void:
	Log.trace("UserDatabaseSynchronizer: Start synchronizing user data.")
	if synchronizing:
		Log.trace("UserDatabaseSynchronizer: User synchronization already started, cancel double-call.")
		return
	if UserDataManager.is_guest():
		# Nothing to synchronize with: the server has never heard of a guest, and
		# would answer every request with a 401.
		Log.trace("UserDatabaseSynchronizer: Guest account, nothing to synchronize.")
		postponed = false
		return
	if UserDataManager.is_researcher():
		# A researcher has no students, so nothing to synchronize: the server refuses
		# every synchronization route to their token (ROLE_FORBIDDEN).
		Log.trace("UserDatabaseSynchronizer: Researcher account, nothing to synchronize.")
		postponed = false
		return
	if not Database.is_open:
		# Progression is validated against the lesson count, which is only known
		# once the language pack is installed. Synchronizing before that applies
		# the server data to a client that cannot interpret it, and the emptied
		# result would then be pushed back. The next caller (login screen,
		# teacher settings, periodic timer) will retry once the pack is ready.
		Log.warn("UserDatabaseSynchronizer: Language database is not open, postponing synchronization.")
		postponed = true
		return
	postponed = false
	await start_sync()

	if not await _check_internet():
		return

	if not await _send_student_languages():
		return

	var response_body: Dictionary = await _pull_timestamps()
	if response_body.is_empty():
		return

	var need_update_user: UpdateNeeded = _determine_user_update(response_body)
	if need_update_user == UpdateNeeded.NOTHING:
		Log.trace("UserDatabaseSynchronizer: User data timestamp is the same in local and on server. No synchronization necessary")
	if not synchronizing:
		return
	var settings_changed: bool = _adopt_server_settings(response_body)
	var need_update_students: Dictionary[int, Dictionary] = _determine_students_update(response_body, need_update_user)
	if not synchronizing:
		return
	await set_loading_bar_progression(40.0)
	set_loading_bar_text("SYNCHRONIZATION_COMPILE_SERVER_INSTRUCTIONS")

	var message_to_server: Dictionary = _build_message_to_server(need_update_user, need_update_students)
	var server_response: Dictionary = await _send_instructions(message_to_server, _record_codes(need_update_students))
	if not synchronizing:
		return
	if server_response.size() > 0:
		_apply_server_response(server_response)

	await set_loading_bar_progression(99.0)
	if message_to_server.keys().size() > 0 or settings_changed:
		UserDataManager._save_device_settings()
		UserDataManager.save_teacher_settings()
	stop_sync(true)
	# The server answers: the logs can go too, behind everything else.
	UserDataManager.upload_raw_logs()
	# And the research requests waiting for an answer, for the settings button's badge.
	UserDataManager.refresh_research_requests()


## The students whose records can go: on this device and on the server alike.
static func _record_codes(need_update_students: Dictionary[int, Dictionary]) -> Array[int]:
	var codes: Array[int] = []
	for code: int in need_update_students.keys():
		var entry: Dictionary = need_update_students[code]
		if entry.has("languages") and entry.get("data") != UpdateNeeded.DELETE_SERVER:
			codes.append(code)
	return codes

#region utils

# Parses a JSON-encoded list of [id, score] pairs received from the server
# into out_scores. Returns false when the payload cannot be parsed at all;
# malformed entries are skipped so one bad record cannot abort the whole
# synchronization.
func _parse_score_remediation(raw_scores: Variant, score_type: String, out_scores: Dictionary[int, int]) -> bool:
	if not (raw_scores is String):
		Log.warn("UserDatabaseSynchronizer: Received %s score remediation is not a string: %s" % [score_type, str(raw_scores)])
		return false
	var parsed: Variant = JSON.parse_string(raw_scores as String)
	if not (parsed is Array):
		Log.warn("UserDatabaseSynchronizer: Cannot parse to JSON the received %s score remediation: %s" % [score_type, raw_scores])
		return false
	for entry: Variant in parsed as Array:
		if not _is_valid_score_pair(entry):
			Log.warn("UserDatabaseSynchronizer: Skipping malformed %s score remediation entry received from server: %s" % [score_type, str(entry)])
			continue
		var pair: Array = entry
		out_scores[int(pair[0] as float)] = int(pair[1] as float)
	return true


func _is_number(value: Variant) -> bool:
	return value is int or value is float


# A score entry received from the server must be an [id, score] pair of numbers.
func _is_valid_score_pair(entry: Variant) -> bool:
	if not (entry is Array):
		return false
	var pair: Array = entry
	return pair.size() == 2 and _is_number(pair[0]) and _is_number(pair[1])


# A confusion matrix entry received from the server must be an [id, [counts...]]
# pair where every count is a number.
func _is_valid_confusion_entry(entry: Variant) -> bool:
	if not (entry is Array):
		return false
	var pair: Array = entry
	if pair.size() != 2 or not _is_number(pair[0]) or not (pair[1] is Array):
		return false
	for value: Variant in pair[1] as Array:
		if not _is_number(value):
			return false
	return true


# The progression payload received from the server must contain a version,
# a timestamp, and an unlock dictionary.
func _is_valid_progression_payload(payload: Variant) -> bool:
	if not (payload is Dictionary):
		return false
	var progression: Dictionary = payload
	return progression.has("version") and progression.has("updated_at") and progression.get("unlocked") is Dictionary


# A lesson unlock entry received from the server must contain a numeric
# look_and_learn status and games / last_duration / total_duration arrays
# of numbers.
func _is_valid_unlock_entry(entry: Variant) -> bool:
	if not (entry is Dictionary):
		return false
	var lesson_dict: Dictionary = entry
	if not _is_number(lesson_dict.get("look_and_learn")):
		return false
	for key: String in ["games", "last_duration", "total_duration"]:
		var values: Variant = lesson_dict.get(key)
		if not (values is Array):
			return false
		for value: Variant in values as Array:
			if not _is_number(value):
				return false
	return true


func validate_student_data(data: Dictionary) -> bool:
	var required_keys: Array[String] = ["device_id", "name", "age", "updated_at"]
	var missing: Array[String] = []
	for key: String in required_keys:
		if not data.has(key):
			missing.append(key)
	
	if missing.is_empty():
		return true

	Log.trace("UserDatabaseSynchronizer: Student data is incomplete. Missing keys: %s" % str(missing))
	return false


func set_loading_bar_progression(value_percent: float, wait_time: float = 0.2) -> void:
	if is_instance_valid(loading_popup) and loading_popup.is_inside_tree():
		loading_popup.set_progress(value_percent)
		await loading_popup.get_tree().create_timer(wait_time).timeout


func set_loading_bar_text(message: String) -> void:
	if is_instance_valid(loading_popup):
		loading_popup.set_text(message)

#endregion
