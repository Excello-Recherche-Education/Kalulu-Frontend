extends GutTest
## Accounts with a phone number open only when the server says so (`phone_accounts` in
## /health): until then the registration and the change of identifier offer the email
## alone, and an account that already has a phone still shows it.
##
## No request leaves: the screens talk to a stand-in (AccountApi.override).

const CREDENTIALS_STEP: String = "res://sources/menus/register/steps/credentials_step.tscn"
const CARD_SCENE: String = "res://sources/menus/account/identifier_card.tscn"


## Answers whether phone accounts are open, at once or, with `late`, when told to.
class FakeApi:
	extends RefCounted
	signal answered()
	var open: bool = false
	var late: bool = false
	var asked: int = 0


	func phone_accounts_open() -> bool:
		asked += 1
		if late:
			await answered
		return open


var fake: FakeApi
var _saved_settings: TeacherSettings


func before_each() -> void:
	fake = FakeApi.new()
	AccountApi.override = fake
	_saved_settings = UserDataManager.teacher_settings
	UserDataManager.teacher_settings = _account("teacher@example.org", "")


func after_each() -> void:
	AccountApi.override = null
	UserDataManager.teacher_settings = _saved_settings


## In memory only: nothing here saves it.
static func _account(email: String, phone: String) -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = email
	settings.phone = phone
	return settings


func _step(settings: TeacherSettings = TeacherSettings.new()) -> CredentialsStep:
	var step: CredentialsStep = (load(CREDENTIALS_STEP) as PackedScene).instantiate()
	step.data = settings
	add_child_autofree(step)
	step.on_enter()
	return step


func _card() -> IdentifierCard:
	var card: IdentifierCard = (load(CARD_SCENE) as PackedScene).instantiate()
	add_child_autofree(card)
	return card


#region What the server says

func test_only_true_opens_phone_accounts() -> void:
	var ok: int = HTTPRequest.RESULT_SUCCESS
	assert_true(ServerManagerClass.says_phone_accounts_open(ok, 200, '{"status": "ok", "phone_accounts": true}'))
	for body: String in ['{"status": "ok", "phone_accounts": false}', '{"status": "ok"}', '{"phone_accounts": "true"}',
			'{"phone_accounts": 1}', '{"phone_accounts": null}', '[true]', '<html>blocked</html>', '']:
		assert_false(ServerManagerClass.says_phone_accounts_open(ok, 200, body), body)
	assert_false(ServerManagerClass.says_phone_accounts_open(ok, 503, '{"phone_accounts": true}'))
	assert_false(ServerManagerClass.says_phone_accounts_open(HTTPRequest.RESULT_CANT_CONNECT, 0, ''), "unreachable")

#endregion

#region Registration

func test_the_registration_asks_for_an_email_alone_while_closed() -> void:
	var step: CredentialsStep = _step()
	assert_eq(fake.asked, 1, "asked as the step opens")
	assert_false(step.kind_toggle.visible)
	assert_eq(step.current_kind(), CredentialsStep.Kind.EMAIL)


func test_the_registration_offers_the_phone_once_open() -> void:
	fake.open = true
	assert_true(_step().kind_toggle.visible)


func test_a_late_answer_leaves_what_is_typed() -> void:
	fake.open = true
	fake.late = true
	var step: CredentialsStep = _step()
	assert_false(step.kind_toggle.visible, "the step does not wait")
	step.identifier_field.text = "teacher@exam"
	fake.answered.emit()
	assert_true(step.kind_toggle.visible)
	assert_eq(step.current_kind(), CredentialsStep.Kind.EMAIL)
	assert_eq(step.identifier_field.text, "teacher@exam")


func test_a_phone_already_chosen_can_be_left_for_an_email() -> void:
	# Back from a refusal: accounts closed after the number was typed.
	var settings: TeacherSettings = _account("", "+33612345678")
	settings.phone_region = "FR"
	var step: CredentialsStep = _step(settings)
	assert_eq(step.current_kind(), CredentialsStep.Kind.PHONE, "not switched under the reader")
	assert_eq(step.identifier_field.text, "+33612345678")
	assert_true(step.kind_toggle.visible)


