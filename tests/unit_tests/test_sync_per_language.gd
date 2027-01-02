extends GutTest
## The synchronization carries each student's data per language.
##
## The server keeps a student's progression, remediations and confusion matrix under
## the locale they were played in, and gives their timestamps per language. These
## tests check this side against that contract: every language compared, every data
## section sent under languages.<locale> and never at the top level, a language the
## server lacks pushed, and each language's answer stored in its own saves and
## checked against its own pack. No server is called: the answers are built here.

const MODEL_DATABASE: String = "res://model_database.db"
## Two packs of this test's own, written like locales so the synchronizer takes them,
## never installed for real, and removed afterwards.
const PACK_A: String = "zz_AA"
const PACK_B: String = "zz_BB"
const LESSONS_IN_A: int = 5
const LESSONS_IN_B: int = 3
## A teacher folder of this test's own, so nothing of a real account is touched.
const TEACHER: String = "test_sync_per_language@example.invalid"
const EARLIER: String = "2026-12-20T09:00:00"
const LATER: String = "2026-12-21T10:00:00"

var synchronizer: UserDatabaseSynchronizer
var _saved_language: String
var _saved_db_path: String
var _saved_is_open: bool
var _saved_teacher: String
var _saved_settings: TeacherSettings


func before_each() -> void:
	_saved_language = Database.language
	_saved_db_path = Database.db.path
	_saved_is_open = Database.is_open
	_saved_teacher = UserDataManager.get_device_settings().teacher
	_saved_settings = UserDataManager.teacher_settings
	Database.close()
	_seed_pack(PACK_A, LESSONS_IN_A)
	_seed_pack(PACK_B, LESSONS_IN_B)
	Database.language = PACK_A
	synchronizer = autofree(UserDatabaseSynchronizer.new())
	_sign_in()


func after_each() -> void:
	Database.close()
	for pack: String in [PACK_A, PACK_B]:
		_force_delete(Database.BASE_PATH.path_join(pack))
	_force_delete("user://".path_join(TEACHER))
	# Straight onto the fields: the setters save to disk, and nothing of this test
	# may reach the device's real settings.
	UserDataManager.get_device_settings().teacher = _saved_teacher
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


func _seed_pack(locale: String, lessons: int) -> void:
	var root: String = Database.BASE_PATH.path_join(locale)
	DirAccess.make_dir_recursive_absolute(root)
	var path: String = root.path_join("language.db")
	DirAccess.remove_absolute(path)
	assert_eq(DirAccess.copy_absolute(MODEL_DATABASE, path), OK, "the model database must be copyable")
	var seed_db: SQLite = SQLite.new()
	seed_db.path = path
	seed_db.open_db()
	for lesson_number: int in range(1, lessons + 1):
		seed_db.query("INSERT INTO Lessons (ID, LessonNb) VALUES (%d, %d)" % [lesson_number, lesson_number])
		seed_db.query("INSERT INTO LessonsExercises (LessonID, Exercise1, Exercise2, Exercise3) VALUES (%d, 1, 2, 3)" % lesson_number)
	seed_db.close_db()


