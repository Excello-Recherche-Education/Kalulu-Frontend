extends GutTest
## An account by email or by phone: the light checks the app makes before the server
## decides, the registration's identifier step, and what is sent and kept.

const CREDENTIALS_STEP: String = "res://sources/menus/register/steps/credentials_step.tscn"


## Phone accounts are open here; test_phone_accounts_switch.gd is about when they are not.
class FakeApi:
	extends RefCounted


	func phone_accounts_open() -> bool:
		return true


func before_each() -> void:
	AccountApi.override = FakeApi.new()


func after_each() -> void:
	AccountApi.override = null


func test_a_number_is_plausible_by_its_shape_only() -> void:
	for good: String in ["06 12 34 56 78", "+33 6 12 34 56 78", "+54 9 11 2345-6789", "(011) 4567.8901"]:
		assert_true(PhoneNumbers.is_plausible(good), good)
	for bad: String in ["", "12345", "06 12 34 56 78 aa", "6+33612345678", "1234567890123456"]:
		assert_false(PhoneNumbers.is_plausible(bad), bad)


func test_a_number_without_its_plus_needs_a_country() -> void:
	assert_true(PhoneNumbers.needs_region("06 12 34 56 78"))
	assert_false(PhoneNumbers.needs_region(" +33612345678"))
	assert_true(PhoneNumbers.looks_like_phone("06 12 34 56 78"))
	assert_false(PhoneNumbers.looks_like_phone("teacher@example.org"))


func test_two_typings_of_a_number_match_whatever_their_spaces() -> void:
	assert_true(PhoneNumbers.same_number("06 12 34 56 78", "0612345678"))
	assert_false(PhoneNumbers.same_number("06 12 34 56 78", "06 12 34 56 79"))
	assert_false(PhoneNumbers.same_number("+33612345678", "33612345678"), "a + is not a separator")


func test_the_country_list_starts_on_the_interface_s() -> void:
	assert_eq(PhoneNumbers.default_region_for("pt_BR"), "BR")
	assert_eq(PhoneNumbers.default_region_for("fr_FR"), "FR")
	assert_eq(PhoneNumbers.default_region_for("es_DO"), "DO")
	assert_eq(PhoneNumbers.default_region_for("fr"), PhoneNumbers.OTHER_REGION)
	var regions: Array[String] = []
	for country: Array in PhoneNumbers.COUNTRIES:
		assert_false(country[0] in regions, "%s is listed once" % country[0])
		regions.append(country[0])
		assert_true((country[2] as String).is_valid_int(), "%s has a calling code" % country[0])


func test_the_country_field_offers_every_country_then_other() -> void:
	var field: PhoneCountryField = PhoneCountryField.new()
	add_child_autofree(field)
	assert_eq(field.item_count, PhoneNumbers.COUNTRIES.size() + 1)
	field.select_region("AR")
	assert_eq(field.get_region(), "AR")
	field.select_region("ZZ")
	assert_eq(field.get_region(), PhoneNumbers.OTHER_REGION, "a country not on the list is Other")


func test_the_identifier_rule_checks_the_kind_asked_for() -> void:
	var rule: IdentifierRule = IdentifierRule.new()
	var control: LineEdit = autofree(LineEdit.new())
	assert_true(rule.apply(control, "teacher@example.org").passed)
	assert_true(rule.apply(control, "06 12 34 56 78").passed)
	assert_false(rule.apply(control, "teacher").passed)
	rule.mode = IdentifierRule.Mode.EMAIL
	assert_false(rule.apply(control, "06 12 34 56 78").passed)
	assert_eq(rule.apply(control, "06 12").message, "EMAIL_INVALID")
	rule.mode = IdentifierRule.Mode.PHONE
	assert_false(rule.apply(control, "teacher@example.org").passed)
	assert_true(rule.apply(control, "").passed, "an empty field is RequiredRule's to report")


func test_the_identifier_is_typed_twice_alike() -> void:
	var step: CredentialsStep = (load(CREDENTIALS_STEP) as PackedScene).instantiate()
	add_child_autofree(step)
	await get_tree().process_frame
	step.identifier_field.text = "teacher@example.org"
	step.identifier_confirm_field.text = "Teacher@Example.org "
	assert_true(step.form_validator.validate(), "an email whatever its case")
	step.identifier_confirm_field.text = "teacher@example.com"
	assert_false(step.form_validator.validate())
	step._show_kind(CredentialsStep.Kind.PHONE)
	step.identifier_field.text = "06 12 34 56 78"
	step.identifier_confirm_field.text = "0612345678"
	assert_true(step.form_validator.validate(), "a number whatever its spaces")
	step.identifier_confirm_field.text = "0612345679"
	assert_false(step.form_validator.validate())
	_accept_warnings()


