extends GutTest
## The educator chooses each student's language, in the settings.
##
## A student's progression panel says which language they play in and offers to
## change it; a student whose pack is not on the device gets a notice instead of
## lesson rows built from another language's pack. Changing the account's own
## language moves the students who played in it, and erases nothing.

const SCENE: String = "res://sources/menus/settings/lesson_unlocks.tscn"
## Not a real locale, so its pack is never installed.
const MISSING_PACK: String = "zz_NONE"

var overlay: LessonUnlocks
var _saved_settings: TeacherSettings


func before_each() -> void:
	_saved_settings = UserDataManager.teacher_settings


func after_each() -> void:
	# Straight onto the field: nothing here may be saved over the device's account.
	UserDataManager.teacher_settings = _saved_settings


func _account() -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	var device_students: Array[StudentData] = []
	for code: int in [123, 124, 125]:
		var student: StudentData = StudentData.new()
		student.code = code
		device_students.append(student)
	settings.students[1] = device_students
	return settings


func test_the_account_s_students_follow_it_to_a_new_language() -> void:
	var settings: TeacherSettings = _account()
	settings.set_student_locale(124, "es_AR")
	var moved: int = settings.move_students_with_language("fr_FR", "pt_BR")
	assert_eq(moved, 2)
	assert_eq(settings.get_student_locale(123), "pt_BR")
	assert_eq(settings.get_student_locale(125), "pt_BR")
	assert_eq(settings.get_student_locale(124), "es_AR",
			"a student the educator gave another language keeps it")


func test_after_the_move_they_no_longer_depend_on_the_account_language() -> void:
	var settings: TeacherSettings = _account()
	settings.move_students_with_language("fr_FR", "pt_BR")
	settings._language = "pt_BR"
	settings._language = "es_CO"
	assert_eq(settings.get_student_locale(123), "pt_BR",
			"moved explicitly, so a later default does not drag them along")


func test_the_panel_names_the_student_s_language() -> void:
	var settings: TeacherSettings = _account()
	settings.set_student_locale(124, "es_AR")
	UserDataManager.teacher_settings = settings
	overlay = (load(SCENE) as PackedScene).instantiate()
	add_child_autofree(overlay)
	await get_tree().process_frame
	overlay.device = 1
	(settings.students[1][1] as StudentData).locale = MISSING_PACK
	overlay.student = 124
	assert_string_contains(overlay.language_button.text, MISSING_PACK,
			"a language Kalulu has no name for is shown by its code")
	settings.set_student_locale(124, "es_AR")
	overlay._show_language("es_AR")
	assert_string_contains(overlay.language_button.text, Utils.SUPPORTED_LOCALES["es_AR"])
	_accept_warnings()


func test_a_student_whose_pack_is_missing_gets_a_notice_not_another_pack_s_lessons() -> void:
	var settings: TeacherSettings = _account()
	(settings.students[1][0] as StudentData).locale = MISSING_PACK
	UserDataManager.teacher_settings = settings
	overlay = (load(SCENE) as PackedScene).instantiate()
	add_child_autofree(overlay)
	await get_tree().process_frame
	overlay.device = 1
	overlay.student = 123
	assert_true(overlay.pack_missing_label.visible, "the notice says the pack is coming")
	assert_false(overlay.scroll_container.visible, "and no lesson rows are shown")
	assert_null(overlay.progression, "nothing is read, so nothing can be saved over")
	_accept_warnings()


func test_the_language_button_asks_the_settings_to_change_it() -> void:
	var settings: TeacherSettings = _account()
	(settings.students[1][2] as StudentData).locale = MISSING_PACK
	UserDataManager.teacher_settings = settings
	overlay = (load(SCENE) as PackedScene).instantiate()
	add_child_autofree(overlay)
	await get_tree().process_frame
	watch_signals(overlay)
	overlay.device = 1
	overlay.student = 125
	overlay._on_language_button_pressed()
	assert_signal_emitted_with_parameters(overlay, "language_change_requested", [125])
	_accept_warnings()


func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["STUDENT_LANGUAGE_BUTTON", "STUDENT_LANGUAGE_POPUP", "STUDENT_PACK_MISSING"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
		assert_string_contains(tr("STUDENT_LANGUAGE_BUTTON"), "{language}")
	TranslationServer.set_locale(was)


## Opening a student reads their saves, which logs when there are none or no pack.
func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
