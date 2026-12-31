extends GutTest
## A forgotten password: what each way back into an account shows, sends and says,
## against a stand-in for the server. No request leaves.

const PANEL: String = "res://sources/menus/welcome/password_reset_panel.tscn"
const PHONE: String = "06 12 34 56 78"
const PASSWORD: String = "a-long-password"
const CODE: String = "7K3M-9QXA-B2CD-4EFG"
const OPTIONS: Dictionary = {"code": 200, "body": {"whatsapp": {"url": "https://wa.me/33123456789?text=Bonjour"},
		"sms": true, "contact_email": "help@example.org"}}


## Answers the reset's requests, one answer after the other for each route, and keeps
## what was sent.
class FakeApi:
	extends RefCounted
	var sent: Array[Array] = []
	var answers: Dictionary = {}


	func _answer(route: String, arguments: Array) -> Dictionary:
		sent.append([route] + arguments)
		var waiting: Array = answers.get(route, [])
		return waiting.pop_front() if not waiting.is_empty() else {"code": 0, "body": {}}


	func reset_options(phone: String, region: String, language: String) -> Dictionary:
		return _answer("reset_options", [phone, region, language])


	func reset_password(mail: String) -> Dictionary:
		return _answer("reset_password", [mail])


	func request_reset_code(phone: String, region: String, request_id: String, _attestation: Dictionary) -> Dictionary:
		return _answer("request_reset_code", [phone, region, request_id])


	func reset_with_code(phone: String, region: String, request_id: String, code: String, password: String,
			replies: Dictionary) -> Dictionary:
		return _answer("reset_with_code", [phone, region, request_id, code, password, replies.duplicate()])


	func reset_with_recovery_code(identifier: String, region: String, code: String, password: String) -> Dictionary:
		return _answer("reset_with_recovery_code", [identifier, region, code, password])


	func login(identifier: String, password: String, region: String) -> Dictionary:
		return _answer("login", [identifier, password, region])


	func routes() -> Array:
		return sent.map(func(call: Array) -> String: return call[0])


var panel: PasswordResetPanel
var fake: FakeApi


func before_each() -> void:
	fake = FakeApi.new()
	AccountApi.override = fake
	panel = (load(PANEL) as PackedScene).instantiate()
	add_child_autofree(panel)
	watch_signals(panel)


func after_each() -> void:
	AccountApi.override = null


static func _refused(code: int, error_code: String, more: Dictionary = {}) -> Dictionary:
	var body: Dictionary = {"error_code": error_code}
	body.merge(more)
	return {"code": code, "body": body}


func _open_phone() -> void:
	fake.answers["reset_options"] = [OPTIONS]
	await panel.open_for(PHONE, "FR")


## As far as the code received by SMS, typed with a new password.
func _type_sms_code() -> void:
	await _open_phone()
	fake.answers["request_reset_code"] = [{"code": 200, "body": {"request_id": "r-1", "retry_after": 60}}]
	await panel.request_code()
	_type(" 123456 ")


func _type(code: String) -> void:
	panel.code_field.text = code
	panel.new_password_field.text = PASSWORD
	panel.confirm_password_field.text = PASSWORD


#region The ways offered

func test_a_number_is_offered_what_the_server_has_for_it() -> void:
	await _open_phone()
	assert_eq(fake.sent[0].slice(0, 3), ["reset_options", PHONE, "FR"])
	assert_false(panel.email_button.visible)
	assert_true(panel.recovery_button.visible)
	assert_true(panel.whatsapp_button.visible)
	assert_true(panel.sms_button.visible)
	assert_string_contains(panel.contact_label.text, "help@example.org")


func test_what_the_server_does_not_have_is_not_offered() -> void:
	fake.answers["reset_options"] = [{"code": 200, "body": {"whatsapp": null, "sms": false, "contact_email": "help@example.org"}}]
	await panel.open_for("+212612345678")
	assert_false(panel.whatsapp_button.visible)
	assert_false(panel.sms_button.visible)
	assert_true(panel.recovery_button.visible, "a recovery code needs nobody")
	assert_true(panel.contact_label.visible)


func test_only_a_web_link_is_handed_to_the_system() -> void:
	panel.identifier = PHONE
	panel.take_options({"whatsapp": {"url": "file:///etc/hosts"}})
	assert_eq(panel.whatsapp_url, "")
	assert_false(panel.whatsapp_button.visible)


