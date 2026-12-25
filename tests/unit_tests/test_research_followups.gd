extends GutTest
## What the app does with the server's latest research and account answers: a
## researcher's own requests show no educator until accepted, "Data to delete", the
## researcher's profile, registration refusals, identifiers changed elsewhere, the
## reset code's channels, a request too large for the gateway, and the connectivity
## check on Kalulu's own /health.
##
## No request leaves: the screens talk to stand-ins (Research.api_override,
## AccountApi.override, ServerManager.probe_sender).

const ACCOUNT_ID: int = 987650091
const ACCOUNT_FOLDER: String = "account_987650091"
const PANEL_SCENE: String = "res://sources/menus/research/research_sharing_panel.tscn"
const WITHDRAWALS_SCENE: String = "res://sources/menus/research/research_withdrawals_card.tscn"
const PROFILE_SCENE: String = "res://sources/menus/research/researcher_profile_form.tscn"
const RESET_SCENE: String = "res://sources/menus/welcome/phone_reset_panel.tscn"


## Answers every request the research home makes without a server, and records them.
class FakeApi:
	extends RefCounted
	var calls: Array[String] = []
	var sent: Array[Dictionary] = []
	var answers: Dictionary = {}


	func _answer(route: String) -> Dictionary:
		calls.append(route)
		return answers.get(route, {"code": 0, "body": {}})


	func get_user_data() -> Dictionary:
		return _answer("get_user_data")


	func phone_accounts_open() -> bool:
		return false


	func research_code() -> Dictionary:
		return _answer("research_code")


	func research_shares() -> Dictionary:
		return _answer("research_shares")


	func research_export_status(_export_id: int = 0) -> Dictionary:
		return _answer("research_export_status")


	func data_export_status(_export_id: int = 0) -> Dictionary:
		return _answer("data_export_status")


	func set_researcher_profile(fields: Dictionary) -> Dictionary:
		sent.append(fields.duplicate())
		return _answer("set_researcher_profile")


var fake: FakeApi
var _saved_teacher: String
var _saved_settings: TeacherSettings


func before_each() -> void:
	fake = FakeApi.new()
	Research.api_override = fake
	AccountApi.override = fake
	var device: DeviceSettings = UserDataManager.get_device_settings()
	_saved_teacher = device.teacher
	_saved_settings = UserDataManager.teacher_settings
	# Straight onto the field: whatever is saved goes to this test's folder only.
	device.teacher = ACCOUNT_FOLDER
	DirAccess.make_dir_recursive_absolute("user://".path_join(ACCOUNT_FOLDER))


func after_each() -> void:
	Research.api_override = null
	AccountApi.override = null
	(ServerManager as ServerManagerClass).probe_sender = Callable()
	UserDataManager.get_device_settings().teacher = _saved_teacher
	UserDataManager.teacher_settings = _saved_settings
	if DirAccess.dir_exists_absolute("user://".path_join(ACCOUNT_FOLDER)):
		Utils.delete_directory_recursive("user://".path_join(ACCOUNT_FOLDER))


static func _researcher() -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = "ada@univ.example"
	settings.token = "a-token"
	settings.account_id = ACCOUNT_ID
	settings.role = TeacherSettings.Role.RESEARCHER
	settings.display_name = "Dr Ada Lovelace"
	settings.institution = "Université de Paris"
	settings.researcher_terms_version = Research.TERMS_VERSION
	settings.researcher_terms_current = Research.TERMS_VERSION
	return settings


static func _teacher() -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = "teacher@example.org"
	settings.token = "a-token"
	settings.account_id = ACCOUNT_ID
	settings.account_type = TeacherSettings.AccountType.TEACHER
	return settings


## The withdrawals of the research contract ("Withdrawals"), newest first.
static func _withdrawals() -> Array:
	return [
		{"educator": "E-7KQ2M4X9", "student": "S-7KQ2M4X9PA", "reason": "excluded", "withdrawn_at": "2026-12-22T09:30:00"},
		{"educator": "E-3HV8RT2Q", "student": null, "reason": "share_ended", "withdrawn_at": "2026-12-20T16:02:11"},
	]


func _panel(settings: TeacherSettings) -> ResearchSharingPanel:
	UserDataManager.teacher_settings = settings
	var panel: ResearchSharingPanel = (load(PANEL_SCENE) as PackedScene).instantiate()
	add_child_autofree(panel)
	return panel


