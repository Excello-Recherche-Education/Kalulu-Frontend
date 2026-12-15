class_name FittedButton
extends Button
## A Button whose text shrinks to fit it, and wraps when it has room for more
## lines, instead of overflowing or stretching the button. The button keeps its
## size; see FittedButtonText for how the text is drawn.

## The smallest the text may get before it is allowed to overflow.
@export var minimum_font_size: int = 32

var _fitted: FittedButtonText


func _ready() -> void:
	_fitted = FittedButtonText.new(self, minimum_font_size)
	_fitted.place()


func _notification(what: int) -> void:
	if _fitted == null:
		return
	match what:
		NOTIFICATION_THEME_CHANGED:
			_fitted.restyle()
			_fitted.place()
		NOTIFICATION_RESIZED:
			_fitted.place()
		NOTIFICATION_DRAW:
			_fitted.sync()
