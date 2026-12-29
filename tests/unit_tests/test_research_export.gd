extends GutTest
## "Request my data": the researcher's export, built by the server in the background,
## watched until it is ready, then downloaded through a short-lived link the system
## browser opens.
##
## No request leaves and no browser opens: the card talks to a stand-in
## (Research.api_override) and its links go to a stand-in opener.

const CARD_SCENE: String = "res://sources/menus/research/research_export_card.tscn"


## Answers the export requests without a server, and records them.
class FakeApi:
	extends RefCounted
	var calls: Array[String] = []
	var answers: Dictionary = {}


	func _answer(route: String) -> Dictionary:
		calls.append(route)
		return answers.get(route, {"code": 0, "body": {}})


	func request_research_export() -> Dictionary:
		return _answer("request_research_export")


	func research_export_status(export_id: int = 0) -> Dictionary:
		return _answer("research_export_status:%d" % export_id)


	func research_export_download(export_id: int) -> Dictionary:
		return _answer("research_export_download:%d" % export_id)


var fake: FakeApi
var opened: Array[String] = []
var _saved_settings: TeacherSettings


func before_each() -> void:
	fake = FakeApi.new()
	Research.api_override = fake
	opened.clear()
	_saved_settings = UserDataManager.teacher_settings
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.token = "a-token"
	settings.role = TeacherSettings.Role.RESEARCHER
	UserDataManager.teacher_settings = settings


func after_each() -> void:
	Research.api_override = null
	UserDataManager.teacher_settings = _saved_settings


func _open(url: String) -> Error:
	opened.append(url)
	return OK


func _card() -> ResearchExportCard:
	var card: ResearchExportCard = (load(CARD_SCENE) as PackedScene).instantiate()
	add_child_autofree(card)
	card.link_opener = _open
	return card


## /research_export_status for a ready export (research contract, "The research export").
static func _ready_export() -> Dictionary:
	return {"code": 200, "body": {"export_id": 12, "status": "ready", "created_at": "2026-12-21T10:00:00",
			"ready_at": "2026-12-21T10:00:41", "expires_at": "2026-12-28T12:00:41", "size": 1834221,
			"educator_count": 3, "student_count": 61, "emailed": true, "downloaded_at": null, "download_count": 0}}


func test_with_no_export_yet_there_is_only_the_request() -> void:
	fake.answers["research_export_status:0"] = {"code": 404, "body": {"error_code": "EXPORT_NOT_FOUND"}}
	var card: ResearchExportCard = _card()
	await card.refresh()
	assert_eq(card.status_label.text, tr("RESEARCH_EXPORT_NONE"))
	assert_false(card.download_button.visible)
	assert_false(card.request_button.disabled)


func test_requesting_starts_the_build_and_watches_it() -> void:
	fake.answers["request_research_export"] = {"code": 202, "body": {"export_id": 12, "status": "building"}}
	var card: ResearchExportCard = _card()
	await card._on_request_data_button_pressed()
	assert_eq(card.export_id, 12)
	assert_eq(card.status_label.text, tr("RESEARCH_EXPORT_BUILDING"))
	assert_true(card.request_button.disabled, "one export at a time")
	assert_false(card.poll_timer.is_stopped(), "asked again every few seconds")
	assert_almost_eq(card.poll_timer.wait_time, ResearchExportCard.POLL_SECONDS, 0.01)


func test_the_watch_ends_once_the_export_is_ready() -> void:
	fake.answers["request_research_export"] = {"code": 202, "body": {"export_id": 12, "status": "building"}}
	fake.answers["research_export_status:12"] = _ready_export()
	var card: ResearchExportCard = _card()
	await card._on_request_data_button_pressed()
	await card._on_poll_timer_timeout()
	assert_has(fake.calls, "research_export_status:12", "the export it started, by its id")
	assert_true(card.poll_timer.is_stopped())
	assert_true(card.download_button.visible)
	assert_true(card.emailed_label.visible, "the link was emailed too")
	assert_string_contains(card.status_label.text, "28/12/2026")
	assert_string_contains(card.status_label.text, "61")
	assert_string_contains(card.status_label.text, "1,7")


func test_the_watch_outlives_a_check_that_failed() -> void:
	fake.answers["request_research_export"] = {"code": 202, "body": {"export_id": 12, "status": "building"}}
	var card: ResearchExportCard = _card()
	await card._on_request_data_button_pressed()
	card.poll_timer.stop() # a one-shot timer, once it has rung
	await card._on_poll_timer_timeout()
	assert_true(card.message_label.visible, "offline")
	assert_false(card.poll_timer.is_stopped(), "asked again: nothing else on the screen would")
	assert_almost_eq(card.poll_timer.wait_time, ResearchExportCard.RETRY_SECONDS, 0.01)
	fake.answers["research_export_status:12"] = {"code": 200, "body": {"export_id": 12, "status": "building"}}
	await card._on_poll_timer_timeout()
	assert_false(card.message_label.visible, "the network is back: the message goes")
	assert_almost_eq(card.poll_timer.wait_time, ResearchExportCard.POLL_SECONDS, 0.01)