func test_without_an_answer_the_recovery_code_is_still_there() -> void:
	await panel.open_for(PHONE, "FR")
	assert_eq(panel.error_label.text, "LOGIN_NETWORK_ERROR")
	assert_true(panel.recovery_button.visible)
	assert_false(panel.busy)


func test_an_address_is_offered_a_link_and_the_recovery_code() -> void:
	await panel.open_for("a@example.org")
	assert_eq(fake.sent, [] as Array[Array], "nothing to ask the server about an address")
	assert_true(panel.email_button.visible)
	assert_true(panel.recovery_button.visible)
	assert_false(panel.whatsapp_button.visible)
	assert_false(panel.sms_button.visible)


func test_the_link_is_sent_once() -> void:
	await panel.open_for("a@example.org")
	fake.answers["reset_password"] = [{"code": 500, "body": {}}, {"code": 200, "body": {}}]
	await panel._on_email_pressed()
	assert_eq(panel.error_label.text, "RESET_PASSWORD_FAILED")
	assert_false(panel.email_button.disabled, "a failure can be tried again")
	await panel._on_email_pressed()
	assert_eq(panel.info_label.text, "CHECK_YOUR_EMAIL")
	assert_true(panel.email_button.disabled)


func test_whatsapp_shows_the_link_as_a_code_to_scan() -> void:
	await _open_phone()
	panel.whatsapp_button.pressed.emit()
	assert_true(panel.whatsapp_box.visible)
	assert_false(panel.ways_box.visible)
	assert_eq(panel.qr_code.text, "https://wa.me/33123456789?text=Bonjour")
	panel.other_way_button.pressed.emit()
	assert_true(panel.ways_box.visible)

#endregion

#region The SMS code

func test_the_code_works_with_the_request_of_this_device() -> void:
	await _type_sms_code()
	assert_eq(panel.stage, PasswordResetPanel.Stage.SMS_CODE)
	fake.answers["reset_with_code"] = [{"code": 200, "body": {"ok": true, "recovery_code_ended": false}}]
	await panel._on_change_pressed()
	assert_eq(fake.sent.back(), ["reset_with_code", PHONE, "FR", "r-1", "123456", PASSWORD, {}])
	assert_signal_emitted_with_parameters(panel, "password_changed", ["PASSWORD_CHANGED_SIGN_IN"])


func test_another_way_and_back_finds_the_code_already_asked_for() -> void:
	await _type_sms_code()
	panel.other_way_button.pressed.emit()
	assert_eq(panel.stage, PasswordResetPanel.Stage.WAYS)
	panel.sms_button.pressed.emit()
	assert_eq(panel.stage, PasswordResetPanel.Stage.SMS_CODE)
	assert_eq(fake.routes().count("request_reset_code"), 1, "no other message, and no refusal")
	assert_true(panel.resend_button.visible, "a new one is asked for from there")


func test_asked_again_it_is_the_same_request() -> void:
	await _type_sms_code()
	assert_true(panel.resend_button.disabled)
	assert_string_contains(panel.resend_button.text, "60")
	panel._process(61.0)
	assert_false(panel.resend_button.disabled)
	fake.answers["request_reset_code"] = [{"code": 200, "body": {"request_id": "r-1", "retry_after": 60}}]
	await panel.request_code()
	assert_eq(fake.sent.back(), ["request_reset_code", PHONE, "FR", "r-1"])


func test_after_five_wrong_codes_a_new_one_is_asked_for() -> void:
	await _type_sms_code()
	for attempt: int in PasswordResetPanel.CODE_TRIES:
		assert_eq(panel.request_id, "r-1", "try %d" % attempt)
		fake.answers["reset_with_code"] = [_refused(400, "INVALID_CODE")]
		await panel._on_change_pressed()
		assert_eq(panel.error_label.text, "RESET_CODE_INVALID")
	assert_eq(panel.request_id, "")


func test_without_a_code_the_screen_says_what_may_be_wrong() -> void:
	await _type_sms_code()
	assert_false(panel.hint_label.visible)
	panel._process(PasswordResetPanel.HINT_SECONDS + 1.0)
	assert_true(panel.hint_label.visible)


