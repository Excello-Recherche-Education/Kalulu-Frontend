@tool
class_name ChangeLanguagePopup
extends CanvasLayer

signal accepted(language: String)
signal refused()

const TICK_ICON_PATH: String = "res://assets/menus/icons/done.svg"

@export_multiline var content_text: String = "CHANGE_LANGUAGE_POPUP": set = _set_content_text
@export var close_on_action: bool = true
## Shows the box that moves every student to the language picked, for the account's
## own language. Without it the students keep theirs.
@export var offer_move_students: bool = false: set = _set_offer_move_students

var _locales: Array[String] = []

@onready var content_label: Label = %ChangeLanguageContentLabel
@onready var language_field: OptionButton = %ChangeLanguageLanguageField
@onready var confirm_button: Button = %ChangeLanguageConfirmButton
@onready var cancel_button: Button = %ChangeLanguageCancelButton
@onready var move_students_row: HBoxContainer = %MoveStudentsRow
@onready var move_students_check: Button = %MoveStudentsCheck
@onready var move_students_label: Label = %MoveStudentsLabel


func _ready() -> void:
	_set_content_text(content_text)
	_set_offer_move_students(offer_move_students)
	if not Engine.is_editor_hint():
		_populate_language_field()


func show_for_current_language(current_language: String) -> void:
	_populate_language_field(current_language)
	if move_students_check:
		# Unticked every time: moving every student is a choice made for one change.
		move_students_check.button_pressed = false
		_refresh_move_students()
	show()


## Whether the educator ticked the box moving every student to the language picked.
func moves_students() -> bool:
	return offer_move_students and move_students_check != null and move_students_check.button_pressed


func get_selected_language() -> String:
	if not language_field:
		return ""
	var selected_id: int = language_field.get_selected_id()
	if selected_id < 0 or selected_id >= _locales.size():
		return ""
	return _locales[selected_id]


func _populate_language_field(preselected_locale: String = "") -> void:
	if not language_field:
		return
	_locales.clear()
	language_field.clear()
	var index: int = 0
	for locale: String in Utils.SUPPORTED_LOCALES.keys():
		if not locale:
			continue
		var locale_name: String = Utils.SUPPORTED_LOCALES[locale]
		if not locale_name:
			continue
		language_field.add_item(locale_name, index)
		_locales.append(locale)
		if locale == preselected_locale:
			language_field.select(index)
		index += 1
	if language_field.get_selected_id() == -1 and _locales.size() > 0:
		language_field.select(0)


func _set_content_text(p_content_text: String) -> void:
	content_text = p_content_text
	if content_label:
		content_label.text = content_text


func _set_offer_move_students(value: bool) -> void:
	offer_move_students = value
	if move_students_row:
		move_students_row.visible = value


## Draws the box as ticked or empty, as the other square boxes of the menus do.
##
## Outlined pale, like the light-graphics box of the settings: this one sits on the
## popup's coloured panel rather than on the white card the theme variation is drawn for.
func _refresh_move_students() -> void:
	move_students_check.icon = load(TICK_ICON_PATH) as Texture2D if move_students_check.button_pressed else null
	var outline: StyleBoxFlat = MenuTheme.outline_stylebox(Color.WHITE, Design.BUTTON_RADIUS,
		Design.CHECKBOX_BORDER)
	for state: String in ["normal", "pressed", "focus"]:
		move_students_check.add_theme_stylebox_override(state, outline)
	var hovered: StyleBoxFlat = MenuTheme.outline_stylebox(Color.WHITE, Design.BUTTON_RADIUS,
		Design.CHECKBOX_BORDER)
	hovered.bg_color = Color(1.0, 1.0, 1.0, 0.15)
	for state: String in ["hover", "hover_pressed"]:
		move_students_check.add_theme_stylebox_override(state, hovered)


## The wording toggles the box too, so the whole row is the target.
func _on_move_students_label_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and (event as InputEventMouseButton).pressed
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT):
		return
	move_students_label.accept_event()
	move_students_check.button_pressed = not move_students_check.button_pressed
	_refresh_move_students()


func _on_confirm_button_pressed() -> void:
	var selected_language: String = get_selected_language()
	accepted.emit(selected_language)
	if close_on_action:
		hide()


func _on_cancel_button_pressed() -> void:
	refused.emit()
	if close_on_action:
		hide()
