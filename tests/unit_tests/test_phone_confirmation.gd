extends GutTest
## Confirming the account's number by a WhatsApp message sent from it.
##
## No request leaves: the card talks to a stand-in (AccountApi.override).

const CARD_SCENE: String = "res://sources/menus/account/phone_confirmation_card.tscn"
const URL: String = "https://wa.me/33123456789?text=KALULU-7K3M9QXA"


class FakeApi:
	extends RefCounted
	var asked: int = 0
	var status: Dictionary = {"code": 200, "body": {"confirmed": false}}
	var link: Dictionary = {"code": 200, "body": {"confirmed": false, "url": URL, "expires_in": 900}}


	func phone_confirmation_status() -> Dictionary:
		asked += 1
		return status


	func confirm_phone(_language: String) -> Dictionary:
		return link


var fake: FakeApi
var _saved_settings: TeacherSettings


func before_each() -> void:
	fake = FakeApi.new()
	AccountApi.override = fake
	_saved_settings = UserDataManager.teacher_settings
	var settings: TeacherSettings = TeacherSettings.new()
	settings.phone = "+33612345678"
	UserDataManager.teacher_settings = settings


func after_each() -> void:
	AccountApi.override = null
	UserDataManager.teacher_settings = _saved_settings


func _card() -> PhoneConfirmationCard:
	var card: PhoneConfirmationCard = (load(CARD_SCENE) as PackedScene).instantiate()
	add_child_autofree(card)
	await card.refresh()
	return card


func test_an_account_without_a_number_sees_nothing() -> void:
	UserDataManager.teacher_settings.phone = ""
	var card: PhoneConfirmationCard = await _card()
	assert_false(card.visible)
	assert_eq(fake.asked, 0)


func test_a_server_that_cannot_tell_shows_nothing() -> void:
	fake.status = {"code": 404, "body": {}}
	var card: PhoneConfirmationCard = await _card()
	assert_false(card.visible)


func test_a_confirmed_number_is_said() -> void:
	fake.status = {"code": 200, "body": {"confirmed": true}}
	var card: PhoneConfirmationCard = await _card()
	assert_true(card.visible)
	assert_eq(card.info_label.text, "CONFIRM_PHONE_DONE")
	assert_false(card.confirm_button.visible)


func test_the_message_is_a_link_and_a_code_to_scan() -> void:
	var card: PhoneConfirmationCard = await _card()
	await card._on_confirm_phone_pressed()
	assert_true(card.link_box.visible)
	assert_eq(card.qr_code.text, URL)
	assert_false(card.poll_timer.is_stopped())
	await card._on_poll_timeout()
	assert_true(card.link_box.visible, "not there yet")
	fake.status = {"code": 200, "body": {"confirmed": true}}
	await card._on_poll_timeout()
	assert_eq(card.info_label.text, "CONFIRM_PHONE_DONE")
	assert_false(card.link_box.visible)
	assert_true(card.poll_timer.is_stopped())


func test_coming_back_from_whatsapp_looks_at_once() -> void:
	var card: PhoneConfirmationCard = await _card()
	card.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	assert_eq(fake.asked, 1, "nothing sent, nothing to look for")
	await card._on_confirm_phone_pressed()
	fake.status = {"code": 200, "body": {"confirmed": true}}
	card.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	assert_eq(card.info_label.text, "CONFIRM_PHONE_DONE")


func test_a_link_that_ran_out_is_taken_away() -> void:
	var card: PhoneConfirmationCard = await _card()
	card.show_link(URL, 5.0)
	await card._on_poll_timeout()
	assert_false(card.link_box.visible)
	assert_true(card.confirm_button.visible)
	assert_true(card.poll_timer.is_stopped())


func test_closing_the_page_stops_looking() -> void:
	var card: PhoneConfirmationCard = await _card()
	await card._on_confirm_phone_pressed()
	card.close()
	assert_true(card.poll_timer.is_stopped())
	assert_eq(card.url, "")


func test_only_a_web_link_is_opened_and_a_refusal_is_said() -> void:
	var card: PhoneConfirmationCard = await _card()
	card.show_link("file:///etc/hosts", 900.0)
	assert_eq(card.url, "")
	fake.link = {"code": 503, "body": {"error_code": "TRY_LATER"}}
	await card._on_confirm_phone_pressed()
	assert_eq(card.message_label.text, tr("CONFIRM_PHONE_LATER"))
	assert_false(card.confirm_button.disabled)


func test_a_researcher_may_confirm_a_number_and_a_guest_has_none() -> void:
	assert_has(ServerManagerClass.RESEARCHER_ROUTES, "confirm_phone")
	assert_does_not_have(ServerManagerClass.GUEST_ROUTES, "confirm_phone")


func test_the_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["CONFIRM_PHONE_TITLE", "CONFIRM_PHONE_INFO", "CONFIRM_PHONE_DONE", "CONFIRM_PHONE_BUTTON",
				"CONFIRM_PHONE_LINK_INFO", "CONFIRM_PHONE_LATER"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)
