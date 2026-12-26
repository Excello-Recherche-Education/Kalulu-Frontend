extends GutTest
## An account's folder is named after its ID on the server, no longer after its email.
##
## Versions 3.x kept an account in user://<email>/, which an account by phone does not
## have. The folder moves to user://account_<ID>/ on the first launch of this version
## when the device is still signed in, or at the next sign-in otherwise -- renamed, or
## copied where renaming is refused -- and nothing in it is lost or mixed with another
## folder. No server is called: the answers and tokens are built here.

## An address and an ID no real account can have, so every folder here is this test's.
const EMAIL: String = "folder-migration-test@example.invalid"
const ACCOUNT_ID: int = 987650001
const ACCOUNT_FOLDER: String = "account_987650001"

var _saved_teacher: String
var _saved_device_id: int
var _saved_settings: TeacherSettings


func before_each() -> void:
	var device: DeviceSettings = UserDataManager.get_device_settings()
	_saved_teacher = device.teacher
	_saved_device_id = device.device_id
	_saved_settings = UserDataManager.teacher_settings
	_clean()


func after_each() -> void:
	_clean()
	var device: DeviceSettings = UserDataManager.get_device_settings()
	device.teacher = _saved_teacher
	device.device_id = _saved_device_id
	UserDataManager._save_device_settings()
	UserDataManager.teacher_settings = _saved_settings


func _clean() -> void:
	for folder: String in [EMAIL, ACCOUNT_FOLDER]:
		if DirAccess.dir_exists_absolute("user://".path_join(folder)):
			Utils.delete_directory_recursive("user://".path_join(folder))


## A token the way the server writes them, carrying `id` (signed by nobody).
static func _token(id: int) -> String:
	var payload: String = Marshalls.utf8_to_base64(JSON.stringify({"ID": id, "date": "2026-01-01"}))
	payload = payload.replace("+", "-").replace("/", "_").replace("=", "")
	return "eyJhbGciOiJIUzI1NiJ9.%s.signature" % payload


## What a 3.x version left: the account in its email's folder, with one save.
func _legacy_account() -> String:
	var settings: TeacherSettings = TeacherSettings.new()
	settings.email = EMAIL
	settings.token = _token(ACCOUNT_ID)
	settings._language = "fr_FR"
	DirAccess.make_dir_recursive_absolute("user://".path_join(EMAIL).path_join("1/fr_FR/123"))
	ResourceSaver.save(settings, "user://".path_join(EMAIL).path_join("teacher_settings.tres"))
	var save: String = "user://".path_join(EMAIL).path_join("1/fr_FR/123/progression.tres")
	var file: FileAccess = FileAccess.open(save, FileAccess.WRITE)
	file.store_string("progress")
	file.close()
	return save


func _moved_save() -> String:
	return "user://".path_join(ACCOUNT_FOLDER).path_join("1/fr_FR/123/progression.tres")


func test_the_folder_is_named_after_the_account_id() -> void:
	assert_eq(UserDataManagerClass.account_folder_name(817), "account_817")
	var settings: TeacherSettings = TeacherSettings.new()
	settings.email = EMAIL
	assert_eq(UserDataManagerClass.folder_of(settings), EMAIL, "a 3.x account with no ID yet keeps its email's")
	settings.account_id = 817
	assert_eq(UserDataManagerClass.folder_of(settings), "account_817")


func test_the_account_id_is_read_from_the_token() -> void:
	assert_eq(UserDataManagerClass.account_id_from_token(_token(817)), 817)
	assert_eq(UserDataManagerClass.account_id_from_token("not-a-token"), 0)
	assert_eq(UserDataManagerClass.account_id_from_token(""), 0)
	assert_eq(UserDataManagerClass.account_id_of({"ID": 42, "token": _token(817)}), 42,
			"an answer that names the account says it best")
	assert_eq(UserDataManagerClass.account_id_of({"token": _token(817)}), 817)


func test_a_legacy_folder_moves_to_the_account_s_own() -> void:
	_legacy_account()
	var folder: String = UserDataManager._move_legacy_account_folder(EMAIL, ACCOUNT_ID)
	assert_eq(folder, ACCOUNT_FOLDER)
	assert_eq(FileAccess.get_file_as_string(_moved_save()), "progress", "every save came along")
	assert_false(DirAccess.dir_exists_absolute("user://".path_join(EMAIL)), "and nothing is left behind")