func test_downloading_opens_a_fresh_link_in_the_browser_and_keeps_none() -> void:
	fake.answers["research_export_status:0"] = _ready_export()
	fake.answers["research_export_download:12"] = {"code": 200,
			"body": {"url": "https://bucket.s3.eu-west-3.amazonaws.com/exports/research/901/12-x.zip?X-Amz-Signature=s", "expires_in": 300}}
	var card: ResearchExportCard = _card()
	await card.refresh()
	await card._on_download_button_pressed()
	assert_eq(opened.size(), 1)
	assert_string_starts_with(opened[0], "https://bucket.s3.")
	assert_eq(card.message_label.text, tr("RESEARCH_DOWNLOAD_OPENED"))
	await card._on_download_button_pressed()
	assert_eq(fake.calls.count("research_export_download:12"), 2, "each press asks for a new link")


func test_a_link_that_is_not_https_is_never_opened() -> void:
	fake.answers["research_export_status:0"] = _ready_export()
	fake.answers["research_export_download:12"] = {"code": 200, "body": {"url": "file:///etc/passwd"}}
	var card: ResearchExportCard = _card()
	await card.refresh()
	await card._on_download_button_pressed()
	assert_true(opened.is_empty())


func test_an_export_gone_since_is_read_again() -> void:
	fake.answers["research_export_status:0"] = _ready_export()
	fake.answers["research_export_download:12"] = {"code": 409, "body": {"error_code": "EXPORT_NOT_READY", "status": "deleted"}}
	var card: ResearchExportCard = _card()
	await card.refresh()
	fake.answers["research_export_status:12"] = {"code": 200, "body": {"export_id": 12, "status": "deleted"}}
	await card._on_download_button_pressed()
	assert_true(opened.is_empty())
	assert_eq(card.status_label.text, tr("RESEARCH_EXPORT_DELETED"))
	assert_false(card.download_button.visible)


func test_every_state_of_an_export_is_worded() -> void:
	for status: String in ["building", "ready", "failed", "expired", "deleted"]:
		var text: String = ResearchExportCard.status_text({"status": status, "expires_at": "2026-12-28T12:00:00", "size": 2048})
		assert_false(text.is_empty(), status)
		assert_false(text.begins_with("RESEARCH_"), status)
	assert_eq(ResearchExportCard.status_text({}), tr("RESEARCH_EXPORT_NONE"))


func test_every_refusal_to_start_an_export_is_worded() -> void:
	assert_eq(ResearchExportCard.request_refusal(409, {"error_code": "NO_SHARES"}), tr("RESEARCH_EXPORT_NO_SHARES"))
	assert_string_contains(ResearchExportCard.request_refusal(429, {"error_code": "RATE_LIMITED", "retry_after": 7200}), "2")
	assert_eq(ResearchExportCard.request_refusal(503, {"error_code": "EXPORTS_DISABLED"}), tr("RESEARCH_EXPORT_DISABLED"))
	assert_eq(ResearchExportCard.request_refusal(503, {"error_code": "TRY_LATER"}), tr("RESEARCH_EXPORT_DISABLED"))
	assert_eq(ResearchExportCard.request_refusal(0, {}), tr("RESEARCH_OFFLINE"))


func test_a_refused_request_says_why() -> void:
	fake.answers["request_research_export"] = {"code": 409, "body": {"error_code": "NO_SHARES"}}
	var card: ResearchExportCard = _card()
	await card._on_request_data_button_pressed()
	assert_true(card.message_label.visible)
	assert_eq(card.message_label.text, tr("RESEARCH_EXPORT_NO_SHARES"))
	assert_false(card.request_button.disabled, "it can be asked again")


func test_new_terms_stop_the_export() -> void:
	fake.answers["request_research_export"] = {"code": 403, "body": {"error_code": "TERMS_NOT_ACCEPTED", "researcher_terms_version": "2"}}
	var card: ResearchExportCard = _card()
	watch_signals(card)
	await card._on_request_data_button_pressed()
	assert_signal_emitted(card, "terms_required")


func test_the_home_carries_the_card() -> void:
	var home: Node = (load(Research.HOME_SCENE_PATH) as PackedScene).instantiate()
	autofree(home)
	assert_not_null(home.get_node_or_null("%ExportCard"))


func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["RESEARCH_EXPORT_TITLE", "RESEARCH_EXPORT_INFO", "RESEARCH_REQUEST_DATA", "RESEARCH_DOWNLOAD",
				"RESEARCH_EXPORT_NONE", "RESEARCH_EXPORT_BUILDING", "RESEARCH_EXPORT_READY", "RESEARCH_EXPORT_SIZE",
				"RESEARCH_EXPORT_EMAILED", "RESEARCH_EXPORT_FAILED", "RESEARCH_EXPORT_EXPIRED", "RESEARCH_EXPORT_DELETED",
				"RESEARCH_EXPORT_NO_SHARES", "RESEARCH_EXPORT_DISABLED", "RESEARCH_EXPORT_LIMIT", "RESEARCH_DOWNLOAD_OPENED",
				"RESEARCH_DOWNLOAD_NOT_OPENED"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)
