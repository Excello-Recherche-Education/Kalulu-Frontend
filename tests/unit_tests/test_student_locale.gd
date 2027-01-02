extends GutTest
## Each student plays in a language of their own, and the pack follows them.
##
## Covers what that rests on: a student's locale and its default, the saves kept per
## language, the integrity rules that only run against the student's own pack, the
## boss-gate cache told apart by language, and an interface that no longer moves with
## the pack.

const MODEL_DATABASE: String = "res://model_database.db"
## Two packs of this test's own. Not real locales, so they can never be mistaken for
## an installed pack, and removed afterwards.
const PACK_A: String = "zz_AA"
const PACK_B: String = "zz_BB"
const LESSONS_IN_A: int = 5
const LESSONS_IN_B: int = 3
## A teacher folder of this test's own, so nothing of a real account is touched.
const TEACHER: String = "test_student_locale@example.invalid"

var _saved_language: String
var _saved_db_path: String
var _saved_is_open: bool
var _saved_teacher: String
var _saved_settings: TeacherSettings
var _saved_locale: String


func before_each() -> void:
	_saved_language = Database.language
	_saved_db_path = Database.db.path
	_saved_is_open = Database.is_open
	_saved_teacher = UserDataManager.get_device_settings().teacher
	_saved_settings = UserDataManager.teacher_settings
	_saved_locale = TranslationServer.get_locale()
	Database.close()
	_seed_pack(PACK_A, LESSONS_IN_A)
	_seed_pack(PACK_B, LESSONS_IN_B)
	StudentProgression.cached_boss_gate_lessons_total = -1
	StudentProgression.cached_boss_gate_lessons = []
	StudentProgression.cached_boss_gate_lessons_locale = ""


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
	TranslationServer.set_locale(_saved_locale)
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


## An account in `language` with two students on device 1, and one on device 2.
func _account(language: String) -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = language
	for code_and_device: Array in [[123, 1], [124, 1], [125, 2]]:
		var student: StudentData = StudentData.new()
		student.code = code_and_device[0]
		var device: int = code_and_device[1]
		if not settings.students.has(device):
			var device_students: Array[StudentData] = []
			settings.students[device] = device_students
		settings.students[device].append(student)
	return settings


func _signed_in(language: String) -> TeacherSettings:
	var settings: TeacherSettings = _account(language)
	UserDataManager.get_device_settings().teacher = TEACHER
	UserDataManager.teacher_settings = settings
	return settings


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _unlocks(lessons: int) -> Dictionary[int, Dictionary]:
	var unlocks: Dictionary[int, Dictionary] = {}
	for lesson_number: int in range(1, lessons + 1):
		unlocks[lesson_number] = {
			"look_and_learn": StudentProgression.Status.COMPLETED,
			"games": [StudentProgression.Status.COMPLETED, StudentProgression.Status.COMPLETED,
					StudentProgression.Status.COMPLETED],
			"last_duration": PackedInt32Array([0, 0, 0]),
			"total_duration": PackedInt32Array([0, 0, 0]),
		}
	return unlocks


#region The student's locale

func test_a_student_without_a_locale_plays_in_the_account_language() -> void:
	var settings: TeacherSettings = _account(PACK_A)
	assert_eq(settings.get_student_locale(123), PACK_A)
	assert_eq(settings.get_student_locale(999), "", "a code not on the account has no language")


func test_a_student_can_be_given_a_language_of_their_own() -> void:
	var settings: TeacherSettings = _account("fr_FR")
	assert_true(settings.set_student_locale(124, "es_AR"))
	assert_eq(settings.get_student_locale(124), "es_AR")
	assert_eq(settings.get_student_locale(123), "fr_FR", "the others are left alone")


func test_a_language_kalulu_does_not_have_is_refused() -> void:
	var settings: TeacherSettings = _account("fr_FR")
	assert_false(settings.set_student_locale(124, "xx_XX"))
	assert_false(settings.set_student_locale(999, "es_AR"), "nor a student not on the account")
	assert_eq(settings.get_student_locale(124), "fr_FR")
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


