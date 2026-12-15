class_name FittedButtonText
extends RefCounted
## The text of a button, drawn by a Label that shrinks it to fit the button
## instead of letting it overflow or stretch the button. Shared by FittedButton
## and FittedOptionButton.
##
## Godot 4.8's `Label.resize_font_to_fit` does the fitting, and Button has no
## such option, so the button's own text is drawn transparent and a Label laid
## over its content area shows it. The label wraps between words when the
## button is tall enough for more lines, and follows the button's font,
## alignment and font colours, hover, pressed and disabled included. The button
## keeps its size: it must not be sized by its text, so `clip_text` is turned on.

const _FONT_COLORS: Array[StringName] = [&"font_color", &"font_hover_color",
		&"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color",
		&"font_disabled_color"]

var label: Label
var _button: Button
var _minimum_font_size: int
## The button's real font colours, read from the theme before they are hidden.
var _colors: Dictionary[StringName, Color] = {}
## Changing an override notifies THEME_CHANGED at once, which calls restyle()
## again: this stops it from looping on its own changes.
var _restyling: bool = false


func _init(button: Button, minimum_font_size: int) -> void:
	_button = button
	_minimum_font_size = minimum_font_size
	_button.autowrap_mode = TextServer.AUTOWRAP_OFF
	_button.clip_text = true
	label = Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.resize_font_to_fit = true
	_button.add_child(label, false, Node.INTERNAL_MODE_FRONT)
	restyle()


## Reads the theme's font, size and colours, then hides the button's own text.
func restyle() -> void:
	if _restyling:
		return
	_restyling = true
	_button.begin_bulk_theme_override()
	for color_name: StringName in _FONT_COLORS:
		_button.remove_theme_color_override(color_name)
	for color_name: StringName in _FONT_COLORS:
		_colors[color_name] = _button.get_theme_color(color_name)
	label.add_theme_font_override(&"font", _button.get_theme_font(&"font"))
	label.maximum_font_size = _button.get_theme_font_size(&"font_size")
	label.minimum_font_size = mini(_minimum_font_size, label.maximum_font_size)
	for color_name: StringName in _FONT_COLORS:
		_button.add_theme_color_override(color_name, Color.TRANSPARENT)
	_button.end_bulk_theme_override()
	_restyling = false


## Lays the label over the button's content area, leaving `right_room` free on
## the right (an OptionButton's arrow) and room for the icon, if there is one.
func place(right_room: float = 0.0) -> void:
	var style: StyleBox = _button.get_theme_stylebox(&"normal")
	var left: float = style.get_margin(SIDE_LEFT)
	var right: float = style.get_margin(SIDE_RIGHT) + right_room
	var top: float = style.get_margin(SIDE_TOP)
	var bottom: float = style.get_margin(SIDE_BOTTOM)
	if _button.icon:
		var icon_room: float = _button.icon.get_width() + _button.get_theme_constant(&"h_separation")
		if _button.icon_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
			right += icon_room
		else:
			left += icon_room
	label.position = Vector2(left, top)
	label.size = Vector2(maxf(_button.size.x - left - right, 1.0),
			maxf(_button.size.y - top - bottom, 1.0))


## Brings the label in line with the button: its text, which an OptionButton
## changes with select() without emitting anything, its alignment, and the
## font colour of its current state. Call it when the button draws.
func sync() -> void:
	if label.text != _button.text:
		label.text = _button.text
	if label.horizontal_alignment != _button.alignment:
		label.horizontal_alignment = _button.alignment
	var shown: Color = _colors.get(_state_color(), Color.WHITE)
	if label.get_theme_color(&"font_color") != shown:
		label.add_theme_color_override(&"font_color", shown)


func _state_color() -> StringName:
	match _button.get_draw_mode():
		BaseButton.DRAW_DISABLED:
			return &"font_disabled_color"
		BaseButton.DRAW_PRESSED:
			return &"font_pressed_color"
		BaseButton.DRAW_HOVER:
			return &"font_hover_color"
		BaseButton.DRAW_HOVER_PRESSED:
			return &"font_hover_pressed_color"
	return &"font_focus_color" if _button.has_focus() else &"font_color"
