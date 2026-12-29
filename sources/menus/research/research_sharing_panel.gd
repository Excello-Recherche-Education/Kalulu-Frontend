class_name ResearchSharingPanel
extends VBoxContainer
## Sharing with researchers, from either side: the account's 8-digit code, the field
## to enter someone else's, the requests to accept or refuse, the shares in force and
## the recent decisions. The same panel serves an educator (in the settings) and a
## researcher (on the research home); what differs is worded for each.
##
## Entering a code sends a request, which the code's owner accepts or refuses: nothing
## is shared before that. An educator sees the researcher's declared name and
## institution; a researcher sees the account type, the number of students, their
## languages and the educator's message, never an email, a phone or a name.
##
## When a researcher changed name or institution since the educator knew them, the row
## says so for as long as the server does (`previous`), and as new the first time.
##
## A teacher is reminded, here, that sharing students' data with researchers requires
## their parents' authorisation.

## A researcher's `withdrawals`, as /research_shares last gave them: the data to delete
## from the exports already downloaded. Never emitted for an educator.
signal withdrawals_received(withdrawals: Array)
## A research route answered TERMS_NOT_ACCEPTED: the researcher terms changed. Its
## body names the version in force.
signal terms_required(body: Dictionary)

## The size of the buttons on a request's row: room for the longest word of the four
## languages, which shrinks to it rather than stretching the row.
const ROW_BUTTON_SIZE: Vector2 = Vector2(440, 110)
## The largest the text on a row's button gets, so the buttons of a row read alike
## before the longer words shrink to fit.
const ROW_BUTTON_FONT_SIZE: int = 46
## Marks a row whose change of name is new, for first_new_rename_row().
const NEW_RENAME_META: StringName = &"new_rename"

## The last /research_shares answer, as shown.
var shares: Dictionary = {}
## The account's code, without spaces; "" until the server has said.
var own_code: String = ""
## Whether the account is a teacher's, whose sharing needs the parents' authorisation.
var parental_authorisation_required: bool = false
## The share the confirmation on screen is about, -1 for none.
var _share_to_end: int = -1
## The shares whose researcher's change of name is new to the educator, by ID. They stay
## new until the panel is left, although seen as soon as it shows them.
var _new_renames: Array[int] = []
## True while a request this panel made is out: one at a time, like the server.
var _busy: bool = false

@onready var disclaimer_banner: PanelContainer = %DisclaimerBanner
@onready var disclaimer_label: Label = %DisclaimerLabel
@onready var code_label: Label = %CodeLabel
@onready var code_info_label: Label = %CodeInfoLabel
@onready var regenerate_button: Button = %RegenerateButton
@onready var enter_heading: Label = %EnterHeading
@onready var enter_info_label: Label = %EnterInfoLabel
@onready var code_field: LineEdit = %CodeField
@onready var message_field: LineEdit = %MessageField
@onready var send_button: Button = %SendButton
@onready var enter_result_label: Label = %EnterResultLabel
@onready var incoming_list: VBoxContainer = %IncomingList
@onready var incoming_empty_label: Label = %IncomingEmptyLabel
@onready var outgoing_section: VBoxContainer = %OutgoingSection
@onready var outgoing_list: VBoxContainer = %OutgoingList
@onready var active_heading: Label = %ActiveHeading
@onready var active_list: VBoxContainer = %ActiveList
@onready var active_empty_label: Label = %ActiveEmptyLabel
@onready var past_section: VBoxContainer = %PastSection
@onready var past_list: VBoxContainer = %PastList
@onready var status_label: Label = %StatusLabel
@onready var regenerate_popup: ConfirmPopup = %RegeneratePopup
@onready var end_share_popup: ConfirmPopup = %EndSharePopup


func _ready() -> void:
	var banner: StyleBoxFlat = MenuTheme.flat_stylebox(Design.WARNING, Design.CARD_RADIUS)
	banner.set_content_margin_all(40)
	disclaimer_banner.add_theme_stylebox_override("panel", banner)
	disclaimer_label.add_theme_color_override("font_color", Design.NAVY)
	enter_result_label.hide()
	status_label.hide()
	code_field.text_submitted.connect(_on_code_submitted)
	_word_for_the_role()
	render()
	visibility_changed.connect(_on_visibility_changed)


## Whether the account signed in is a researcher's.
func is_researcher() -> bool:
	return UserDataManager.is_researcher()


