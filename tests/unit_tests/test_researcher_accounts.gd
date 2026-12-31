extends GutTest
## Researcher accounts: signing up as one, signing in as one, and a home with no
## student and no game behind it.
##
## No request leaves: the account answers are built here, the research screens talk
## to a stand-in (Research.api_override), and ServerManager refuses a researcher's
## student routes before sending anything.

const ACCOUNT_ID: int = 987650042
const ACCOUNT_FOLDER: String = "account_987650042"
const REGISTER_SCENE: String = "res://sources/menus/register/register.tscn"
const ACCOUNT_TYPE_SCENE: String = "res://sources/menus/register/steps/account_type_step.tscn"
const IDENTITY_SCENE: String = "res://sources/menus/register/steps/researcher/identity_step.tscn"
const TERMS_SCENE: String = "res://sources/menus/register/steps/researcher/terms_step.tscn"


## Answers the research screens' requests without a server, and records them.
class FakeApi:
	extends RefCounted
	var calls: Array[String] = []
	var answers: Dictionary = {}


	func _answer(route: String) -> Dictionary:
		calls.append(route)
		return answers.get(route, {"code": 0, "body": {}})


	func get_user_data() -> Dictionary:
		return _answer("get_user_data")


	func phone_accounts_open() -> bool:
		return false


	func accept_researcher_terms(version: String) -> Dictionary:
		return _answer("accept_researcher_terms:" + version)


	func set_user_language(language: String, _move: bool = false) -> Dictionary:
		return _answer("set_language:" + language)


	func logout(all_devices: bool = false) -> Dictionary:
		return _answer("logout_all" if all_devices else "logout")


	func delete_account() -> Dictionary:
		return _answer("delete_account")


var fake: FakeApi
var _saved_teacher: String
var _saved_device_id: int
var _saved_settings: TeacherSettings


func before_each() -> void:
	fake = FakeApi.new()
	Research.api_override = fake
	var device: DeviceSettings = UserDataManager.get_device_settings()
	_saved_teacher = device.teacher
	_saved_device_id = device.device_id
	_saved_settings = UserDataManager.teacher_settings
	# Straight onto the field: whatever a screen saves goes to this test's folder only.
	device.teacher = ACCOUNT_FOLDER
	DirAccess.make_dir_recursive_absolute("user://".path_join(ACCOUNT_FOLDER))


func after_each() -> void:
	Research.api_override = null
	if DirAccess.dir_exists_absolute("user://".path_join(ACCOUNT_FOLDER)):
		Utils.delete_directory_recursive("user://".path_join(ACCOUNT_FOLDER))
	var device: DeviceSettings = UserDataManager.get_device_settings()
	device.teacher = _saved_teacher
	device.device_id = _saved_device_id
	UserDataManager._save_device_settings()
	UserDataManager.teacher_settings = _saved_settings
	(ServerManager as ServerManagerClass).reset_result()


## What /login answers a 4.0 app for a researcher (research contract, "The role in answers").
static func _researcher_answer() -> Dictionary:
	var payload: String = Marshalls.utf8_to_base64(JSON.stringify({"ID": ACCOUNT_ID}))
	payload = payload.replace("+", "-").replace("/", "_").replace("=", "")
	return {"role": "researcher", "display_name": "Dr Ada Lovelace", "institution": "Université de Paris",
			"researcher_terms_version": "1", "researcher_terms_current": "1", "account_type": null,
			"students": {}, "email": "ada@univ.example", "phone": null, "language": "fr_FR",
			"token": "eyJhbGciOiJIUzI1NiJ9.%s.signature" % payload}


## A researcher signed in, in memory only.
static func _researcher() -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = "ada@univ.example"
	settings.token = "a-token"
	settings.role = TeacherSettings.Role.RESEARCHER
	settings.display_name = "Dr Ada Lovelace"
	settings.institution = "Université de Paris"
	settings.researcher_terms_version = Research.TERMS_VERSION
	settings.researcher_terms_current = Research.TERMS_VERSION
	return settings


#region The account

func test_a_researcher_s_answer_makes_a_researcher_with_no_students() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.update_from_dict(_researcher_answer())
	assert_true(settings.is_researcher())
	assert_eq(settings.display_name, "Dr Ada Lovelace")
	assert_eq(settings.institution, "Université de Paris")
	assert_eq(settings.researcher_terms_version, "1")
	assert_eq(settings.get_number_of_students(), 0)
	assert_eq(settings.account_type, TeacherSettings.AccountType.TEACHER, "a null account type leaves the default")


func test_an_answer_without_a_role_is_an_educator_s() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings.update_role_from_dict({"account_type": 1})
	assert_false(settings.is_researcher(), "a 3.x answer has no role: every such account is an educator")
	settings.update_role_from_dict({"role": "something new"})
	assert_false(settings.is_researcher())


