@tool
extends Step
## The terms, on a card, with a box to tick before the wizard will move on.
##
## The terms of use and the privacy policy are accepted together, at the versions
## this app shows (LegalDocuments), which the registration sends: the line under
## the terms names them, and the privacy policy opens in the system browser. The
## researcher terms reuse this step without that line.

## Shown inside the box once it is ticked. Loaded rather than preloaded, so the
## icon is not pulled in with the script on every step that inherits base_step.
const TICK_ICON_PATH: String = "res://assets/menus/icons/done.svg"

## Whether the step names the terms of use and privacy policy versions and opens the
## privacy policy. Off on the researcher terms, a document of their own.
@export var shows_legal_documents: bool = true

@onready var conditions_label: RichTextLabel = %ConditionsLabel
@onready var accept: Button = %Accept
@onready var accept_label: Label = %AcceptLabel
@onready var accept_error: Label = %AcceptError
@onready var documents_row: Control = %DocumentsRow
@onready var documents_label: Label = %DocumentsLabel
@onready var privacy_policy_button: Button = %PrivacyPolicyButton
@onready var document_error: Label = %DocumentError


func _ready() -> void:
	super()
	show_question_board_as_card()
	# From the token rather than the scene: a colour written into a .tscn is
	# rounded to six decimals, so it stops being the token it was copied from.
	conditions_label.add_theme_color_override("default_color", Design.GREY_DARK)
	# The wording is part of the control, not a caption beside it: a 90px square
	# is a small target next to the sentence that explains it.
	accept_label.gui_input.connect(_on_accept_label_gui_input)
	documents_row.visible = shows_legal_documents
	document_error.hide()
	if shows_legal_documents:
		documents_label.text = "%s · %s" % [
			LegalDocuments.title_of(LegalDocuments.TERMS, LegalDocuments.TERMS_VERSION),
			LegalDocuments.title_of(LegalDocuments.PRIVACY_POLICY, LegalDocuments.PRIVACY_POLICY_VERSION)]
	_refresh_accept()


func _on_back() -> bool:
	accept.button_pressed = false
	# Assigning button_pressed does not emit pressed, so the box has to be
	# redrawn by hand.
	_refresh_accept()
	return true


func _on_next() -> bool:
	if not accept.button_pressed:
		accept_error.show()
		return false
	if shows_legal_documents and data is TeacherSettings:
		# The versions shown are the versions accepted: the registration sends them.
		(data as TeacherSettings).terms_version = LegalDocuments.TERMS_VERSION
		(data as TeacherSettings).privacy_policy_version = LegalDocuments.PRIVACY_POLICY_VERSION
	return true


func _on_privacy_policy_button_pressed() -> void:
	document_error.hide()
	if LegalDocuments.open(LegalDocuments.PRIVACY_POLICY) != OK:
		document_error.text = LegalDocuments.not_opened_text(LegalDocuments.PRIVACY_POLICY)
		document_error.show()


func _on_validate_button_pressed() -> void:
	if _on_next():
		next.emit(self)


func _on_accept_pressed() -> void:
	accept_error.hide()
	_refresh_accept()


## Ticking the box by clicking the sentence next to it.
func _on_accept_label_gui_input(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if not click or click.button_index != MOUSE_BUTTON_LEFT or not click.pressed:
		return
	accept_label.accept_event()
	accept.button_pressed = not accept.button_pressed
	_on_accept_pressed()


## Fills the box in and turns the wording purple once the terms are accepted.
##
## The box is a toggling Button rather than a CheckBox: a CheckBox draws its
## state as a themed icon beside its own text, and the mockups want a filled
## square with the wording as a separate, restyled label.
func _refresh_accept() -> void:
	accept.icon = load(TICK_ICON_PATH) as Texture2D if accept.button_pressed else null
	accept_label.add_theme_color_override("font_color",
		Design.PURPLE if accept.button_pressed else Design.GREY_DARK)
