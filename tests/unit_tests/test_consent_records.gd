extends GutTest
## Consent records: which versions of the terms of use and of the privacy policy an
## account accepted. The registration sends the versions it showed; a newer version
## in force is put in front of the account after a sign-in, without blocking it.
##
## No request leaves and no browser opens: the screens talk to a stand-in
## (AccountApi.override) and the documents open through LegalDocuments.link_opener.

const ACCOUNT_FOLDER: String = "account_987650077"
const CONDITIONS_SCENE: String = "res://sources/menus/register/steps/general_conditions_step.tscn"
const RESEARCHER_TERMS_SCENE: String = "res://sources/menus/register/steps/researcher/terms_step.tscn"
const OVERLAY_SCENE: String = "res://sources/menus/account/consent_overlay.tscn"
const CARD_SCENE: String = "res://sources/menus/account/legal_documents_card.tscn"


## Answers the account requests without a server, and records them.
class FakeApi:
	extends RefCounted
	var calls: Array[String] = []
	var answers: Dictionary = {}


	func _answer(route: String) -> Dictionary:
		calls.append(route)
		return answers.get(route, {"code": 0, "body": {}})


	func accept_terms(terms_version: String, privacy_policy_version: String) -> Dictionary:
		return _answer("accept_terms:%s:%s" % [terms_version, privacy_policy_version])


	func get_user_data() -> Dictionary:
		return _answer("get_user_data")


var fake: FakeApi
var opened: Array[String] = []
var _saved_teacher: String
var _saved_settings: TeacherSettings


func before_each() -> void:
	fake = FakeApi.new()
	AccountApi.override = fake
	ConsentOverlay.offered_this_run.clear()
	opened.clear()
	LegalDocuments.link_opener = _open
	var device: DeviceSettings = UserDataManager.get_device_settings()
	_saved_teacher = device.teacher
	_saved_settings = UserDataManager.teacher_settings
	# Whatever a screen saves goes to this test's folder only.
	device.teacher = ACCOUNT_FOLDER
	DirAccess.make_dir_recursive_absolute("user://".path_join(ACCOUNT_FOLDER))


func after_each() -> void:
	AccountApi.override = null
	ConsentOverlay.offered_this_run.clear()
	LegalDocuments.link_opener = Callable()
	if DirAccess.dir_exists_absolute("user://".path_join(ACCOUNT_FOLDER)):
		Utils.delete_directory_recursive("user://".path_join(ACCOUNT_FOLDER))
	UserDataManager.get_device_settings().teacher = _saved_teacher
	UserDataManager._save_device_settings()
	UserDataManager.teacher_settings = _saved_settings


func _open(url: String) -> Error:
	opened.append(url)
	return OK


## `consents` as /login gives it (GDPR contract, "consents in answers").
static func _consents(terms_accepted: Variant, policy_accepted: Variant, terms_current: String = "1",
		policy_current: String = "1") -> Dictionary:
	var terms_ok: bool = terms_accepted == terms_current
	var policy_ok: bool = policy_accepted == policy_current
	return {
		"terms": {"accepted_version": terms_accepted, "accepted_at": "2026-12-21T10:15:00" if terms_accepted != null else null,
				"current_version": terms_current, "up_to_date": terms_ok},
		"privacy_policy": {"accepted_version": policy_accepted,
				"accepted_at": "2026-12-21T10:15:00" if policy_accepted != null else null,
				"current_version": policy_current, "up_to_date": policy_ok},
		"required": not (terms_ok and policy_ok),
	}


## An educator signed in, in memory only, with `consents`.
static func _educator(consents: Dictionary) -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = "teacher@example.org"
	settings.token = "a-token"
	settings.account_id = 987650077
	settings.take_consents({"consents": consents})
	return settings


#region The record on the device

func test_an_answer_s_consents_are_kept_and_an_answer_without_them_leaves_them() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings.update_from_dict({"consents": _consents("1", null)})
	assert_true(settings.consents_required())
	assert_eq(settings.outdated_documents(), [LegalDocuments.PRIVACY_POLICY] as Array[String])
	settings.take_consents({"token": "t"})
	assert_true(settings.consents_required(), "a 3.x answer says nothing about them")
	settings.take_consents({"consents": _consents("1", "1")})
	assert_false(settings.consents_required())
	assert_eq(settings.outdated_documents(), [] as Array[String])


func test_a_server_without_consent_records_requires_nothing() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	assert_false(settings.consents_required())
	assert_eq(settings.outdated_documents(), [] as Array[String])
	assert_eq(settings.current_version_of(LegalDocuments.TERMS), "")

#endregion

#region Registration

