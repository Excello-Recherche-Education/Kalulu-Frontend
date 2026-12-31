extends GutTest
## "Download my data": the account's own export, for an educator and a researcher,
## built by the server in the background, watched until it is ready, then downloaded
## through a short-lived link the system browser opens.
##
## No request leaves and no browser opens: the card talks to a stand-in
## (AccountApi.override) and its links go to a stand-in opener.

const CARD_SCENE: String = "res://sources/menus/account/data_export_card.tscn"


## Answers the export requests without a server, and records them.
class FakeApi:
	extends RefCounted
	var calls: Array[String] = []
	var answers: Dictionary = {}


	func _answer(route: String) -> Dictionary:
		calls.append(route)
		return answers.get(route, {"code": 0, "body": {}})


	func request_data_export() -> Dictionary:
		return _answer("request_data_export")


	func data_export_status(export_id: int = 0) -> Dictionary:
		return _answer("data_export_status:%d" % export_id)


var fake: FakeApi
var opened: Array[String] = []
var _saved_settings: TeacherSettings


func before_each() -> void:
	fake = FakeApi.new()
	AccountApi.override = fake
	opened.clear()
	_saved_settings = UserDataManager.teacher_settings
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.token = "a-token"
	UserDataManager.teacher_settings = settings


func after_each() -> void:
	AccountApi.override = null
	UserDataManager.teacher_settings = _saved_settings


func _open(url: String) -> Error:
	opened.append(url)
	return OK


func _card() -> DataExportCard:
	var card: DataExportCard = (load(CARD_SCENE) as PackedScene).instantiate()
	add_child_autofree(card)
	card.link_opener = _open
	return card


## /data_export_status for a ready export (sync contract, "The educator's export").
static func _ready_export() -> Dictionary:
	return {"code": 200, "body": {"export_id": 12, "status": "ready", "created_at": "2026-12-21T10:00:00",
			"ready_at": "2026-12-21T10:00:41", "expires_at": "2026-12-24T10:00:41", "size": 1834221,
			"download": {"url": "https://bucket.s3.eu-west-3.amazonaws.com/exports/817/12-x.zip?X-Amz-Signature=s",
					"expires_in": 900}}}


func test_an_educator_and_a_researcher_are_told_what_the_file_holds() -> void:
	var card: DataExportCard = _card()
	assert_eq(card.info_label.text, "DATA_EXPORT_INFO_EDUCATOR")
	UserDataManager.teacher_settings.role = TeacherSettings.Role.RESEARCHER
	var researcher_card: DataExportCard = _card()
	assert_eq(researcher_card.info_label.text, "DATA_EXPORT_INFO_RESEARCHER", "their own account, not the shares")


func test_with_no_export_yet_there_is_only_the_request() -> void:
	fake.answers["data_export_status:0"] = {"code": 404, "body": {"error_code": "EXPORT_NOT_FOUND"}}
	var card: DataExportCard = _card()
	await card.refresh()
	assert_eq(card.status_label.text, tr("RESEARCH_EXPORT_NONE"))
	assert_false(card.download_button.visible)
	assert_false(card.request_button.disabled)


func test_requesting_starts_the_build_and_watches_it() -> void:
	fake.answers["request_data_export"] = {"code": 202, "body": {"export_id": 12, "status": "building"}}
	var card: DataExportCard = _card()
	await card._on_download_my_data_button_pressed()
	assert_eq(card.export_id, 12)
	assert_eq(card.status_label.text, tr("RESEARCH_EXPORT_BUILDING"))
	assert_true(card.request_button.disabled, "one export at a time")
	assert_false(card.poll_timer.is_stopped(), "asked again every few seconds")
	assert_almost_eq(card.poll_timer.wait_time, DataExportCard.POLL_SECONDS, 0.01)


func test_the_watch_ends_once_the_export_is_ready_and_keeps_no_link() -> void:
	fake.answers["request_data_export"] = {"code": 202, "body": {"export_id": 12, "status": "building"}}
	fake.answers["data_export_status:12"] = _ready_export()
	var card: DataExportCard = _card()
	await card._on_download_my_data_button_pressed()
	await card._on_poll_timer_timeout()
	assert_has(fake.calls, "data_export_status:12", "the export it started, by its id")
	assert_true(card.poll_timer.is_stopped())
	assert_true(card.download_button.visible)
	assert_string_contains(card.status_label.text, "24/12/2026")
	assert_string_contains(card.status_label.text, "1,7")
	assert_eq(opened, [] as Array[String], "nothing opens before Download is pressed")


func test_the_watch_outlives_a_check_that_failed() -> void:
	fake.answers["request_data_export"] = {"code": 202, "body": {"export_id": 12, "status": "building"}}
	var card: DataExportCard = _card()
	await card._on_download_my_data_button_pressed()
	card.poll_timer.stop() # a one-shot timer, once it has rung
	await card._on_poll_timer_timeout()
	assert_true(card.message_label.visible, "offline")
	assert_false(card.poll_timer.is_stopped(), "asked again: nothing else on the screen would")
	assert_almost_eq(card.poll_timer.wait_time, DataExportCard.RETRY_SECONDS, 0.01)
	fake.answers["data_export_status:12"] = {"code": 200, "body": {"export_id": 12, "status": "building"}}
	await card._on_poll_timer_timeout()
	assert_false(card.message_label.visible, "the network is back: the message goes")
	assert_almost_eq(card.poll_timer.wait_time, DataExportCard.POLL_SECONDS, 0.01)
	_accept_warnings()