## Words the parts that are not the same for both sides.
func _word_for_the_role() -> void:
	var researcher: bool = is_researcher()
	code_info_label.text = tr("RESEARCH_CODE_INFO_RESEARCHER" if researcher else "RESEARCH_CODE_INFO_EDUCATOR")
	enter_heading.text = tr("RESEARCH_ASK_EDUCATOR" if researcher else "RESEARCH_SHARE_WITH_RESEARCHER")
	enter_info_label.text = tr("RESEARCH_ASK_EDUCATOR_INFO" if researcher else "RESEARCH_SHARE_WITH_RESEARCHER_INFO")
	# Only an educator's request carries a message: the server refuses a researcher's.
	message_field.visible = not researcher
	active_heading.text = tr("RESEARCH_ACTIVE_RESEARCHER" if researcher else "RESEARCH_ACTIVE_EDUCATOR")
	active_empty_label.text = tr("RESEARCH_NOTHING_ACTIVE_RESEARCHER" if researcher else "RESEARCH_NOTHING_ACTIVE_EDUCATOR")


## Asks the server for the code and the shares, and shows them. Run when the panel
## opens, and again after anything that changes them.
func refresh() -> void:
	status_label.hide()
	var code_answer: Dictionary = await Research.api().research_code()
	if not is_inside_tree():
		return
	if _refused_for_terms(code_answer):
		return
	if code_answer.get("code", 0) == 200 and code_answer.get("body") is Dictionary:
		var body: Dictionary = code_answer.body
		own_code = str(body.get("code", ""))
		parental_authorisation_required = body.get("parental_authorisation_required") == true
	var shares_answer: Dictionary = await Research.api().research_shares()
	if not is_inside_tree():
		return
	if _refused_for_terms(shares_answer):
		return
	if shares_answer.get("code", 0) == 200 and shares_answer.get("body") is Dictionary:
		shares = shares_answer.body
		if shares.has("parental_authorisation_required"):
			parental_authorisation_required = shares.parental_authorisation_required == true
		UserDataManager.take_research_shares(shares)
		_take_renames()
		if shares.get("withdrawals") is Array:
			withdrawals_received.emit(shares.withdrawals as Array)
	else:
		var code: int = int(shares_answer.get("code", 0))
		Log.info("ResearchSharingPanel: The shares could not be read (code %d)" % code)
		_show_status(tr(Research.failure_message(code, _body_of(shares_answer))))
	render()


## Draws everything from what the server last said.
func render() -> void:
	disclaimer_banner.visible = parental_authorisation_required and not is_researcher()
	disclaimer_label.text = tr("RESEARCH_TEACHER_DISCLAIMER")
	code_label.text = Research.format_code(own_code) if not own_code.is_empty() else "–"
	regenerate_button.disabled = own_code.is_empty()
	_fill(incoming_list, _list("incoming"), _incoming_row)
	incoming_empty_label.visible = incoming_list.get_child_count() == 0
	_fill(outgoing_list, _list("outgoing"), _outgoing_row)
	outgoing_section.visible = outgoing_list.get_child_count() > 0
	_fill(active_list, _list("active"), _active_row)
	active_empty_label.visible = active_list.get_child_count() == 0
	_fill(past_list, _list("past"), _past_row)
	past_section.visible = past_list.get_child_count() > 0


## Picks out the changes of name to show as new, which are then seen: they are on
## screen. Closed before the answer came, the panel showed nothing and marks nothing.
func _take_renames() -> void:
	if not is_visible_in_tree() or not UserDataManager.teacher_settings:
		return
	_new_renames.append_array(Research.unseen_renames(shares, UserDataManager.teacher_settings.research_renames_seen))
	UserDataManager.mark_research_renames_seen(shares)


## The first row that says a researcher's name changed since the last visit, null for
## none. The lists are under the code and the field for one: the screen scrolls there.
func first_new_rename_row() -> Control:
	for list_container: VBoxContainer in [incoming_list, outgoing_list, active_list]:
		for row: Node in list_container.get_children():
			if row.has_meta(NEW_RENAME_META):
				return row as Control
	return null


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		_new_renames.clear()
		# What was typed and what became of it belong to this visit.
		code_field.text = ""
		message_field.text = ""
		enter_result_label.hide()


func _list(list_name: String) -> Array:
	return shares.get(list_name, []) if shares.get(list_name) is Array else []


func _fill(container: VBoxContainer, items: Array, make_row: Callable) -> void:
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()
	for item: Variant in items:
		if item is Dictionary:
			container.add_child(make_row.call(item) as Control)


#region Rows

