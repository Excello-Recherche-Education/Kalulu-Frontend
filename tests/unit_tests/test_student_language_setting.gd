extends GutTest
## The educator chooses each student's language, in the settings.
##
## A student's progression panel says which language they play in and offers to
## change it; a student whose pack is not on the device gets a notice instead of
## lesson rows built from another language's pack. Changing the account's own
## language moves the students only when the educator asks for it, and erases nothing.

const SCENE: String = "res://sources/menus/settings/lesson_unlocks.tscn"
const POPUP_SCENE: String = "res://sources/ui/change_language_popup.tscn"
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


func test_moving_every_student_puts_each_on_the_new_language() -> void:
	var settings: TeacherSettings = _account()
	settings.set_student_locale(124, "es_AR")
	var moved: int = settings.move_all_students_to("pt_BR")
	assert_eq(moved, 3, "every student, as the server does with apply_to_students")
	for code: int in [123, 124, 125]:
		assert_eq(settings.get_student_locale(code), "pt_BR")


func test_without_the_move_each_student_keeps_their_language() -> void:
	var settings: TeacherSettings = _account()
	settings.set_student_locale(124, "es_AR")
	settings.pin_student_languages()
	settings._language = "pt_BR"
	assert_eq(settings.get_student_locale(123), "fr_FR",
			"pinned to the old account language, so the new default does not drag them along")
	assert_eq(settings.get_student_locale(124), "es_AR")


func test_the_language_popup_offers_the_move_for_the_account_only() -> void:
	var account_popup: ChangeLanguagePopup = (load(POPUP_SCENE) as PackedScene).instantiate()
	account_popup.offer_move_students = true
	add_child_autofree(account_popup)
	var student_popup: ChangeLanguagePopup = (load(POPUP_SCENE) as PackedScene).instantiate()
	add_child_autofree(student_popup)
	await get_tree().process_frame
	account_popup.show_for_current_language("fr_FR")
	student_popup.show_for_current_language("fr_FR")
	assert_true(account_popup.move_students_row.visible)
	assert_false(student_popup.move_students_row.visible)
	assert_false(account_popup.moves_students(), "unticked when the popup opens")
	account_popup.move_students_check.button_pressed = true
	assert_true(account_popup.moves_students())
	account_popup.show_for_current_language("fr_FR")
	assert_false(account_popup.moves_students(), "a choice made for one change only")
	student_popup.move_students_check.button_pressed = true
	assert_false(student_popup.moves_students(), "never for a student's own language")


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


func test_what_was_unlocked_is_kept_when_the_language_changes() -> void:
	var folder: String = "test_language_change"
	var real_folder: String = UserDataManager._device_settings.teacher
	UserDataManager._device_settings.teacher = folder
	var settings: TeacherSettings = _account()
	(settings.students[1][0] as StudentData).locale = MISSING_PACK
	UserDataManager.teacher_settings = settings
	overlay = (load(SCENE) as PackedScene).instantiate()
	add_child_autofree(overlay)
	await get_tree().process_frame
	overlay.device = 1
	overlay.student = 123
	overlay.progression = StudentProgression.new()
	overlay._unlocks_on_open = overlay.progression.unlocks.duplicate(true)
	var path: String = UserDataManager.get_student_dir(1, 123, MISSING_PACK).path_join("progression.tres")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())

	overlay.save_changes()
	assert_false(FileAccess.file_exists(path), "nothing changed, nothing saved")
	overlay.progression.highest_boss_defeated = 3
	overlay.save_changes()
	assert_true(FileAccess.file_exists(path), "saved in the language they are leaving")

	UserDataManager._device_settings.teacher = real_folder
	Utils.delete_directory_recursive("user://".path_join(folder))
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
		for key: String in ["STUDENT_LANGUAGE_BUTTON", "STUDENT_LANGUAGE_POPUP", "STUDENT_PACK_MISSING",
				"MOVE_ALL_STUDENTS_TO_LANGUAGE", "CHANGE_LANGUAGE_POPUP"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
		assert_string_contains(tr("STUDENT_LANGUAGE_BUTTON"), "{language}")
	TranslationServer.set_locale(was)


## Opening a student reads their saves, which logs when there are none or no pack.
func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