func test_choosing_a_phone_shows_the_country_and_a_phone_keyboard() -> void:
	var step: CredentialsStep = (load(CREDENTIALS_STEP) as PackedScene).instantiate()
	add_child_autofree(step)
	await get_tree().process_frame
	step.data = TeacherSettings.new()
	step.on_enter()
	assert_false(step.country_field.visible, "an email first")
	step.kind_toggle.selected = CredentialsStep.Kind.PHONE
	assert_true(step.country_field.visible)
	assert_eq(step.identifier_field.placeholder_text, "PHONE_NUMBER")
	assert_eq(step.identifier_field.virtual_keyboard_type, LineEdit.KEYBOARD_TYPE_PHONE)
	step.country_field.select_region("FR")
	assert_eq(step.region_for("06 12 34 56 78"), "FR")
	assert_eq(step.region_for("+33 6 12 34 56 78"), "", "the number carries its own")


func test_coming_back_to_the_step_finds_the_phone_typed() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings.phone = "+5491123456789"
	settings.phone_region = "AR"
	var step: CredentialsStep = (load(CREDENTIALS_STEP) as PackedScene).instantiate()
	step.data = settings
	add_child_autofree(step)
	await get_tree().process_frame
	step.on_enter()
	assert_eq(step.current_kind(), CredentialsStep.Kind.PHONE)
	assert_eq(step.identifier_field.text, "+5491123456789")
	assert_eq(step.identifier_confirm_field.text, "+5491123456789")
	assert_eq(step.country_field.get_region(), "AR")


func test_the_server_s_refusals_are_shown_by_their_code() -> void:
	assert_eq(CredentialsStep.message_for_refusal({"error_code": "PHONE_NOT_MOBILE"}, CredentialsStep.Kind.PHONE), "PHONE_NOT_MOBILE")
	assert_eq(CredentialsStep.message_for_refusal({"error_code": "INVALID_PHONE"}, CredentialsStep.Kind.PHONE), "PHONE_NUMBER_INVALID")
	assert_eq(CredentialsStep.message_for_refusal({"error_code": "INVALID_EMAIL"}, CredentialsStep.Kind.EMAIL), "EMAIL_INVALID")


func test_a_registration_sends_the_identifier_it_has() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings.phone = "+33612345678"
	settings.phone_region = "FR"
	var payload: Dictionary = settings.to_dict()
	assert_false(payload.has("email"), "a phone account sends no email")
	assert_eq(payload.phone, "+33612345678")
	assert_eq(payload.phone_region, "FR")
	settings.phone = ""
	settings.email = "teacher@example.org"
	payload = settings.to_dict()
	assert_eq(payload.email, "teacher@example.org")
	assert_false(payload.has("phone"))


func test_an_answer_with_no_email_leaves_none() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings.update_from_dict({"email": null, "phone": "+33612345678", "ID": 817, "students": {}})
	assert_eq(settings.email, "")
	assert_eq(settings.phone, "+33612345678")
	assert_eq(settings.account_id, 817)
	assert_eq(settings.identifier(), "+33612345678")


func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["EMAIL_OR_PHONE", "PHONE", "PHONE_NUMBER", "CONFIRM_PHONE_NUMBER", "CONFIRM_EMAIL",
				"PHONE_COUNTRY_OTHER", "IDENTIFIER_INVALID", "EMAIL_INVALID", "PHONE_NUMBER_INVALID",
				"PHONE_NEEDS_COUNTRY_CODE", "PHONE_NOT_MOBILE", "USED_PHONE_NUMBER", "IDENTIFIERS_DO_NOT_MATCH",
				"IDENTIFIER_CHECK_RATE_LIMITED", "SUMMARY_PHONE", "LOGIN_INVALID_CREDENTIALS",
				"LOGIN_TOO_MANY_ATTEMPTS", "PASSWORD_PROMPT", "EMAIL_SHORT"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
