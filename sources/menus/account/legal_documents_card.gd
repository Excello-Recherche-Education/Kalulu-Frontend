class_name LegalDocumentsCard
extends PanelContainer
## The terms of use and the privacy policy on the account's page: each one's version
## and what the account accepted, as the server records it, with a button to read it;
## and, while a newer version waits, the button that puts it in front of the account.

## The account asked to read and accept the documents it has still to accept.
signal accept_requested()

@onready var rows: VBoxContainer = %DocumentRows
@onready var pending_label: Label = %DocumentsPendingLabel
@onready var accept_button: Button = %ReviewDocumentsButton
@onready var error_label: Label = %DocumentsErrorLabel


func _ready() -> void:
	error_label.hide()
	show_consents(UserDataManager.teacher_settings)


## Shows what `settings` accepted, as the server last said.
func show_consents(settings: TeacherSettings) -> void:
	for child: Node in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	for document: String in LegalDocuments.DOCUMENTS:
		rows.add_child(_row(document, settings.consent_of(document) if settings else {}))
	var required: bool = settings != null and not settings.outdated_documents().is_empty()
	pending_label.visible = required
	accept_button.visible = required


## What the card says about one document, from its record in `consents`.
static func status_text(document: String, record: Dictionary) -> String:
	var current: String = str(record.get("current_version")) if record.get("current_version") != null \
			else LegalDocuments.version_of(document)
	var title: String = LegalDocuments.title_of(document, current)
	var accepted: Variant = record.get("accepted_version")
	var date: String = LegalDocuments.format_date(record.get("accepted_at"))
	if record.is_empty():
		return title
	if record.get("up_to_date") == true:
		return "%s · %s" % [title, TranslationServer.translate("CONSENT_ACCEPTED_ON").format({"date": date})]
	if accepted == null:
		return "%s · %s" % [title, TranslationServer.translate("CONSENT_NOT_RECORDED")]
	return "%s · %s" % [title, TranslationServer.translate("CONSENT_OLDER_ACCEPTED").format(
			{"version": str(accepted), "date": date})]


func _row(document: String, record: Dictionary) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 40)
	var label: Label = Label.new()
	label.theme_type_variation = &"CardLabel"
	label.text = status_text(document, record)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(label)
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
		error_label.text = LegalDocuments.not_opened_text(document)
		error_label.show()


func _on_review_documents_button_pressed() -> void:
	accept_requested.emit()
