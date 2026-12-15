class_name CaterpillarBody
extends Node2D

const DEFAULT_COLOR: Color = Color("#d0df65")
const MINIGAMES_LABEL_SETTINGS_CATERPILLAR: LabelSettings = preload("res://resources/themes/minigames_label_settings_caterpillar.tres")
## Width of the stretchable middle of a body part. Every part is the same size,
## and its label shrinks its font to fit (Label.resize_font_to_fit), so a long
## grapheme no longer stretches the body.
const BODY_CENTER_WIDTH: float = 120.0

var gp: Dictionary = {}:
	set(value):
		gp = value
		label.text = str(gp.get("Grapheme", ""))

# @onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var label: Label = %Label
@onready var right_fx: RightFX = %RightFX
@onready var right_stars: RightStarsFX = $Position/Right_Stars
@onready var body_left: Sprite2D = %Sprite2D_Body_Left
@onready var body_center: TextureRect = %TextureRect_Body_Center
@onready var body_right: Sprite2D = %Sprite2D_Body_Right
@onready var caterpillar_leg_back: AnimatedSprite2D = $Position/AnimatedSprite2D_Leg_Back
@onready var caterpillar_leg_front: AnimatedSprite2D = $Position/AnimatedSprite2D_Leg_Front


func idle() -> void:
	caterpillar_leg_front.pause()
	caterpillar_leg_back.pause()


func walk() -> void:
	caterpillar_leg_front.play()
	caterpillar_leg_back.play()


func right() -> void:
	_set_body_color(Minigame.LABEL_COLOR_WIN)
	label.label_settings = label.label_settings.duplicate()
	label.label_settings.font_color = Minigame.LABEL_COLOR_NEUTRAL
	var fx_position: Vector2 = Vector2(body_center.position.x + body_center.get_size().x/2, right_fx.get_position().y)
	right_fx.set_position(fx_position)
	right_stars.set_position(body_center.position)
	right_fx.play()
	right_stars.play()
	await right_fx.finished
	_set_body_color(DEFAULT_COLOR)
	label.label_settings = MINIGAMES_LABEL_SETTINGS_CATERPILLAR


## The width the body takes in the caterpillar, without its left and right ends.
func get_width() -> float:
	return BODY_CENTER_WIDTH


func _set_body_color(color: Color) -> void:
	body_left.self_modulate = color
	body_center.self_modulate = color
	body_right.self_modulate = color