## What one side is shown of the other: the researcher's declared name and
## institution for an educator; for a researcher, the account type, the pseudonym
## the export names it by, its students' number and languages, and its message.
##
## A researcher who entered an educator's code learns nothing of that account until
## the educator accepts: the server sends no `educator` while the request waits, nor
## after a refusal, an expiry or a withdrawal. Such a request reads "An educator", with
## what became of it under; nothing is kept from an earlier answer.
func describe(share: Dictionary) -> PackedStringArray:
	if share.get("researcher") is Dictionary:
		var researcher: Dictionary = share.researcher
		return PackedStringArray([str(researcher.get("display_name", "")), str(researcher.get("institution", ""))])
	if not share.get("educator") is Dictionary:
		var unknown: PackedStringArray = [tr("RESEARCH_EDUCATOR_UNKNOWN")]
		if str(share.get("status", "")) == "pending":
			unknown.append(tr("RESEARCH_EDUCATOR_HIDDEN_UNTIL_ACCEPTED"))
		return unknown
	var educator: Dictionary = share.educator
	var kind: String = "RESEARCH_EDUCATOR_PARENT" if educator.get("account_type") == "parent" else "RESEARCH_EDUCATOR_TEACHER"
	var languages: PackedStringArray = []
	if educator.get("languages") is Array:
		for locale: Variant in educator.languages:
			languages.append(Utils.SUPPORTED_LOCALES.get(str(locale), str(locale)))
	var lines: PackedStringArray = [tr(kind).format({"ref": str(educator.get("ref", ""))}),
			tr("RESEARCH_EDUCATOR_STUDENTS").format({"count": int(educator.get("student_count", 0)),
					"languages": ", ".join(languages) if not languages.is_empty() else "–"})]
	if share.get("message") is String and not (share.message as String).is_empty():
		lines.append(tr("RESEARCH_EDUCATOR_MESSAGE").format({"message": share.message}))
	return lines


func _incoming_row(share: Dictionary) -> Control:
	var status: String = tr("RESEARCH_RECEIVED_ON").format({"date": Research.format_date(share.get("created_at")),
			"expires": Research.format_date(share.get("expires_at"))})
	var row: Control = _live_row(share, status)
	_add_button(row, "RESEARCH_REFUSE", MenuTheme.VARIATION_CARD_SECONDARY_BUTTON, _answer.bind(int(share.get("share_id", 0)), false))
	_add_button(row, "RESEARCH_ACCEPT", MenuTheme.VARIATION_PRIMARY_BUTTON, _answer.bind(int(share.get("share_id", 0)), true))
	return row


func _outgoing_row(share: Dictionary) -> Control:
	var status: String = tr("RESEARCH_SENT_ON").format({"date": Research.format_date(share.get("created_at")),
			"expires": Research.format_date(share.get("expires_at"))})
	var row: Control = _live_row(share, status)
	_add_button(row, "RESEARCH_WITHDRAW", MenuTheme.VARIATION_CARD_SECONDARY_BUTTON, _end.bind(int(share.get("share_id", 0))))
	return row


func _active_row(share: Dictionary) -> Control:
	var status: String = tr("RESEARCH_SHARED_SINCE").format({"date": Research.format_date(share.get("decided_at"))})
	if not is_researcher():
		# When this researcher last took the data, for the educator who shares it.
		var downloaded: String = Research.format_date(share.get("last_downloaded_at"))
		status += "\n" + (tr("RESEARCH_LAST_DOWNLOAD").format({"date": downloaded}) if not downloaded.is_empty()
				else tr("RESEARCH_NEVER_DOWNLOADED"))
	var row: Control = _live_row(share, status)
	var label: String = "RESEARCH_END_SHARE" if is_researcher() else "RESEARCH_REMOVE_ACCESS"
	_add_button(row, label, MenuTheme.VARIATION_CARD_SECONDARY_BUTTON, _confirm_end.bind(share))
	return row


func _past_row(share: Dictionary) -> Control:
	return _row(describe(share), past_status(share))