func test_the_server_s_language_of_each_student_is_taken() -> void:
	var settings: TeacherSettings = _account("fr_FR")
	settings.set_student_locale(124, "es_AR")
	settings.update_from_dict({"students": {
		"1": [{"code": 123, "name": "A", "locale": "pt_BR"}, {"code": 124, "name": "B", "locale": "fr_FR"}],
		"2": [{"code": 125, "name": "C", "locale": "xx_XX"}],
	}})
	assert_eq(settings.get_student_locale(123), "pt_BR")
	assert_eq(settings.get_student_locale(124), "fr_FR", "the server's, over this device's")
	assert_eq(settings.get_student_locale(125), "fr_FR", "a language Kalulu has not is not taken")


func test_a_server_copy_without_languages_keeps_the_local_ones() -> void:
	var settings: TeacherSettings = _account("fr_FR")
	settings.set_student_locale(124, "es_AR")
	# What a server from before languages were per student sends.
	settings.update_from_dict({"students": {
		"1": [{"code": 123, "name": "A"}, {"code": 124, "name": "B"}],
		"2": [{"code": 125, "name": "C"}],
	}})
	assert_eq(settings.get_student_locale(124), "es_AR")
	assert_eq(settings.get_student_locale(123), "fr_FR")


func test_the_languages_in_use_start_with_the_account_language() -> void:
	var settings: TeacherSettings = _account("fr_FR")
	settings.set_student_locale(124, "es_AR")
	settings.set_student_locale(125, "pt_BR")
	assert_eq(settings.get_locales_in_use(), ["fr_FR", "es_AR", "pt_BR"] as Array[String])
	assert_eq(settings.get_locales_in_use(1), ["fr_FR", "es_AR"] as Array[String],
			"one device needs only its own students' packs")


func test_a_new_local_student_takes_the_account_language() -> void:
	var settings: TeacherSettings = _account("pt_BR")
	var added: StudentData = settings.add_local_student(1)
	assert_eq(added.locale, "pt_BR")

#endregion

#region Saves per language

func test_the_save_paths_take_the_language_given() -> void:
	_signed_in(PACK_A)
	var path_a: String = UserDataManager.get_student_progression_path(1, 123, PACK_A)
	var path_b: String = UserDataManager.get_student_progression_path(0, 123, PACK_B)
	assert_eq(path_a, "user://%s/1/%s/123/progression.tres" % [TEACHER, PACK_A])
	assert_eq(path_b, "user://%s/1/%s/123/progression.tres" % [TEACHER, PACK_B],
			"device 0 is looked up on the account, even before any save exists")


func test_moving_a_student_to_another_device_moves_every_language() -> void:
	_signed_in(PACK_A)
	_write(UserDataManager.get_student_dir(1, 124, PACK_A).path_join("progression.tres"), "a")
	_write(UserDataManager.get_student_dir(1, 124, PACK_B).path_join("progression.tres"), "b")

	# The move alone: TeacherSettings.update_student_device also saves the device
	# settings, and this test must not write to the real ones.
	UserDataManager.move_user_device_folder("1", "2", 124)

	for locale: String in [PACK_A, PACK_B]:
		assert_true(FileAccess.file_exists(UserDataManager.get_student_dir(2, 124, locale).path_join("progression.tres")),
				"the %s saves came along" % locale)
		assert_false(DirAccess.dir_exists_absolute(UserDataManager.get_student_dir(1, 124, locale)))