func test_the_registration_of_a_researcher_carries_no_students() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "es_AR"
	settings.account_kind = TeacherSettings.AccountKind.RESEARCHER
	settings.email = "ada@univ.example"
	settings.password = "a-long-password"
	settings.display_name = "  Dr Ada Lovelace "
	settings.institution = "Université de Paris"
	settings.researcher_terms_version = Research.TERMS_VERSION
	var body: Dictionary = settings.to_dict()
	assert_eq(body.role, "researcher")
	assert_eq(body.display_name, "Dr Ada Lovelace", "trimmed")
	assert_eq(body.institution, "Université de Paris")
	assert_eq(body.researcher_terms_version, "1")
	assert_eq(body.language, "es_AR")
	for absent: String in ["students", "account_type", "education_method"]:
		assert_false(body.has(absent), "a researcher has no %s" % absent)


func test_the_account_kind_question_maps_onto_role_and_account_type() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings.account_kind = TeacherSettings.AccountKind.PARENT
	assert_eq(settings.account_type, TeacherSettings.AccountType.PARENT)
	assert_false(settings.is_researcher())
	settings.account_kind = TeacherSettings.AccountKind.RESEARCHER
	assert_true(settings.is_researcher())
	assert_eq(settings.account_kind, TeacherSettings.AccountKind.RESEARCHER)
	settings.account_kind = TeacherSettings.AccountKind.TEACHER
	assert_false(settings.is_researcher(), "changing the answer back makes an educator again")
	assert_eq(settings.account_type, TeacherSettings.AccountType.TEACHER)


func test_terms_behind_the_server_s_are_not_up_to_date() -> void:
	var settings: TeacherSettings = _researcher()
	assert_true(settings.researcher_terms_up_to_date())
	settings.researcher_terms_current = "2"
	assert_false(settings.researcher_terms_up_to_date())
	assert_true(TeacherSettings.new().researcher_terms_up_to_date(), "an educator accepts no researcher terms")


func test_a_researcher_signs_in_without_an_account_type_and_on_no_device() -> void:
	UserDataManager.logout()
	assert_true(UserDataManager.login(_researcher_answer()))
	assert_true(UserDataManager.is_researcher())
	assert_eq(UserDataManager.get_device_settings().teacher, ACCOUNT_FOLDER)
	assert_eq(UserDataManager.get_device_settings().device_id, 0, "a researcher has no device")
	var saved: TeacherSettings = ResourceLoader.load(UserDataManager.get_teacher_settings_path(), "",
			ResourceLoader.CACHE_MODE_IGNORE) as TeacherSettings
	assert_true(saved.is_researcher(), "the role is kept on disk for the next launch")
	assert_false(UserDataManager.login_student("123"), "no code is ever a researcher's student")
	_accept_warnings()


func test_an_educator_still_needs_an_account_type() -> void:
	UserDataManager.logout()
	var answer: Dictionary = _researcher_answer()
	answer.erase("role")
	assert_false(UserDataManager.login(answer), "an educator's answer with a null account type is refused, as before")
	_accept_warnings()

#endregion

#region No students, no game

func test_the_app_never_sends_a_researcher_s_student_routes() -> void:
	UserDataManager.teacher_settings = _researcher()
	var server: ServerManagerClass = ServerManager as ServerManagerClass
	for route: String in ["pull_timestamps", "add_student", "dashboard_user", "raw_log_upload_url",
			"set_student_research_sharing"]:
		assert_true(server._refused_for_researcher(route), "%s is a student route" % route)
		assert_eq(server.code, ServerManagerClass.ROLE_FORBIDDEN_CODE)
		assert_eq(server.json.get("error_code"), "ROLE_FORBIDDEN")
	for route: String in ["login", "refresh", "logout", "get_user_data", "delete_account", "set_language",
			"accept_researcher_terms", "accept_terms", "request_data_export", "data_export_status"]:
		assert_false(server._refused_for_researcher(route), "%s is open to a researcher" % route)
	_accept_warnings()


func test_an_educator_s_routes_are_not_refused() -> void:
	var settings: TeacherSettings = _researcher()
	settings.role = TeacherSettings.Role.EDUCATOR
	UserDataManager.teacher_settings = settings
	assert_false((ServerManager as ServerManagerClass)._refused_for_researcher("pull_timestamps"))


func test_a_researcher_is_never_synchronized() -> void:
	UserDataManager.teacher_settings = _researcher()
	var synchronizer: UserDatabaseSynchronizer = UserDataManager.user_database_synchronizer
	await synchronizer.synchronize()
	assert_false(synchronizer.synchronizing, "nothing started")
	assert_false(synchronizer.postponed, "and nothing waits for a pack")


