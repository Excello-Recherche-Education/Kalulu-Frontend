class_name CountBadge
extends PanelContainer
## A small red disc with a number, on the top right corner of a button: how many
## things wait for the reader. Hidden at zero.
##
## Laid over the button rather than in its layout, so the button keeps its size and
## place whether the badge shows or not.

const DIAMETER: int = 64
const FONT_SIZE: int = 38

var _label: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(DIAMETER, DIAMETER)
	var disc: StyleBoxFlat = MenuTheme.flat_stylebox(Design.ERROR, DIAMETER / 2)
	disc.content_margin_left = 14
	disc.content_margin_right = 14
	add_theme_stylebox_override("panel", disc)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	_label.add_theme_font_override("font", load(Design.FONT_BOLD_PATH) as Font)
	add_child(_label)
	hide()


## Puts a badge on the top right corner of `button`, half outside it.
static func attach_to(button: Control) -> CountBadge:
	var badge: CountBadge = CountBadge.new()
	button.add_child(badge)
	badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	badge.offset_left = -DIAMETER * 0.75
	badge.offset_right = DIAMETER * 0.25
	badge.offset_top = -DIAMETER * 0.25
	badge.offset_bottom = DIAMETER * 0.75
	return badge


## Shows `count`, or nothing at zero. Past 9 it reads "9+": the badge says there is
## something to look at, the list says how much.
func set_count(count: int) -> void:
	visible = count > 0
	_label.text = str(count) if count <= 9 else "9+"


func get_text() -> String:
	return _label.text