func test_the_conditions_step_names_both_documents_and_opens_the_privacy_policy() -> void:
	var step: Step = (load(CONDITIONS_SCENE) as PackedScene).instantiate()
	step.data = TeacherSettings.new()
	add_child_autofree(step)
	assert_eq(step.step_name, "conditions")
	assert_true(step.get("documents_row").visible)
	var line: String = (step.get("documents_label") as Label).text
	assert_string_contains(line, LegalDocuments.title_of(LegalDocuments.TERMS, LegalDocuments.TERMS_VERSION))
	assert_string_contains(line, LegalDocuments.title_of(LegalDocuments.PRIVACY_POLICY, LegalDocuments.PRIVACY_POLICY_VERSION))
	assert_eq((step.get_node("%AcceptLabel") as Label).text, "ACCEPT_TERMS_AND_PRIVACY_POLICY")
	step.call("_on_privacy_policy_button_pressed")
	assert_eq(opened, [LegalDocuments.PRIVACY_POLICY_URL] as Array[String])


func test_the_box_starts_unticked_and_the_versions_are_sent_once_it_is_ticked() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = "teacher@example.org"
	var step: Step = (load(CONDITIONS_SCENE) as PackedScene).instantiate()
	step.data = settings
	add_child_autofree(step)
	assert_false((step.get_node("%Accept") as Button).button_pressed, "an active choice, never pre-ticked")
	assert_false(step._on_next())
	assert_false(settings.to_dict().has("terms_version"), "nothing accepted, nothing sent")
	(step.get_node("%Accept") as Button).button_pressed = true
	assert_true(step._on_next())
	var sent: Dictionary = settings.to_dict()
	assert_eq(sent.get("terms_version"), LegalDocuments.TERMS_VERSION)
	assert_eq(sent.get("privacy_policy_version"), LegalDocuments.PRIVACY_POLICY_VERSION)


func test_a_researcher_s_registration_sends_the_versions_too() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.role = TeacherSettings.Role.RESEARCHER
	settings.email = "ada@univ.example"
	settings.terms_version = LegalDocuments.TERMS_VERSION
	settings.privacy_policy_version = LegalDocuments.PRIVACY_POLICY_VERSION
	var sent: Dictionary = settings.to_dict()
	assert_eq(sent.get("role"), "researcher")
	assert_eq(sent.get("terms_version"), "1")
	assert_eq(sent.get("privacy_policy_version"), "1")


func test_the_researcher_terms_step_keeps_to_its_own_document() -> void:
	var settings: TeacherSettings = TeacherSettings.new()
	var step: Step = (load(RESEARCHER_TERMS_SCENE) as PackedScene).instantiate()
	step.data = settings
	add_child_autofree(step)
	assert_false(step.get("documents_row").visible)
	(step.get_node("%Accept") as Button).button_pressed = true
	assert_true(step._on_next())
	assert_eq(settings.terms_version, "", "the researcher terms are not the terms of use")


func test_documents_newer_than_the_app_s_ask_for_an_update_at_registration() -> void:
	assert_eq(LegalDocuments.registration_refusal({"error_code": "CONSENT_REQUIRED", "documents": ["privacy_policy"],
			"terms_version": "1", "privacy_policy_version": "2"}), "LEGAL_DOCUMENTS_UPDATE_REQUIRED_REGISTER")
	assert_eq(LegalDocuments.registration_refusal({"error_code": "IDENTIFIER_TAKEN"}), "")

#endregion

#region The documents

func test_only_the_versions_this_app_carries_can_be_accepted() -> void:
	assert_true(LegalDocuments.can_show(LegalDocuments.TERMS, LegalDocuments.TERMS_VERSION))
	assert_false(LegalDocuments.can_show(LegalDocuments.TERMS, "2"))
	assert_true(LegalDocuments.TERMS_URL.begins_with("https://"))
	assert_true(LegalDocuments.PRIVACY_POLICY_URL.begins_with("https://"))


func test_a_document_that_cannot_be_opened_gives_its_address() -> void:
	LegalDocuments.link_opener = func(_url: String) -> Error: return ERR_CANT_OPEN
	assert_eq(LegalDocuments.open(LegalDocuments.TERMS), ERR_CANT_OPEN)
	assert_string_contains(LegalDocuments.not_opened_text(LegalDocuments.TERMS), LegalDocuments.TERMS_URL)
	_accept_warnings()

#endregion

#region After a sign-in

func _overlay() -> ConsentOverlay:
	var overlay: ConsentOverlay = (load(OVERLAY_SCENE) as PackedScene).instantiate()
	add_child_autofree(overlay)
	return overlay