## How a request or share that is over ended, from this side's point of view.
func past_status(share: Dictionary) -> String:
	var mine: String = "researcher" if is_researcher() else "educator"
	var date: String = Research.format_date(share.get("ended_at", share.get("decided_at")))
	if date.is_empty():
		date = Research.format_date(share.get("decided_at", share.get("expires_at")))
	match str(share.get("status", "")):
		"refused":
			# The side that did not send the request is the one that refused it.
			var refused_by_me: bool = share.get("direction") == "incoming"
			return tr("RESEARCH_PAST_REFUSED_BY_ME" if refused_by_me else "RESEARCH_PAST_REFUSED_BY_OTHER").format({"date": date})
		"revoked":
			if share.get("ended_by") == mine:
				# Ended before anyone accepted it: a request taken back, not a share ended.
				var never_accepted: bool = share.has("decided_at") and share.decided_at == null
				return tr("RESEARCH_PAST_WITHDRAWN_BY_ME" if never_accepted else "RESEARCH_PAST_ENDED_BY_ME").format({"date": date})
			return tr("RESEARCH_PAST_ENDED_BY_RESEARCHER" if mine == "educator" else "RESEARCH_PAST_ENDED_BY_EDUCATOR").format({"date": date})
		"expired":
			# The server writes the day it expired the request in `decided_at`.
			var expired_on: String = Research.format_date(share.get("decided_at"))
			if expired_on.is_empty():
				expired_on = Research.format_date(share.get("expires_at"))
			return tr("RESEARCH_PAST_EXPIRED").format({"date": expired_on})
	return ""


## The row of a request that waits or a share in force: as _row, and what the
## researcher was called before, if that changed, highlighted while it is new.
func _live_row(share: Dictionary, status: String) -> Control:
	var rename: String = Research.rename_text(share)
	var is_new: bool = not rename.is_empty() and int(share.get("share_id", 0)) in _new_renames
	if is_new:
		rename = tr("RESEARCH_WITHDRAWAL_NEW") + " · " + rename
	var row: Control = _row(describe(share), status, rename, is_new)
	if is_new:
		row.set_meta(NEW_RENAME_META, true)
	return row


## A row: who, on the left, with what became of it under; the buttons on the right.
func _row(lines: PackedStringArray, status: String, rename: String = "", highlighted: bool = false) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	var background: StyleBoxFlat = MenuTheme.flat_stylebox(Design.WARNING if highlighted else Design.LAVENDER, Design.CARD_RADIUS)
	background.content_margin_left = 48
	background.content_margin_right = 48
	background.content_margin_top = 28
	background.content_margin_bottom = 28
	panel.add_theme_stylebox_override("panel", background)
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override("separation", 32)
	panel.add_child(row)
	var text: VBoxContainer = VBoxContainer.new()
	text.name = "Text"
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 6)
	row.add_child(text)
	for index: int in lines.size():
		if lines[index].is_empty():
			continue
		text.add_child(_label(lines[index], MenuTheme.VARIATION_CARD_HEADING if index == 0 else MenuTheme.VARIATION_CARD_LABEL))
	if not rename.is_empty():
		var rename_line: Label = _label(rename, MenuTheme.VARIATION_CARD_LABEL)
		rename_line.name = "RenameLine"
		rename_line.add_theme_color_override("font_color", Design.NAVY)
		text.add_child(rename_line)
	if not status.is_empty():
		var status_line: Label = _label(status, MenuTheme.VARIATION_CARD_LABEL)
		status_line.add_theme_color_override("font_color", Design.PURPLE)
		text.add_child(status_line)
	return panel


func _label(text: String, variation: StringName) -> Label:
	var label: Label = Label.new()
	label.theme_type_variation = variation
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if variation == MenuTheme.VARIATION_CARD_HEADING:
		# A name is the reader's own words, and can be long: the line shrinks rather
		# than wrapping it into the status under it.
		label.add_theme_font_size_override("font_size", Design.FONT_SIZE_BODY)
	return label


func _add_button(row: Control, text: String, variation: StringName, action: Callable) -> void:
	var button: FittedButton = FittedButton.new()
	button.text = text
	button.theme_type_variation = variation
	button.custom_minimum_size = ROW_BUTTON_SIZE
	button.add_theme_font_size_override("font_size", ROW_BUTTON_FONT_SIZE)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(action)
	row.get_node("Row").add_child(button)

#endregion

#region Actions

func _on_code_submitted(_text: String) -> void:
	_on_send_button_pressed()


