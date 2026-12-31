class_name QrCodeView
extends Control
## Shows a link as a QR code, black on white with the margin a camera needs.

## Light modules around the code.
const MARGIN: int = 4

## What the code says. "" shows nothing.
var text: String = "":
	set(value):
		text = value
		_code = QrCode.encode(value) if not value.is_empty() else null
		if _code == null and not value.is_empty():
			Log.error("QrCodeView: A text of %d characters does not fit" % value.length())
		queue_redraw()
var _code: QrCode


func _draw() -> void:
	if _code == null:
		return
	var across: int = _code.size + MARGIN * 2
	# Whole pixels, so that no seam shows between modules.
	var step: float = maxf(1.0, floorf(minf(size.x, size.y) / across))
	var origin: Vector2 = ((size - Vector2.ONE * step * across) / 2.0).floor()
	draw_rect(Rect2(origin, Vector2.ONE * step * across), Color.WHITE)
	for row: int in _code.size:
		for column: int in _code.size:
			if _code.is_dark(column, row):
				draw_rect(Rect2(origin + Vector2(column + MARGIN, row + MARGIN) * step, Vector2.ONE * step), Color.BLACK)