func test_it_is_offered_once_a_run_and_only_when_something_is_missing() -> void:
	UserDataManager.teacher_settings = _educator(_consents("1", "1"))
	assert_false(ConsentOverlay.worth_offering())
	UserDataManager.teacher_settings = _educator(_consents(null, null))
	assert_true(ConsentOverlay.worth_offering())
	var overlay: ConsentOverlay = _overlay()
	assert_true(overlay.open_for(UserDataManager.teacher_settings))
	assert_false(ConsentOverlay.worth_offering(), "once in a run is enough")
	UserDataManager.get_device_settings().teacher = "account_987650099"
	assert_true(ConsentOverlay.worth_offering(), "another account has not been asked")
	UserDataManager.get_device_settings().teacher = ACCOUNT_FOLDER
	assert_false(ConsentOverlay.worth_offering(), "and the first one is not asked twice")


func test_unknown_consents_list_both_documents_with_an_unticked_box() -> void:
	var settings: TeacherSettings = _educator(_consents(null, null))
	var overlay: ConsentOverlay = _overlay()
	assert_true(overlay.open_for(settings))
	assert_true(overlay.visible)
	assert_eq(overlay.documents, [LegalDocuments.TERMS, LegalDocuments.PRIVACY_POLICY] as Array[String])
	assert_eq(overlay.documents_list.get_child_count(), 2)
	assert_eq(overlay.intro_label.text, tr("CONSENT_UNKNOWN"))
	assert_false(overlay.accept_check.button_pressed, "never pre-ticked")
	assert_true(overlay.accept_button.visible)
	assert_true(overlay.later_button.visible, "never blocking")


func test_accepting_without_the_box_ticked_sends_nothing() -> void:
	UserDataManager.teacher_settings = _educator(_consents("1", null))
	var overlay: ConsentOverlay = _overlay()
	overlay.open_for(UserDataManager.teacher_settings)
	await overlay._on_accept_button_pressed()
	assert_eq(fake.calls, [] as Array[String])
	assert_true(overlay.error_label.visible)
	assert_true(overlay.visible)


func test_accepting_records_the_missing_documents_at_this_app_s_versions() -> void:
	UserDataManager.teacher_settings = _educator(_consents("1", null))
	fake.answers["accept_terms::1"] = {"code": 200, "body": {"consents": _consents("1", "1")}}
	var overlay: ConsentOverlay = _overlay()
	overlay.open_for(UserDataManager.teacher_settings)
	assert_eq(overlay.intro_label.text, tr("CONSENT_UNKNOWN"), "the policy was never recorded")
	watch_signals(overlay)
	overlay.accept_check.button_pressed = true
	await overlay._on_accept_button_pressed()
	assert_eq(fake.calls, ["accept_terms::1"] as Array[String], "only the document still to accept")
	assert_signal_emitted_with_parameters(overlay, "closed", [true])
	assert_false(overlay.visible)
	assert_false(UserDataManager.teacher_settings.consents_required())
	_accept_warnings()


func test_later_closes_and_records_nothing() -> void:
	UserDataManager.teacher_settings = _educator(_consents("0", "1"))
	var overlay: ConsentOverlay = _overlay()
	overlay.open_for(UserDataManager.teacher_settings)
	assert_eq(overlay.intro_label.text, tr("CONSENT_NEW_VERSIONS"))
	watch_signals(overlay)
	overlay._on_later_button_pressed()
	assert_signal_emitted_with_parameters(overlay, "closed", [false])
	assert_eq(fake.calls, [] as Array[String])
	_accept_warnings()


func test_documents_this_app_does_not_carry_ask_for_an_update() -> void:
	var settings: TeacherSettings = _educator(_consents("1", "1", "2", "1"))
	var overlay: ConsentOverlay = _overlay()
	overlay.open_for(settings)
	assert_eq(overlay.intro_label.text, tr("CONSENT_UPDATE_REQUIRED"))
	assert_false(overlay.accept_button.visible, "a version it cannot show cannot be accepted")
	assert_false(overlay.accept_row.visible)


func test_newer_documents_since_the_screen_opened_ask_for_an_update() -> void:
	UserDataManager.teacher_settings = _educator(_consents(null, null))
	fake.answers["accept_terms:1:1"] = {"code": 400, "body": {"error_code": "VERSION_NOT_CURRENT",
			"documents": ["terms"], "terms_version": "2", "privacy_policy_version": "1"}}
	var overlay: ConsentOverlay = _overlay()
	overlay.open_for(UserDataManager.teacher_settings)
	overlay.accept_check.button_pressed = true
	await overlay._on_accept_button_pressed()
	assert_eq(UserDataManager.teacher_settings.current_version_of(LegalDocuments.TERMS), "2")
	assert_eq(overlay.intro_label.text, tr("CONSENT_UPDATE_REQUIRED"))
	assert_true(overlay.visible)
	_accept_warnings()