#region A researcher's own requests

func test_a_request_the_researcher_sent_names_no_educator_until_accepted() -> void:
	var panel: ResearchSharingPanel = _panel(_researcher())
	var pending: Dictionary = {"share_id": 40, "status": "pending", "requested_by": "researcher", "direction": "outgoing",
			"created_at": "2026-12-21T10:00:00", "expires_at": "2027-01-20T10:00:00", "educator": null}
	assert_eq(panel.describe(pending), PackedStringArray([tr("RESEARCH_EDUCATOR_UNKNOWN"),
			tr("RESEARCH_EDUCATOR_HIDDEN_UNTIL_ACCEPTED")]))
	for status: String in ["refused", "expired", "revoked"]:
		var over: Dictionary = {"share_id": 41, "status": status, "requested_by": "researcher", "direction": "outgoing"}
		var lines: PackedStringArray = panel.describe(over)
		assert_eq(lines, PackedStringArray([tr("RESEARCH_EDUCATOR_UNKNOWN")]), "%s, with or without the key" % status)
		assert_false(" ".join(lines).contains("0"), "no student count made up for %s" % status)


func test_nothing_is_kept_from_an_earlier_answer() -> void:
	var with_summary: Dictionary = {"code": 200, "body": {"incoming": [], "active": [], "past": [], "pending_incoming_count": 0,
			"outgoing": [{"share_id": 40, "status": "pending", "direction": "outgoing", "created_at": "2026-12-21T10:00:00",
			"educator": {"ref": "E-7KQ2M4X9", "account_type": "teacher", "student_count": 24, "languages": ["fr_FR"]}}]}}
	fake.answers["research_shares"] = with_summary
	var panel: ResearchSharingPanel = _panel(_researcher())
	await panel.refresh()
	var without: Dictionary = with_summary.duplicate(true)
	without.body.outgoing[0].educator = null
	fake.answers["research_shares"] = without
	await panel.refresh()
	var shown: Dictionary = panel.shares.outgoing[0]
	assert_eq(panel.describe(shown)[0], tr("RESEARCH_EDUCATOR_UNKNOWN"), "the server's latest word, not the one before")
	_accept_warnings()


func test_an_expired_request_shows_the_day_the_server_expired_it() -> void:
	var panel: ResearchSharingPanel = _panel(_researcher())
	var expired: Dictionary = {"status": "expired", "direction": "outgoing", "decided_at": "2027-01-20T12:00:00",
			"ended_at": null, "educator": null}
	assert_eq(panel.past_status(expired), tr("RESEARCH_PAST_EXPIRED").format({"date": "20/01/2027"}))


func test_a_request_taken_back_reads_as_withdrawn_and_an_ended_share_as_ended() -> void:
	var panel: ResearchSharingPanel = _panel(_researcher())
	var taken_back: Dictionary = {"status": "revoked", "ended_by": "researcher", "ended_at": "2026-12-10T12:00:00",
			"decided_at": null}
	assert_eq(panel.past_status(taken_back), tr("RESEARCH_PAST_WITHDRAWN_BY_ME").format({"date": "10/12/2026"}))
	taken_back.decided_at = "2026-12-01T12:00:00"
	assert_eq(panel.past_status(taken_back), tr("RESEARCH_PAST_ENDED_BY_ME").format({"date": "10/12/2026"}))

#endregion

#region Data to delete

func test_the_panel_and_the_export_card_hand_on_the_withdrawals() -> void:
	fake.answers["research_shares"] = {"code": 200, "body": {"incoming": [], "outgoing": [], "active": [], "past": [],
			"pending_incoming_count": 0, "withdrawals": _withdrawals()}}
	var panel: ResearchSharingPanel = _panel(_researcher())
	watch_signals(panel)
	await panel.refresh()
	assert_signal_emitted_with_parameters(panel, "withdrawals_received", [_withdrawals()])
	var card: ResearchExportCard = (load("res://sources/menus/research/research_export_card.tscn") as PackedScene).instantiate()
	add_child_autofree(card)
	watch_signals(card)
	card._take_status({"code": 200, "body": {"export_id": 3, "status": "failed", "withdrawals": _withdrawals()}})
	assert_signal_emitted_with_parameters(card, "withdrawals_received", [_withdrawals()])
	_accept_warnings()