func test_a_recovery_code_that_ended_is_said() -> void:
	await _type_sms_code()
	fake.answers["reset_with_code"] = [{"code": 200, "body": {"ok": true, "recovery_code_ended": true}}]
	await panel._on_change_pressed()
	assert_signal_emitted_with_parameters(panel, "password_changed", ["PASSWORD_CHANGED_NO_RECOVERY_CODE"])


func test_a_refused_sms_leaves_the_other_ways() -> void:
	await _open_phone()
	fake.answers["request_reset_code"] = [_refused(400, "SMS_NOT_AVAILABLE")]
	await panel.request_code()
	assert_eq(panel.stage, PasswordResetPanel.Stage.WAYS)
	assert_true(panel.sms_button.disabled)
	assert_false(panel.recovery_button.disabled)

#endregion

#region The questions

func test_the_questions_are_asked_one_at_a_time_and_sent_with_the_code() -> void:
	await _type_sms_code()
	fake.answers["reset_with_code"] = [_refused(403, "STUDENT_NAME_REQUIRED"),
			_refused(403, "WRONG_STUDENT_NAME", {"tries_left": 2}),
			_refused(403, "EMAIL_TO_CONFIRM", {"email": "c•••@e•••.org"}),
			{"code": 200, "body": {"ok": true}}]
	await panel._on_change_pressed()
	assert_true(panel.name_box.visible)
	assert_false(panel.code_box.visible)

	await panel._on_name_pressed()
	assert_eq(fake.sent.filter(func(call: Array) -> bool: return call[0] == "reset_with_code").size(), 1, "nothing typed, nothing sent")

	panel.name_field.text = " Lea "
	await panel._on_name_pressed()
	assert_eq((fake.sent.back() as Array).back(), {"student_name": "Lea"})
	assert_string_contains(panel.error_label.text, "2")

	panel.name_field.text = "Léa"
	await panel._on_name_pressed()
	assert_true(panel.email_box.visible)
	assert_string_contains(panel.info_label.text, "c•••@e•••.org")

	panel.remove_email_button.pressed.emit()
	await get_tree().process_frame
	assert_eq(fake.sent.back(), ["reset_with_code", PHONE, "FR", "r-1", "123456", PASSWORD,
			{"student_name": "Léa", "keep_email": false}])
	assert_signal_emitted(panel, "password_changed")


func test_a_wrong_name_is_not_sent_again_with_the_next_code() -> void:
	await _type_sms_code()
	fake.answers["reset_with_code"] = [_refused(403, "WRONG_STUDENT_NAME", {"tries_left": 2}),
			_refused(400, "INVALID_CODE"), _refused(403, "STUDENT_NAME_REQUIRED")]
	panel.answers["student_name"] = "Tom"
	await panel._on_change_pressed()
	assert_eq(panel.answers, {})
	await panel._on_change_pressed()
	await panel._on_change_pressed()
	assert_eq((fake.sent.back() as Array).back(), {}, "each name sent uses up one of three tries")
	panel.answers = {"student_name": "Léa", "keep_email": false}
	fake.answers["request_reset_code"] = [{"code": 200, "body": {"request_id": "r-2"}}]
	await panel.request_code()
	assert_eq(panel.answers, {}, "another code, the questions again")


func test_wrong_tries_are_counted_for_each_code() -> void:
	await _type_sms_code()
	panel.wrong_codes = 3
	fake.answers["request_reset_code"] = [{"code": 200, "body": {"request_id": panel.request_id}},
			{"code": 200, "body": {"request_id": "r-2"}}]
	await panel.request_code()
	assert_eq(panel.wrong_codes, 3, "the same code, sent again")
	await panel.request_code()
	assert_eq(panel.wrong_codes, 0)


func test_no_more_tries_says_whom_to_write_to() -> void:
	await _type_sms_code()
	fake.answers["reset_with_code"] = [_refused(403, "STUDENT_NAME_LOCKED", {"contact_email": "person@example.org"})]
	await panel._on_change_pressed()
	assert_true(panel.name_button.disabled)
	assert_string_contains(panel.error_label.text, "person@example.org")
	await _open_phone()
	assert_false(panel.name_button.disabled, "another account starts afresh")

#endregion

#region The recovery code

