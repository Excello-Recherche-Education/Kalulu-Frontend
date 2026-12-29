extends GutTest
## What a student plays, beyond progression and remediation, reaches the server.
##
## Sessions with their end and duration, boss sessions, the difficulty of each
## minigame, the speeches heard and the level, per student and language, as the
## server's contract for them says (sync-v3-more-data in the backend). Sessions and
## boss sessions are records, pushed until the server has them and then dropped here;
## difficulty, speeches and level are state, pushed when this device's is newer and
## pulled when the server's is. No server is called: the answers are built here.

const MODEL_DATABASE: String = "res://model_database.db"
const PACK_A: String = "zz_AA"
const PACK_B: String = "zz_BB"
const TEACHER: String = "test_played_data_sync@example.invalid"
const EARLIER: String = "2026-12-20T09:00:00"
const LATER: String = "2026-12-21T10:00:00"

var synchronizer: UserDatabaseSynchronizer
var _saved_language: String
var _saved_db_path: String
var _saved_is_open: bool
var _saved_teacher: String
var _saved_settings: TeacherSettings
var _saved_device: int


func before_each() -> void:
	_saved_language = Database.language
	_saved_db_path = Database.db.path
	_saved_is_open = Database.is_open
	_saved_teacher = UserDataManager.get_device_settings().teacher
	_saved_device = UserDataManager.get_device_settings().device_id
	_saved_settings = UserDataManager.teacher_settings
	Database.close()
	for pack: String in [PACK_A, PACK_B]:
		_seed_pack(pack)
	Database.language = PACK_A
	synchronizer = autofree(UserDatabaseSynchronizer.new())
	_sign_in()


func after_each() -> void:
	UserDataManager.student_session_id = ""
	UserDataManager._student_sessions = null
	UserDataManager.student = ""
	Database.close()
	for pack: String in [PACK_A, PACK_B]:
		_force_delete(Database.BASE_PATH.path_join(pack))
	_force_delete("user://".path_join(TEACHER))
	UserDataManager.get_device_settings().teacher = _saved_teacher
	UserDataManager.get_device_settings().device_id = _saved_device
	UserDataManager.teacher_settings = _saved_settings
	Database.language = _saved_language
	Database.db.path = _saved_db_path
	if _saved_is_open:
		Database.connect_to_db()
	else:
		Database.close()
	StudentProgression.cached_boss_gate_lessons_total = -1
	StudentProgression.cached_boss_gate_lessons = []
	StudentProgression.cached_boss_gate_lessons_locale = ""


func _seed_pack(locale: String) -> void:
	var root: String = Database.BASE_PATH.path_join(locale)
	DirAccess.make_dir_recursive_absolute(root)
	var path: String = root.path_join("language.db")
	DirAccess.remove_absolute(path)
	assert_eq(DirAccess.copy_absolute(MODEL_DATABASE, path), OK, "the model database must be copyable")