## Sends a request to the owner of the code typed in, with the educator's message.
func _on_send_button_pressed() -> void:
	if _busy:
		return
	var code: String = Research.normalize_code(code_field.text)
	if code.is_empty():
		_show_enter_result(tr("RESEARCH_CODE_INVALID"), false)
		return
	if code == own_code:
		_show_enter_result(tr("RESEARCH_CODE_OWN"), false)
		return
	_busy = true
	send_button.disabled = true
	var message: String = "" if is_researcher() else message_field.text
	var res: Dictionary = await Research.api().research_share_request(code, message)
	if not is_inside_tree():
		return
	_busy = false
	send_button.disabled = false
	if _refused_for_terms(res):
		return
	var status: int = int(res.get("code", 0))
	if status == 201 or status == 200:
		var share: Dictionary = _body_of(res).get("share", {}) if _body_of(res).get("share") is Dictionary else {}
		var accepted: bool = share.get("status") == "accepted"
		Log.info("ResearchSharingPanel: Request sent (%s)" % ("accepted at once" if accepted else "pending"))
		_show_enter_result(tr("RESEARCH_REQUEST_ACCEPTED_BOTH" if accepted else "RESEARCH_REQUEST_SENT"), true)
		code_field.text = ""
		message_field.text = ""
		await refresh()
		return
	Log.info("ResearchSharingPanel: The request was not sent (code %d, %s)" % [status, str(_body_of(res).get("error_code", ""))])
	_show_enter_result(Research.share_request_refusal(status, _body_of(res)), false)


## Accepts or refuses the request `share_id`.
func _answer(share_id: int, accept: bool) -> void:
	if _busy:
		return
	_busy = true
	var res: Dictionary = await Research.api().answer_research_share(share_id, accept)
	if not is_inside_tree():
		return
	_busy = false
	if _refused_for_terms(res):
		return
	# The lists first, then why nothing changed: reading them clears the last message.
	await refresh()
	if int(res.get("code", 0)) != 200 and is_inside_tree():
		_show_status(_answer_refusal(res))


## Ends the share or withdraws the request `share_id`.
func _end(share_id: int) -> void:
	if _busy:
		return
	_busy = true
	var res: Dictionary = await Research.api().end_research_share(share_id)
	if not is_inside_tree():
		return
	_busy = false
	if _refused_for_terms(res):
		return
	# The lists first, then why nothing changed: reading them clears the last message.
	await refresh()
	if int(res.get("code", 0)) != 200 and is_inside_tree():
		_show_status(_answer_refusal(res))


## Ending an accepted share deletes the other side's files: it is asked first.
func _confirm_end(share: Dictionary) -> void:
	_share_to_end = int(share.get("share_id", 0))
	var lines: PackedStringArray = describe(share)
	end_share_popup.title_text = "RESEARCH_END_SHARE" if is_researcher() else "RESEARCH_REMOVE_ACCESS"
	end_share_popup.content_text = tr("RESEARCH_END_SHARE_POPUP" if is_researcher() else "RESEARCH_REMOVE_ACCESS_POPUP").format(
			{"name": lines[0] if not lines.is_empty() else ""})
	end_share_popup.show()


func _on_end_share_popup_accepted() -> void:
	if _share_to_end < 0:
		return
	var share_id: int = _share_to_end
	_share_to_end = -1
	await _end(share_id)


func _on_regenerate_button_pressed() -> void:
	regenerate_popup.show()


## A new code: the old one stops working for new requests, and nothing else changes.
func _on_regenerate_popup_accepted() -> void:
	if _busy:
		return
	_busy = true
	var res: Dictionary = await Research.api().regenerate_research_code()
	if not is_inside_tree():
		return
	_busy = false
	if _refused_for_terms(res):
		return
	if int(res.get("code", 0)) == 200 and _body_of(res).get("code") != null:
		own_code = str(_body_of(res).code)
		Log.info("ResearchSharingPanel: The account has a new code")
		render()
		return
	_show_status(tr(Research.failure_message(int(res.get("code", 0)), _body_of(res))))

#endregion

## Why answering or ending did not happen: it was over already, or the usual.
static func _answer_refusal(res: Dictionary) -> String:
	var body: Dictionary = _body_of(res)
	if str(body.get("error_code", "")) in ["NOT_PENDING", "NOT_LIVE", "SHARE_NOT_FOUND"]:
		return TranslationServer.translate("RESEARCH_SHARE_ALREADY_OVER")
	return TranslationServer.translate(Research.failure_message(int(res.get("code", 0)), body))


static func _body_of(res: Dictionary) -> Dictionary:
	return res.body if res.get("body") is Dictionary else {}


## A researcher behind on the terms: the screen around this panel shows them.
func _refused_for_terms(res: Dictionary) -> bool:
	var body: Dictionary = _body_of(res)
	if int(res.get("code", 0)) != 403 or str(body.get("error_code", "")) != "TERMS_NOT_ACCEPTED":
		return false
	_busy = false
	terms_required.emit(body)
	return true


func _show_enter_result(text: String, success: bool) -> void:
	enter_result_label.text = text
	enter_result_label.add_theme_color_override("font_color", Design.PURPLE if success else Design.ERROR)
	enter_result_label.show()


func _show_status(text: String) -> void:
	status_label.text = text
	status_label.show()