func test_nothing_is_watched_behind_a_closed_page() -> void:
	fake.answers["data_export_status:0"] = {"code": 200, "body": {"export_id": 12, "status": "building"}}
	var card: DataExportCard = _card()
	card.hide()
	await card.refresh()
	assert_true(card.poll_timer.is_stopped())


func test_downloading_asks_for_a_fresh_link_and_opens_it_in_the_browser() -> void:
	fake.answers["data_export_status:0"] = _ready_export()
	fake.answers["data_export_status:12"] = _ready_export()
	var card: DataExportCard = _card()
	await card.refresh()
	await card._on_download_button_pressed()
	assert_eq(fake.calls, ["data_export_status:0", "data_export_status:12"] as Array[String],
			"each press asks again: a link works 15 minutes")
	assert_eq(opened.size(), 1)
	assert_string_starts_with(opened[0], "https://bucket.s3.")
	assert_eq(card.message_label.text, tr("DATA_EXPORT_DOWNLOAD_OPENED"))


func test_a_link_that_is_not_https_is_never_opened() -> void:
	fake.answers["data_export_status:0"] = _ready_export()
	var plain: Dictionary = _ready_export()
	plain.body.download.url = "http://bucket.example/file.zip"
	fake.answers["data_export_status:12"] = plain
	var card: DataExportCard = _card()
	await card.refresh()
	await card._on_download_button_pressed()
	assert_eq(opened, [] as Array[String])


func test_an_export_gone_since_shows_what_it_became() -> void:
	fake.answers["data_export_status:0"] = _ready_export()
	fake.answers["data_export_status:12"] = {"code": 200, "body": {"export_id": 12, "status": "expired"}}
	var card: DataExportCard = _card()
	await card.refresh()
	await card._on_download_button_pressed()
	assert_eq(opened, [] as Array[String])
	assert_eq(card.status_label.text, tr("DATA_EXPORT_EXPIRED"))
	assert_false(card.download_button.visible)


func test_a_link_the_system_cannot_open_says_so() -> void:
	fake.answers["data_export_status:0"] = _ready_export()
	fake.answers["data_export_status:12"] = _ready_export()
	var card: DataExportCard = _card()
	card.link_opener = func(_url: String) -> Error: return ERR_CANT_OPEN
	await card.refresh()
	await card._on_download_button_pressed()
	assert_eq(card.message_label.text, tr("RESEARCH_DOWNLOAD_NOT_OPENED"))
	_accept_warnings()


func test_every_state_and_refusal_is_worded() -> void:
	assert_eq(DataExportCard.status_text({"status": "failed"}), tr("RESEARCH_EXPORT_FAILED"))
	assert_eq(DataExportCard.status_text({"status": "deleted"}), tr("DATA_EXPORT_DELETED"))
	assert_eq(DataExportCard.status_text({}), tr("RESEARCH_EXPORT_NONE"))
	assert_string_contains(DataExportCard.request_refusal(429, {"error_code": "RATE_LIMITED", "retry_after": 7200}),
			tr("RESEARCH_WAIT_HOURS").format({"hours": 2}))
	assert_eq(DataExportCard.request_refusal(503, {"error_code": "EXPORTS_DISABLED"}), tr("RESEARCH_EXPORT_DISABLED"))
	assert_eq(DataExportCard.request_refusal(503, {"error_code": "TRY_LATER"}), tr("RESEARCH_EXPORT_DISABLED"))
	assert_eq(DataExportCard.request_refusal(0, {}), tr("RESEARCH_OFFLINE"))


func test_a_refused_request_says_why_and_starts_nothing() -> void:
	fake.answers["request_data_export"] = {"code": 429, "body": {"error_code": "RATE_LIMITED", "retry_after": 600}}
	var card: DataExportCard = _card()
	await card._on_download_my_data_button_pressed()
	assert_true(card.message_label.visible)
	assert_true(card.poll_timer.is_stopped())
	assert_false(card.request_button.disabled)


func test_the_watch_stops_when_the_card_leaves() -> void:
	fake.answers["request_data_export"] = {"code": 202, "body": {"export_id": 12, "status": "building"}}
	var card: DataExportCard = _card()
	await card._on_download_my_data_button_pressed()
	remove_child(card)
	await card._on_poll_timer_timeout()
	assert_eq(fake.calls, ["request_data_export"] as Array[String], "no request from a card off screen")
	card.free()


func test_the_settings_and_the_research_home_carry_the_card() -> void:
	var settings_screen: Node = (load("res://sources/menus/settings/teacher_settings.tscn") as PackedScene).instantiate()
	autofree(settings_screen)
	assert_not_null(settings_screen.get_node_or_null("AccountOverlay/Page/Scroll/AccountSections/DataExportCard"))
	var home: Node = (load(Research.HOME_SCENE_PATH) as PackedScene).instantiate()
	autofree(home)
	assert_not_null(home.get_node_or_null("%DataExportCard"))


func test_researchers_may_ask_for_their_own_data() -> void:
	for route: String in ["request_data_export", "data_export_status"]:
		assert_has(ServerManagerClass.RESEARCHER_ROUTES, route)


func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["DATA_EXPORT_TITLE", "DATA_EXPORT_INFO_EDUCATOR", "DATA_EXPORT_INFO_RESEARCHER",
				"DOWNLOAD_MY_DATA", "DATA_EXPORT_READY", "DATA_EXPORT_EXPIRED", "DATA_EXPORT_DELETED",
				"DATA_EXPORT_DOWNLOAD_OPENED"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
