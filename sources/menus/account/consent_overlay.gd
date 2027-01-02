class_name ConsentOverlay
extends Control
## The terms of use and the privacy policy, when the server says the account has not
## accepted the versions in force (`consents.required`): which documents, a button to
## read each, an unticked box, and Accept or Later.
##
## It never blocks: the server serves an account whatever its consents, and children's
## play does not stop over a document update. Later closes it, and it comes back the
## next time the app is opened (offered once per run), with a banner in the settings
## until then. To make it blocking, hide the Later button and keep the screens that
## open it from going on until `closed` says accepted -- the server would then need
## to refuse service too, which it does not (see the backend's GDPR contract).
##
## Documents this app does not carry -- a version newer than LegalDocuments' --
## cannot be accepted here: the overlay says to update Kalulu, and only closes.

## The overlay closed: accepted, or put off for later.
signal closed(accepted: bool)

## The tick that fills the box in, as on the registration's conditions step.
const TICK_ICON_PATH: String = "res://assets/menus/icons/done.svg"

## The accounts, by their folder on this device, the overlay has been put in front of
## in this run of the app, so a screen opening again does not ask again. Accepting or
## not, once is enough; another account signing in is asked for itself.
static var offered_this_run: Array[String] = []

## The documents on screen, the ones still to accept.
var documents: Array[String] = []
var _busy: bool = false

@onready var intro_label: Label = %ConsentIntroLabel
@onready var documents_list: VBoxContainer = %ConsentDocuments
@onready var accept_row: Control = %ConsentAcceptRow
@onready var accept_check: Button = %ConsentAcceptCheck
@onready var accept_label: Label = %ConsentAcceptLabel
@onready var error_label: Label = %ConsentErrorLabel
@onready var later_button: Button = %ConsentLaterButton
@onready var accept_button: Button = %ConsentAcceptButton


func _ready() -> void:
	hide()
	accept_label.gui_input.connect(_on_accept_label_gui_input)


## Whether the account signed in has documents to accept, and this run has not asked.
static func worth_offering() -> bool:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	return not offered_this_run.has(UserDataManager.get_device_settings().teacher) and settings != null and not settings.is_guest \
			and settings.consents_required()


## Shows the documents the account has still to accept, and waits until it closes.
## Returns whether they were accepted.
func ask() -> bool:
	if not open_for(UserDataManager.teacher_settings):
		return false
	return await closed


## Shows the documents `settings` has still to accept. False, and nothing shown, when
## there are none.
func open_for(settings: TeacherSettings) -> bool:
	documents = settings.outdated_documents() if settings else ([] as Array[String])
	if documents.is_empty():
		return false
	var account: String = UserDataManager.get_device_settings().teacher
	if not offered_this_run.has(account):
		offered_this_run.append(account)
	_busy = false
	accept_check.button_pressed = false
	error_label.hide()
	_refresh_check()
	_fill(settings)
	show()
	return true


## Lists each document with its version in force and a button to read it, and says
## why they are asked for.
func _fill(settings: TeacherSettings) -> void:
	for child: Node in documents_list.get_children():
		documents_list.remove_child(child)
		child.queue_free()
	var can_accept: bool = true
	var unknown: bool = true
	for document: String in documents:
		var current: String = settings.current_version_of(document)
		if not LegalDocuments.can_show(document, current):
			can_accept = false
		if settings.consent_of(document).get("accepted_version") != null:
			unknown = false
		documents_list.add_child(_document_row(document, current))
	if not can_accept:
		intro_label.text = tr("CONSENT_UPDATE_REQUIRED")
	else:
		intro_label.text = tr("CONSENT_UNKNOWN" if unknown else "CONSENT_NEW_VERSIONS")
	accept_row.visible = can_accept
	accept_button.visible = can_accept
	later_button.text = "CONSENT_LATER" if can_accept else "CLOSE"


func _document_row(document: String, version: String) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	var title: Label = Label.new()
	title.theme_type_variation = &"CardBody"
	title.text = LegalDocuments.title_of(document, version if not version.is_empty() else LegalDocuments.version_of(document))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(title)
	var read: Button = FittedButton.new()
	read.theme_type_variation = &"CardSecondaryButton"
	read.custom_minimum_size = Vector2(360, 110)
	read.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	read.text = "READ_DOCUMENT"
	read.pressed.connect(_on_read_pressed.bind(document))
	row.add_child(read)
	return row


func _on_read_pressed(document: String) -> void:
	error_label.hide()
	if LegalDocuments.open(document) != OK:
		_show_error(LegalDocuments.not_opened_text(document))


func _on_accept_check_pressed() -> void:
	error_label.hide()
	_refresh_check()


func _on_accept_label_gui_input(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if not click or click.button_index != MOUSE_BUTTON_LEFT or not click.pressed:
		return
	accept_label.accept_event()
	accept_check.button_pressed = not accept_check.button_pressed
	_on_accept_check_pressed()


func _refresh_check() -> void:
	accept_check.icon = load(TICK_ICON_PATH) as Texture2D if accept_check.button_pressed else null
	accept_label.add_theme_color_override("font_color",
			Design.PURPLE if accept_check.button_pressed else Design.GREY_DARK)


func _on_later_button_pressed() -> void:
	if _busy:
		return
	Log.info("ConsentOverlay: The documents were put off for later")
	hide()
	closed.emit(false)


## Records the acceptance of the documents on screen, at the versions this app shows.
func _on_accept_button_pressed() -> void:
	if _busy:
		return
	if not accept_check.button_pressed:
		_show_error(tr("CONSENT_ACCEPT_ERROR"))
		return
	_busy = true
	accept_button.disabled = true
	error_label.hide()
	var terms: String = LegalDocuments.TERMS_VERSION if LegalDocuments.TERMS in documents else ""
	var policy: String = LegalDocuments.PRIVACY_POLICY_VERSION if LegalDocuments.PRIVACY_POLICY in documents else ""
	var res: Dictionary = await AccountApi.api().accept_terms(terms, policy)
	if not is_inside_tree():
		return
	_busy = false
	accept_button.disabled = false
	var code: int = int(res.get("code", 0))
	var body: Dictionary = res.body if res.get("body") is Dictionary else {}
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if code == 200:
		if settings:
			settings.take_consents(body)
			UserDataManager.save_teacher_settings()
		Log.info("ConsentOverlay: The documents were accepted")
		hide()
		closed.emit(true)
		return
	if str(body.get("error_code", "")) == "VERSION_NOT_CURRENT" and settings:
		# Newer documents than this app's since the screen opened: say to update.
		Log.info("ConsentOverlay: The server has newer documents than this app")
		for document: String in LegalDocuments.DOCUMENTS:
			var field: String = document + "_version"
			if body.get(field) is String and settings.consents.get(document) is Dictionary:
				(settings.consents[document] as Dictionary)["current_version"] = body[field]
				(settings.consents[document] as Dictionary)["up_to_date"] = false
		UserDataManager.save_teacher_settings()
		_fill(settings)
		return
	Log.warn("ConsentOverlay: Accepting the documents failed with code %d" % code)
	_show_error(tr(Research.failure_message(code, body)))


func _show_error(text: String) -> void:
	error_label.text = text
	error_label.show()