func _force_delete(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub: String in DirAccess.get_directories_at(path):
		_force_delete(path.path_join(sub))
	for file_name: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


## Student 123 plays in pack A, 124 in pack B, both on device 1.
func _sign_in() -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = PACK_A
	var device_students: Array[StudentData] = []
	for code_and_locale: Array in [[123, PACK_A], [124, PACK_B]]:
		var student: StudentData = StudentData.new()
		student.code = code_and_locale[0]
		student.locale = code_and_locale[1]
		student.last_modified = LATER
		# The level as the server has it already, so these tests see only what they
		# set up; the level's own exchange is test_played_data_sync's.
		student.level_last_modified = LATER
		student.level_locale = code_and_locale[1]
		device_students.append(student)
	settings.students[1] = device_students
	settings.last_modified = LATER
	UserDataManager.get_device_settings().teacher = TEACHER
	UserDataManager.teacher_settings = settings
	return settings


func _unlocks(lessons: int) -> Dictionary:
	var unlocks: Dictionary = {}
	for lesson_number: int in range(1, lessons + 1):
		unlocks[str(lesson_number)] = {
			"games": [2, 2, 2], "look_and_learn": 2,
			"last_duration": [1, 1, 1], "total_duration": [1, 1, 1],
		}
	return unlocks


## A local progression of `code` in `locale`, last changed at `when`.
func _save_local_progression(code: int, locale: String, when: String) -> void:
	var progression: StudentProgression = UserDataManager.get_student_progression_for_code(1, code, locale)
	progression.last_modified = when
	UserDataManager.save_student_progression_for_code(1, code, locale, progression)


## What /pull_timestamps answers for one student, from locale -> progression time.
## `level_time` is the server's level in the current language.
func _timestamps(code: int, current: String, progression_times: Dictionary, level_time: Variant = LATER) -> Dictionary:
	var languages: Dictionary = {}
	for locale: String in progression_times.keys():
		languages[locale] = {
			"progression_last_modified": progression_times[locale],
			"gp_remediation_last_modified": null,
			"syllables_remediation_last_modified": null,
			"words_remediation_last_modified": null,
			"confusion_matrix_gp_last_modified": null,
			"difficulty_last_modified": null,
			"speeches_last_modified": null,
			"level_last_modified": level_time if locale == current else null,
		}
	if not languages.has(current):
		languages[current] = {"level_last_modified": level_time}
	return {"code": code, "updated_at": LATER, "locale": current, "languages": languages}


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


#region Reading the server's timestamps

func test_the_server_s_timestamps_are_read_per_language() -> void:
	var student_dic: Dictionary = _timestamps(123, PACK_A, {PACK_A: LATER, PACK_B: null})
	(student_dic.languages as Dictionary)["fr-FR"] = {"progression_last_modified": LATER}
	var times: Dictionary[String, Dictionary] = synchronizer._server_language_timestamps(student_dic)
	assert_eq(times.keys(), [PACK_A, PACK_B], "a key not written ll_CC is skipped, as the server does")
	assert_eq(times[PACK_A].progression, Time.get_unix_time_from_datetime_string(LATER))
	assert_eq(times[PACK_B].progression, 0, "null: nothing of that kind in that language")
	assert_eq(times[PACK_A].remediation_gp, 0)
	_accept_warnings()


func test_a_server_without_languages_is_read_as_the_current_language() -> void:
	var times: Dictionary[String, Dictionary] = synchronizer._server_language_timestamps(
			{"code": 124, "progression_last_modified": LATER})
	assert_eq(times.keys(), [PACK_B], "the student's own language here")
	assert_eq(times[PACK_B].progression, Time.get_unix_time_from_datetime_string(LATER))
	_accept_warnings()


func test_the_server_s_language_of_a_student_is_taken() -> void:
	var changed: bool = synchronizer._adopt_server_settings({"students": [
		{"code": 123, "locale": "es_AR"}, {"code": 124, "locale": "xx_XX"}]})
	assert_true(changed)
	assert_eq(UserDataManager.teacher_settings.get_student_locale(123), "es_AR")
	assert_eq(UserDataManager.teacher_settings.get_student_locale(124), PACK_B,
			"a language Kalulu has not is not taken")
	assert_false(synchronizer._adopt_server_settings({"students": [{"code": 123, "locale": "es_AR"}]}),
			"nothing to save the second time")
	_accept_warnings()


func test_the_research_box_ticked_elsewhere_is_taken_whatever_the_times() -> void:
	var student: StudentData = UserDataManager.teacher_settings.get_student_with_code(123)
	var before: String = student.last_modified
	assert_true(synchronizer._adopt_server_settings({"students": [{"code": 123, "research_shared": false}]}))
	assert_false(student.research_shared)
	assert_eq(student.last_modified, before)
	assert_false(synchronizer._adopt_server_settings({"students": [{"code": 123}]}), "an older server says nothing")
	_accept_warnings()

#endregion

#region What goes up

func test_a_language_the_server_lacks_is_pushed_under_its_locale() -> void:
	_save_local_progression(123, PACK_B, EARLIER)
	var response_body: Dictionary = {"user": {"last_modified": LATER}, "students": [
		_timestamps(123, PACK_A, {PACK_A: null}),
		_timestamps(124, PACK_B, {PACK_B: null}),
	]}
	var updates: Dictionary = synchronizer._determine_students_update(response_body, UserDatabaseSynchronizer.UpdateNeeded.NOTHING)
	var message: Dictionary = synchronizer._build_message_to_server(UserDatabaseSynchronizer.UpdateNeeded.NOTHING, updates)
	assert_true(message.has("students"))
	var block: Dictionary = message.students[123]
	assert_false(block.has("progression"), "never at the top level, where it would read as the current language")
	assert_eq((block.languages as Dictionary).keys(), [PACK_B],
			"pack A has nothing on either side, so nothing about it goes")
	var pushed: Dictionary = block.languages[PACK_B].progression
	assert_eq(pushed.updated_at, EARLIER)
	assert_true(pushed.has("unlocked"))
	assert_false(message.students.has(124), "nothing to say about 124")
	_accept_warnings()


## A tablet whose 3.x app was refused for a while, on its first synchronization since
## the update: whichever side is the newer, the server is asked for the best of both.
func test_a_save_of_the_previous_version_is_merged_once() -> void:
	for server_time: String in [EARLIER, LATER]:
		_save_local_progression(123, PACK_A, "2026-12-20T18:00:00")
		var path: String = UserDataManager.get_student_progression_path(1, 123, PACK_A)
		var file: FileAccess = FileAccess.open(path, FileAccess.READ)
		var text: String = file.get_as_text()
		file.close()
		file = FileAccess.open(path, FileAccess.WRITE)
		file.store_string(text.replace('locale = "%s"\n' % PACK_A, ""))
		file.close()
		var response_body: Dictionary = {"students": [
			_timestamps(123, PACK_A, {PACK_A: server_time}),
			_timestamps(124, PACK_B, {PACK_B: null}),
		]}
		var nothing: UserDatabaseSynchronizer.UpdateNeeded = UserDatabaseSynchronizer.UpdateNeeded.NOTHING
		var updates: Dictionary = synchronizer._determine_students_update(response_body, nothing)
		var message: Dictionary = synchronizer._build_message_to_server(nothing, updates)
		var pushed: Dictionary = message.students[123].languages[PACK_A].progression
		assert_true(pushed.get("merge", false), "server at %s" % server_time)
		assert_true(pushed.has("unlocked"))
		synchronizer._apply_server_response({"students": {"123": {"languages": {PACK_A: {"progression":
				{"version": "1", "unlocked": _unlocks(LESSONS_IN_A), "updated_at": LATER, "highest_boss_defeated": -1}}}}}})
		_save_local_progression(123, PACK_A, "2026-12-22T10:00:00")
		updates = synchronizer._determine_students_update(response_body, nothing)
		message = synchronizer._build_message_to_server(nothing, updates)
		assert_false((message.students[123].languages[PACK_A].progression as Dictionary).has("merge"), "once")
	_accept_warnings()


func test_a_newer_language_on_the_server_is_asked_for() -> void:
	_save_local_progression(123, PACK_A, EARLIER)
	var response_body: Dictionary = {"students": [
		_timestamps(123, PACK_A, {PACK_A: LATER, PACK_B: LATER}),
		_timestamps(124, PACK_B, {PACK_B: null}),
	]}
	var updates: Dictionary = synchronizer._determine_students_update(response_body, UserDatabaseSynchronizer.UpdateNeeded.NOTHING)
	var message: Dictionary = synchronizer._build_message_to_server(UserDatabaseSynchronizer.UpdateNeeded.NOTHING, updates)
	assert_eq(message.students[123].languages[PACK_A].progression, {"need_update": true})
	assert_eq(message.students[123].languages[PACK_B].progression, {"need_update": true},
			"a language this device never had is asked for too")
	_accept_warnings()


func test_a_student_new_to_this_device_gets_every_language_the_server_has() -> void:
	var response_body: Dictionary = {"students": [
		_timestamps(123, PACK_A, {PACK_A: null}),
		_timestamps(124, PACK_B, {PACK_B: null}),
		_timestamps(125, PACK_B, {PACK_A: LATER, PACK_B: null}, null),
	]}
	var updates: Dictionary = synchronizer._determine_students_update(response_body, UserDatabaseSynchronizer.UpdateNeeded.FROM_SERVER)
	var message: Dictionary = synchronizer._build_message_to_server(UserDatabaseSynchronizer.UpdateNeeded.FROM_SERVER, updates)
	assert_eq(message.students[125], {"need_update": true, "languages": {PACK_A: {"progression": {"need_update": true}}}})
	_accept_warnings()


## Added on another tablet while a setting was changed on this one, whose account is then
## the newer side; and, on a tablet that missed them that way, both sides equal.
func test_a_student_added_elsewhere_is_asked_for_whichever_account_is_newer() -> void:
	var response_body: Dictionary = {"students": [_timestamps(125, PACK_A, {PACK_A: LATER})]}
	for account: UserDatabaseSynchronizer.UpdateNeeded in [UserDatabaseSynchronizer.UpdateNeeded.FROM_LOCAL,
			UserDatabaseSynchronizer.UpdateNeeded.NOTHING]:
		var updates: Dictionary = synchronizer._determine_students_update(response_body, account)
		var message: Dictionary = synchronizer._build_message_to_server(account, updates)
		var asked: Dictionary = message.students[125]
		assert_true(asked.get("need_update", false), "the profile")
		assert_false(asked.has("delete"), "never a deletion")
		assert_true(asked.languages[PACK_A].progression.need_update, "and what they have played")
	_accept_warnings()

#endregion

#region What comes down

func test_each_language_s_answer_is_stored_in_its_own_saves() -> void:
	synchronizer._apply_server_response({"students": {"123": {"languages": {
		PACK_A: {"progression": {"version": "1", "unlocked": _unlocks(7), "updated_at": LATER, "highest_boss_defeated": -1}},
		PACK_B: {
			"progression": {"version": "1", "unlocked": _unlocks(7), "updated_at": EARLIER, "highest_boss_defeated": -1},
			"remediation_gp": {"score_remediation": "[[14, -1], [19, -2]]", "updated_at": EARLIER},
		},
	}}}})
	var in_a: StudentProgression = ResourceLoader.load(UserDataManager.get_student_progression_path(1, 123, PACK_A),
			"", ResourceLoader.CACHE_MODE_IGNORE)
	var in_b: StudentProgression = ResourceLoader.load(UserDataManager.get_student_progression_path(1, 123, PACK_B),
			"", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(in_a.unlocks.size(), LESSONS_IN_A, "checked against pack A's lessons")
	assert_eq(in_b.unlocks.size(), LESSONS_IN_B, "and pack B's against its own")
	assert_eq(in_a.last_modified, LATER)
	assert_eq(in_b.last_modified, EARLIER)
	var remediation: UserRemediation = UserDataManager.get_student_remediation_data(123, PACK_B)
	assert_not_null(remediation, "filed in pack B's saves")
	assert_eq(remediation.gps_scores, {14: -1, 19: -2} as Dictionary[int, int])
	assert_null(UserDataManager.get_student_remediation_data(123, PACK_A), "and not in A's")
	assert_eq(Database.language, PACK_A, "the open pack is the one that was open")
	_accept_warnings()


func test_a_language_with_no_data_on_the_server_writes_nothing() -> void:
	synchronizer._apply_server_response({"students": {"123": {"languages": {
		PACK_B: {
			"progression": {"version": "1", "unlocked": {}, "updated_at": null, "highest_boss_defeated": -1},
			"remediation_words": {"score_remediation": [], "updated_at": null},
		},
	}}}})
	assert_false(FileAccess.file_exists(UserDataManager.get_student_progression_path(1, 123, PACK_B)))
	assert_null(UserDataManager.get_student_remediation_data(123, PACK_B))
	_accept_warnings()


func test_top_level_data_is_not_taken_for_the_current_language() -> void:
	synchronizer._apply_server_response({"students": {"123": {
		"progression": {"version": "1", "unlocked": _unlocks(2), "updated_at": LATER, "highest_boss_defeated": -1},
	}}})
	assert_false(FileAccess.file_exists(UserDataManager.get_student_progression_path(1, 123, PACK_A)))
	_accept_warnings()


func test_a_profile_from_the_server_carries_the_student_s_language() -> void:
	synchronizer._apply_server_response({"students": {"125": {
		"code": 125, "name": "C", "age": 6, "level": 0, "updated_at": LATER, "device_id": 1, "locale": "es_AR",
	}}})
	var created: StudentData = UserDataManager.teacher_settings.get_student_with_code(125)
	assert_not_null(created)
	assert_eq(created.locale, "es_AR")
	_accept_warnings()

#endregion