func test_a_signed_in_researcher_opens_on_the_research_home() -> void:
	UserDataManager.teacher_settings = _researcher()
	assert_eq(EntryFlow.scene_after_greeting(), Research.HOME_SCENE_PATH)
	assert_eq(EntryFlow.scene_when_offline(), Research.HOME_SCENE_PATH, "which needs no pack")
	UserDataManager.teacher_settings.token = ""
	assert_eq(EntryFlow.scene_after_greeting(), EntryFlow.WELCOME_SCENE_PATH, "signed out, the welcome screen")


func test_the_game_s_screens_keep_an_educator() -> void:
	# A researcher's side changes the scene, which a test cannot do under GUT: the
	# decision is is_researcher(), checked above.
	var settings: TeacherSettings = _researcher()
	settings.role = TeacherSettings.Role.EDUCATOR
	UserDataManager.teacher_settings = settings
	var screen: Node = Node.new()
	add_child_autofree(screen)
	assert_false(Research.send_researcher_home(screen), "an educator stays")

#endregion

#region Registration

func test_the_account_type_question_offers_a_researcher() -> void:
	var step: Step = (load(ACCOUNT_TYPE_SCENE) as PackedScene).instantiate()
	add_child_autofree(step)
	var select: OptionButton = step.get("type")
	assert_eq(select.item_count, 3)
	assert_eq(select.get_item_text(2), "RESEARCHER")
	assert_eq(select.get_item_id(2), TeacherSettings.AccountKind.RESEARCHER)


func test_registering_a_guest_does_not_offer_a_researcher() -> void:
	var step: Step = (load(ACCOUNT_TYPE_SCENE) as PackedScene).instantiate()
	step.set("offer_researcher", false)
	add_child_autofree(step)
	assert_eq((step.get("type") as OptionButton).item_count, 2, "a guest has students")


func test_choosing_researcher_asks_the_name_institution_and_terms_and_no_codes() -> void:
	var wizard: RegisterWizard = (load(REGISTER_SCENE) as PackedScene).instantiate()
	add_child_autofree(wizard)
	await get_tree().process_frame
	wizard._go_to_step(1)
	wizard.register_data.account_kind = TeacherSettings.AccountKind.RESEARCHER
	wizard._on_step_completed(wizard.current_steps[1])
	var names: Array[String] = []
	for step: Step in wizard.current_steps:
		names.append(step.step_name)
	assert_eq(names, ["language", "type", "researcher_identity", "credentials", "password", "conditions",
			"researcher_terms"] as Array[String], "no device, student or recap step")
	assert_eq(wizard.current_step, 2)
	# The terms step's bookkeeping, run from a step that is not the last, so that the
	# wizard moves on instead of submitting.
	await wizard._on_step_completed(wizard.current_steps[-1])
	assert_eq(wizard.register_data.researcher_terms_version, Research.TERMS_VERSION,
			"the terms shown are the terms accepted")
	assert_eq(wizard.current_step, 3, "and nothing was sent")
	for step: Step in wizard.current_steps:
		if is_instance_valid(step) and not step.is_inside_tree():
			step.free()


func test_the_identity_step_binds_the_name_and_institution() -> void:
	var step: Step = (load(IDENTITY_SCENE) as PackedScene).instantiate()
	var settings: TeacherSettings = TeacherSettings.new()
	settings.display_name = "Dr Ada Lovelace"
	settings.institution = "Université de Paris"
	step.data = settings
	add_child_autofree(step)
	step.on_enter()
	var name_field: LineEdit = step.get_node("%DisplayNameField")
	var institution_field: LineEdit = step.get_node("%InstitutionField")
	assert_eq(name_field.text, "Dr Ada Lovelace")
	assert_eq(institution_field.text, "Université de Paris")
	assert_eq(name_field.max_length, Research.DISPLAY_NAME_MAX_LENGTH)
	assert_eq(institution_field.max_length, Research.INSTITUTION_MAX_LENGTH)
	institution_field.text = "Institut Pasteur"
	assert_true(step.form_binder.write())
	assert_eq(settings.institution, "Institut Pasteur")


func test_the_terms_step_shows_the_researcher_terms() -> void:
	var step: Step = (load(TERMS_SCENE) as PackedScene).instantiate()
	add_child_autofree(step)
	assert_eq(step.step_name, "researcher_terms")
	assert_eq((step.get_node("%ConditionsLabel") as RichTextLabel).text, "RESEARCHER_TERMS_TEXT")
	assert_eq((step.get_node("%AcceptLabel") as Label).text, "ACCEPT_RESEARCHER_TERMS")
	assert_false(step._on_next(), "not without the box ticked")


