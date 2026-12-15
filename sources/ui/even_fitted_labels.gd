class_name EvenFittedLabels
extends VBoxContainer
## A column of labels that fit their text (`resize_font_to_fit`) and are all
## drawn at one size. Each label left alone would pick its own size, and a
## column whose lines are each a different size reads as a mistake.
##
## Every label may wrap onto `max_lines` lines before the column has to shrink.
## The column picks the largest size at which every label fits that, caps the
## labels' fitting at it, and gives each label the height of the lines it then
## uses. So text that fits stays at the design size and wraps as before, and a
## longer translation makes the whole column smaller rather than overflowing.
##
## The size is worked out from the font's own measurements, at once: the labels
## only re-fit when they next draw, and growing them to measure would make the
## screen jump for a frame. The labels' own fitting still does the drawing, and
## catches anything the measurement missed.
##
## Call even_out() after changing the labels' text; the column also evens itself
## out when its width changes.

## The breaks a label with AUTOWRAP_WORD_SMART makes.
const _BREAKS: int = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE

## The labels' design size: the largest any line may be.
@export var maximum_font_size: int = 64
## How many lines a label may wrap onto before the column shrinks.
@export var max_lines: int = 2

var _last_width: float = -1.0


func _notification(what: int) -> void:
	# Only a width change can change how the text fits: even_out() changes the
	# labels' heights, which resizes the column again, and must not loop on it.
	if what == NOTIFICATION_RESIZED and not is_equal_approx(size.x, _last_width):
		_last_width = size.x
		even_out()


## Finds the largest size at which every label fits in max_lines lines, then
## sets each label to it and to the height of the lines it uses.
func even_out() -> void:
	var labels: Array[Label] = _fitted_labels()
	if labels.is_empty() or size.x <= 0.0:
		return
	var font: Font = labels[0].get_theme_font(&"font")
	var floor_size: int = mini(labels[0].minimum_font_size, maximum_font_size)
	var chosen: int = floor_size
	for font_size: int in range(maximum_font_size, floor_size - 1, -1):
		var fits: bool = true
		for label: Label in labels:
			if _lines(font, label.text, font_size) > max_lines:
				fits = false
				break
		if fits:
			chosen = font_size
			break
	var line: float = _line_height(labels[0], font, chosen)
	for label: Label in labels:
		label.maximum_font_size = chosen
		var used: int = clampi(_lines(font, label.text, chosen), 1, max_lines)
		label.custom_minimum_size.y = ceilf(line * used)


## How many lines `text` wraps onto across the column at `font_size`.
func _lines(font: Font, text: String, font_size: int) -> int:
	if text == "":
		return 1
	var height: float = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT,
			size.x, font_size, -1, _BREAKS).y
	return maxi(roundi(height / font.get_height(font_size)), 1)


## One line of `label` at `font_size`, line spacing included.
func _line_height(label: Label, font: Font, font_size: int) -> float:
	return font.get_height(font_size) + label.get_theme_constant(&"line_spacing")


func _fitted_labels() -> Array[Label]:
	var labels: Array[Label] = []
	for child: Node in get_children():
		if child is Label and (child as Label).resize_font_to_fit and (child as Control).visible:
			labels.append(child)
	return labels