func _force_delete(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub: String in DirAccess.get_directories_at(path):
		_force_delete(path.path_join(sub))
	for file_name: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


## Student 123 plays in pack A, 124 in pack B, both on device 1. The levels are the
## server's already unless a test says otherwise.
func _sign_in() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = PACK_A
	var device_students: Array[StudentData] = []
	for code_and_locale: Array in [[123, PACK_A], [124, PACK_B]]:
		var student: StudentData = StudentData.new()
		student.code = code_and_locale[0]
		student.locale = code_and_locale[1]
		student.last_modified = LATER
		student.level_last_modified = LATER
		student.level_locale = code_and_locale[1]
		device_students.append(student)
	settings.students[1] = device_students
	settings.last_modified = LATER
	UserDataManager.get_device_settings().teacher = TEACHER
	UserDataManager.get_device_settings().device_id = 1
	UserDataManager.teacher_settings = settings


## /pull_timestamps for one student: `times` is locale -> {field: time}.
func _timestamps(code: int, current: String, times: Dictionary) -> Dictionary:
	var languages: Dictionary = {}
	for locale: String in times.keys():
		var entry: Dictionary = {}
		for field: String in UserDatabaseSynchronizer.SECTION_TIMESTAMP_FIELDS.values():
			entry[field] = null
		entry["level_last_modified"] = LATER if locale == current else null
		entry.merge(times[locale] as Dictionary, true)
		languages[locale] = entry
	return {"code": code, "updated_at": LATER, "locale": current, "languages": languages}


func _message_for(response_body: Dictionary) -> Dictionary:
	var updates: Dictionary = synchronizer._determine_students_update(response_body, UserDatabaseSynchronizer.UpdateNeeded.NOTHING)
	return synchronizer._build_message_to_server(UserDatabaseSynchronizer.UpdateNeeded.NOTHING, updates)


func _both_students(times_123: Dictionary, times_124: Dictionary = {PACK_B: {}}) -> Dictionary:
	return {"students": [_timestamps(123, PACK_A, times_123), _timestamps(124, PACK_B, times_124)]}


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


#region Times

func test_times_carry_the_device_offset() -> void:
	assert_eq(ClientTime.offset_string(60), "+01:00")
	assert_eq(ClientTime.offset_string(-210), "-03:30")
	assert_eq(ClientTime.offset_string(0), "+00:00")
	# 2026-12-21T08:00:00Z
	var unix_time: int = Time.get_unix_time_from_datetime_string("2026-12-21T08:00:00")
	assert_eq(ClientTime.iso_with_offset(unix_time, 60), "2026-12-21T09:00:00+01:00")
	assert_eq(ClientTime.iso_with_offset(unix_time + 0.418, 60, true), "2026-12-21T09:00:00.418+01:00")
	assert_eq(ClientTime.local_date(unix_time, -600), "2026-12-20", "ten hours behind UTC it is still the day before")


func test_both_kinds_of_time_read_back_as_the_same_instant() -> void:
	var unix_time: int = Time.get_unix_time_from_datetime_string("2026-12-21T08:00:00")
	assert_eq(ClientTime.to_unix("2026-12-21T09:00:00+01:00"), unix_time)
	assert_eq(ClientTime.to_unix("2026-12-21T09:00:00.418+01:00"), unix_time)
	assert_eq(ClientTime.to_unix("2026-12-21T05:30:00-02:30"), unix_time)
	assert_eq(ClientTime.to_unix("2026-12-21T08:00:00Z"), unix_time)
	assert_eq(ClientTime.to_unix("2026-12-21T08:00:00"), unix_time, "no offset is UTC, as the server writes it")
	assert_eq(ClientTime.to_unix(""), 0)
	assert_eq(ClientTime.to_unix("yesterday at noon"), 0, "unreadable, without an engine error")

#endregion

#region Sessions

func test_a_session_is_pushed_until_the_server_has_its_last_end() -> void:
	var sessions: UserSessions = UserSessions.new()
	sessions.start("s-1", "2026-12-21T09:00:00+01:00")
	assert_eq(sessions.unsynced(10).size(), 1, "the start is not on the server yet")
	assert_eq(UserSessions.payload(sessions.sessions[0]), {"id": "s-1", "started_at": "2026-12-21T09:00:00+01:00"},
			"no end while it goes on")

	sessions.mark_synced([UserSessions.payload(sessions.sessions[0])], "s-1")
	assert_eq(sessions.unsynced(10).size(), 0, "the server has its start")
	assert_eq(sessions.sessions.size(), 1, "but it is being played: kept")

	sessions.checkpoint("s-1", "2026-12-21T09:20:00+01:00", 1100)
	var with_end: Dictionary = UserSessions.payload(sessions.sessions[0])
	assert_eq(with_end, {"id": "s-1", "started_at": "2026-12-21T09:00:00+01:00",
			"ended_at": "2026-12-21T09:20:00+01:00", "duration_s": 1100})
	assert_eq(sessions.unsynced(10).size(), 1, "a new end goes up")

	sessions.mark_synced([with_end], "")
	assert_eq(sessions.sessions.size(), 0, "whole on the server and over: nothing left to keep")


func test_an_end_moved_while_the_push_was_out_still_goes_up() -> void:
	var sessions: UserSessions = UserSessions.new()
	sessions.start("s-1", "2026-12-21T09:00:00+01:00")
	sessions.checkpoint("s-1", "2026-12-21T09:05:00+01:00", 300)
	var pushed: Dictionary = UserSessions.payload(sessions.sessions[0])
	sessions.checkpoint("s-1", "2026-12-21T09:10:00+01:00", 600)
	sessions.mark_synced([pushed], "")
	assert_eq(sessions.unsynced(10).size(), 1, "the server has the earlier end only")


func test_sessions_are_pushed_at_most_the_limit_at_a_time() -> void:
	var sessions: UserSessions = UserSessions.new()
	for index: int in range(5):
		sessions.start("s-%d" % index, "2026-12-21T09:0%d:00+01:00" % index)
	var first: Array[Dictionary] = sessions.unsynced(2)
	assert_eq(first.size(), 2)
	assert_eq(first[0].id, "s-0", "oldest first")


func test_session_ids_are_what_the_server_takes() -> void:
	var pattern: RegEx = RegEx.create_from_string("^[A-Za-z0-9_-]{1,64}$")
	var first: String = UserDataManagerClass.new_session_id()
	assert_not_null(pattern.search(first))
	assert_eq(first.length(), 36, "a UUID")
	assert_ne(first, UserDataManagerClass.new_session_id())


func test_a_session_is_checkpointed_on_a_pause_and_closed_at_logout() -> void:
	# A guest: the server is never called, and the session stays on the device.
	UserDataManager.teacher_settings.is_guest = true
	UserDataManager.student_locale = PACK_A
	UserDataManager.student = "123"
	UserDataManager._start_student_session()
	var session_id: String = UserDataManager.student_session_id
	var path: String = UserDataManager.get_student_dir(1, 123, PACK_A).path_join("sessions.tres")
	assert_true(FileAccess.file_exists(path), "saved as soon as it starts")

	UserDataManager._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var saved: UserSessions = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_false(str(saved.find(session_id).ended_at).is_empty(), "a pause leaves an end, in case the app never comes back")
	UserDataManager._notification(Node.NOTIFICATION_APPLICATION_RESUMED)

	UserDataManager._end_student_session()
	assert_eq(UserDataManager.student_session_id, "")
	saved = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var ended: Dictionary = saved.find(session_id)
	assert_false(str(ended.ended_at).is_empty())
	assert_true(int(ended.duration_s) >= 0)
	assert_eq(ClientTime.to_unix(str(ended.started_at)) > 0, true, "the start carries the device offset and reads back")
	_accept_warnings()


func _playing() -> UserSessions:
	UserDataManager.teacher_settings.is_guest = true
	UserDataManager.student_locale = PACK_A
	UserDataManager.student = "123"
	UserDataManager._start_student_session()
	return UserDataManager._student_sessions


func test_coming_back_the_next_day_is_another_session() -> void:
	_playing()
	var first: String = UserDataManager.student_session_id
	UserDataManager._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var left_at: String = UserDataManager._student_sessions.find(first).ended_at
	UserDataManager._session_paused_at -= 86400.0 # put down a day ago
	UserDataManager._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	var second: String = UserDataManager.student_session_id
	assert_false(second.is_empty())
	assert_ne(second, first)
	UserDataManager._end_student_session()
	var saved: UserSessions = ResourceLoader.load(
			UserDataManager.get_student_dir(1, 123, PACK_A).path_join("sessions.tres"), "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(str(saved.find(first).ended_at), left_at, "it ended when the tablet was put down")
	assert_false(saved.find(second).is_empty())
	_accept_warnings()


func test_a_short_pause_stays_in_the_same_session() -> void:
	_playing()
	var first: String = UserDataManager.student_session_id
	UserDataManager._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	UserDataManager._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_eq(UserDataManager.student_session_id, first)
	var noon: float = ClientTime.to_unix(ClientTime.today() + "T12:00:00" + ClientTime.offset_string(ClientTime.offset_minutes()))
	UserDataManager._session_paused_at = noon
	assert_false(UserDataManager._is_another_sitting(noon + 600.0))
	assert_true(UserDataManager._is_another_sitting(noon + 3600.0), "an hour away")
	assert_true(UserDataManager._is_another_sitting(noon - 60.0), "the clock was set back")
	UserDataManager._session_paused_at = noon + 12 * 3600.0 - 60.0
	assert_true(UserDataManager._is_another_sitting(noon + 12 * 3600.0 + 60.0), "past midnight")
	UserDataManager._end_student_session()
	_accept_warnings()


func test_a_clock_set_again_never_makes_a_session_the_server_refuses() -> void:
	var start: int = ClientTime.to_unix("2026-12-21T09:00:00+01:00")
	for ended_at: String in ["2026-11-21T09:10:00+01:00", "2026-12-21T09:01:00+01:00", "2027-01-21T09:10:00+01:00"]:
		var sessions: UserSessions = UserSessions.new()
		sessions.start("s-1", "2026-12-21T09:00:00+01:00")
		sessions.checkpoint("s-1", ended_at, 600)
		assert_eq(ClientTime.to_unix(str(sessions.sessions[0].ended_at)), start + 600, ended_at)
		assert_eq(sessions.sessions[0].duration_s, 600)


func test_a_session_dated_in_the_future_waits_for_its_date() -> void:
	var sessions: UserSessions = UserSessions.new()
	sessions.start("ahead", "2027-01-21T09:00:00+01:00")
	sessions.start("now", "2026-12-21T09:00:00+01:00")
	var today: float = ClientTime.to_unix("2026-12-21T10:00:00+01:00")
	assert_eq(sessions.unsynced(10, today).map(func(session: Dictionary) -> String: return session.id), ["now"])
	assert_eq(sessions.unsynced(10, today + 60 * 86400.0).size(), 2)


func test_the_route_takes_the_session_with_its_locale() -> void:
	var payload: Dictionary = UserSessions.payload({"id": "s-1", "started_at": "2026-12-21T09:00:00+01:00",
			"ended_at": "2026-12-21T09:20:00+01:00", "duration_s": 1100})
	assert_eq(payload.keys(), ["id", "started_at", "ended_at", "duration_s"])
	assert_false(UserSessions.payload({"id": "s-2", "started_at": "x", "ended_at": "", "duration_s": -1}).has("duration_s"),
			"no duration without an end, which the server would refuse")

#endregion

#region Boss sessions

func test_boss_sessions_go_with_their_lesson_and_a_time_with_offset() -> void:
	var boss: UserBossData = UserBossData.new()
	var index: int = boss.start_session(1766300000, 4)
	boss.add_answer(index, true, 5, 1830, true)
	boss.add_answer(index, false, 400, 99999999, false)
	boss.finish_session(index, true)
	var payload: Dictionary = UserBossData.payload(boss.sessions[0], 1000)
	assert_eq(payload.lesson, 4)
	assert_true(payload.victory)
	assert_eq(ClientTime.to_unix(str(payload.started_at)), 1766300000)
	assert_eq(str(payload.started_at).right(6), ClientTime.offset_string(ClientTime.offset_minutes()))
	assert_eq(payload.answers[1].word_length, 100, "kept within the server's bounds, or the whole session is skipped")
	assert_eq(payload.answers[1].response_time_ms, 3600000)


func test_a_boss_session_recorded_before_its_lesson_was_kept_goes_without() -> void:
	var payload: Dictionary = UserBossData.payload({"timestamp": 1766300000, "victory": false, "answers": []}, 1000)
	assert_false(payload.has("lesson"))


func test_the_latest_boss_session_goes_again_until_a_newer_one_starts() -> void:
	var boss: UserBossData = UserBossData.new()
	boss.start_session(100, 1)
	boss.start_session(200, 2)
	assert_eq(boss.unsynced(10).size(), 2)
	boss.mark_synced(200)
	assert_eq(boss.unsynced(10).size(), 1, "the server keeps the copy with the most answers, so the last one may grow")
	assert_eq(boss.unsynced(10)[0].timestamp, 200)
	boss.start_session(300, 3)
	boss.mark_synced(300)
	assert_eq(boss.unsynced(10)[0].timestamp, 300)


func test_a_boss_played_with_the_clock_ahead_holds_nothing_back() -> void:
	var boss: UserBossData = UserBossData.new()
	boss.start_session(5000, 1) # the clock was ahead
	boss.start_session(1000, 2)
	assert_eq(boss.unsynced(10, 2000.0).map(func(session: Dictionary) -> int: return session.timestamp), [1000])
	assert_eq(boss.unsynced(10, 6000.0).size(), 2, "its date has come")
	# Marked ahead by a version that did not wait.
	boss.last_synchronized_at = 5000
	assert_eq(boss.unsynced(10, 2000.0).size(), 1, "sent all the same")
	boss.mark_synced(1000, 2000.0)
	assert_eq(boss.last_synchronized_at, 1000)

#endregion

#region Records in the synchronization

func _save_records(code: int, locale: String) -> void:
	var sessions: UserSessions = UserSessions.new()
	sessions.start("s-%d" % code, "2026-12-21T09:00:00+01:00")
	sessions.checkpoint("s-%d" % code, "2026-12-21T09:20:00+01:00", 1100)
	UserDataManager.save_student_sessions(code, locale, sessions)
	var boss: UserBossData = UserBossData.new()
	boss.start_session(1766300000, 4)
	UserDataManager.save_student_boss_data_for(code, locale, boss)


func test_records_go_under_the_locale_they_were_played_in() -> void:
	_save_records(123, PACK_B)
	var records: Array[Dictionary] = synchronizer._collect_records([123, 124])
	assert_eq(records.size(), 1, "124 has none")
	var message: Dictionary = {}
	UserDatabaseSynchronizer._add_records(message, records)
	var block: Dictionary = message.students[123].languages[PACK_B]
	assert_eq((block.sessions.items as Array).size(), 1)
	assert_eq(block.sessions.items[0].duration_s, 1100)
	assert_eq((block.boss_sessions.items as Array).size(), 1)
	assert_false((message.students[123] as Dictionary).has("sessions"), "never at the top level")
	_accept_warnings()


func test_records_join_the_rest_of_the_student_s_block() -> void:
	_save_records(123, PACK_A)
	var message: Dictionary = {"students": {123: {"languages": {PACK_A: {"progression": {"need_update": true}}}}}}
	UserDatabaseSynchronizer._add_records(message, synchronizer._collect_records([123]))
	var block: Dictionary = message.students[123].languages[PACK_A]
	assert_eq(block.progression, {"need_update": true}, "what was there stays")
	assert_true(block.has("sessions"))
	_accept_warnings()


func test_records_the_server_took_are_marked_and_dropped() -> void:
	_save_records(123, PACK_A)
	var records: Array[Dictionary] = synchronizer._collect_records([123])
	synchronizer._mark_records_synced(records)
	assert_eq(UserDataManager.get_student_sessions(123, PACK_A).sessions.size(), 0, "the session is whole on the server")
	assert_eq(UserDataManager.get_student_boss_data(123, PACK_A).last_synchronized_at, 1766300000)
	assert_eq(synchronizer._collect_records([123]).size(), 1, "the latest boss session still goes, in case it grew")
	assert_false(synchronizer._collect_records([123])[0].has("sessions"))
	_accept_warnings()


func test_only_students_on_both_sides_have_records_sent() -> void:
	var updates: Dictionary[int, Dictionary] = {
		123: {"data": UserDatabaseSynchronizer.UpdateNeeded.NOTHING, "languages": {}},
		124: {"data": UserDatabaseSynchronizer.UpdateNeeded.DELETE_SERVER},
		125: {"data": UserDatabaseSynchronizer.UpdateNeeded.FROM_SERVER, "languages": {}},
	}
	updates[125].erase("languages")
	assert_eq(UserDatabaseSynchronizer._record_codes(updates), [123] as Array[int])


func test_a_too_large_section_is_sent_again_in_smaller_batches() -> void:
	assert_true(synchronizer._lower_record_limit({"error_code": "SYNC_TOO_LARGE", "section": "sessions", "max": 100}))
	assert_eq(synchronizer.record_limits["sessions"], 100, "the server's own limit")
	assert_true(synchronizer._lower_record_limit({"error_code": "SYNC_TOO_LARGE", "section": "sessions", "max": 100}))
	assert_eq(synchronizer.record_limits["sessions"], 50, "then by halves")
	synchronizer.record_limits["boss_sessions"] = 1
	assert_false(synchronizer._lower_record_limit({"section": "boss_sessions"}), "nothing smaller than one")
	assert_false(synchronizer._lower_record_limit({"section": "speeches", "max": 10}))
	_accept_warnings()

#endregion

#region Difficulty, speeches and level

func _save_difficulty(code: int, locale: String, when: String) -> void:
	var difficulty: UserDifficulty = UserDifficulty.new()
	difficulty.add_game("crabs", true)
	difficulty.add_game("crabs", true)
	difficulty.add_game("crabs", false)
	(difficulty.minigames_histories["crabs"] as UserMinigameHistory).last_modified = when
	difficulty.last_modified = when
	UserDataManager.save_student_difficulty_for(code, locale, difficulty)


func test_a_newer_difficulty_here_is_pushed_minigame_by_minigame() -> void:
	_save_difficulty(123, PACK_A, LATER)
	var message: Dictionary = _message_for(_both_students({PACK_A: {"difficulty_last_modified": EARLIER}}))
	var pushed: Dictionary = message.students[123].languages[PACK_A].difficulty
	assert_eq(pushed.updated_at, LATER)
	assert_eq(pushed.minigames.crabs, {"difficulty": 1, "consecutive_wins": 0, "consecutive_losses": 1,
			"history": "110", "updated_at": LATER})
	_accept_warnings()


func test_a_newer_difficulty_on_the_server_is_asked_for_and_merged() -> void:
	_save_difficulty(123, PACK_A, EARLIER)
	var message: Dictionary = _message_for(_both_students({PACK_A: {"difficulty_last_modified": LATER}}))
	assert_eq(message.students[123].languages[PACK_A].difficulty, {"need_update": true})

	synchronizer._apply_server_response({"students": {"123": {"languages": {PACK_A: {"difficulty": {
		"minigames": {
			"crabs": {"difficulty": 3, "consecutive_wins": 1, "consecutive_losses": 0, "history": "1111", "updated_at": LATER},
			"frog": {"difficulty": 0, "consecutive_wins": 0, "consecutive_losses": 1, "history": "0", "updated_at": LATER},
		},
		"updated_at": LATER}}}}}})
	var stored: UserDifficulty = UserDataManager.get_student_difficulty_data(123, PACK_A)
	assert_eq(stored.get_difficulty("crabs"), 3)
	assert_eq(stored.get_difficulty("frog"), 0)
	assert_eq((stored.minigames_histories["crabs"] as UserMinigameHistory).history, [true, true, true, true] as Array[bool])
	assert_eq(stored.last_modified, LATER, "nothing newer here: level with the server")
	_accept_warnings()


func test_a_minigame_newer_here_survives_the_server_s_answer() -> void:
	var difficulty: UserDifficulty = UserDifficulty.new()
	difficulty.add_game("crabs", true)
	(difficulty.minigames_histories["crabs"] as UserMinigameHistory).last_modified = LATER
	var local_newer: bool = difficulty.merge_from_server({"crabs": {"difficulty": 4, "history": "0", "updated_at": EARLIER}}, EARLIER)
	assert_true(local_newer, "this device's goes up next time")
	assert_eq(difficulty.get_difficulty("crabs"), 0, "this device's was newer")


func test_a_minigame_played_earlier_here_still_reaches_the_other_device() -> void:
	# Played here before the server's latest, and never sent.
	var difficulty: UserDifficulty = UserDifficulty.new()
	for minigame_name: String in ["crabs", "frog"]:
		difficulty.add_game(minigame_name, true)
	(difficulty.minigames_histories["crabs"] as UserMinigameHistory).last_modified = "2026-12-20T10:00:00"
	(difficulty.minigames_histories["frog"] as UserMinigameHistory).last_modified = "2026-12-20T09:00:00"
	var server: Dictionary = {"jellyfish": {"difficulty": 3, "history": "1", "updated_at": "2026-12-20T10:20:00"}}
	assert_true(difficulty.merge_from_server(server, "2026-12-20T10:20:00"))
	assert_eq(difficulty.last_modified, "2026-12-20T10:20:01", "later than what the other device knows")
	var minigames: Dictionary = difficulty.payload(10).minigames
	assert_eq(minigames.crabs.updated_at, "2026-12-20T10:20:01")
	assert_eq(minigames.frog.updated_at, "2026-12-20T09:00:00", "one is enough, the others keep their time")
	assert_eq(minigames.jellyfish.updated_at, "2026-12-20T10:20:00")


func test_a_difficulty_from_before_its_time_was_kept_gets_its_file_s() -> void:
	var difficulty: UserDifficulty = UserDifficulty.new()
	difficulty.add_game("frog", true)
	difficulty.last_modified = ""
	UserDataManager.save_student_difficulty_for(123, PACK_A, difficulty)
	var read_back: UserDifficulty = UserDataManager.get_student_difficulty_data(123, PACK_A)
	assert_false(read_back.last_modified.is_empty(), "stamped with the file's last write")
	var message: Dictionary = _message_for(_both_students({PACK_A: {}}))
	assert_true((message.students[123].languages[PACK_A] as Dictionary).has("difficulty"),
			"the server has none: it goes up")
	_accept_warnings()


func test_speeches_are_a_set_on_both_sides() -> void:
	var speeches: UserSpeeches = UserSpeeches.new()
	speeches.add_speech("crabs")
	speeches.add_speech("not a valid name")
	speeches.last_modified = LATER
	UserDataManager.save_student_speeches_for(123, PACK_A, speeches)
	var message: Dictionary = _message_for(_both_students({PACK_A: {"speeches_last_modified": EARLIER}}))
	assert_eq(message.students[123].languages[PACK_A].speeches, {"heard": ["crabs"] as Array[String], "updated_at": LATER},
			"a name the server would skip stays here")

	var extra: bool = speeches.merge_from_server(["gardens"], LATER)
	assert_true(extra, "this device has some the server lacks")
	assert_eq(speeches.speeches_played, ["crabs", "not a valid name", "gardens"] as Array[String], "nothing removed")
	_accept_warnings()


func test_speeches_heard_elsewhere_come_down() -> void:
	synchronizer._apply_server_response({"students": {"124": {"languages": {PACK_B: {
		"speeches": {"heard": ["frog", "gardens"], "updated_at": LATER}}}}}})
	var stored: UserSpeeches = UserDataManager.get_student_speeches_data(124, PACK_B)
	assert_eq(stored.speeches_played, ["frog", "gardens"] as Array[String])
	assert_eq(stored.last_modified, LATER)
	_accept_warnings()


func test_a_level_never_exchanged_goes_up_in_the_current_language_only() -> void:
	var student: StudentData = UserDataManager.teacher_settings.get_student_with_code(123)
	student.level = StudentData.Level.REVIEWER
	student.level_last_modified = ""
	var message: Dictionary = _message_for({"students": [
		_timestamps(123, PACK_A, {PACK_A: {"level_last_modified": null}, PACK_B: {}}),
		_timestamps(124, PACK_B, {PACK_B: {}}),
	]})
	var languages: Dictionary = message.students[123].languages
	assert_eq(languages[PACK_A].level.level, 1)
	assert_false(languages.has(PACK_B) and (languages[PACK_B] as Dictionary).has("level"),
			"nothing here says what the level is in another language")
	assert_eq(student.level_last_modified, "", "stamped only once the server has it")
	synchronizer._keep_level_stamps()
	assert_eq(student.level_locale, PACK_A)
	assert_eq(student.level_last_modified, languages[PACK_A].level.updated_at)
	_accept_warnings()


func test_a_stamp_from_another_language_counts_for_nothing() -> void:
	var student: StudentData = UserDataManager.teacher_settings.get_student_with_code(123)
	student.level_locale = PACK_B
	assert_eq(synchronizer._level_update(123, PACK_A, Time.get_unix_time_from_datetime_string(EARLIER)),
			UserDatabaseSynchronizer.UpdateNeeded.FROM_SERVER)


func test_the_server_s_level_is_kept_for_the_current_language_only() -> void:
	synchronizer._apply_server_response({"students": {"123": {"languages": {
		PACK_A: {"level": {"level": 2, "updated_at": LATER}},
		PACK_B: {"level": {"level": 0, "updated_at": LATER}},
	}}}})
	var student: StudentData = UserDataManager.teacher_settings.get_student_with_code(123)
	assert_eq(student.level, StudentData.Level.ADULT)
	assert_eq(student.level_locale, PACK_A)
	_accept_warnings()


func test_the_profile_s_level_raises_no_warning() -> void:
	synchronizer._apply_server_response({"students": {"125": {
		"code": 125, "name": "C", "age": 6, "level": 0, "updated_at": LATER, "device_id": 1, "locale": PACK_A,
	}}})
	for tracked_error: GutTrackedError in get_errors():
		var text: String = str(tracked_error.code) + str(tracked_error.rationale)
		assert_false(text.contains("top-level level"), "the profile's level is not a stray section")
	_accept_warnings()

#endregion

#region One request at a time

func test_a_request_waits_for_the_one_out() -> void:
	var server: ServerManagerClass = ServerManager as ServerManagerClass
	server._request_in_flight = true
	var order: Array[String] = []
	var waiter: Callable = func() -> void:
		await server._take_request_slot()
		order.append("second")
	waiter.call()
	assert_eq(order, [] as Array[String], "held while the first is out")
	server._request_in_flight = false
	server.request_completed.emit(true, 200, {})
	assert_eq(order, ["second"] as Array[String], "taken once it answers")
	assert_true(server._request_in_flight, "and held by the second now")
	server._request_in_flight = false

#endregion