func test_an_educator_is_never_handed_withdrawals() -> void:
	fake.answers["research_shares"] = {"code": 200, "body": {"incoming": [], "outgoing": [], "active": [], "past": [],
			"pending_incoming_count": 0}}
	var panel: ResearchSharingPanel = _panel(_teacher())
	watch_signals(panel)
	await panel.refresh()
	assert_signal_not_emitted(panel, "withdrawals_received")
	_accept_warnings()


func test_each_withdrawal_names_its_pseudonyms_reason_and_date() -> void:
	var items: Array = _withdrawals()
	assert_eq(ResearchWithdrawalsCard.describe(items[0] as Dictionary), PackedStringArray([
			tr("RESEARCH_WITHDRAWAL_EDUCATOR").format({"ref": "E-7KQ2M4X9"}),
			tr("RESEARCH_WITHDRAWAL_STUDENT").format({"ref": "S-7KQ2M4X9PA"}),
			tr("RESEARCH_WITHDRAWAL_EXCLUDED").format({"date": "22/12/2026"})]))
	assert_eq(ResearchWithdrawalsCard.describe(items[1] as Dictionary)[1], tr("RESEARCH_WITHDRAWAL_ALL_DATA"),
			"no student: everything of this educator's")
	assert_eq(ResearchWithdrawalsCard.describe({"educator": "E-1", "student": null, "reason": "erased",
			"withdrawn_at": "2026-12-21T12:00:00"})[2], tr("RESEARCH_WITHDRAWAL_ERASED").format({"date": "21/12/2026"}))
	assert_eq(ResearchWithdrawalsCard.describe({"educator": "E-1", "reason": "something_new",
			"withdrawn_at": "2026-12-21T12:00:00"})[2], tr("RESEARCH_WITHDRAWAL_OTHER").format({"date": "21/12/2026"}),
			"a reason this app does not know still says when")


func test_the_new_ones_are_those_after_the_last_read_on_this_device() -> void:
	var items: Array = _withdrawals()
	assert_eq(ResearchWithdrawalsCard.unseen_count(items, ""), 2)
	assert_eq(ResearchWithdrawalsCard.unseen_count(items, "2026-12-21T00:00:00"), 1)
	assert_eq(ResearchWithdrawalsCard.unseen_count(items, "2026-12-22T09:30:00"), 0)
	assert_eq(ResearchWithdrawalsCard.newest(items, ""), "2026-12-22T09:30:00")
	assert_eq(ResearchWithdrawalsCard.newest([], "2026-12-01T00:00:00"), "2026-12-01T00:00:00")


func test_the_card_lists_them_counts_the_new_ones_and_keeps_what_was_read() -> void:
	UserDataManager.teacher_settings = _researcher()
	var card: ResearchWithdrawalsCard = (load(WITHDRAWALS_SCENE) as PackedScene).instantiate()
	add_child_autofree(card)
	assert_true(card.empty_label.visible, "nothing to delete yet")
	watch_signals(card)
	card.show_withdrawals(_withdrawals())
	assert_eq(card.list.get_child_count(), 2)
	assert_false(card.empty_label.visible)
	assert_true(card.badge.visible)
	assert_eq(card.badge.get_text(), "2")
	assert_true(card.mark_read_button.visible)
	assert_signal_emitted_with_parameters(card, "unseen_count_changed", [2])
	card._on_mark_read_button_pressed()
	assert_eq(UserDataManager.teacher_settings.research_withdrawals_seen_at, "2026-12-22T09:30:00")
	assert_false(card.badge.visible)
	assert_false(card.mark_read_button.visible)
	assert_signal_emitted_with_parameters(card, "unseen_count_changed", [0])
	assert_eq(card.list.get_child_count(), 2, "read, still listed: the duty stays")
	var saved: TeacherSettings = ResourceLoader.load(UserDataManager.get_teacher_settings_path(),
			"", ResourceLoader.CACHE_MODE_IGNORE) as TeacherSettings
	assert_eq(saved.research_withdrawals_seen_at, "2026-12-22T09:30:00", "kept on the device")
	_accept_warnings()


