extends GutTest
## Sharing with researchers, both ways: the 8-digit codes, the requests the code's
## owner accepts or refuses, the shares and their end, the badge, and each student's
## "shared with researchers" box.
##
## No request leaves: the screens talk to a stand-in (Research.api_override) that
## answers what the research contract says the server answers.

const ACCOUNT_FOLDER: String = "account_987650043"
const PANEL_SCENE: String = "res://sources/menus/research/research_sharing_panel.tscn"
const UNLOCKS_SCENE: String = "res://sources/menus/settings/lesson_unlocks.tscn"
const SETTINGS_SCENE: String = "res://sources/menus/settings/teacher_settings.tscn"
## Not a real locale, so the student panel shows no lesson rows and needs no pack.
const MISSING_PACK: String = "zz_NONE"


## Answers the research requests without a server, and records them.
class FakeApi:
	extends RefCounted
	var calls: Array[String] = []
	var answers: Dictionary = {}


	func _answer(route: String) -> Dictionary:
		calls.append(route)
		return answers.get(route, {"code": 0, "body": {}})


	func research_code() -> Dictionary:
		return _answer("research_code")


	func regenerate_research_code() -> Dictionary:
		return _answer("regenerate_research_code")


	func research_shares() -> Dictionary:
		return _answer("research_shares")


	func research_share_request(code: String, message: String = "") -> Dictionary:
		return _answer("research_share_request:%s:%s" % [code, message])


	func answer_research_share(share_id: int, accept: bool) -> Dictionary:
		return _answer("answer_research_share:%d:%s" % [share_id, str(accept)])


	func end_research_share(share_id: int) -> Dictionary:
		return _answer("end_research_share:%d" % share_id)


	func set_student_research_sharing(code: int, shared: bool) -> Dictionary:
		return _answer("set_student_research_sharing:%d:%s" % [code, str(shared)])


var fake: FakeApi
var _saved_teacher: String
var _saved_settings: TeacherSettings


func before_each() -> void:
	fake = FakeApi.new()
	Research.api_override = fake
	var device: DeviceSettings = UserDataManager.get_device_settings()
	_saved_teacher = device.teacher
	_saved_settings = UserDataManager.teacher_settings
	# Straight onto the field: whatever is saved goes to this test's folder only.
	device.teacher = ACCOUNT_FOLDER
	DirAccess.make_dir_recursive_absolute("user://".path_join(ACCOUNT_FOLDER))


func after_each() -> void:
	Research.api_override = null
	UserDataManager.get_device_settings().teacher = _saved_teacher
	UserDataManager.teacher_settings = _saved_settings
	if DirAccess.dir_exists_absolute("user://".path_join(ACCOUNT_FOLDER)):
		Utils.delete_directory_recursive("user://".path_join(ACCOUNT_FOLDER))


## A teacher with three students, signed in, in memory only.
static func _teacher() -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = "teacher@example.org"
	settings.token = "a-token"
	settings.account_type = TeacherSettings.AccountType.TEACHER
	var device_students: Array[StudentData] = []
	for code: int in [123, 124, 125]:
		var student: StudentData = StudentData.new()
		student.code = code
		student.locale = MISSING_PACK
		device_students.append(student)
	settings.students[1] = device_students
	return settings


static func _researcher() -> TeacherSettings:
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = "ada@univ.example"
	settings.token = "a-token"
	settings.role = TeacherSettings.Role.RESEARCHER
	settings.display_name = "Dr Ada Lovelace"
	return settings


## What /research_shares answers an educator (research contract, "A share").
static func _educator_shares() -> Dictionary:
	var ada: Dictionary = {"display_name": "Dr Ada Lovelace", "institution": "Université de Paris"}
	return {"code": 200, "body": {
		"incoming": [{"share_id": 31, "status": "pending", "requested_by": "researcher", "direction": "incoming",
				"created_at": "2026-12-21T10:00:00", "expires_at": "2027-01-20T10:00:00", "researcher": ada}],
		"outgoing": [],
		"active": [{"share_id": 12, "status": "accepted", "direction": "outgoing", "decided_at": "2026-11-03T15:00:00",
				"last_downloaded_at": "2026-12-22T08:14:03",
				"researcher": {"display_name": "Pr Jean Piaget", "institution": "Université de Genève"}}],
		"past": [], "pending_incoming_count": 1, "parental_authorisation_required": true}}