func test_a_failed_acceptance_says_so_and_stays() -> void:
	UserDataManager.teacher_settings = _educator(_consents(null, null))
	var overlay: ConsentOverlay = _overlay()
	overlay.open_for(UserDataManager.teacher_settings)
	overlay.accept_check.button_pressed = true
	await overlay._on_accept_button_pressed()
	assert_eq(overlay.error_label.text, tr("RESEARCH_OFFLINE"))
	assert_true(overlay.visible)
	_accept_warnings()


func test_each_document_opens_from_the_overlay() -> void:
	var overlay: ConsentOverlay = _overlay()
	overlay.open_for(_educator(_consents(null, null)))
	overlay._on_read_pressed(LegalDocuments.TERMS)
	overlay._on_read_pressed(LegalDocuments.PRIVACY_POLICY)
	assert_eq(opened, [LegalDocuments.TERMS_URL, LegalDocuments.PRIVACY_POLICY_URL] as Array[String])
	_accept_warnings()

#endregion

#region The account page

func test_the_card_says_what_was_accepted_and_when() -> void:
	var records: Dictionary = _consents("1", null, "1", "1")
	assert_string_contains(LegalDocumentsCard.status_text(LegalDocuments.TERMS, records["terms"]), "21/12/2026")
	assert_string_contains(LegalDocumentsCard.status_text(LegalDocuments.PRIVACY_POLICY, records["privacy_policy"]),
			tr("CONSENT_NOT_RECORDED"))
	var older: Dictionary = _consents("1", "1", "2", "1")
	assert_string_contains(LegalDocumentsCard.status_text(LegalDocuments.TERMS, older["terms"]),
			tr("CONSENT_OLDER_ACCEPTED").format({"version": "1", "date": "21/12/2026"}))
	assert_eq(LegalDocumentsCard.status_text(LegalDocuments.TERMS, {}),
			LegalDocuments.title_of(LegalDocuments.TERMS, LegalDocuments.TERMS_VERSION), "a server without records")


func test_the_card_offers_the_acceptance_only_while_something_waits() -> void:
	UserDataManager.teacher_settings = _educator(_consents("1", "1"))
	var card: LegalDocumentsCard = (load(CARD_SCENE) as PackedScene).instantiate()
	add_child_autofree(card)
	assert_eq(card.rows.get_child_count(), 2)
	assert_false(card.accept_button.visible)
	card.show_consents(_educator(_consents("1", null)))
	assert_true(card.accept_button.visible)
	watch_signals(card)
	card._on_review_documents_button_pressed()
	assert_signal_emitted(card, "accept_requested")


func test_the_settings_and_the_research_home_carry_the_documents() -> void:
	# Detached: a settings screen's _ready checks the network.
	var settings_screen: Node = (load("res://sources/menus/settings/teacher_settings.tscn") as PackedScene).instantiate()
	autofree(settings_screen)
	for unique_name: String in ["%AccountOverlay", "%LegalDocumentsCard", "%ConsentBanner", "%ConsentOverlay"]:
		assert_not_null(settings_screen.get_node_or_null(unique_name), unique_name)
	assert_false((settings_screen.get_node("%AccountOverlay") as Control).visible)
	assert_false((settings_screen.get_node("%ConsentBanner") as Control).visible)
	var home: Node = (load(Research.HOME_SCENE_PATH) as PackedScene).instantiate()
	autofree(home)
	assert_not_null(home.get_node_or_null("%LegalDocumentsCard"))
	assert_not_null(home.get_node_or_null("%ConsentOverlay"))
	var welcome: Node = (load("res://sources/menus/welcome/welcome.tscn") as PackedScene).instantiate()
	autofree(welcome)
	assert_not_null(welcome.get_node_or_null("%ConsentOverlay"), "after a sign-in")

#endregion

func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["MY_ACCOUNT", "TERMS_OF_USE_VERSION", "PRIVACY_POLICY_VERSION", "READ_PRIVACY_POLICY",
				"READ_DOCUMENT", "ACCEPT_TERMS_AND_PRIVACY_POLICY", "LEGAL_DOCUMENT_NOT_OPENED",
				"LEGAL_DOCUMENTS_UPDATE_REQUIRED_REGISTER", "CONSENT_TITLE", "CONSENT_NEW_VERSIONS", "CONSENT_UNKNOWN",
				"CONSENT_UPDATE_REQUIRED", "CONSENT_ACCEPT", "CONSENT_ACCEPT_ERROR", "CONSENT_LATER",
				"CONSENT_ACCEPT_BUTTON", "CONSENT_ACCEPTED_ON", "CONSENT_NOT_RECORDED", "CONSENT_OLDER_ACCEPTED",
				"CONSENT_PENDING", "CONSENT_REVIEW", "CONSENT_BANNER"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