func test_the_research_home_puts_new_withdrawals_at_the_top() -> void:
	UserDataManager.teacher_settings = _researcher()
	var home: ResearcherHome = (load(Research.HOME_SCENE_PATH) as PackedScene).instantiate()
	add_child_autofree(home)
	assert_false(home.withdrawals_banner.visible)
	home._on_withdrawals_received(_withdrawals())
	assert_true(home.withdrawals_banner.visible)
	assert_eq(home.withdrawals_banner_label.text, tr("RESEARCH_WITHDRAWALS_BANNER").format({"count": 2}))
	home.withdrawals_card._on_mark_read_button_pressed()
	assert_false(home.withdrawals_banner.visible, "nothing new once read")
	await get_tree().process_frame
	_accept_warnings()

#endregion

#region The researcher's profile

func _profile_form() -> ResearcherProfileForm:
	UserDataManager.teacher_settings = _researcher()
	var form: ResearcherProfileForm = (load(PROFILE_SCENE) as PackedScene).instantiate()
	add_child_autofree(form)
	form._on_edit_profile_button_pressed()
	return form


func test_the_form_opens_on_the_account_s_name_and_sends_only_what_changed() -> void:
	var form: ResearcherProfileForm = _profile_form()
	assert_true(form.form.visible)
	assert_eq(form.display_name_field.text, "Dr Ada Lovelace")
	assert_eq(form.institution_field.text, "Université de Paris")
	assert_eq(form.request_body(), {})
	form.institution_field.text = "  Inria  "
	assert_eq(form.request_body(), {"institution": "Inria"})
	form.display_name_field.text = "Ada Lovelace"
	assert_eq(form.request_body(), {"display_name": "Ada Lovelace", "institution": "Inria"})


func test_nothing_is_sent_for_an_empty_field_or_no_change() -> void:
	var form: ResearcherProfileForm = _profile_form()
	await form._on_save_profile_button_pressed()
	assert_true(fake.sent.is_empty(), "no change, no request")
	assert_false(form.form.visible)
	form._on_edit_profile_button_pressed()
	form.display_name_field.text = "   "
	await form._on_save_profile_button_pressed()
	assert_true(fake.sent.is_empty())
	assert_eq(form.error_label.text, tr("RESEARCHER_DISPLAY_NAME_INVALID"))


func test_a_change_becomes_the_account_s_profile_on_this_device() -> void:
	var form: ResearcherProfileForm = _profile_form()
	fake.answers["set_researcher_profile"] = {"code": 200, "body": {"display_name": "Dr Ada Lovelace", "institution": "Inria"}}
	watch_signals(form)
	form.institution_field.text = "Inria"
	await form._on_save_profile_button_pressed()
	assert_eq(fake.sent, [{"institution": "Inria"}] as Array[Dictionary])
	assert_eq(UserDataManager.teacher_settings.institution, "Inria")
	assert_signal_emitted(form, "profile_changed")
	assert_true(form.result_label.visible)
	_accept_warnings()


func test_every_refusal_of_the_profile_is_worded() -> void:
	assert_eq(ResearcherProfileForm.refusal(400, {"error_code": "INVALID_DISPLAY_NAME", "max_length": 100}),
			tr("RESEARCHER_DISPLAY_NAME_INVALID"))
	assert_eq(ResearcherProfileForm.refusal(400, {"error_code": "INVALID_INSTITUTION", "max_length": 150}),
			tr("RESEARCHER_INSTITUTION_INVALID"))
	assert_eq(ResearcherProfileForm.refusal(400, {"error_code": "NOTHING_TO_CHANGE"}),
			tr("RESEARCHER_PROFILE_NOTHING_TO_CHANGE"))
	var limited: String = ResearcherProfileForm.refusal(429, {"error_code": "RATE_LIMITED", "retry_after": 3600})
	assert_eq(limited, tr("RESEARCHER_PROFILE_LIMIT").format({"wait": Research.wait_text({"retry_after": 3600})}))
	assert_string_contains(limited, "60")
	assert_eq(ResearcherProfileForm.refusal(0, {}), tr("RESEARCH_OFFLINE"))


func test_a_researcher_may_call_the_profile_and_consents_routes() -> void:
	for route: String in ["set_researcher_profile", "consents"]:
		assert_has(ServerManagerClass.RESEARCHER_ROUTES, route)

#endregion

#region Registration refusals