## Moved from another tablet, and heard of in the answer to another change here,
## before any synchronization.
func test_a_student_moved_elsewhere_keeps_what_was_not_sent_yet() -> void:
	_signed_in(PACK_A)
	_write(UserDataManager.get_student_dir(1, 124, PACK_A).path_join("progression.tres"), "a")
	_write(UserDataManager.get_student_dir(1, 124, PACK_B).path_join("sessions.tres"), "b")
	_write(UserDataManager.get_student_dir(1, 123, PACK_A).path_join("progression.tres"), "stays")
	UserDataManager._update_teacher_settings({"last_modified": "2026-12-29T10:00:00", "students": {
		"1": [{"code": 123}], "2": [{"code": 125}, {"code": 124}]}})
	UserDataManager._delete_inexistants_students_saves()
	assert_true(FileAccess.file_exists(UserDataManager.get_student_dir(2, 124, PACK_A).path_join("progression.tres")))
	assert_true(FileAccess.file_exists(UserDataManager.get_student_dir(2, 124, PACK_B).path_join("sessions.tres")))
	assert_true(FileAccess.file_exists(UserDataManager.get_student_dir(1, 123, PACK_A).path_join("progression.tres")))
	assert_false(DirAccess.dir_exists_absolute(UserDataManager.get_student_dir(1, 124, PACK_A)))
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


func test_another_language_s_progression_is_kept_apart() -> void:
	_signed_in(PACK_A)
	Database.language = PACK_A
	var in_a: StudentProgression = UserDataManager.get_student_progression_for_code(1, 123, PACK_A)
	var in_b: StudentProgression = UserDataManager.get_student_progression_for_code(1, 123, PACK_B)
	assert_eq(in_a.locale, PACK_A)
	assert_eq(in_b.locale, PACK_B)
	assert_true(FileAccess.file_exists(UserDataManager.get_student_progression_path(1, 123, PACK_A)))
	assert_true(FileAccess.file_exists(UserDataManager.get_student_progression_path(1, 123, PACK_B)))

#endregion

#region The integrity check runs against the student's own pack

func test_another_pack_does_not_prune_a_progression() -> void:
	Database.language = PACK_B # three lessons
	var progression: StudentProgression = StudentProgression.new(PACK_A)
	progression.unlocks = _unlocks(LESSONS_IN_A)
	assert_eq(progression.unlocks.size(), LESSONS_IN_A,
			"lessons 4 and 5 exist in its own pack, and stay")
	# The integrity check reports each repair it makes.
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


func test_its_own_pack_still_prunes_it() -> void:
	Database.language = PACK_B
	var progression: StudentProgression = StudentProgression.new(PACK_B)
	progression.unlocks = _unlocks(LESSONS_IN_A)
	assert_eq(progression.unlocks.size(), LESSONS_IN_B, "beyond its own pack's lessons, gone")
	# The integrity check reports each repair it makes.
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


func test_a_progression_with_no_language_is_not_checked_until_it_has_one() -> void:
	Database.language = PACK_B
	var progression: StudentProgression = StudentProgression.new()
	progression.unlocks = _unlocks(LESSONS_IN_A)
	assert_eq(progression.unlocks.size(), LESSONS_IN_A, "whose lessons they are is not known yet")
	progression.locale = PACK_B
	progression.init_unlocks()
	assert_eq(progression.unlocks.size(), LESSONS_IN_B)
	# The integrity check reports each repair it makes.
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


## A 3.x save, which does not say its language, read by the synchronization while
## another child plays in another pack: what is read is what is sent.
func test_a_save_of_the_previous_version_is_not_cut_to_another_pack() -> void:
	_signed_in(PACK_A)
	Database.language = PACK_A
	var saved: StudentProgression = StudentProgression.new(PACK_A)
	saved.unlocks = _unlocks(LESSONS_IN_A)
	for lesson: int in saved.unlocks.keys():
		saved.unlocks[lesson]["look_and_learn"] = StudentProgression.Status.COMPLETED
		(saved.unlocks[lesson]["games"] as Array).fill(StudentProgression.Status.COMPLETED)
	saved.highest_boss_defeated = LESSONS_IN_A + 1
	var expected: Dictionary = saved.unlocks.duplicate(true)
	var expected_boss: int = saved.highest_boss_defeated
	var path: String = UserDataManager.get_student_progression_path(1, 123, PACK_A)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	ResourceSaver.save(saved, path)
	var text: String = FileAccess.get_file_as_string(path)
	assert_string_contains(text, 'locale = "%s"' % PACK_A)
	_write(path, text.replace('locale = "%s"\n' % PACK_A, ""))

	Database.language = PACK_B # another child's, with fewer lessons
	var loaded: StudentProgression = UserDataManager.get_student_progression_for_code(1, 123, PACK_A)
	assert_eq(loaded.locale, PACK_A)
	assert_eq_deep(loaded.unlocks, expected)
	assert_eq(loaded.highest_boss_defeated, expected_boss)
	# The integrity check reports each repair it makes.
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


