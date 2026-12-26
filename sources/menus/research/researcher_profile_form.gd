class_name ResearcherProfileForm
extends VBoxContainer
## Changes the researcher's declared name and institution (/set_researcher_profile):
## what every educator sees of them, on requests and shares alike. A move to another
## laboratory, a typo; the server allows a few changes a day, so a name an educator
## knows does not keep changing under them.
##
## Only the fields that changed are sent. On success the account on this device takes
## the server's values.

## The account's name or institution changed, and this device has the new ones.
signal profile_changed()

var _busy: bool = false

@onready var edit_button: Button = %EditProfileButton
@onready var result_label: Label = %ProfileResultLabel
@onready var form: Control = %ProfileForm
@onready var display_name_field: LineEdit = %DisplayNameField
@onready var institution_field: LineEdit = %InstitutionField
@onready var error_label: Label = %ProfileErrorLabel
@onready var save_button: Button = %SaveProfileButton


func _ready() -> void:
	display_name_field.max_length = Research.DISPLAY_NAME_MAX_LENGTH
	institution_field.max_length = Research.INSTITUTION_MAX_LENGTH
	form.hide()
	result_label.hide()
	error_label.hide()


func _on_edit_profile_button_pressed() -> void:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	display_name_field.text = settings.display_name if settings else ""
	institution_field.text = settings.institution if settings else ""
	result_label.hide()
	error_label.hide()
	edit_button.hide()
	form.show()


func _on_cancel_profile_button_pressed() -> void:
	_close_form()


func _close_form() -> void:
	form.hide()
	edit_button.show()


## What /set_researcher_profile is sent for what the form holds: the fields that
## differ from the account's, trimmed. {} when nothing changed.
func request_body() -> Dictionary:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	var body: Dictionary = {}
	var display_name: String = display_name_field.text.strip_edges()
	var institution: String = institution_field.text.strip_edges()
	if not settings or display_name != settings.display_name:
		body["display_name"] = display_name
	if not settings or institution != settings.institution:
		body["institution"] = institution
	return body


## What is wrong with the form before anything is sent, as a translation key; "" for
## nothing. Both are required, on one line, as at registration.
func form_problem() -> String:
	if display_name_field.text.strip_edges().is_empty():
		return "RESEARCHER_DISPLAY_NAME_INVALID"
	if institution_field.text.strip_edges().is_empty():
		return "RESEARCHER_INSTITUTION_INVALID"
	return ""


func _on_save_profile_button_pressed() -> void:
	if _busy:
		return
	var problem: String = form_problem()
	if not problem.is_empty():
		_show_error(tr(problem))
		return
	var body: Dictionary = request_body()
	if body.is_empty():
		# Nothing to send: the account already has these.
		_close_form()
		return
	_busy = true
	save_button.disabled = true
	error_label.hide()
	var res: Dictionary = await Research.api().set_researcher_profile(body)
	if not is_inside_tree():
		return
	_busy = false
	save_button.disabled = false
	var code: int = int(res.get("code", 0))
	var answer: Dictionary = res.body if res.get("body") is Dictionary else {}
	if code == 200:
		_take_profile(answer)
		return
	Log.info("ResearcherProfileForm: The profile was not changed (code %d, %s)" % [code, str(answer.get("error_code", ""))])
	_show_error(refusal(code, answer))


## Keeps the server's answer as the account's name and institution on this device.
func _take_profile(answer: Dictionary) -> void:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if settings:
		if answer.get("display_name") is String:
			settings.display_name = answer.display_name
		if answer.get("institution") is String:
			settings.institution = answer.institution
		UserDataManager.save_teacher_settings()
	Log.info("ResearcherProfileForm: The researcher's profile was changed")
	_close_form()
	result_label.text = tr("RESEARCHER_PROFILE_SAVED")
	result_label.show()
	profile_changed.emit()


## What to say when the server did not change the profile. Translated already, since
## the daily limit carries a wait.
static func refusal(code: int, body: Dictionary) -> String:
	match str(body.get("error_code", "")):
		"INVALID_DISPLAY_NAME":
			return TranslationServer.translate("RESEARCHER_DISPLAY_NAME_INVALID")
		"INVALID_INSTITUTION":
			return TranslationServer.translate("RESEARCHER_INSTITUTION_INVALID")
		"NOTHING_TO_CHANGE":
			return TranslationServer.translate("RESEARCHER_PROFILE_NOTHING_TO_CHANGE")
		"RATE_LIMITED":
			return TranslationServer.translate("RESEARCHER_PROFILE_LIMIT").format({"wait": Research.wait_text(body)})
	return TranslationServer.translate(Research.failure_message(code, body))


func _show_error(text: String) -> void:
	error_label.text = text
	error_label.show()