func test_every_registration_refusal_is_worded() -> void:
	assert_eq(RegisterWizard.registration_refusal(409, {"error_code": "IDENTIFIER_TAKEN", "field": "phone"}, false),
			tr("USED_PHONE_NUMBER"), "the field the server names")
	assert_eq(RegisterWizard.registration_refusal(409, {"error_code": "IDENTIFIER_TAKEN", "field": "email"}, true),
			tr("USED_EMAIL_ADDRESS"))
	assert_eq(RegisterWizard.registration_refusal(409, {"error_code": "IDENTIFIER_TAKEN"}, true), tr("USED_PHONE_NUMBER"))
	assert_eq(RegisterWizard.registration_refusal(400, {"error_code": "INVALID_EMAIL"}, false), tr("EMAIL_INVALID"))
	assert_eq(RegisterWizard.registration_refusal(400, {"error_code": "INVALID_PHONE"}, true), tr("PHONE_NUMBER_INVALID"))
	assert_eq(RegisterWizard.registration_refusal(400, {"error_code": "PHONE_NOT_MOBILE"}, true), tr("PHONE_NOT_MOBILE"))
	assert_eq(RegisterWizard.registration_refusal(400, {"error_code": "INVALID_ROLE"}, false), tr("REGISTER_INVALID_ROLE"))
	var limited: String = RegisterWizard.registration_refusal(429, {"error_code": "RATE_LIMITED", "retry_after": 600}, false)
	assert_eq(limited, tr("REGISTER_RATE_LIMITED").format({"wait": Research.wait_text({"retry_after": 600})}))
	assert_string_contains(limited, "10")


func test_a_registration_refusal_is_never_an_empty_card() -> void:
	assert_eq(RegisterWizard.registration_refusal(400, {"error": "Invalid password"}, false), tr("REGISTER_REFUSED"))
	assert_eq(RegisterWizard.registration_refusal(400, {}, false), tr("REGISTER_REFUSED"))
	assert_eq(RegisterWizard.registration_refusal(400, {"message": "Old server words"}, false), "Old server words")

#endregion

#region Identifiers changed on another device

func test_a_synchronization_brings_the_identifiers_changed_elsewhere() -> void:
	UserDataManager.teacher_settings = _teacher()
	var synchronizer: UserDatabaseSynchronizer = autofree(UserDatabaseSynchronizer.new())
	synchronizer._apply_server_response({"user": {"account_type": 1, "education_method": 0,
			"last_modified": "2026-12-22T10:00:00", "email": "new@example.org", "phone": "+33612345678"}})
	assert_eq(UserDataManager.teacher_settings.email, "new@example.org")
	assert_eq(UserDataManager.teacher_settings.phone, "+33612345678")
	synchronizer._apply_server_response({"user": {"account_type": 1, "education_method": 0,
			"last_modified": "2026-12-22T11:00:00", "email": null, "phone": "+33612345678"}})
	assert_eq(UserDataManager.teacher_settings.email, "", "an account left with its phone only")
	_accept_warnings()


func test_an_answer_without_identifiers_keeps_them() -> void:
	var settings: TeacherSettings = _teacher()
	assert_false(settings.refresh_identifiers({"consents": {}}))
	assert_eq(settings.email, "teacher@example.org")


func test_an_account_still_named_after_its_email_does_not_follow_it() -> void:
	var settings: TeacherSettings = _teacher()
	settings.account_id = 0
	assert_false(settings.refresh_identifiers({"email": "new@example.org"}), "its folder would be lost")
	assert_eq(settings.email, "teacher@example.org")


func test_the_research_home_takes_the_identifiers_from_the_server() -> void:
	UserDataManager.teacher_settings = _researcher()
	var home: ResearcherHome = (load(Research.HOME_SCENE_PATH) as PackedScene).instantiate()
	add_child_autofree(home)
	fake.answers["get_user_data"] = {"code": 200, "body": {"role": "researcher", "display_name": "Dr Ada Lovelace",
			"institution": "Université de Paris", "researcher_terms_version": "1", "researcher_terms_current": "1",
			"email": "ada@inria.example", "phone": null}}
	await home._refresh_account()
	assert_eq(UserDataManager.teacher_settings.email, "ada@inria.example")
	assert_eq(home.identifier_label.text, "ada@inria.example")
	await get_tree().process_frame
	_accept_warnings()


