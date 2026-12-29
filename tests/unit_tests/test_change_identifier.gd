extends GutTest
## Changing what an account signs in with (/change_identifier): typed twice, the
## password asked again, every refusal of the contract worded, and the account on
## this device taking the server's values.
##
## No request leaves: the card talks to a stand-in (AccountApi.override).

const ACCOUNT_FOLDER: String = "account_987650078"
const CARD_SCENE: String = "res://sources/menus/account/identifier_card.tscn"


## Answers /change_identifier without a server, and records what was sent.
class FakeApi:
	extends RefCounted
	var sent: Array[Dictionary] = []
	var answer: Dictionary = {"code": 0, "body": {}}


	func change_identifier(data: Dictionary) -> Dictionary:
		sent.append(data.duplicate())
		return answer


	func phone_accounts_open() -> bool:
		return true


var fake: FakeApi
var _saved_teacher: String
var _saved_settings: TeacherSettings


func before_each() -> void:
	fake = FakeApi.new()
	AccountApi.override = fake
	var device: DeviceSettings = UserDataManager.get_device_settings()
	_saved_teacher = device.teacher
	_saved_settings = UserDataManager.teacher_settings
	# Whatever the card saves goes to this test's folder only.
	device.teacher = ACCOUNT_FOLDER
	DirAccess.make_dir_recursive_absolute("user://".path_join(ACCOUNT_FOLDER))
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = "teacher@example.org"
	settings.token = "a-token"
	settings.account_id = 987650078
	UserDataManager.teacher_settings = settings


func after_each() -> void:
	AccountApi.override = null
	if DirAccess.dir_exists_absolute("user://".path_join(ACCOUNT_FOLDER)):
		Utils.delete_directory_recursive("user://".path_join(ACCOUNT_FOLDER))
	UserDataManager.get_device_settings().teacher = _saved_teacher
	UserDataManager._save_device_settings()
	UserDataManager.teacher_settings = _saved_settings


func _card() -> IdentifierCard:
	var card: IdentifierCard = (load(CARD_SCENE) as PackedScene).instantiate()
	add_child_autofree(card)
	return card


func _fill(card: IdentifierCard, typed: String, again: String, password: String = "a-password") -> void:
	card.new_field.text = typed
	card.confirm_field.text = again
	card.password_field.text = password


func test_the_card_shows_what_the_account_signs_in_with() -> void:
	var card: IdentifierCard = _card()
	assert_eq(card.email_label.text, tr("IDENTIFIER_CURRENT_EMAIL").format({"email": "teacher@example.org"}))
	assert_eq(card.phone_label.text, tr("IDENTIFIER_NO_PHONE"))
	assert_false(card.form.visible)


func test_the_form_opens_on_the_kind_the_account_signs_in_with() -> void:
	var card: IdentifierCard = _card()
	card._on_change_identifier_button_pressed()
	assert_true(card.form.visible)
	assert_eq(card.current_kind(), IdentifierCard.Kind.EMAIL)
	assert_false(card.country_field.visible)
	UserDataManager.teacher_settings.email = ""
	UserDataManager.teacher_settings.phone = "+33612345678"
	card._on_cancel_identifier_button_pressed()
	card._on_change_identifier_button_pressed()
	assert_eq(card.current_kind(), IdentifierCard.Kind.PHONE)
	assert_true(card.country_field.visible)


func test_nothing_is_sent_until_the_form_holds_together() -> void:
	var card: IdentifierCard = _card()
	card._on_change_identifier_button_pressed()
	_fill(card, "", "")
	assert_eq(card.form_problem(), "IDENTIFIER_NEW_REQUIRED")
	_fill(card, "not-an-email", "not-an-email")
	assert_eq(card.form_problem(), "EMAIL_INVALID")
	_fill(card, "new@example.org", "nwe@example.org")
	assert_eq(card.form_problem(), "IDENTIFIERS_DO_NOT_MATCH", "typed twice, like registration")
	_fill(card, "new@example.org", "New@Example.org", "")
	assert_eq(card.form_problem(), "IDENTIFIER_PASSWORD_REQUIRED", "the password is asked again")
	await card._on_save_identifier_button_pressed()
	assert_eq(fake.sent.size(), 0)
	assert_true(card.error_label.visible)