static func _researcher_shares() -> Dictionary:
	return {"code": 200, "body": {
		"incoming": [{"share_id": 31, "status": "pending", "requested_by": "educator", "direction": "incoming",
				"message": "École Jules Ferry, CP B", "created_at": "2026-12-21T10:00:00",
				"expires_at": "2027-01-20T10:00:00", "educator": {"ref": "E-7KQ2M4X9", "account_type": "teacher",
				"student_count": 24, "languages": ["es_AR", "fr_FR"]}}],
		"outgoing": [], "active": [], "past": [], "pending_incoming_count": 1}}


func _panel(settings: TeacherSettings) -> ResearchSharingPanel:
	UserDataManager.teacher_settings = settings
	var panel: ResearchSharingPanel = (load(PANEL_SCENE) as PackedScene).instantiate()
	add_child_autofree(panel)
	return panel


#region Codes

func test_a_code_is_shown_in_two_groups_and_read_without_them() -> void:
	assert_eq(Research.format_code("48151623"), "4815 1623")
	assert_eq(Research.normalize_code(" 4815 1623 "), "48151623")
	assert_eq(Research.normalize_code("4815-1623"), "48151623", "dashes are left out, as the server does")
	assert_eq(Research.normalize_code("4815162"), "", "seven digits are not a code")
	assert_eq(Research.normalize_code("4815162a"), "")


func test_a_date_is_the_day_written_the_way_every_language_of_the_app_does() -> void:
	assert_eq(Research.format_date("2026-12-21T12:00:00"), "21/12/2026")
	assert_eq(Research.format_date(null), "")
	assert_eq(Research.format_date(""), "")


func test_every_refusal_of_a_code_is_worded() -> void:
	for error_code: String in ["INVALID_CODE", "OWN_CODE", "CODE_NOT_FOUND", "MESSAGE_TOO_LONG", "ALREADY_REQUESTED",
			"ALREADY_SHARED", "REQUEST_BLOCKED", "TOO_MANY_ATTEMPTS", "TOO_MANY_PENDING"]:
		var text: String = Research.share_request_refusal(400, {"error_code": error_code, "retry_after": 3600,
				"until": "2027-01-20T10:00:00", "max_pending": 20})
		assert_false(text.is_empty(), error_code)
		assert_false(text.begins_with("RESEARCH_"), "%s is translated" % error_code)
	assert_string_contains(Research.share_request_refusal(409, {"error_code": "REQUEST_BLOCKED",
			"until": "2027-01-20T12:00:00"}), "20/01/2027", "says from when a new request can go")
	assert_string_contains(Research.share_request_refusal(429, {"error_code": "TOO_MANY_PENDING", "max_pending": 20}), "20")
	assert_eq(Research.share_request_refusal(0, {}), tr("RESEARCH_OFFLINE"))

#endregion

#region The panel, for an educator

func test_an_educator_sees_the_researcher_s_name_and_institution_and_never_more() -> void:
	fake.answers["research_code"] = {"code": 200, "body": {"code": "90210417", "parental_authorisation_required": true}}
	fake.answers["research_shares"] = _educator_shares()
	var panel: ResearchSharingPanel = _panel(_teacher())
	await panel.refresh()
	assert_eq(panel.code_label.text, "9021 0417")
	assert_eq(panel.incoming_list.get_child_count(), 1)
	assert_eq(panel.describe(_educator_shares().body.incoming[0]),
			PackedStringArray(["Dr Ada Lovelace", "Université de Paris"]))
	assert_false(panel.incoming_empty_label.visible)
	assert_eq(panel.active_list.get_child_count(), 1)
	assert_false(panel.outgoing_section.visible, "nothing of its own waits")
	assert_true(panel.message_field.visible, "an educator's request may carry a message")


func test_a_teacher_is_told_sharing_needs_the_parents_authorisation() -> void:
	fake.answers["research_code"] = {"code": 200, "body": {"code": "90210417", "parental_authorisation_required": true}}
	fake.answers["research_shares"] = _educator_shares()
	var panel: ResearchSharingPanel = _panel(_teacher())
	await panel.refresh()
	assert_true(panel.disclaimer_banner.visible)
	assert_eq(panel.disclaimer_label.text, tr("RESEARCH_TEACHER_DISCLAIMER"))


