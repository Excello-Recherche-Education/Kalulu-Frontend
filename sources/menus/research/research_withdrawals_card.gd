class_name ResearchWithdrawalsCard
extends PanelContainer
## "Data to delete", on the research home: what educators withdrew after the
## researcher downloaded it, which the researcher has to delete from their copies.
##
## The server lists, newest first, each withdrawal (`withdrawals` in /research_shares
## and /research_export_status): the educator's pseudonym, the student's -- or none,
## for everything of that educator's --, why, and when. It names nobody else and says
## nothing more. Deleting the files on the server does not reach what was downloaded,
## and the researcher terms ask for those copies to go too: this card is how the
## researcher knows which.
##
## The ones newer than the last "Mark as read" on this device are new, and counted on
## the research home. The server keeps no "seen" flag: that stays on the device.

## How many withdrawals are new, after each answer and after "Mark as read".
signal unseen_count_changed(count: int)

## What each `reason` is called, as the server writes it.
const REASON_KEYS: Dictionary[String, String] = {
	"share_ended": "RESEARCH_WITHDRAWAL_SHARE_ENDED",
	"excluded": "RESEARCH_WITHDRAWAL_EXCLUDED",
	"erased": "RESEARCH_WITHDRAWAL_ERASED",
}

## The last list the server gave, newest first.
var withdrawals: Array = []
## The number of new ones, on the heading.
var badge: CountBadge

@onready var heading_label: Label = %WithdrawalsHeading
@onready var list: VBoxContainer = %WithdrawalsList
@onready var empty_label: Label = %WithdrawalsEmptyLabel
@onready var mark_read_button: Button = %MarkReadButton


func _ready() -> void:
	badge = CountBadge.attach_to(heading_label)
	# Drawn, not announced: the screen around it is not ready yet.
	_draw_list()


## Shows `items`, a `withdrawals` list as the server sends it.
func show_withdrawals(items: Array) -> void:
	withdrawals = []
	for item: Variant in items:
		if item is Dictionary:
			withdrawals.append(item)
	render()


## How many of `items` are newer than `seen_at`, an ISO time ("" for none seen).
static func unseen_count(items: Array, seen_at: String) -> int:
	var seen: int = _unix(seen_at)
	var count: int = 0
	for item: Variant in items:
		if item is Dictionary and is_unseen(item as Dictionary, seen):
			count += 1
	return count


## Whether `withdrawal` came after `seen`, a Unix time (0 for none seen).
static func is_unseen(withdrawal: Dictionary, seen: int) -> bool:
	return _unix(withdrawal.get("withdrawn_at")) > seen


## The newest `withdrawn_at` of `items`, as the server wrote it; `seen_at` when none is
## newer. What "Mark as read" keeps.
static func newest(items: Array, seen_at: String) -> String:
	var best: String = seen_at
	for item: Variant in items:
		if item is Dictionary and _unix((item as Dictionary).get("withdrawn_at")) > _unix(best):
			best = str((item as Dictionary).withdrawn_at)
	return best


## The three lines of one withdrawal: whose data, which, and why and when.
static func describe(withdrawal: Dictionary) -> PackedStringArray:
	var who: String = TranslationServer.translate("RESEARCH_WITHDRAWAL_EDUCATOR").format(
			{"ref": str(withdrawal.get("educator", ""))})
	var student: Variant = withdrawal.get("student")
	var what: String = TranslationServer.translate("RESEARCH_WITHDRAWAL_STUDENT").format({"ref": str(student)}) \
			if student is String and not (student as String).is_empty() \
			else TranslationServer.translate("RESEARCH_WITHDRAWAL_ALL_DATA")
	var reason_key: String = REASON_KEYS.get(str(withdrawal.get("reason", "")), "RESEARCH_WITHDRAWAL_OTHER")
	var why: String = TranslationServer.translate(reason_key).format(
			{"date": Research.format_date(withdrawal.get("withdrawn_at"))})
	return PackedStringArray([who, what, why])


## The withdrawals not yet marked as read on this device.
func current_unseen_count() -> int:
	return unseen_count(withdrawals, _seen_at())


## Draws the list, and says how many are new.
func render() -> void:
	unseen_count_changed.emit(_draw_list())


## Draws the list; returns how many are new.
func _draw_list() -> int:
	var seen: int = _unix(_seen_at())
	for child: Node in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for withdrawal: Dictionary in withdrawals:
		list.add_child(_row(describe(withdrawal), is_unseen(withdrawal, seen)))
	empty_label.visible = withdrawals.is_empty()
	var unseen: int = current_unseen_count()
	mark_read_button.visible = unseen > 0
	badge.set_count(unseen)
	return unseen


## Everything listed now has been read, on this device.
func _on_mark_read_button_pressed() -> void:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if not settings:
		return
	settings.research_withdrawals_seen_at = newest(withdrawals, settings.research_withdrawals_seen_at)
	UserDataManager.save_teacher_settings()
	Log.info("ResearchWithdrawalsCard: The withdrawals up to %s were marked as read" % settings.research_withdrawals_seen_at)
	render()


func _seen_at() -> String:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	return settings.research_withdrawals_seen_at if settings else ""


## A row: who and what on top, why and when under it, with "New" for one not yet read.
func _row(lines: PackedStringArray, unseen: bool) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	var background: StyleBoxFlat = MenuTheme.flat_stylebox(Design.WARNING if unseen else Design.LAVENDER, Design.CARD_RADIUS)
	background.content_margin_left = 48
	background.content_margin_right = 48
	background.content_margin_top = 28
	background.content_margin_bottom = 28
	panel.add_theme_stylebox_override("panel", background)
	var text: VBoxContainer = VBoxContainer.new()
	text.add_theme_constant_override("separation", 6)
	panel.add_child(text)
	for index: int in lines.size():
		var label: Label = Label.new()
		label.theme_type_variation = MenuTheme.VARIATION_CARD_HEADING if index == 0 else MenuTheme.VARIATION_CARD_LABEL
		label.text = lines[index]
		if index == 2 and unseen:
			label.text = TranslationServer.translate("RESEARCH_WITHDRAWAL_NEW") + " · " + label.text
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if index == 0:
			label.add_theme_font_size_override("font_size", Design.FONT_SIZE_BODY)
		elif index == 2:
			label.add_theme_color_override("font_color", Design.PURPLE)
		text.add_child(label)
	return panel


static func _unix(iso: Variant) -> int:
	if not iso is String or (iso as String).is_empty():
		return 0
	return maxi(0, Time.get_unix_time_from_datetime_string(iso as String))