func test_a_new_email_is_sent_with_the_password() -> void:
	var card: IdentifierCard = _card()
	card._on_change_identifier_button_pressed()
	_fill(card, " new@example.org ", "new@example.org")
	assert_eq(card.form_problem(), "")
	assert_eq(card.request_body(), {"password": "a-password", "email": "new@example.org"})


func test_a_new_phone_is_sent_with_its_country() -> void:
	var card: IdentifierCard = _card()
	card._on_change_identifier_button_pressed()
	card.kind_toggle.selected = IdentifierCard.Kind.PHONE
	card.country_field.select_region("FR")
	_fill(card, "06 12 34 56 78", "0612345678")
	assert_eq(card.form_problem(), "", "two typings of one number match whatever their spaces")
	assert_eq(card.request_body(), {"password": "a-password", "phone": "06 12 34 56 78", "phone_region": "FR"})
	_fill(card, "+33 6 12 34 56 78", "+33612345678")
	assert_false(card.request_body().has("phone_region"), "a number with its + carries its own country")


func test_a_teaching_method_not_sent_yet_survives_the_change() -> void:
	fake.answer = {"code": 200, "body": {"email": "new@example.org", "phone": null, "last_modified": "2026-12-22T09:00:00"}}
	var settings: TeacherSettings = UserDataManager.teacher_settings
	settings.education_method = TeacherSettings.EducationMethod.values()[1]
	settings.education_method_to_send = true
	settings.last_modified = "2026-12-22T08:59:00"
	var card: IdentifierCard = _card()
	card._on_change_identifier_button_pressed()
	_fill(card, "new@example.org", "new@example.org")
	await card._on_save_identifier_button_pressed()
	assert_eq(settings.last_modified, "2026-12-22T09:00:01", "later than the server's: the next synchronization sends it")
	# Whatever the server answers in between carries its own, older one.
	settings.update_from_dict({"education_method": 0, "last_modified": "2026-12-22T10:00:00"})
	assert_eq(int(settings.education_method), 1)
	assert_eq(settings.last_modified, "2026-12-22T10:00:01")
	UserDatabaseSynchronizer._mark_profile_sent({"user": {"education_method": 0}})
	assert_true(settings.education_method_to_send, "changed again since: still to send")
	UserDatabaseSynchronizer._mark_profile_sent({"user": {"education_method": 1}})
	settings.update_from_dict({"education_method": 0, "last_modified": "2026-12-22T11:00:00"})
	assert_eq(int(settings.education_method), 0, "sent: the server's counts again")
	assert_eq(settings.last_modified, "2026-12-22T11:00:00")
	_accept_warnings()


func test_a_change_becomes_the_account_s_identity_on_this_device() -> void:
	fake.answer = {"code": 200, "body": {"email": "teacher@example.org", "phone": "+33612345678",
			"display_phone": "+33 6 12 34 56 78", "last_modified": "2026-12-22T09:00:00"}}
	var card: IdentifierCard = _card()
	watch_signals(card)
	card._on_change_identifier_button_pressed()
	card.kind_toggle.selected = IdentifierCard.Kind.PHONE
	card.country_field.select_region("FR")
	_fill(card, "06 12 34 56 78", "06 12 34 56 78")
	await card._on_save_identifier_button_pressed()
	assert_eq(fake.sent.size(), 1)
	var settings: TeacherSettings = UserDataManager.teacher_settings
	assert_eq(settings.phone, "+33612345678", "as the server stores it")
	assert_eq(settings.email, "teacher@example.org")
	assert_eq(settings.last_modified, "2026-12-22T09:00:00")
	assert_eq(settings.account_id, 987650078, "the folder is the account's ID's, whatever the identifier")
	assert_eq(card.phone_label.text, tr("IDENTIFIER_CURRENT_PHONE").format({"phone": "+33 6 12 34 56 78"}))
	assert_false(card.form.visible)
	assert_eq(card.password_field.text, "", "the password is not kept")
	assert_true(card.result_label.visible)
	assert_signal_emitted(card, "identifier_changed")
	_accept_warnings()