func test_a_parent_shares_their_own_child_and_gets_no_disclaimer() -> void:
	var shares: Dictionary = _educator_shares()
	shares.body.parental_authorisation_required = false
	fake.answers["research_code"] = {"code": 200, "body": {"code": "90210417", "parental_authorisation_required": false}}
	fake.answers["research_shares"] = shares
	var settings: TeacherSettings = _teacher()
	settings.account_type = TeacherSettings.AccountType.PARENT
	var panel: ResearchSharingPanel = _panel(settings)
	await panel.refresh()
	assert_false(panel.disclaimer_banner.visible)


func test_the_badge_follows_the_requests_waiting() -> void:
	fake.answers["research_shares"] = _educator_shares()
	var panel: ResearchSharingPanel = _panel(_teacher())
	watch_signals(UserDataManager)
	await panel.refresh()
	assert_eq(UserDataManager.get_research_pending_count(), 1)
	assert_signal_emitted_with_parameters(UserDataManager, "research_badge_count_changed", [1])


func test_entering_a_researcher_s_code_sends_a_request_with_the_message() -> void:
	fake.answers["research_share_request:48151623:École Jules Ferry"] = {"code": 201, "body": {"share": {"status": "pending"}}}
	var panel: ResearchSharingPanel = _panel(_teacher())
	panel.code_field.text = "4815 1623"
	panel.message_field.text = "École Jules Ferry"
	await panel._on_send_button_pressed()
	assert_has(fake.calls, "research_share_request:48151623:École Jules Ferry")
	assert_eq(panel.enter_result_label.text, tr("RESEARCH_REQUEST_SENT"))
	assert_eq(panel.code_field.text, "", "cleared for the next one")
	assert_has(fake.calls, "research_shares", "and the lists read again")


func test_the_next_visit_starts_with_an_empty_form() -> void:
	var panel: ResearchSharingPanel = _panel(_teacher())
	panel.code_field.text = "1234"
	panel.message_field.text = "École Jules Ferry"
	await panel._on_send_button_pressed()
	assert_true(panel.enter_result_label.visible)
	panel.hide()
	panel.show()
	assert_false(panel.enter_result_label.visible)
	assert_eq(panel.code_field.text + panel.message_field.text, "")


func test_a_request_the_other_side_had_sent_is_accepted_by_entering_their_code() -> void:
	fake.answers["research_share_request:48151623:"] = {"code": 200, "body": {"share": {"status": "accepted"}}}
	var panel: ResearchSharingPanel = _panel(_teacher())
	panel.code_field.text = "48151623"
	await panel._on_send_button_pressed()
	assert_eq(panel.enter_result_label.text, tr("RESEARCH_REQUEST_ACCEPTED_BOTH"))


func test_a_malformed_code_or_one_s_own_is_refused_before_anything_is_sent() -> void:
	var panel: ResearchSharingPanel = _panel(_teacher())
	panel.own_code = "90210417"
	panel.code_field.text = "1234"
	await panel._on_send_button_pressed()
	assert_eq(panel.enter_result_label.text, tr("RESEARCH_CODE_INVALID"))
	panel.code_field.text = "9021 0417"
	await panel._on_send_button_pressed()
	assert_eq(panel.enter_result_label.text, tr("RESEARCH_CODE_OWN"))
	assert_true(fake.calls.is_empty(), "nothing was sent: not counted as a wrong code either")


func test_a_wrong_code_says_so_without_saying_whose_it_is() -> void:
	fake.answers["research_share_request:11112222:"] = {"code": 404, "body": {"error_code": "CODE_NOT_FOUND"}}
	var panel: ResearchSharingPanel = _panel(_teacher())
	panel.code_field.text = "11112222"
	await panel._on_send_button_pressed()
	assert_eq(panel.enter_result_label.text, tr("RESEARCH_CODE_NOT_FOUND"))
	assert_eq(panel.code_field.text, "11112222", "kept, to be corrected")