func test_the_server_s_progression_is_checked_against_its_own_pack() -> void:
	_signed_in(PACK_A)
	Database.language = PACK_B
	# Seven lessons sent for pack A, which has five: 6 and 7 go, 4 and 5 stay -- pack
	# B, the open one, has three only and would have dropped them too.
	UserDataManager.set_student_progression_data(123, PACK_A, "1", _unlocks(LESSONS_IN_A + 2), "2026-12-21T10:00:00")
	var stored: StudentProgression = ResourceLoader.load(UserDataManager.get_student_progression_path(1, 123, PACK_A),
			"", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(stored, "stored in pack A's saves")
	assert_eq(stored.unlocks.size(), LESSONS_IN_A)
	assert_eq(stored.last_modified, "2026-12-21T10:00:00")
	assert_eq(Database.language, PACK_B, "the open pack is put back")
	assert_true(Database.is_open)
	assert_eq(Database.get_lessons_count(), LESSONS_IN_B)
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


func test_a_progression_whose_pack_is_not_here_is_stored_as_received() -> void:
	_signed_in(PACK_A)
	Database.language = PACK_B
	UserDataManager.set_student_progression_data(123, "zz_CC", "1", _unlocks(7), "2026-12-21T10:00:00")
	var stored: StudentProgression = ResourceLoader.load(UserDataManager.get_student_progression_path(1, 123, "zz_CC"),
			"", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(stored)
	assert_eq(stored.unlocks.size(), 7, "checked once that pack is opened for the student")
	assert_eq(Database.language, PACK_B)
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true


func test_the_boss_gates_are_cached_per_language() -> void:
	Database.language = PACK_A
	StudentProgression.get_boss_gate_lessons()
	assert_eq(StudentProgression.cached_boss_gate_lessons_locale, PACK_A)
	Database.language = PACK_B
	StudentProgression.get_boss_gate_lessons()
	assert_eq(StudentProgression.cached_boss_gate_lessons_locale, PACK_B,
			"another pack is worked out again, not served from the first one's cache")

#endregion

#region The pack follows the student, the interface the account

func test_setting_the_account_language_leaves_the_pack_and_interface_alone() -> void:
	Database.language = PACK_A
	TranslationServer.set_locale("fr_FR")
	var settings: TeacherSettings = TeacherSettings.new()
	settings.language = "es_AR"
	assert_eq(Database.language, PACK_A, "the pack is opened by UserDataManager, for the student")
	assert_eq(TranslationServer.get_locale(), "fr_FR")


func test_setting_the_device_language_leaves_the_pack_and_interface_alone() -> void:
	Database.language = PACK_A
	TranslationServer.set_locale("fr_FR")
	var device: DeviceSettings = DeviceSettings.new()
	device.language = "es_AR"
	assert_eq(Database.language, PACK_A)
	assert_eq(TranslationServer.get_locale(), "fr_FR")


func test_opening_a_pack_switches_the_database() -> void:
	Database.language = PACK_A
	UserDataManager.open_pack(PACK_B)
	assert_eq(Database.language, PACK_B)
	assert_true(Database.is_open)
	assert_eq(Database.get_lessons_count(), LESSONS_IN_B)


func test_a_pack_is_installed_once_its_database_is_there() -> void:
	assert_true(UserDataManagerClass.is_pack_installed(PACK_A))
	assert_false(UserDataManagerClass.is_pack_installed("zz_ZZ"))
	assert_false(UserDataManagerClass.is_pack_installed(""))

#endregion
