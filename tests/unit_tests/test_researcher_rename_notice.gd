extends GutTest
## An educator is told, in the app, when a researcher they share with -- or who asked --
## changed name or institution: a line on the share for as long as the server sends
## `previous`, counted once in the badge. What was seen is kept on the device only.
##
## No request leaves: the panel talks to a stand-in (Research.api_override).

const ACCOUNT_FOLDER: String = "account_987650101"
const PANEL_SCENE: String = "res://sources/menus/research/research_sharing_panel.tscn"


class FakeApi:
	extends RefCounted
	var shares: Dictionary = {}


	func research_code() -> Dictionary:
		return {"code": 200, "body": {"code": "90210417"}}


	func research_shares() -> Dictionary:
		return {"code": 200, "body": shares.duplicate(true)} if not shares.is_empty() else {"code": 0, "body": {}}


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
	var settings: TeacherSettings = TeacherSettings.new()
	settings._language = "fr_FR"
	settings.email = "teacher@example.org"
	settings.token = "a-token"
	UserDataManager.teacher_settings = settings


func after_each() -> void:
	Research.api_override = null
	UserDataManager.get_device_settings().teacher = _saved_teacher
	UserDataManager.teacher_settings = _saved_settings
	if DirAccess.dir_exists_absolute("user://".path_join(ACCOUNT_FOLDER)):
		Utils.delete_directory_recursive("user://".path_join(ACCOUNT_FOLDER))


static func _person(display_name: String, institution: String, previous: Variant = null) -> Dictionary:
	return {"display_name": display_name, "institution": institution, "previous": previous}


## A /research_shares answer whose one share in force is with `researcher`.
static func _shares(researcher: Dictionary, pending: int = 0) -> Dictionary:
	return {"incoming": [], "outgoing": [], "past": [], "pending_incoming_count": pending,
			"active": [{"share_id": 12, "status": "accepted", "direction": "incoming",
					"decided_at": "2026-11-03T15:00:00", "researcher": researcher}]}


static func _renamed() -> Dictionary:
	return _person("Dr Dupont-Martin", "Inria", _person("Dr Dupont", "CNRS"))


func _panel() -> ResearchSharingPanel:
	var panel: ResearchSharingPanel = (load(PANEL_SCENE) as PackedScene).instantiate()
	add_child_autofree(panel)
	return panel


## The rename line of the only share in force, null when the row has none.
func _rename_line(panel: ResearchSharingPanel) -> Label:
	return panel.active_list.get_child(0).get_node_or_null("Row/Text/RenameLine") as Label


#region Wording

func test_a_new_name_is_said_with_the_institutions() -> void:
	assert_eq(Research.rename_text({"researcher": _renamed()}), tr("RESEARCH_RESEARCHER_RENAMED").format(
			{"before": "Dr Dupont (CNRS)", "after": "Dr Dupont-Martin (Inria)"}))


func test_a_new_institution_alone_is_said_as_that() -> void:
	var share: Dictionary = {"researcher": _person("Dr Dupont", "Inria", _person("Dr Dupont", "CNRS"))}
	assert_eq(Research.rename_text(share), tr("RESEARCH_INSTITUTION_CHANGED").format(
			{"name": "Dr Dupont", "before": "CNRS", "after": "Inria"}))


func test_nothing_is_said_when_nothing_changed() -> void:
	for researcher: Dictionary in [_person("Dr Dupont", "CNRS"), {"display_name": "Dr Dupont", "institution": "CNRS"},
			_person("Dr Dupont", "CNRS", _person("Dr Dupont", "CNRS")), {}]:
		assert_eq(Research.rename_text({"researcher": researcher}), "", str(researcher))
	assert_eq(Research.rename_text({"educator": null}), "", "a researcher's own list has no researcher")


func test_the_strings_are_translated_in_every_language() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["fr", "es", "pt_BR", "it"]:
		TranslationServer.set_locale(locale)
		for key: String in ["RESEARCH_RESEARCHER_RENAMED", "RESEARCH_INSTITUTION_CHANGED"]:
			assert_ne(tr(key), key, "%s in %s" % [key, locale])
			assert_string_contains(tr(key), "{before}")
			assert_string_contains(tr(key), "{after}")
	TranslationServer.set_locale(was)