func test_a_wrong_password_changes_nothing_and_keeps_the_session() -> void:
	fake.answer = {"code": 403, "body": {"error": "Wrong password", "error_code": "WRONG_PASSWORD"}}
	var card: IdentifierCard = _card()
	card._on_change_identifier_button_pressed()
	_fill(card, "new@example.org", "new@example.org", "wrong")
	await card._on_save_identifier_button_pressed()
	assert_eq(UserDataManager.teacher_settings.email, "teacher@example.org")
	assert_false(UserDataManager.teacher_settings.token.is_empty(), "a 403, not a 401: still signed in")
	assert_eq(card.error_label.text, tr("IDENTIFIER_WRONG_PASSWORD"))
	assert_true(card.form.visible, "the form stays, to try again")
	assert_eq(card.password_field.text, "")
	_accept_warnings()


func test_every_refusal_of_the_contract_is_worded() -> void:
	var email: IdentifierCard.Kind = IdentifierCard.Kind.EMAIL
	assert_eq(IdentifierCard.refusal(409, {"error_code": "IDENTIFIER_TAKEN", "field": "email"}, email),
			tr("USED_EMAIL_ADDRESS"))
	assert_eq(IdentifierCard.refusal(409, {"error_code": "IDENTIFIER_TAKEN", "field": "phone"}, email),
			tr("USED_PHONE_NUMBER"), "the field the server names")
	assert_eq(IdentifierCard.refusal(400, {"error_code": "INVALID_EMAIL"}, email), tr("EMAIL_INVALID"))
	assert_eq(IdentifierCard.refusal(400, {"error_code": "INVALID_PHONE"}, email), tr("PHONE_NUMBER_INVALID"))
	assert_eq(IdentifierCard.refusal(400, {"error_code": "PHONE_NOT_MOBILE"}, email), tr("PHONE_NOT_MOBILE"))
	assert_eq(IdentifierCard.refusal(400, {"error_code": "MISSING_PASSWORD"}, email), tr("IDENTIFIER_PASSWORD_REQUIRED"))
	assert_eq(IdentifierCard.refusal(400, {"error_code": "APP_VERSION_REQUIRED"}, email), tr("IDENTIFIER_UPDATE_REQUIRED"))
	assert_eq(IdentifierCard.refusal(429, {"error_code": "TOO_MANY_ATTEMPTS", "retry_after": 600}, email),
			tr("LOGIN_TOO_MANY_ATTEMPTS").format({"minutes": 10}), "counted with the sign-in's")
	assert_string_contains(IdentifierCard.refusal(429, {"error_code": "RATE_LIMITED", "retry_after": 3600}, email),
			tr("RESEARCH_WAIT_MINUTES").format({"minutes": 60}))
	assert_eq(IdentifierCard.refusal(0, {}, email), tr("RESEARCH_OFFLINE"))
	assert_eq(IdentifierCard.refusal(503, {"error_code": "TRY_LATER"}, email), tr("RESEARCH_TRY_LATER"))


func test_the_settings_and_the_research_home_carry_the_card() -> void:
	var settings_screen: Node = (load("res://sources/menus/settings/teacher_settings.tscn") as PackedScene).instantiate()
	autofree(settings_screen)
	assert_not_null(settings_screen.get_node_or_null("AccountOverlay/Page/Scroll/AccountSections/IdentifierCard"))
	var home: Node = (load(Research.HOME_SCENE_PATH) as PackedScene).instantiate()
	autofree(home)
	assert_not_null(home.get_node_or_null("%IdentifierCard"))
	assert_has(ServerManagerClass.RESEARCHER_ROUTES, "change_identifier")


func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["IDENTIFIER_TITLE", "IDENTIFIER_CURRENT_EMAIL", "IDENTIFIER_CURRENT_PHONE",
				"IDENTIFIER_NO_EMAIL", "IDENTIFIER_NO_PHONE", "IDENTIFIER_CHANGE", "IDENTIFIER_CHANGE_INFO",
				"IDENTIFIER_NEW_EMAIL", "IDENTIFIER_NEW_PHONE", "IDENTIFIER_CURRENT_PASSWORD",
				"IDENTIFIER_NEW_REQUIRED", "IDENTIFIER_PASSWORD_REQUIRED", "IDENTIFIER_WRONG_PASSWORD",
				"IDENTIFIER_CHANGE_LIMIT", "IDENTIFIER_UPDATE_REQUIRED", "IDENTIFIER_CHANGED"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