func test_every_researcher_refusal_is_worded() -> void:
	assert_eq(Research.registration_refusal({"error_code": "TERMS_NOT_ACCEPTED", "researcher_terms_version": "2"}),
			"RESEARCHER_TERMS_UPDATE_REQUIRED", "newer terms than the app's: only an update shows them")
	assert_eq(Research.registration_refusal({"error_code": "INVALID_DISPLAY_NAME"}), "RESEARCHER_DISPLAY_NAME_INVALID")
	assert_eq(Research.registration_refusal({"error_code": "INVALID_INSTITUTION"}), "RESEARCHER_INSTITUTION_INVALID")
	assert_eq(Research.registration_refusal({"error_code": "RATE_LIMITED", "retry_after": 600}),
			"RESEARCHER_REGISTER_RATE_LIMITED")
	assert_eq(Research.registration_refusal({"error_code": "IDENTIFIER_TAKEN"}), "",
			"an educator's refusals keep their own wording")
	assert_eq(Research.failure_message(0, {}), "RESEARCH_OFFLINE")
	assert_eq(Research.failure_message(429, {}), "RESEARCH_TRY_LATER")
	assert_eq(Research.failure_message(500, {}), "LOGIN_SERVER_ERROR")

#endregion

#region The research home

func _home() -> ResearcherHome:
	var home: ResearcherHome = (load(Research.HOME_SCENE_PATH) as PackedScene).instantiate()
	add_child_autofree(home)
	return home


func test_the_home_shows_who_the_account_is() -> void:
	UserDataManager.teacher_settings = _researcher()
	var home: ResearcherHome = _home()
	await get_tree().process_frame
	assert_eq(home.name_label.text, "Dr Ada Lovelace")
	assert_eq(home.institution_label.text, "Université de Paris")
	assert_eq(home.identifier_label.text, "ada@univ.example")
	assert_false(home.terms_overlay.visible, "the terms in force are accepted")
	assert_eq(fake.calls, ["get_user_data"] as Array[String], "the account is refreshed as the home opens")
	_accept_warnings()


func test_new_terms_come_before_anything_else() -> void:
	UserDataManager.teacher_settings = _researcher()
	fake.answers["accept_researcher_terms:1"] = {"code": 200, "body": {"researcher_terms_version": "1"}}
	UserDataManager.teacher_settings.researcher_terms_version = ""
	var home: ResearcherHome = _home()
	assert_true(home.terms_overlay.visible)
	assert_true(home.accept_terms_button.visible)
	await home._on_accept_terms_button_pressed()
	assert_has(fake.calls, "accept_researcher_terms:1")
	assert_false(home.terms_overlay.visible)
	assert_eq(UserDataManager.teacher_settings.researcher_terms_version, "1")
	_accept_warnings()


func test_terms_this_app_does_not_carry_ask_for_an_update() -> void:
	UserDataManager.teacher_settings = _researcher()
	UserDataManager.teacher_settings.researcher_terms_current = "2"
	var home: ResearcherHome = _home()
	assert_true(home.terms_overlay.visible)
	assert_false(home.accept_terms_button.visible, "terms it cannot show cannot be accepted")
	assert_false(home.terms_text.visible)
	assert_eq(home.terms_intro_label.text, tr("RESEARCHER_TERMS_UPDATE_REQUIRED"))
	_accept_warnings()


func test_a_terms_refusal_from_any_route_brings_the_terms_back() -> void:
	UserDataManager.teacher_settings = _researcher()
	var home: ResearcherHome = _home()
	home.on_terms_not_accepted({"error_code": "TERMS_NOT_ACCEPTED", "researcher_terms_version": "1"})
	assert_true(home.terms_overlay.visible)
	assert_true(home.accept_terms_button.visible, "version 1 is this app's")
	_accept_warnings()

#endregion

func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["RESEARCHER", "RESEARCHER_IDENTITY_PROMPT", "RESEARCHER_IDENTITY_INFOS",
				"RESEARCHER_DISPLAY_NAME", "RESEARCHER_INSTITUTION", "RESEARCHER_TERMS", "RESEARCHER_TERMS_TEXT",
				"ACCEPT_RESEARCHER_TERMS", "ACCEPT_RESEARCHER_TERMS_ERROR", "ACCEPT_RESEARCHER_TERMS_BUTTON",
				"RESEARCHER_TERMS_NEW", "RESEARCHER_TERMS_UPDATE_REQUIRED", "RESEARCHER_DISPLAY_NAME_INVALID",
				"RESEARCHER_INSTITUTION_INVALID", "RESEARCHER_REGISTER_RATE_LIMITED", "RESEARCH_HOME_TITLE",
				"RESEARCH_HOME_INFO", "RESEARCHER_CHANGE_LANGUAGE_POPUP", "RESEARCHER_DELETE_ACCOUNT_POPUP",
				"RESEARCHER_LOGOUT_EVERYWHERE_POPUP", "RESEARCH_OFFLINE", "RESEARCH_TRY_LATER",
				"RESEARCH_REQUEST_FAILED"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