#endregion

#region The row

func test_the_line_stays_as_long_as_the_server_sends_it_and_is_new_once() -> void:
	fake.shares = _shares(_renamed())
	var panel: ResearchSharingPanel = _panel()
	await panel.refresh()
	var text: String = Research.rename_text({"researcher": _renamed()})
	assert_eq(_rename_line(panel).text, tr("RESEARCH_WITHDRAWAL_NEW") + " · " + text)
	assert_eq(panel.first_new_rename_row(), panel.active_list.get_child(0), "where the settings scroll to")
	await panel.refresh()
	assert_string_starts_with(_rename_line(panel).text, tr("RESEARCH_WITHDRAWAL_NEW"), "still new until the panel is left")
	panel.hide()
	panel.show()
	await panel.refresh()
	assert_eq(_rename_line(panel).text, text, "seen, and still said")
	assert_null(panel.first_new_rename_row())
	fake.shares = _shares(_person("Dr Dupont-Martin", "Inria"))
	await panel.refresh()
	assert_null(_rename_line(panel), "gone with the server's `previous`")


func test_a_request_that_waits_says_it_too() -> void:
	fake.shares = {"active": [], "outgoing": [], "past": [], "pending_incoming_count": 1,
			"incoming": [{"share_id": 31, "status": "pending", "direction": "incoming",
					"created_at": "2026-12-21T10:00:00", "expires_at": "2027-01-20T10:00:00", "researcher": _renamed()}]}
	var panel: ResearchSharingPanel = _panel()
	await panel.refresh()
	assert_not_null(panel.incoming_list.get_child(0).get_node_or_null("Row/Text/RenameLine"))

#endregion

#region The badge

func test_a_change_is_counted_with_the_requests_until_seen() -> void:
	fake.shares = _shares(_renamed(), 2)
	watch_signals(UserDataManager)
	await UserDataManager.refresh_research_requests()
	assert_eq(UserDataManager.get_research_pending_count(), 2)
	assert_eq(UserDataManager.get_research_badge_count(), 3)
	assert_signal_emitted_with_parameters(UserDataManager, "research_badge_count_changed", [3])
	await _panel().refresh()
	assert_eq(UserDataManager.get_research_badge_count(), 2, "the requests still wait")
	assert_signal_emitted_with_parameters(UserDataManager, "research_badge_count_changed", [2])
	await UserDataManager.refresh_research_requests()
	assert_eq(UserDataManager.get_research_badge_count(), 2, "seen once, not counted again")


func test_a_second_change_counts_again() -> void:
	fake.shares = _shares(_renamed())
	await _panel().refresh()
	assert_eq(UserDataManager.get_research_badge_count(), 0)
	fake.shares = _shares(_person("Dr Martin", "Inria", _person("Dr Dupont", "CNRS")))
	await UserDataManager.refresh_research_requests()
	assert_eq(UserDataManager.get_research_badge_count(), 1)


func test_a_panel_closed_before_the_answer_marks_nothing() -> void:
	fake.shares = _shares(_renamed())
	var panel: ResearchSharingPanel = _panel()
	panel.hide()
	await panel.refresh()
	assert_eq(UserDataManager.get_research_badge_count(), 1)


func test_no_answer_keeps_what_was_counted() -> void:
	fake.shares = _shares(_renamed())
	await UserDataManager.refresh_research_requests()
	fake.shares = {}
	await UserDataManager.refresh_research_requests()
	assert_eq(UserDataManager.get_research_badge_count(), 1)


func test_what_was_seen_is_kept_on_disk_without_the_name() -> void:
	fake.shares = _shares(_renamed())
	await _panel().refresh()
	var path: String = UserDataManager.get_teacher_settings_path()
	var kept: TeacherSettings = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as TeacherSettings
	assert_true(Research.unseen_renames(fake.shares, kept.research_renames_seen).is_empty())
	assert_false(FileAccess.get_file_as_string(path).contains("Dupont"), "a fingerprint, not the researcher's name")

#endregion
