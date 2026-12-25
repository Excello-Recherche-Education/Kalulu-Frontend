extends GutTest
## A forgotten password for an account by phone: a code by WhatsApp or SMS, then the
## code and a new password. What the screen says to each answer is checked without a
## server: none of it may tell whether the number has an account.

const PANEL: String = "res://sources/menus/welcome/phone_reset_panel.tscn"

var panel: PhoneResetPanel


func before_each() -> void:
	panel = (load(PANEL) as PackedScene).instantiate()
	add_child_autofree(panel)
	await get_tree().process_frame


func test_it_opens_on_the_request_for_a_code() -> void:
	panel.open_for(" 06 12 34 56 78 ", "FR")
	assert_eq(panel.phone, "06 12 34 56 78")
	assert_eq(panel.region, "FR")
	assert_true(panel.request_box.visible)
	assert_false(panel.code_box.visible)
	assert_eq(panel.channel, PhoneResetPanel.WHATSAPP, "WhatsApp first")


func test_once_a_code_is_asked_for_it_takes_the_code_and_the_password() -> void:
	panel.open_for("06 12 34 56 78", "FR")
	panel.channel = PhoneResetPanel.SMS
	panel._show_stage(PhoneResetPanel.Stage.CODE)
	assert_true(panel.code_box.visible)
	assert_false(panel.request_box.visible)
	assert_eq(panel.info_label.text, tr("RESET_CODE_SENT_INFO_SMS"))


func test_another_code_waits_for_the_server_s_delay() -> void:
	panel._start_resend_wait(60.0)
	assert_true(panel.resend_button.disabled)
	assert_string_contains(panel.resend_button.text, "60")
	panel._process(61.0)
	assert_false(panel.resend_button.disabled)
	assert_eq(panel.resend_button.text, tr("RESEND_CODE"))


func test_every_refusal_is_worded_without_a_word_about_the_account() -> void:
	assert_string_contains(PhoneResetPanel.message_for_request_failure(429, {"error_code": "RATE_LIMITED", "retry_after": 120}), "2")
	assert_eq(PhoneResetPanel.message_for_request_failure(503, {"error_code": "TRY_LATER", "reason": "budget"}), "RESET_CODE_TRY_LATER")
	assert_eq(PhoneResetPanel.message_for_request_failure(400, {"error_code": "CHANNEL_NOT_AVAILABLE"}), "RESET_CODE_SMS_NOT_AVAILABLE")
	assert_eq(PhoneResetPanel.message_for_request_failure(403, {"error_code": "ATTESTATION_FAILED"}), "RESET_CODE_TRY_AGAIN")
	assert_eq(PhoneResetPanel.message_for_request_failure(400, {"error_code": "PHONE_NOT_MOBILE"}), "PHONE_NOT_MOBILE")
	assert_eq(PhoneResetPanel.message_for_request_failure(0, {}), "LOGIN_NETWORK_ERROR")
	assert_eq(PhoneResetPanel.message_for_reset_failure(400, {"error_code": "INVALID_CODE"}), "RESET_CODE_INVALID",
			"a wrong code, an expired one and a number without an account read alike")
	assert_eq(PhoneResetPanel.message_for_reset_failure(400, {"error_code": "PASSWORD_TOO_SHORT"}), "PASSWORD_TOO_SHORT")
	assert_string_contains(PhoneResetPanel.message_for_reset_failure(429, {"error_code": "RATE_LIMITED", "retry_after": 3600}), "60")


func test_the_code_and_password_are_checked_before_anything_is_sent() -> void:
	assert_eq(PhoneResetPanel.check_new_password("12345", "a-long-password", "a-long-password"), "RESET_CODE_SIX_DIGITS")
	assert_eq(PhoneResetPanel.check_new_password("12a456", "a-long-password", "a-long-password"), "RESET_CODE_SIX_DIGITS")
	assert_eq(PhoneResetPanel.check_new_password("123456", "short", "short"), "PASSWORD_TOO_SHORT")
	assert_eq(PhoneResetPanel.check_new_password("123456", "a-long-password", "another-one"), "IDENTIFIERS_DO_NOT_MATCH")
	assert_eq(PhoneResetPanel.check_new_password(" 123456 ", "a-long-password", "a-long-password"), "")


func test_attestation_is_a_stub_that_sends_nothing() -> void:
	assert_false(AppAttestation.is_available(), "no native plugin yet: requests go without, under the strict limit")
	assert_eq(AppAttestation.request_token("anything"), "")
	assert_eq(AppAttestation.binding_for("c", "+33612345678"), "c|+33612345678".sha256_text())
	assert_eq(AppAttestation.binding_for("c", "+33612345678").length(), 64, "hex of a SHA-256")


func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["RESET_BY_CODE_TITLE", "RESET_CODE_REQUEST_INFO", "RESET_CODE_SENT_INFO_WHATSAPP",
				"RESET_CODE_SENT_INFO_SMS", "SEND_CODE_WHATSAPP", "SEND_CODE_SMS", "RESET_CODE", "NEW_PASSWORD",
				"CHANGE_PASSWORD", "RESEND_CODE", "RESEND_CODE_IN", "BACK_TO_LOGIN", "RESET_CODE_RATE_LIMITED",
				"RESET_CODE_TRY_LATER", "RESET_CODE_SMS_NOT_AVAILABLE", "RESET_CODE_TRY_AGAIN", "RESET_CODE_INVALID",
				"RESET_CODE_SIX_DIGITS", "PASSWORD_TOO_SHORT", "PASSWORD_CHANGED_SIGN_IN"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)