func test_a_recovery_code_gives_the_next_one() -> void:
	await panel.open_for("a@example.org")
	panel.recovery_button.pressed.emit()
	assert_false(panel.resend_button.visible)
	_type("7k3m 9qxa b2cd 4efg")
	fake.answers["reset_with_recovery_code"] = [{"code": 200, "body": {"ok": true, "recovery_code": CODE}}]
	await panel._on_change_pressed()
	assert_eq(fake.sent.back(), ["reset_with_recovery_code", "a@example.org", "", "7K3M9QXAB2CD4EFG", PASSWORD])
	assert_eq(panel.next_code_view.code_label.text, CODE)
	assert_false(panel.back_button.visible, "not before it is written down")
	assert_signal_not_emitted(panel, "password_changed")
	panel.next_code_view.kept_button.pressed.emit()
	assert_eq(panel.next_code_view.code_label.text, "")
	assert_signal_emitted_with_parameters(panel, "password_changed", ["PASSWORD_CHANGED_SIGN_IN"])


func test_a_lost_answer_is_settled_by_signing_in() -> void:
	await panel.open_for("a@example.org")
	panel.recovery_button.pressed.emit()
	_type(CODE)
	fake.answers["login"] = [{"code": 200, "body": {}}]
	await panel._on_change_pressed()
	assert_eq(fake.sent.back(), ["login", "a@example.org", PASSWORD, ""])
	assert_signal_emitted_with_parameters(panel, "password_changed", ["PASSWORD_CHANGED_NO_RECOVERY_CODE"])


func test_a_lost_request_is_a_network_error() -> void:
	await panel.open_for("a@example.org")
	panel.recovery_button.pressed.emit()
	_type(CODE)
	fake.answers["login"] = [_refused(401, "INVALID_CREDENTIALS")]
	await panel._on_change_pressed()
	assert_signal_not_emitted(panel, "password_changed")
	assert_eq(panel.error_label.text, "LOGIN_NETWORK_ERROR")


func test_a_wrong_recovery_code_does_not_try_to_sign_in() -> void:
	await panel.open_for("a@example.org")
	panel.recovery_button.pressed.emit()
	_type(CODE)
	fake.answers["reset_with_recovery_code"] = [_refused(400, "INVALID_RECOVERY_CODE")]
	await panel._on_change_pressed()
	assert_eq(panel.error_label.text, "RECOVERY_CODE_INVALID")
	assert_does_not_have(fake.routes(), "login")

#endregion

#region What is said and checked

func test_every_refusal_is_worded_without_a_word_about_the_account() -> void:
	var asked: Callable = PasswordResetPanel.message_for_request_failure
	assert_string_contains(asked.call(429, {"error_code": "RATE_LIMITED", "scope": "address", "retry_after": 120}) as String, "2")
	assert_eq(asked.call(429, {"error_code": "RATE_LIMITED", "scope": "number", "retry_after": 9000}), "RESET_CODE_NUMBER_LIMIT")
	assert_eq(asked.call(503, {"error_code": "TRY_LATER", "reason": "budget"}), "RESET_CODE_TRY_LATER")
	assert_eq(asked.call(400, {"error_code": "SMS_NOT_AVAILABLE"}), "RESET_CODE_SMS_NOT_AVAILABLE")
	assert_eq(asked.call(403, {"error_code": "ATTESTATION_FAILED"}), "RESET_CODE_TRY_AGAIN")
	assert_eq(asked.call(400, {"error_code": "PHONE_NOT_MOBILE"}), "PHONE_NOT_MOBILE")
	assert_eq(asked.call(0, {}), "LOGIN_NETWORK_ERROR")
	var changed: Callable = PasswordResetPanel.message_for_reset_failure
	assert_eq(changed.call(400, {"error_code": "INVALID_CODE"}), "RESET_CODE_INVALID",
			"a wrong code, an expired one and a number without an account read alike")
	assert_eq(changed.call(400, {"error_code": "PASSWORD_TOO_SHORT"}), "PASSWORD_TOO_SHORT")
	assert_string_contains(changed.call(429, {"error_code": "RATE_LIMITED", "retry_after": 3600}) as String, "60")