func test_accepting_and_refusing_answer_the_request_and_read_the_lists_again() -> void:
	fake.answers["answer_research_share:31:true"] = {"code": 200, "body": {"share": {"status": "accepted"}}}
	fake.answers["answer_research_share:32:false"] = {"code": 200, "body": {"share": {"status": "refused"}}}
	var panel: ResearchSharingPanel = _panel(_teacher())
	await panel._answer(31, true)
	await panel._answer(32, false)
	assert_has(fake.calls, "answer_research_share:31:true")
	assert_has(fake.calls, "answer_research_share:32:false")
	assert_eq(fake.calls.count("research_shares"), 2)


func test_a_request_answered_already_says_so() -> void:
	fake.answers["answer_research_share:31:true"] = {"code": 409, "body": {"error_code": "NOT_PENDING", "status": "expired"}}
	var panel: ResearchSharingPanel = _panel(_teacher())
	await panel._answer(31, true)
	assert_true(panel.status_label.visible)
	assert_eq(panel.status_label.text, tr("RESEARCH_SHARE_ALREADY_OVER"))


func test_removing_a_researcher_s_access_is_asked_first() -> void:
	fake.answers["research_shares"] = _educator_shares()
	fake.answers["end_research_share:12"] = {"code": 200, "body": {"share": {"status": "revoked", "ended_by": "educator"}}}
	var panel: ResearchSharingPanel = _panel(_teacher())
	await panel.refresh()
	panel._confirm_end(_educator_shares().body.active[0])
	assert_true(panel.end_share_popup.visible)
	assert_string_contains(panel.end_share_popup.content_text, "Pr Jean Piaget")
	assert_false(fake.calls.has("end_research_share:12"), "nothing ends before the confirmation")
	await panel._on_end_share_popup_accepted()
	assert_has(fake.calls, "end_research_share:12")


func test_an_educator_sees_when_each_researcher_last_downloaded() -> void:
	var panel: ResearchSharingPanel = _panel(_teacher())
	var row: Control = panel._active_row(_educator_shares().body.active[0])
	add_child_autofree(row)
	var texts: PackedStringArray = []
	for label: Node in row.find_children("*", "Label", true, false):
		texts.append((label as Label).text)
	assert_has(texts, tr("RESEARCH_SHARED_SINCE").format({"date": Research.format_date("2026-11-03T15:00:00")})
			+ "\n" + tr("RESEARCH_LAST_DOWNLOAD").format({"date": Research.format_date("2026-12-22T08:14:03")}))


func test_a_new_code_replaces_the_old_one_on_screen() -> void:
	fake.answers["regenerate_research_code"] = {"code": 200, "body": {"code": "77778888"}}
	var panel: ResearchSharingPanel = _panel(_teacher())
	panel.own_code = "90210417"
	await panel._on_regenerate_popup_accepted()
	assert_eq(panel.code_label.text, "7777 8888")

#endregion

#region The panel, for a researcher

func test_a_researcher_sees_the_account_type_students_languages_and_message() -> void:
	fake.answers["research_code"] = {"code": 200, "body": {"code": "48151623"}}
	fake.answers["research_shares"] = _researcher_shares()
	var panel: ResearchSharingPanel = _panel(_researcher())
	await panel.refresh()
	var lines: PackedStringArray = panel.describe(_researcher_shares().body.incoming[0])
	assert_eq(lines[0], tr("RESEARCH_EDUCATOR_TEACHER").format({"ref": "E-7KQ2M4X9"}))
	assert_string_contains(lines[1], "24")
	assert_string_contains(lines[1], Utils.SUPPORTED_LOCALES["es_AR"])
	assert_string_contains(lines[2], "École Jules Ferry, CP B")
	assert_false(panel.disclaimer_banner.visible, "a researcher shares no student")
	assert_false(panel.message_field.visible, "the server refuses a researcher's message")
	assert_eq(panel.enter_heading.text, tr("RESEARCH_ASK_EDUCATOR"))


func test_a_researcher_ends_a_share_rather_than_removing_access() -> void:
	var panel: ResearchSharingPanel = _panel(_researcher())
	var share: Dictionary = {"share_id": 5, "status": "accepted", "decided_at": "2026-11-03T15:00:00",
			"educator": {"ref": "E-M8ZRB4QN", "account_type": "parent", "student_count": 1, "languages": ["fr_FR"]}}
	panel._confirm_end(share)
	assert_eq(panel.end_share_popup.title_text, "RESEARCH_END_SHARE")
	assert_string_contains(panel.end_share_popup.content_text, "E-M8ZRB4QN")


