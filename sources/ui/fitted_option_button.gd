class_name FittedOptionButton
extends OptionButton
## An OptionButton whose shown choice shrinks to fit the button, instead of
## overflowing or wrapping onto lines the button has no room for and growing
## taller. The popup list is untouched: its items keep the theme's full size.
## See FittedButtonText for how the choice is drawn.

## The smallest the shown choice may get before it is allowed to overflow.
@export var minimum_font_size: int = 24

var _fitted: FittedButtonText


func _ready() -> void:
	_fitted = FittedButtonText.new(self, minimum_font_size)
	_fitted.place(_arrow_room())


func _notification(what: int) -> void:
	if _fitted == null:
		return
	match what:
		NOTIFICATION_THEME_CHANGED:
			_fitted.restyle()
			_fitted.place(_arrow_room())
		NOTIFICATION_RESIZED:
			_fitted.place(_arrow_room())
		NOTIFICATION_DRAW:
			_fitted.sync()


func _arrow_room() -> float:
	var arrow: Texture2D = get_theme_icon(&"arrow")
	return (arrow.get_width() if arrow else 0.0) + get_theme_constant(&"arrow_margin")