func test_the_code_and_password_are_checked_before_anything_is_sent() -> void:
	assert_eq(PasswordResetPanel.check_new_password("12345", PASSWORD, PASSWORD), "RESET_CODE_SIX_DIGITS")
	assert_eq(PasswordResetPanel.check_new_password("12a456", PASSWORD, PASSWORD), "RESET_CODE_SIX_DIGITS")
	assert_eq(PasswordResetPanel.check_new_password("123456", "short", "short"), "PASSWORD_TOO_SHORT")
	assert_eq(PasswordResetPanel.check_new_password("123456", PASSWORD, "another-one"), "IDENTIFIERS_DO_NOT_MATCH")
	assert_eq(PasswordResetPanel.check_new_password(" 123456 ", PASSWORD, PASSWORD), "")
	assert_eq(PasswordResetPanel.check_new_password("123456", PASSWORD, PASSWORD, true), "RECOVERY_CODE_SIXTEEN")
	assert_eq(PasswordResetPanel.check_new_password(CODE.to_lower(), PASSWORD, PASSWORD, true), "")


func test_a_recovery_code_is_read_however_it_is_written() -> void:
	assert_eq(RecoveryCode.bare(" 7k3m-9qxa b2cd4efg "), "7K3M9QXAB2CD4EFG")
	assert_true(RecoveryCode.is_well_formed("OIL0-1234-5678-9ABC"), "O, I and L are read as 0, 1 and 1 by the server")
	assert_false(RecoveryCode.is_well_formed("7K3M-9QXA-B2CD-4EF"))
	assert_false(RecoveryCode.is_well_formed("7K3M-9QXA-B2CD-4EF!"))


func test_attestation_is_a_stub_that_sends_nothing() -> void:
	assert_false(AppAttestation.is_available(), "no native plugin yet: requests go without, under the strict limit")
	assert_eq(AppAttestation.request_token("anything"), "")
	assert_eq(AppAttestation.binding_for("c", "+33612345678"), "c|+33612345678".sha256_text())
	assert_eq(AppAttestation.binding_for("c", "+33612345678").length(), 64, "hex of a SHA-256")


func test_the_routes_need_no_session_and_are_open_to_guests() -> void:
	for route: String in ["reset_options", "request_reset_code", "reset_with_code", "reset_with_recovery_code"]:
		assert_has(ServerManagerClass.SESSION_FREE_ROUTES, route)
		assert_has(ServerManagerClass.GUEST_ROUTES, route)
		assert_has(ServerManagerClass.RESEARCHER_ROUTES, route)


func test_the_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["RESET_BY_CODE_TITLE", "RESET_WAYS_INFO_PHONE", "RESET_WAYS_INFO_EMAIL", "RESET_WAY_EMAIL",
				"RESET_WAY_RECOVERY", "RESET_WAY_WHATSAPP", "RESET_WAY_SMS", "RESET_CONTACT", "RESET_WHATSAPP_INFO",
				"RESET_OPEN_WHATSAPP", "RESET_RECOVERY_INFO", "RESET_NO_CODE_HINT", "RESET_CODE_SENT_INFO_SMS", "RESET_CODE",
				"NEW_PASSWORD", "CHANGE_PASSWORD", "RESEND_CODE", "RESEND_CODE_IN", "BACK_TO_LOGIN", "RESET_CODE_RATE_LIMITED",
				"RESET_CODE_NUMBER_LIMIT", "RESET_CODE_TRY_LATER", "RESET_CODE_SMS_NOT_AVAILABLE", "RESET_CODE_TRY_AGAIN",
				"RESET_CODE_INVALID", "RESET_CODE_SIX_DIGITS", "RESET_TRIES_LIMITED", "RESET_STUDENT_NAME",
				"RESET_STUDENT_NAME_INFO", "RESET_WRONG_STUDENT_NAME", "RESET_STUDENT_NAME_LOCKED", "RESET_EMAIL_CHECK_INFO",
				"RESET_EMAIL_MINE", "RESET_EMAIL_NOT_MINE", "RESET_OTHER_WAY", "RESET_NEXT_CODE_INFO", "RECOVERY_CODE",
				"RECOVERY_CODE_YOURS", "RECOVERY_CODE_KEEP_INFO", "RECOVERY_CODE_KEPT", "RECOVERY_CODE_INVALID",
				"RECOVERY_CODE_SIXTEEN", "PASSWORD_TOO_SHORT", "PASSWORD_CHANGED_SIGN_IN", "PASSWORD_CHANGED_NO_RECOVERY_CODE"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)

#endregion