func test_an_account_folder_already_there_is_never_mixed_with_the_old_one() -> void:
	_legacy_account()
	DirAccess.make_dir_recursive_absolute("user://".path_join(ACCOUNT_FOLDER))
	var folder: String = UserDataManager._move_legacy_account_folder(EMAIL, ACCOUNT_ID)
	assert_eq(folder, ACCOUNT_FOLDER, "the account keeps its own")
	assert_false(FileAccess.file_exists(_moved_save()), "nothing copied into it")
	assert_true(DirAccess.dir_exists_absolute("user://".path_join(EMAIL)), "and the old one is left untouched")
	_accept_warnings()


func test_an_old_folder_already_copied_is_not_moved_again() -> void:
	_legacy_account()
	var marker: FileAccess = FileAccess.open("user://".path_join(EMAIL).path_join(UserDataManagerClass.MOVED_MARKER), FileAccess.WRITE)
	marker.close()
	assert_eq(UserDataManager._move_legacy_account_folder(EMAIL, ACCOUNT_ID), ACCOUNT_FOLDER)
	assert_false(DirAccess.dir_exists_absolute("user://".path_join(ACCOUNT_FOLDER)))


func test_a_device_still_signed_in_by_3_x_moves_at_launch() -> void:
	_legacy_account()
	UserDataManager.get_device_settings().teacher = EMAIL
	UserDataManager._move_signed_in_account_folder()
	assert_eq(UserDataManager.get_device_settings().teacher, ACCOUNT_FOLDER)
	assert_eq(FileAccess.get_file_as_string(_moved_save()), "progress")
	UserDataManager._load_teacher_settings()
	assert_not_null(UserDataManager.teacher_settings, "the account loads from its new folder")
	assert_eq(UserDataManager.teacher_settings.account_id, ACCOUNT_ID, "and knows its ID from then on")


func test_a_device_whose_account_names_no_id_stays_where_it_is() -> void:
	_legacy_account()
	var settings: TeacherSettings = load("user://".path_join(EMAIL).path_join("teacher_settings.tres")) as TeacherSettings
	settings.token = "not-a-token"
	ResourceSaver.save(settings, "user://".path_join(EMAIL).path_join("teacher_settings.tres"))
	UserDataManager.get_device_settings().teacher = EMAIL
	UserDataManager._move_signed_in_account_folder()
	assert_eq(UserDataManager.get_device_settings().teacher, EMAIL)
	assert_true(FileAccess.file_exists("user://".path_join(EMAIL).path_join("1/fr_FR/123/progression.tres")))
	_accept_warnings()


func test_signing_in_moves_the_legacy_folder_too() -> void:
	_legacy_account()
	UserDataManager.logout()
	var answer: Dictionary = {"email": EMAIL, "phone": null, "token": _token(ACCOUNT_ID), "account_type": 0,
			"students": {"1": [{"code": 123, "name": "", "age": 0, "level": 0}]}}
	assert_true(UserDataManager.login(answer))
	assert_eq(UserDataManager.get_device_settings().teacher, ACCOUNT_FOLDER)
	assert_eq(FileAccess.get_file_as_string(_moved_save()), "progress")
	assert_eq(UserDataManager.teacher_settings.account_id, ACCOUNT_ID)
	assert_eq(UserDataManager.teacher_settings.phone, "", "a null phone is no phone")
	_accept_warnings()


func test_a_phone_account_signs_in_to_its_id_s_folder() -> void:
	UserDataManager.logout()
	var answer: Dictionary = {"email": null, "phone": "+33612345678", "token": _token(ACCOUNT_ID), "account_type": 1,
			"students": {"1": [{"code": 123, "name": "", "age": 0, "level": 0}]}}
	assert_true(UserDataManager.login(answer))
	assert_eq(UserDataManager.get_device_settings().teacher, ACCOUNT_FOLDER)
	assert_eq(UserDataManager.teacher_settings.email, "")
	assert_eq(UserDataManager.teacher_settings.phone, "+33612345678")
	assert_eq(UserDataManager.teacher_settings.identifier(), "+33612345678")
	_accept_warnings()


func test_an_answer_naming_no_account_is_refused() -> void:
	UserDataManager.logout()
	assert_false(UserDataManager.login({"email": EMAIL, "token": "not-a-token", "account_type": 0, "students": {}}))
	_accept_warnings()


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