func test_the_settings_take_the_identifiers_from_the_server() -> void:
	UserDataManager.teacher_settings = _teacher()
	# The screen checks the connection as it opens: answered here, never sent.
	(ServerManager as ServerManagerClass).probe_sender = func(_url: String, _headers: PackedStringArray) -> bool: return false
	fake.answers["get_user_data"] = {"code": 200, "body": {"email": "moved@example.org", "phone": null, "consents": {}}}
	var screen: SettingsTeacherSettings = (load("res://sources/menus/settings/teacher_settings.tscn") as PackedScene).instantiate()
	add_child_autofree(screen)
	await screen._refresh_consents()
	assert_eq(UserDataManager.teacher_settings.email, "moved@example.org")
	assert_string_contains(screen.identifier_card.email_label.text, "moved@example.org")
	await get_tree().process_frame
	_accept_warnings()

#endregion

#region The reset code's channels

func test_the_unavailable_channel_is_named_from_the_server_s_list() -> void:
	var sms_refused: Dictionary = {"error_code": "CHANNEL_NOT_AVAILABLE", "channels": ["whatsapp"]}
	assert_eq(PhoneResetPanel.channels_not_offered(sms_refused, "sms"), PackedStringArray(["sms"]))
	assert_eq(PhoneResetPanel.message_for_request_failure(400, sms_refused, "sms"), "RESET_CODE_SMS_NOT_AVAILABLE")
	var whatsapp_refused: Dictionary = {"error_code": "CHANNEL_NOT_AVAILABLE", "channels": ["sms"]}
	assert_eq(PhoneResetPanel.channels_not_offered(whatsapp_refused, "whatsapp"), PackedStringArray(["whatsapp"]))
	assert_eq(PhoneResetPanel.message_for_request_failure(400, whatsapp_refused, "whatsapp"), "RESET_CODE_WHATSAPP_NOT_AVAILABLE")
	assert_eq(PhoneResetPanel.message_for_request_failure(400, {"error_code": "CHANNEL_NOT_AVAILABLE", "channels": []}, "sms"),
			"RESET_CODE_NO_CHANNEL")
	assert_eq(PhoneResetPanel.channels_not_offered({"error_code": "CHANNEL_NOT_AVAILABLE"}, "whatsapp"),
			PackedStringArray(["whatsapp"]), "a server without the list: the one asked for")


func test_only_the_unavailable_channel_is_switched_off() -> void:
	var panel: PhoneResetPanel = (load(RESET_SCENE) as PackedScene).instantiate()
	add_child_autofree(panel)
	panel.open_for("0612345678", "FR")
	panel.unavailable_channels = PackedStringArray(["whatsapp"])
	panel.send_button.disabled = true
	panel._refresh_resend_button()
	assert_false(panel.sms_button.disabled, "SMS is still offered")
	assert_eq(panel.resend_channel(), "sms")
	panel.channel = "sms"
	panel.unavailable_channels = PackedStringArray(["sms"])
	assert_eq(panel.resend_channel(), "sms")
	panel._refresh_resend_button()
	assert_true(panel.resend_button.disabled, "no channel left to send it again by")
	panel.channel = "whatsapp"
	panel._refresh_resend_button()
	assert_eq(panel.resend_channel(), "whatsapp", "again by WhatsApp when SMS is not offered")
	assert_eq(panel.resend_button.text, tr("RESEND_CODE_WHATSAPP"))
	assert_false(panel.resend_button.disabled)
	panel.open_for("+5491123456789", "")
	assert_true(panel.unavailable_channels.is_empty(), "another number, another country")
	assert_false(panel.send_button.disabled)

#endregion

#region A request too large for the gateway

func test_a_413_names_a_section_only_when_the_server_wrote_it() -> void:
	assert_true(UserDatabaseSynchronizer.names_a_section({"error_code": "SYNC_TOO_LARGE", "section": "sessions"}))
	assert_false(UserDatabaseSynchronizer.names_a_section({"message": "Request Entity Too Large"}))
	assert_false(UserDatabaseSynchronizer.names_a_section(null))
	assert_false(UserDatabaseSynchronizer.names_a_section({"section": ""}))