func test_an_answer_after_the_step_is_gone_does_nothing() -> void:
	fake.late = true
	var left: CredentialsStep = _step()
	remove_child(left)
	var freed: CredentialsStep = (load(CREDENTIALS_STEP) as PackedScene).instantiate()
	freed.data = TeacherSettings.new()
	add_child(freed)
	freed.on_enter()
	freed.free()
	fake.open = true
	fake.answered.emit()
	assert_false(left.kind_toggle.visible)
	add_child(left)


func test_the_refusal_is_worded_at_registration() -> void:
	var body: Dictionary = {"error": "Phone accounts are not open", "error_code": "PHONE_ACCOUNTS_CLOSED"}
	assert_eq(RegisterWizard.registration_refusal(403, body, true), tr("PHONE_ACCOUNTS_CLOSED"))

#endregion

#region The change of identifier

func test_the_card_speaks_of_the_email_alone_while_closed() -> void:
	var card: IdentifierCard = _card()
	assert_false(card.phone_label.visible, "no number, and none can be given")
	assert_eq(card.change_button.text, "IDENTIFIER_CHANGE_EMAIL")
	card._on_change_identifier_button_pressed()
	assert_false(card.kind_toggle.visible)
	assert_eq(card.form_info_label.text, "IDENTIFIER_CHANGE_EMAIL_INFO")
	assert_eq(card.form_problem(), "IDENTIFIER_NEW_EMAIL_REQUIRED")


func test_a_phone_account_still_shows_its_number_and_can_take_an_email() -> void:
	UserDataManager.teacher_settings = _account("", "+33612345678")
	var card: IdentifierCard = _card()
	assert_true(card.phone_label.visible)
	assert_string_contains(card.phone_label.text, "+33612345678")
	card._on_change_identifier_button_pressed()
	assert_eq(card.current_kind(), IdentifierCard.Kind.EMAIL, "the only one that can be given")
	assert_false(card.kind_toggle.visible)


func test_the_card_offers_the_phone_once_open() -> void:
	fake.open = true
	var card: IdentifierCard = _card()
	assert_true(card.phone_label.visible)
	assert_eq(card.change_button.text, "IDENTIFIER_CHANGE")
	card._on_change_identifier_button_pressed()
	assert_true(card.kind_toggle.visible)


func test_a_late_answer_leaves_the_card_s_form() -> void:
	fake.open = true
	fake.late = true
	var card: IdentifierCard = _card()
	card._on_change_identifier_button_pressed()
	card.new_field.text = "new@exam"
	fake.answered.emit()
	assert_true(card.kind_toggle.visible)
	assert_eq(card.current_kind(), IdentifierCard.Kind.EMAIL)
	assert_eq(card.new_field.text, "new@exam")


func test_a_phone_being_typed_survives_the_server_closing() -> void:
	fake.open = true
	var card: IdentifierCard = _card()
	card._on_change_identifier_button_pressed()
	card.kind_toggle.selected = IdentifierCard.Kind.PHONE
	card.new_field.text = "06 12"
	fake.open = false
	card.hide()
	card.show()
	assert_eq(card.current_kind(), IdentifierCard.Kind.PHONE)
	assert_eq(card.new_field.text, "06 12")
	assert_true(card.kind_toggle.visible, "to go back to the email")


func test_the_card_asks_when_its_page_opens() -> void:
	var page: Control = Control.new()
	add_child_autofree(page)
	page.hide()
	var card: IdentifierCard = (load(CARD_SCENE) as PackedScene).instantiate()
	page.add_child(card)
	assert_eq(fake.asked, 0, "behind a closed page")
	page.show()
	assert_eq(fake.asked, 1)


func test_the_refusal_is_worded_on_the_card() -> void:
	assert_eq(IdentifierCard.refusal(403, {"error_code": "PHONE_ACCOUNTS_CLOSED"}, IdentifierCard.Kind.PHONE),
			tr("PHONE_ACCOUNTS_CLOSED"))

#endregion

func test_the_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["PHONE_ACCOUNTS_CLOSED", "IDENTIFIER_CHANGE_EMAIL", "IDENTIFIER_CHANGE_EMAIL_INFO",
				"IDENTIFIER_NEW_EMAIL_REQUIRED"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)