func test_new_terms_stop_the_panel_and_are_asked_for() -> void:
	fake.answers["research_code"] = {"code": 403, "body": {"error_code": "TERMS_NOT_ACCEPTED", "researcher_terms_version": "2"}}
	var panel: ResearchSharingPanel = _panel(_researcher())
	watch_signals(panel)
	await panel.refresh()
	assert_signal_emitted(panel, "terms_required")
	assert_false(fake.calls.has("research_shares"), "nothing more is asked until they are accepted")


func test_every_way_a_share_ends_is_worded_from_each_side() -> void:
	var researcher_panel: ResearchSharingPanel = _panel(_researcher())
	var refused: Dictionary = {"status": "refused", "direction": "outgoing", "decided_at": "2026-12-02T12:00:00"}
	assert_eq(researcher_panel.past_status(refused), tr("RESEARCH_PAST_REFUSED_BY_OTHER").format({"date": "02/12/2026"}))
	refused.direction = "incoming"
	assert_eq(researcher_panel.past_status(refused), tr("RESEARCH_PAST_REFUSED_BY_ME").format({"date": "02/12/2026"}))
	var ended: Dictionary = {"status": "revoked", "ended_by": "educator", "ended_at": "2026-12-10T12:00:00"}
	assert_eq(researcher_panel.past_status(ended), tr("RESEARCH_PAST_ENDED_BY_EDUCATOR").format({"date": "10/12/2026"}))
	ended.ended_by = "researcher"
	assert_eq(researcher_panel.past_status(ended), tr("RESEARCH_PAST_ENDED_BY_ME").format({"date": "10/12/2026"}))
	UserDataManager.teacher_settings = _teacher()
	assert_eq(researcher_panel.past_status(ended), tr("RESEARCH_PAST_ENDED_BY_RESEARCHER").format({"date": "10/12/2026"}),
			"an educator reads who ended it")
	var expired: Dictionary = {"status": "expired", "expires_at": "2027-01-20T12:00:00"}
	assert_eq(researcher_panel.past_status(expired), tr("RESEARCH_PAST_EXPIRED").format({"date": "20/01/2027"}))

#endregion

#region The badge

func test_the_badge_shows_a_count_and_hides_at_zero() -> void:
	var button: Button = Button.new()
	button.size = Vector2(120, 120)
	add_child_autofree(button)
	var badge: CountBadge = CountBadge.attach_to(button)
	badge.set_count(0)
	assert_false(badge.visible)
	badge.set_count(3)
	assert_true(badge.visible)
	assert_eq(badge.get_text(), "3")
	badge.set_count(12)
	assert_eq(badge.get_text(), "9+")


func test_the_requests_are_counted_at_each_synchronization() -> void:
	fake.answers["research_shares"] = {"code": 200, "body": {"pending_incoming_count": 2}}
	UserDataManager.teacher_settings = _teacher()
	await UserDataManager.refresh_research_requests()
	assert_eq(UserDataManager.get_research_pending_count(), 2)


func test_no_answer_keeps_the_last_count() -> void:
	UserDataManager.teacher_settings = _teacher()
	UserDataManager.teacher_settings.research_pending_count = 1
	await UserDataManager.refresh_research_requests()
	assert_eq(UserDataManager.get_research_pending_count(), 1)


func test_a_guest_is_never_asked_about() -> void:
	var settings: TeacherSettings = _teacher()
	settings.is_guest = true
	settings.token = ""
	UserDataManager.teacher_settings = settings
	await UserDataManager.refresh_research_requests()
	assert_true(fake.calls.is_empty())


func test_the_settings_have_a_researchers_button_and_screen() -> void:
	var screen: Node = (load(SETTINGS_SCENE) as PackedScene).instantiate()
	autofree(screen)
	for unique_name: String in ["%ResearchButton", "%ResearchOverlay", "%ResearchSharingPanel"]:
		assert_not_null(screen.get_node_or_null(unique_name), unique_name)
	assert_false((screen.get_node("%ResearchOverlay") as Control).visible, "closed at load")
	for method: String in ["_on_research_button_pressed", "_on_research_close_button_pressed",
			"report_research_sharing_failure"]:
		assert_true(screen.has_method(method), method)