func test_a_413_without_a_section_halves_every_record_limit_down_to_a_floor() -> void:
	var synchronizer: UserDatabaseSynchronizer = autofree(UserDatabaseSynchronizer.new())
	assert_true(synchronizer.halve_record_limits())
	assert_eq(synchronizer.record_limits["sessions"], 250)
	assert_eq(synchronizer.record_limits["boss_sessions"], 100)
	for attempt: int in range(10):
		synchronizer.halve_record_limits()
	assert_eq(synchronizer.record_limits["sessions"], UserDatabaseSynchronizer.MIN_RECORD_LIMIT)
	assert_eq(synchronizer.record_limits["boss_sessions"], UserDatabaseSynchronizer.MIN_RECORD_LIMIT)
	assert_false(synchronizer.halve_record_limits(), "nothing smaller left to send")

#endregion

#region The connectivity check

func test_the_connectivity_check_asks_kalulu_s_own_health_route() -> void:
	var manager: ServerManagerClass = ServerManager as ServerManagerClass
	var asked: Array[String] = []
	var headers_sent: Array[PackedStringArray] = []
	manager.probe_sender = func(url: String, headers: PackedStringArray) -> bool:
		asked.append(url)
		headers_sent.append(headers)
		return true
	assert_true(await manager.check_internet_access())
	assert_eq(asked, [manager.environment_url + "health"] as Array[String])
	assert_false(asked[0].contains("google"), "nothing goes to a third party")
	assert_eq(headers_sent[0], ServerManagerClass.app_identity_headers(), "the app's identity, and no token")
	manager.probe_sender = func(_url: String, _headers: PackedStringArray) -> bool: return false
	assert_false(await manager.check_internet_access())


func test_only_a_diagnosis_asks_a_third_party() -> void:
	var manager: ServerManagerClass = ServerManager as ServerManagerClass
	var asked: Array[String] = []
	manager.probe_sender = func(url: String, _headers: PackedStringArray) -> bool:
		asked.append(url)
		return true
	assert_true(await manager.check_third_party_access())
	assert_eq(asked, [ServerManagerClass.THIRD_PARTY_PROBE_URL] as Array[String])

#endregion

#region Researcher terms

func test_the_researcher_terms_ask_to_act_on_the_data_to_delete() -> void:
	var was: String = TranslationServer.get_locale()
	var screens: Dictionary[String, String] = {"fr": "Données à supprimer", "es": "Datos que debe eliminar",
			"pt_BR": "Dados a excluir", "it": "Dati da eliminare"}
	for locale: String in screens.keys():
		TranslationServer.set_locale(locale)
		assert_eq(tr("RESEARCH_WITHDRAWALS_TITLE"), screens[locale])
		assert_string_contains(tr("RESEARCHER_TERMS_TEXT"), screens[locale], "the terms name the list in %s" % locale)
	TranslationServer.set_locale(was)

#endregion

func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	var keys: Array[String] = ["RESEARCH_EDUCATOR_UNKNOWN", "RESEARCH_EDUCATOR_HIDDEN_UNTIL_ACCEPTED",
			"RESEARCH_PAST_WITHDRAWN_BY_ME", "RESEARCH_WITHDRAWALS_TITLE", "RESEARCH_WITHDRAWALS_INFO",
			"RESEARCH_WITHDRAWALS_NONE", "RESEARCH_WITHDRAWALS_MARK_READ", "RESEARCH_WITHDRAWALS_BANNER",
			"RESEARCH_WITHDRAWALS_SHOW", "RESEARCH_WITHDRAWAL_EDUCATOR", "RESEARCH_WITHDRAWAL_STUDENT",
			"RESEARCH_WITHDRAWAL_ALL_DATA", "RESEARCH_WITHDRAWAL_SHARE_ENDED", "RESEARCH_WITHDRAWAL_EXCLUDED",
			"RESEARCH_WITHDRAWAL_ERASED", "RESEARCH_WITHDRAWAL_OTHER", "RESEARCH_WITHDRAWAL_NEW",
			"RESEARCHER_PROFILE_EDIT", "RESEARCHER_PROFILE_EDIT_INFO", "RESEARCHER_PROFILE_SAVED",
			"RESEARCHER_PROFILE_NOTHING_TO_CHANGE", "RESEARCHER_PROFILE_LIMIT", "REGISTER_RATE_LIMITED",
			"REGISTER_INVALID_ROLE", "REGISTER_REFUSED", "RESET_CODE_WHATSAPP_NOT_AVAILABLE", "RESET_CODE_NO_CHANNEL",
			"RESEND_CODE_WHATSAPP"]
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in keys:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
