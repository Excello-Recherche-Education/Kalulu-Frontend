extends GutTest
## The recovery code, made on the account's page with the password asked again, and at
## the end of registration: shown once, and kept nowhere.
##
## No request leaves: the screens talk to a stand-in (AccountApi.override).

const CARD_SCENE: String = "res://sources/menus/account/recovery_code_card.tscn"
const CODE: String = "7K3M-9QXA-B2CD-4EFG"


class FakeApi:
	extends RefCounted
	var passwords: Array[String] = []
	var status: Dictionary = {"code": 200, "body": {"exists": false, "created_at": null}}
	var made: Dictionary = {"code": 200, "body": {"recovery_code": CODE, "replaced": false}}
	## Called before the answer is given, for what happens meanwhile.
	var meanwhile: Callable = Callable()


	func recovery_code_status() -> Dictionary:
		return status


	func make_recovery_code(password: String) -> Dictionary:
		passwords.append(password)
		if meanwhile.is_valid():
			meanwhile.call()
		return made


var fake: FakeApi


func before_each() -> void:
	fake = FakeApi.new()
	AccountApi.override = fake


func after_each() -> void:
	AccountApi.override = null


func _card() -> RecoveryCodeCard:
	var card: RecoveryCodeCard = (load(CARD_SCENE) as PackedScene).instantiate()
	add_child_autofree(card)
	return card


func test_the_card_says_whether_there_is_a_code() -> void:
	var card: RecoveryCodeCard = _card()
	assert_false(card.status_label.visible, "nothing is said before the server answered")
	await card.refresh()
	assert_eq(card.status_label.text, tr("RECOVERY_CODE_NONE"))
	assert_eq(card.create_button.text, "RECOVERY_CODE_CREATE")
	fake.status = {"code": 200, "body": {"exists": true, "created_at": "2026-12-26T10:00:00"}}
	await card.refresh()
	assert_string_contains(card.status_label.text, "26")
	assert_eq(card.create_button.text, "RECOVERY_CODE_REPLACE")
	fake.status = {"code": 0, "body": {}}
	await card.refresh()
	assert_false(card.status_label.visible, "nor when it could not be read")


func test_a_code_takes_the_password_and_is_shown_once() -> void:
	var card: RecoveryCodeCard = _card()
	card.create_button.pressed.emit()
	assert_true(card.form.visible)
	await card._on_confirm_pressed()
	assert_eq(fake.passwords, [] as Array[String], "no password, no request")
	card.password_field.text = "a-password"
	await card._on_confirm_pressed()
	assert_eq(fake.passwords, ["a-password"] as Array[String])
	assert_true(card.code_view.visible)
	assert_eq(card.code_view.code_label.text, CODE)
	assert_false(card.form.visible)
	assert_eq(card.password_field.text, "")
	assert_true(card.has_code)
	assert_false(card.status_label.visible, "how to replace a lost code is for later")
	card.code_view.kept_button.pressed.emit()
	assert_false(card.code_view.visible)
	assert_eq(card.code_view.code_label.text, "")
	assert_true(card.create_button.visible)
	assert_true(card.status_label.visible)


func test_a_wrong_password_is_said_and_asked_again() -> void:
	var card: RecoveryCodeCard = _card()
	card.create_button.pressed.emit()
	card.password_field.text = "not-it"
	fake.made = {"code": 403, "body": {"error_code": "WRONG_PASSWORD"}}
	await card._on_confirm_pressed()
	assert_eq(card.error_label.text, tr("IDENTIFIER_WRONG_PASSWORD"))
	assert_true(card.form.visible)
	assert_false(card.confirm_button.disabled)
	assert_string_contains(RecoveryCodeCard.refusal(429, {"error_code": "TOO_MANY_ATTEMPTS", "retry_after": 600}), "10")


func test_closing_the_page_leaves_nothing_behind() -> void:
	var card: RecoveryCodeCard = _card()
	card.create_button.pressed.emit()
	card.password_field.text = "a-password"
	fake.meanwhile = card.close
	await card._on_confirm_pressed()
	assert_false(card.code_view.visible, "a code that comes after the page closed is not shown")
	assert_eq(card.password_field.text, "")
	card.code_view.show_code(CODE)
	card.close()
	assert_eq(card.code_view.code_label.text, "")


func test_registration_shows_the_first_code_and_waits() -> void:
	var screen: Control = Control.new()
	add_child_autofree(screen)
	var done: Array[bool] = []
	var offer: Callable = func() -> void:
		await RecoveryCodeScreen.offer_over(screen, "a-password")
		done.append(true)
	offer.call()
	await get_tree().process_frame
	assert_eq(fake.passwords, ["a-password"] as Array[String])
	assert_eq(screen.get_child_count(), 1)
	var shown: RecoveryCodeScreen = screen.get_child(0)
	assert_eq(shown.code_view.code_label.text, CODE)
	assert_true(done.is_empty(), "not before the user kept it")
	shown.code_view.kept_button.pressed.emit()
	await get_tree().process_frame
	assert_eq(done, [true] as Array[bool])
	assert_eq(screen.get_child_count(), 0)


func test_registration_goes_on_without_a_code() -> void:
	var screen: Control = Control.new()
	add_child_autofree(screen)
	fake.made = {"code": 0, "body": {}}
	await RecoveryCodeScreen.offer_over(screen, "a-password")
	assert_eq(screen.get_child_count(), 0)


func test_a_researcher_may_have_one_and_a_guest_may_not() -> void:
	assert_has(ServerManagerClass.RESEARCHER_ROUTES, "recovery_code")
	assert_does_not_have(ServerManagerClass.GUEST_ROUTES, "recovery_code")
	assert_does_not_have(ServerManagerClass.SESSION_FREE_ROUTES, "recovery_code")


func test_the_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["RECOVERY_CODE_INFO", "RECOVERY_CODE_EXISTS", "RECOVERY_CODE_NONE", "RECOVERY_CODE_CREATE",
				"RECOVERY_CODE_REPLACE", "RECOVERY_CODE_SHOW", "RECOVERY_CODE_SIGN_UP"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)