#endregion

#region Each student's box

func test_every_student_list_carries_the_box() -> void:
	var settings: TeacherSettings = _teacher()
	settings.update_from_dict({"students": {"1": [{"code": 123, "research_shared": false}, {"code": 124}]}})
	assert_false(settings.get_student_with_code(123).research_shared)
	assert_true(settings.get_student_with_code(124).research_shared, "ticked by default")
	settings.set_data_student_with_code(124, 1, "", 7, "2026-12-21T10:00:00", "", false)
	assert_false(settings.get_student_with_code(124).research_shared, "and in a synchronized profile")
	settings.set_data_student_with_code(124, 1, "", 7, "2026-12-21T10:00:00", "", null)
	assert_false(settings.get_student_with_code(124).research_shared, "a profile without it keeps it")


func _unlocks(settings: TeacherSettings) -> LessonUnlocks:
	UserDataManager.teacher_settings = settings
	var unlocks: LessonUnlocks = (load(UNLOCKS_SCENE) as PackedScene).instantiate()
	add_child_autofree(unlocks)
	unlocks.device = 1
	unlocks.student = 124
	return unlocks


func test_the_box_shows_the_student_s_choice_with_the_teacher_s_reminder() -> void:
	var settings: TeacherSettings = _teacher()
	settings.get_student_with_code(124).research_shared = false
	var unlocks: LessonUnlocks = _unlocks(settings)
	assert_true(unlocks.research_row.visible)
	assert_false(unlocks.research_shared_check.button_pressed)
	assert_true(unlocks.research_disclaimer_label.visible, "a teacher needs the parents' authorisation")
	_accept_warnings()


func test_a_parent_is_not_given_the_reminder_and_a_guest_has_no_box() -> void:
	var settings: TeacherSettings = _teacher()
	settings.account_type = TeacherSettings.AccountType.PARENT
	var unlocks: LessonUnlocks = _unlocks(settings)
	assert_true(unlocks.research_shared_check.button_pressed, "ticked by default")
	assert_false(unlocks.research_disclaimer_label.visible)
	settings.is_guest = true
	unlocks.student = 124
	assert_false(unlocks.research_row.visible, "no researcher can reach a guest")
	_accept_warnings()


func test_unticking_tells_the_server_first() -> void:
	fake.answers["set_student_research_sharing:124:false"] = {"code": 200,
			"body": {"code": 124, "research_shared": false, "updated_at": "2026-12-22T09:00:00"}}
	var unlocks: LessonUnlocks = _unlocks(_teacher())
	unlocks.research_shared_check.button_pressed = false
	var student: StudentData = UserDataManager.teacher_settings.get_student_with_code(124)
	student.last_modified = "2026-12-22T10:00:00"
	await unlocks._on_research_shared_check_pressed()
	assert_has(fake.calls, "set_student_research_sharing:124:false")
	assert_false(student.research_shared)
	assert_eq(student.last_modified, "2026-12-22T10:00:00", "a new name not sent yet still goes up")
	_accept_warnings()


func test_a_box_the_server_was_not_told_about_goes_back() -> void:
	var unlocks: LessonUnlocks = _unlocks(_teacher())
	unlocks.research_shared_check.button_pressed = false
	await unlocks._on_research_shared_check_pressed()
	assert_true(unlocks.research_shared_check.button_pressed, "back where it was: nothing changed on the server")
	assert_true(UserDataManager.teacher_settings.get_student_with_code(124).research_shared)
	_accept_warnings()

#endregion

func test_the_new_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	var keys: Array[String] = []
	for row: String in FileAccess.get_file_as_string("res://kalulu_localization.csv").split("\n"):
		var key: String = row.get_slice(",", 0)
		if key.begins_with("RESEARCH_") and not key.begins_with("RESEARCHER_") and key != "RESEARCH_HOME_TITLE":
			keys.append(key)
	assert_gt(keys.size(), 60)
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in keys:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
	TranslationServer.set_locale(was)


func _accept_warnings() -> void:
	for tracked_error: GutTrackedError in get_errors():
		tracked_error.handled = true
