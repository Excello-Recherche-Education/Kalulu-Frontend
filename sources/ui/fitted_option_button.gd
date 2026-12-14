class_name FittedOptionButton
extends OptionButton
## An OptionButton whose shown choice shrinks to fit the button, instead of
## wrapping onto lines the button has no room for and growing taller.
##
## Godot 4.8's `Label.resize_font_to_fit` does the fitting, and Button has no
## such option, so the button's own text is drawn transparent and a Label laid
## over its content area shows the choice. The popup list is untouched: its items
## keep the theme's full size. The label wraps between words only, and follows
## the button's font, colours and disabled state.

## The smallest the shown choice may get before it is allowed to overflow.
@export var minimum_font_size: int = 24

var _label: Label
var _font_color: Color = Color.WHITE
var _font_disabled_color: Color = Color.WHITE
## Changing an override notifies THEME_CHANGED at once, which calls _restyle()
## again: this stops it from looping on its own changes.
var _restyling: bool = false


func _ready() -> void:
	# The button must not size itself to its own text: the label does the fitting.
	autowrap_mode = TextServer.AUTOWRAP_OFF
	clip_text = true
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.resize_font_to_fit = true
	add_child(_label, false, Node.INTERNAL_MODE_FRONT)
	_restyle()
	_place_label()


func _notification(what: int) -> void:
	if _label == null:
		return
	match what:
		NOTIFICATION_THEME_CHANGED:
			if not _restyling:
				_restyle()
				_place_label()
		NOTIFICATION_RESIZED:
			_place_label()
		NOTIFICATION_DRAW:
			# `text` follows the selected item, whether it was picked by hand or
			# set with select(), which emits nothing: reading it at draw time
			# catches both.
			if _label.text != text:
				_label.text = text
			var shown: Color = _font_disabled_color if disabled else _font_color
			if _label.get_theme_color(&"font_color") != shown:
				_label.add_theme_color_override(&"font_color", shown)


## Reads the theme's font and colours, then hides the button's own text.
func _restyle() -> void:
	_restyling = true
	begin_bulk_theme_override()
	for color_name: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color",
			&"font_focus_color", &"font_hover_pressed_color", &"font_disabled_color"]:
		remove_theme_color_override(color_name)
	_font_color = get_theme_color(&"font_color")
	_font_disabled_color = get_theme_color(&"font_disabled_color")
	_label.add_theme_font_override(&"font", get_theme_font(&"font"))
	_label.maximum_font_size = get_theme_font_size(&"font_size")
	_label.minimum_font_size = mini(minimum_font_size, _label.maximum_font_size)
	for color_name: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color",
			&"font_focus_color", &"font_hover_pressed_color", &"font_disabled_color"]:
		add_theme_color_override(color_name, Color.TRANSPARENT)
	end_bulk_theme_override()
	_restyling = false


## Lays the label over the button's content area, left of the arrow.
func _place_label() -> void:
	var style: StyleBox = get_theme_stylebox(&"normal")
	var arrow: Texture2D = get_theme_icon(&"arrow")
	var arrow_room: float = (arrow.get_width() if arrow else 0.0) + get_theme_constant(&"arrow_margin")
	var left: float = style.get_margin(SIDE_LEFT)
	var top: float = style.get_margin(SIDE_TOP)
	_label.position = Vector2(left, top)
	_label.size = Vector2(
		maxf(size.x - left - style.get_margin(SIDE_RIGHT) - arrow_room, 1.0),
		maxf(size.y - top - style.get_margin(SIDE_BOTTOM), 1.0))
