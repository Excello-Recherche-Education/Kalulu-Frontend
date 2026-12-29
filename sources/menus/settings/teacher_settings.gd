class_name SettingsTeacherSettings
extends Control

## Items in the overflow menu, in the order the PopupMenu lists them.
enum OverflowItem {
	MY_ACCOUNT,
	CHANGE_LANGUAGE,
	LOGOUT,
	LOGOUT_EVERYWHERE,
	DELETE_ACCOUNT,
}

# Both exits below run after the account is logged out or deleted, so the device
# no longer holds a token and the welcome screen is where it belongs.
const SIGNED_OUT_SCENE_PATH: String = EntryFlow.WELCOME_SCENE_PATH
const LOGIN_MENU_PATH: String = "res://sources/menus/login/login.tscn"
const SPLASH_SCREEN_PATH: String = "res://sources/menus/splash_screen/splash_screen.tscn"
const REGISTER_SCENE_PATH: String = "res://sources/menus/register/register.tscn"
const DEVICE_SELECTION_SCENE_PATH: String = "res://sources/menus/device_selection/device_selection.tscn"
const SETTINGS_SCENE_PATH: String = "res://sources/menus/settings/teacher_settings.tscn"
const PACKAGE_LOADER_SCENE_PATH: String = "res://sources/menus/language_selection/package_downloader.tscn"
const STUDENT_PANEL_SCENE: PackedScene = preload("res://sources/menus/settings/student_panel.tscn")
## The tick that fills the light-graphics box in. A path rather than a preload, for
## the same reason the box itself exists: nothing on this screen should carry
## artwork it might not draw.
const TICK_ICON_PATH: String = "res://assets/menus/icons/done.svg"
## What the server answers with when the account has used up every student code.
##
## Matched on the message because that is all the server sends: the status is a
## plain 400, the same as every other rejection. Should the wording ever change,
## the teacher gets the generic failure instead of the wrong explanation.
const STUDENT_LIMIT_ERROR: String = "Maximum student limit reached"

var last_device_id: int = -1
## Device whose students are on screen, or -1 before the first is chosen.
var selected_device: int = -1
## Draws the code sheet, keeps a copy inside the app, and offers the teacher one
## of their own. Built in _ready and added as a child, which is where it renders.
var code_sheet_saver: CodeSheetSaver
## The research requests waiting for an answer and the researchers' changes of name not
## seen yet, on the researchers button.
var research_badge: CountBadge

@onready var device_pills: HBoxContainer = %DevicePills
@onready var device_pills_scroll: ScrollContainer = %DevicePillsScroll
@onready var students_container: GridContainer = %StudentsContainer
@onready var lesson_unlocks: LessonUnlocks = $LessonUnlocks
@onready var delete_popup: ConfirmPopup = %DeletePopup
@onready var logout_everywhere_popup: ConfirmPopup = %LogoutEverywherePopup
@onready var change_language_popup: ChangeLanguagePopup = %ChangeLanguagePopup
@onready var change_language_error_popup: ConfirmPopup = %ChangeLanguageErrorPopup
## Picks the language of the student open in the progression panel.
@onready var student_language_popup: ChangeLanguagePopup = %StudentLanguagePopup
@onready var loading_popup: LoadingPopup = %LoadingPopup
@onready var account_type_option_button: OptionButton = %AccountTypeOptionButton
@onready var education_method_option_button: OptionButton = %EducationMethodOptionButton
@onready var add_device_button: Button = %AddDeviceButton
@onready var add_student_button: Button = %AddStudentButton
@onready var label_internet_mandatory: Label = %LabelInternetMandatory
@onready var add_device_popup: CanvasLayer = %AddDevicePopup
@onready var add_student_popup: CanvasLayer = %AddStudentPopup
@onready var add_student_error_popup: ConfirmPopup = %AddStudentErrorPopup
## Says that a destructive action did not happen. One dialog for both deletions:
## each sets its own heading and sentence, and neither has anything to decide.
@onready var action_failed_popup: ConfirmPopup = %ActionFailedPopup
@onready var delete_student_popup: CanvasLayer = %DeleteStudentPopup
@onready var export_codes_button: Button = %ExportCodesButton
@onready var export_codes_file_dialog: FileDialog = %ExportCodesFileDialog
@onready var export_codes_progress_popup: LoadingPopup = %ExportCodesProgressPopup
@onready var export_codes_result_popup: ConfirmPopup = %ExportCodesResultPopup
@onready var menu_button: Button = %MenuButton
@onready var overflow_menu: PopupMenu = %OverflowMenu
@onready var light_graphics_check: Button = %LightGraphicsCheck
@onready var light_graphics_label: Label = %LightGraphicsLabel
@onready var guest_banner: PanelContainer = %GuestBanner
@onready var guest_banner_label: Label = %GuestBannerLabel
@onready var register_button: Button = %RegisterButton
@onready var register_offline_popup: ConfirmPopup = %RegisterOfflinePopup
@onready var synchronize_button: Button = %SynchronizeButton
@onready var dashboard_button: Button = %Dashboard
## Sharing with researchers: the account's code, the requests and the shares.
@onready var research_button: Button = %ResearchButton
@onready var research_overlay: Control = %ResearchOverlay
@onready var research_sharing_panel: ResearchSharingPanel = %ResearchSharingPanel
## The account's page: the documents it accepted, its data, its identifier.
@onready var account_overlay: Control = %AccountOverlay
@onready var legal_documents_card: LegalDocumentsCard = %LegalDocumentsCard
@onready var data_export_card: DataExportCard = %DataExportCard
@onready var identifier_card: IdentifierCard = %IdentifierCard
@onready var phone_confirmation_card: PhoneConfirmationCard = %PhoneConfirmationCard
@onready var recovery_code_card: RecoveryCodeCard = %RecoveryCodeCard
## Says newer documents wait, until they are accepted.
@onready var consent_banner: PanelContainer = %ConsentBanner
@onready var consent_banner_label: Label = %ConsentBannerLabel
@onready var consent_overlay: ConsentOverlay = %ConsentOverlay


func _ready() -> void:
	# A researcher's settings are the research home.
	if Research.send_researcher_home(self):
		return
	if UserDataManager.session_lost:
		# The server ended the session while a child was playing: nothing here can
		# reach it any more, so the educator signs in again first.
		_sign_in_again.call_deferred()
		return
	(ServerManager as ServerManagerClass).session_ended.connect(_on_session_ended)
	refresh_devices()
	light_graphics_label.gui_input.connect(_on_light_graphics_label_gui_input)
	_read_light_graphics()
	# Read before the await below, not after: nothing here needs the network, and
	# code that runs after an await runs at a moment nobody chose -- whenever the
	# internet check answers, which may be long after the teacher has left.
	# Guarded like refresh_devices, which already bails when the account is gone;
	# it has logged the reason by the time we get here.
	if UserDataManager.teacher_settings:
		account_type_option_button.select(UserDataManager.teacher_settings.account_type)
		education_method_option_button.select(UserDataManager.teacher_settings.education_method)
	_show_guest_state()
	_show_research_requests()
	_show_consents()
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if settings and not settings.is_guest and not settings.token.is_empty():
		_refresh_consents.call_deferred()

	# Internet mandatory to add student because only the server can ensure the student code is not a duplicate.
	# A guest allocates its own codes, so it needs no server and does not wait on the check.
	if UserDataManager.is_guest() or await ServerManager.check_internet_access():
		add_device_button.show()
		add_student_button.show()
		label_internet_mandatory.hide()
	else:
		add_device_button.hide()
		add_student_button.hide()
		label_internet_mandatory.show()
	
	# Built here rather than on the first student tap: it costs about two seconds
	# and this screen is already loading, so the tap itself stays instant.
	lesson_unlocks.prepare_lesson_rows()

	OpeningCurtain.open()
	lesson_unlocks.teacher_settings = self
	
	UserDataManager.user_database_synchronizer.loading_popup = loading_popup

	MobileFileDialog.configure_save(export_codes_file_dialog, tr("EXPORT_STUDENT_CODES"),
			CodeSheet.FILE_EXTENSION, CodeSheet.MIME_TYPE)
	# The saver owns the dialog's signals, so this screen deliberately listens to
	# none of them: the choice of a folder is one step of a longer job, and the
	# screen only wants the end of it.
	code_sheet_saver = CodeSheetSaver.new(self, export_codes_file_dialog)
	code_sheet_saver.drawing_started.connect(_on_code_sheet_drawing_started)
	code_sheet_saver.drawing_progressed.connect(_on_code_sheet_drawing_progressed)
	code_sheet_saver.drawing_finished.connect(_on_code_sheet_drawing_finished)
	add_child(code_sheet_saver)
	Log.info("SettingsTeacherSettings: Export codes dialog configured")


func _exit_tree() -> void:
	# The synchronizer outlives this scene: clear the popup reference so a
	# later background synchronization does not call into a freed node.
	if UserDataManager.user_database_synchronizer.loading_popup == loading_popup:
		UserDataManager.user_database_synchronizer.loading_popup = null


#region Guest account

## Shapes the screen for a guest: the warning and the Register button up top, and
## nothing that would ask a server about an account it has never heard of.
##
## The banner is amber, like the server warning, and sits above everything else on
## the page: registering is the only way this account survives the app being
## uninstalled, and the button for it must not be something a teacher finds later.
func _show_guest_state() -> void:
	var guest: bool = UserDataManager.is_guest()
	guest_banner.visible = guest
	synchronize_button.visible = not guest
	dashboard_button.visible = not guest
	# Set once, at registration: the server ignores any other value sent since, so a
	# choice made here would hold on this device only.
	account_type_option_button.disabled = not guest
	if not guest:
		return
	var panel: StyleBoxFlat = MenuTheme.flat_stylebox(Design.WARNING, Design.CARD_RADIUS)
	panel.set_content_margin_all(40)
	guest_banner.add_theme_stylebox_override("panel", panel)
	guest_banner_label.add_theme_color_override("font_color", Design.NAVY)
	# Not the account's deletion: a guest's is only this device's data, and the
	# warning before it has to say so.
	overflow_menu.set_item_text(overflow_menu.get_item_index(OverflowItem.DELETE_ACCOUNT),
			"DELETE_GUEST_ACCOUNT")
	# No server knows a guest, so there are no other devices to sign out, and no
	# account on a server to show.
	overflow_menu.remove_item(overflow_menu.get_item_index(OverflowItem.LOGOUT_EVERYWHERE))
	overflow_menu.remove_item(overflow_menu.get_item_index(OverflowItem.MY_ACCOUNT))
	delete_popup.title_text = "DELETE_GUEST_ACCOUNT"
	delete_popup.content_text = "DELETE_GUEST_ACCOUNT_POPUP"


## Registering needs the server, so the connection is checked on the press: a
## teacher with no connection is told so here, rather than after filling in every
## step of the wizard.
func _on_register_button_pressed() -> void:
	register_button.disabled = true
	var online: bool = await ServerManager.check_internet_access()
	if not is_inside_tree():
		return
	register_button.disabled = false
	if not online:
		Log.info("SettingsTeacherSettings: No internet, the guest cannot register now")
		register_offline_popup.show()
		return
	Log.info("SettingsTeacherSettings: Registering the guest account")
	RegisterWizard.next_mode = RegisterWizard.Mode.REGISTER_GUEST
	await OpeningCurtain.close()
	get_tree().change_scene_to_file(REGISTER_SCENE_PATH)

#endregion

#region The account's page and its documents

## Shows the banner while the account has documents to accept, and the account page's
## card as the server last said. A guest has neither: it registers to have an account.
func _show_consents() -> void:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	var waiting: bool = settings != null and not settings.is_guest and not settings.outdated_documents().is_empty()
	consent_banner.visible = waiting
	if waiting:
		var panel: StyleBoxFlat = MenuTheme.flat_stylebox(Design.WARNING, Design.CARD_RADIUS)
		panel.set_content_margin_all(40)
		consent_banner.add_theme_stylebox_override("panel", panel)
		consent_banner_label.add_theme_color_override("font_color", Design.NAVY)
	legal_documents_card.show_consents(settings)


## Asks the server for the account's consents -- new documents can be in force since
## the sign-in -- and puts them in front of the account once in this run. Nothing is
## said when the server cannot be reached: the screen keeps what this device knows.
func _refresh_consents() -> void:
	var res: Dictionary = await AccountApi.api().get_user_data()
	if not is_inside_tree() or not UserDataManager.teacher_settings:
		return
	if int(res.get("code", 0)) != 200 or not res.get("body") is Dictionary:
		Log.info("SettingsTeacherSettings: The account's consents could not be read (code %d)" % int(res.get("code", 0)))
	else:
		UserDataManager.teacher_settings.take_consents(res.body as Dictionary)
		# The email and phone too: they can have been changed on another device.
		if UserDataManager.teacher_settings.refresh_identifiers(res.body as Dictionary):
			Log.info("SettingsTeacherSettings: The account's identifier changed on another device")
			identifier_card.show_identifiers(UserDataManager.teacher_settings)
		UserDataManager.save_teacher_settings()
		_show_consents()
	if ConsentOverlay.worth_offering():
		consent_overlay.open_for(UserDataManager.teacher_settings)


## The account's page, with where its data export stands, read when it opens.
func _open_account_page() -> void:
	identifier_card.show_identifiers(UserDataManager.teacher_settings)
	account_overlay.show()
	for card: Node in [phone_confirmation_card, recovery_code_card, data_export_card]:
		await card.call("refresh")
		if not is_inside_tree() or not account_overlay.visible:
			return


func _on_account_close_button_pressed() -> void:
	account_overlay.hide()
	recovery_code_card.close()
	phone_confirmation_card.close()
	# Nothing is watched behind a closed page.
	data_export_card.poll_timer.stop()


func _on_consent_review_requested() -> void:
	consent_overlay.open_for(UserDataManager.teacher_settings)


func _on_consent_overlay_closed(_accepted: bool) -> void:
	_show_consents()

#endregion

#region Researchers

## Puts what waits for the educator (get_research_badge_count()) on the researchers
## button, and asks the server for it again: requests are fetched when the settings
## open and at each synchronization. A guest has no researcher to share with.
func _show_research_requests() -> void:
	research_button.visible = not UserDataManager.is_guest()
	research_badge = CountBadge.attach_to(research_button)
	research_badge.set_count(UserDataManager.get_research_badge_count())
	UserDataManager.research_badge_count_changed.connect(research_badge.set_count)
	if research_button.visible:
		UserDataManager.refresh_research_requests.call_deferred()


func _on_research_button_pressed() -> void:
	research_overlay.show()
	await research_sharing_panel.refresh()
	if not is_inside_tree() or research_sharing_panel.first_new_rename_row() == null:
		return
	# What the badge counted is below the fold. The rows take their height over two
	# frames, their text wrapping to the width of the first.
	await get_tree().process_frame
	await get_tree().process_frame
	var row: Control = research_sharing_panel.first_new_rename_row()
	if row and research_overlay.is_visible_in_tree():
		(research_sharing_panel.get_parent() as ScrollContainer).ensure_control_visible(row)


func _on_research_close_button_pressed() -> void:
	research_overlay.hide()


## The student's research box could not be set: it is back where it was.
func report_research_sharing_failure() -> void:
	_report_action_failure("RESEARCH_SHARED_STUDENT", "RESEARCH_SHARED_STUDENT_FAILED")

#endregion

func _on_account_type_option_button_item_selected(index: int) -> void:
	if TeacherSettings.AccountType.values().has(index):
		UserDataManager.teacher_settings.account_type = index as TeacherSettings.AccountType
		UserDataManager.teacher_settings.last_modified = Time.get_datetime_string_from_system(true)
		UserDataManager.save_teacher_settings()
	else:
		Log.warn("SettingsTeacherSettings: Cannot assign index %d to AccountType" % index)


func _on_education_method_option_button_item_selected(index: int) -> void:
	if TeacherSettings.EducationMethod.values().has(index):
		UserDataManager.teacher_settings.education_method = index as TeacherSettings.EducationMethod
		UserDataManager.teacher_settings.education_method_to_send = not UserDataManager.is_guest()
		UserDataManager.teacher_settings.last_modified = Time.get_datetime_string_from_system(true)
		UserDataManager.save_teacher_settings()
	else:
		Log.warn("SettingsTeacherSettings: Cannot assign index %d to EducationMethod" % index)


## Empties a container now, rather than at the end of the frame.
##
## queue_free defers, and both callers refill the container in the same call, so
## the new children would be appended after the old ones instead of replacing
## them. For the pills that is not just a flicker: show_device presses
## get_child(index) with an index into the new device list, so with a stale pill
## still in front of them it pressed the wrong one -- adding a second device left
## device 1 highlighted over device 2's students. The student grid meanwhile laid
## out both sets of cards for a frame.
##
## Safe to free outright: neither container is rebuilt from one of its own
## children's signals.
func _clear_now(container: Node) -> void:
	for child: Node in container.get_children():
		container.remove_child(child)
		child.free()


## Rebuilds the device pills and shows the selected device's students.
func refresh_devices() -> void:
	_clear_now(device_pills)

	if not UserDataManager.teacher_settings:
		Log.error("SettingsTeacherSettings: Teacher settings not found")
		return

	var devices: Array = UserDataManager.teacher_settings.students.keys()
	devices.sort()
	var group: ButtonGroup = ButtonGroup.new()
	for device: int in devices:
		var pill: Button = Button.new()
		pill.text = tr("DEVICE_NUMBER").format({"number": device})
		pill.theme_type_variation = MenuTheme.VARIATION_TAB_PILL
		pill.custom_minimum_size = Vector2(Design.PILL_WIDTH, Design.PILL_HEIGHT)
		pill.toggle_mode = true
		pill.button_group = group
		pill.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		pill.focus_mode = Control.FOCUS_NONE
		pill.pressed.connect(show_device.bind(device))
		device_pills.add_child(pill)
		last_device_id = device

	# Keep the device already on screen selected across a refresh, so adding a
	# student does not bounce the teacher back to the first device.
	if not devices.has(selected_device):
		selected_device = devices[0] if devices else -1
	show_device(selected_device)


## Brings the pill at `index` into view, so the selected device is on screen.
##
## Only ever called when the selection changes, never on its own, so scrolling
## away from the selected device stays where the teacher left it.
func _scroll_to_selected_pill(index: int) -> void:
	# Waited for unconditionally: ensure_control_visible works off real geometry,
	# and a pill that has just been built has none until the row is laid out --
	# which is every time the settings are opened, since refresh_devices runs from
	# _ready. A pill's size is already its minimum by then, so it is no use as a
	# signal for whether the row has been positioned.
	#
	# Two of these overlapping cannot fight: the later call started later, so it
	# resumes later and has the last word.
	await get_tree().process_frame
	await get_tree().process_frame

	if index < 0 or index >= device_pills.get_child_count():
		return
	var pill: Control = device_pills.get_child(index) as Control
	if pill:
		device_pills_scroll.ensure_control_visible(pill)


## Fills the students grid with the students of `device`.
func show_device(device: int) -> void:
	selected_device = device
	var devices: Array = UserDataManager.teacher_settings.students.keys() if UserDataManager.teacher_settings else []
	devices.sort()
	var index: int = devices.find(device)
	for pill_index: int in device_pills.get_child_count():
		var pill: Button = device_pills.get_child(pill_index) as Button
		if pill:
			pill.set_pressed_no_signal(pill_index == index)
	_scroll_to_selected_pill(index)

	_clear_now(students_container)
	if device < 0 or not UserDataManager.teacher_settings:
		return
	lesson_unlocks.device = device

	var students: Array = UserDataManager.teacher_settings.students.get(device, [])
	var student_count: int = 1
	for student: StudentData in students:
		var panel: StudentPanel = STUDENT_PANEL_SCENE.instantiate()
		panel.student_count = student_count
		panel.student_data = student
		panel.pressed.connect(_on_student_pressed.bind(student.code))
		students_container.add_child(panel)
		student_count += 1


func _on_back_button_pressed() -> void:
	await OpeningCurtain.close()
	if not UserDataManager.get_device_settings().device_id:
		get_tree().change_scene_to_file(DEVICE_SELECTION_SCENE_PATH)
	else:
		get_tree().change_scene_to_file(LOGIN_MENU_PATH)


func _on_menu_button_pressed() -> void:
	# Dropped just under the button rather than at the pointer, so it lands in
	# the same place however it was opened.
	var below: Vector2 = menu_button.global_position + Vector2(0, menu_button.size.y)
	overflow_menu.position = Vector2i((get_window().position as Vector2) + below)
	overflow_menu.reset_size()
	overflow_menu.popup()


#region Light graphics

## Puts the light-graphics box in the position the device is actually in.
##
## Read here rather than authored in the scene: it is a device setting, so the same
## build opens with the box ticked or empty depending on the tablet.
func _read_light_graphics() -> void:
	light_graphics_check.button_pressed = UserDataManager.get_light_graphics()
	_refresh_light_graphics()


## Draws the box as ticked or empty.
##
## A toggling Button rather than a CheckBox, which is what the one other checkbox in
## the app does: a CheckBox draws its state as a themed icon beside its own text,
## and the design calls for a filled square with the wording separate. And the
## square is outlined pale here because this one sits on the navy page rather than
## on a white card, which is what the theme variation is drawn for.
func _refresh_light_graphics() -> void:
	var light: bool = light_graphics_check.button_pressed
	light_graphics_check.icon = load(TICK_ICON_PATH) as Texture2D if light else null
	var outline: StyleBoxFlat = MenuTheme.outline_stylebox(Color.WHITE, Design.BUTTON_RADIUS,
		Design.CHECKBOX_BORDER)
	for state: String in ["normal", "pressed", "focus"]:
		light_graphics_check.add_theme_stylebox_override(state, outline)
	var hovered: StyleBoxFlat = MenuTheme.outline_stylebox(Color.WHITE, Design.BUTTON_RADIUS,
		Design.CHECKBOX_BORDER)
	hovered.bg_color = Color(1.0, 1.0, 1.0, 0.15)
	for state: String in ["hover", "hover_pressed"]:
		light_graphics_check.add_theme_stylebox_override(state, hovered)


## Turns the decorative artwork off, or back on.
##
## Takes effect the next time a screen is built, which for a teacher leaving these
## settings means the very next one: the gardens and the minigames read the setting
## as they load. Nothing already on screen changes, and nothing needs restarting.
func _on_light_graphics_check_pressed() -> void:
	UserDataManager.set_light_graphics(light_graphics_check.button_pressed)
	_refresh_light_graphics()


## The wording toggles the box too, so the whole row is the target rather than a
## 120-pixel square next to it.
func _on_light_graphics_label_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and (event as InputEventMouseButton).pressed
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT):
		return
	light_graphics_label.accept_event()
	light_graphics_check.button_pressed = not light_graphics_check.button_pressed
	_on_light_graphics_check_pressed()

#endregion

func _on_overflow_menu_id_pressed(id: int) -> void:
	match id:
		OverflowItem.MY_ACCOUNT:
			_open_account_page()
		OverflowItem.CHANGE_LANGUAGE:
			_on_change_language_button_pressed()
		OverflowItem.LOGOUT:
			_on_logout_button_pressed()
		OverflowItem.LOGOUT_EVERYWHERE:
			logout_everywhere_popup.show()
		OverflowItem.DELETE_ACCOUNT:
			_on_delete_button_pressed()
		_:
			Log.warn("SettingsTeacherSettings: Unknown overflow menu item %d" % id)


func _on_delete_button_pressed() -> void:
	delete_popup.show()


func _on_delete_popup_accepted() -> void:
	if UserDataManager.is_guest():
		# Only this device holds a guest, so deleting it is deleting the folder.
		Log.warn("SettingsTeacherSettings: Deleting the guest account and all its data")
		UserDataManager.delete_teacher_data()
		UserDataManager.logout()
		get_tree().change_scene_to_file(SIGNED_OUT_SCENE_PATH)
		return
	var res: Dictionary = await ServerManager.delete_account()
	if res.code != 200:
		# Nothing local is touched on this path, so the account is still there and
		# the teacher is still signed in -- which is exactly what the notice has to
		# say. Without it the dialog simply closed and the account stayed, which
		# reads as a button that does nothing.
		Log.error("SettingsTeacherSettings: Delete account failed with code %d" % res.code)
		_report_action_failure("DELETE_ACCOUNT", "DELETE_ACCOUNT_FAILED")
		return
	UserDataManager.delete_teacher_data()
	UserDataManager.logout()
	get_tree().change_scene_to_file(SIGNED_OUT_SCENE_PATH)


func _on_logout_button_pressed() -> void:
	await OpeningCurtain.close()
	if not UserDataManager.is_guest():
		# This device's refresh token stops working on the server too. Signed out
		# here whatever the answer: offline, the token is forgotten all the same.
		await ServerManager.logout()
	UserDataManager.sign_out()
	get_tree().change_scene_to_file(SIGNED_OUT_SCENE_PATH)


## Signs every device of the account out, this one included, once the educator has
## confirmed: a lost tablet, a password that got around.
func _on_logout_everywhere_popup_accepted() -> void:
	var res: Dictionary = await ServerManager.logout(true)
	if not is_inside_tree():
		return
	if res.code != 200:
		Log.error("SettingsTeacherSettings: Sign-out of every device failed with code %d" % res.code)
		_report_action_failure("LOGOUT_EVERYWHERE", "LOGOUT_EVERYWHERE_FAILED")
		return
	await OpeningCurtain.close()
	UserDataManager.sign_out()
	get_tree().change_scene_to_file(SIGNED_OUT_SCENE_PATH)


func _on_session_ended(_reason: String) -> void:
	_sign_in_again.call_deferred()


## Back to the welcome screen, which says the session ended. The account's data
## stays on the device for the next sign-in.
func _sign_in_again() -> void:
	if not is_inside_tree():
		return
	UserDataManager.logout()
	get_tree().change_scene_to_file(SIGNED_OUT_SCENE_PATH)


func _on_change_language_button_pressed() -> void:
	var current_language: String = UserDataManager.get_language()
	change_language_popup.show_for_current_language(current_language)


func _on_change_language_popup_accepted(new_language: String) -> void:
	if not new_language:
		Log.warn("SettingsTeacherSettings: Change language cancelled - no language selected")
		return
	var current_language: String = UserDataManager.get_language()
	if new_language == current_language:
		Log.info("SettingsTeacherSettings: Change language skipped - selected language matches current (%s)" % current_language)
		return
	Log.warn("SettingsTeacherSettings: Change language from %s to %s" % [current_language, new_language])

	# Whether every student goes along, the box under the languages. Without it each
	# student keeps the language they play in: the account's language is the one new
	# students start in.
	var move_students: bool = change_language_popup.moves_students()

	if UserDataManager.is_guest():
		# Nothing changes until the new language's pack is in reach: installed, or
		# offered by the server. An account's change is gated the same way, by needing
		# the server to accept it; without this a guest offline would land on a pack it
		# cannot download, on every launch.
		if not await _can_reach_pack(new_language):
			Log.warn("SettingsTeacherSettings: No %s pack in reach; the guest's language is unchanged" % new_language)
			change_language_error_popup.show()
			return
		# Every language keeps its saves on this device. The splash then takes the
		# guest through the new pack.
		UserDataManager.change_account_language(new_language, move_students)
		get_tree().change_scene_to_file(SPLASH_SCREEN_PATH)
		return

	# The server erases nothing: every student's data stays filed under the language
	# it was played in, and the students move only when the educator asked for it.
	var res: Dictionary = await ServerManager.set_user_language(new_language, move_students)
	if res.code != 200:
		Log.error("SettingsTeacherSettings: Set language request failed. Error code %d" % res.code)
		change_language_error_popup.show()
		return

	# Server confirmed. Nothing local is deleted: every language keeps its saves on
	# this device, and going back to one finds them. The splash revalidates the
	# language and installs the new pack.
	UserDataManager.change_account_language(new_language, move_students, true)
	get_tree().change_scene_to_file(SPLASH_SCREEN_PATH)


## Whether the pack for `language` is installed, or the server will hand it over.
func _can_reach_pack(language: String) -> bool:
	if DirAccess.dir_exists_absolute(PackageDownloader.USER_LANGUAGE_RESOURCES_PATH.path_join(language)):
		return true
	var res: Dictionary = await ServerManager.get_language_pack_url(language)
	return res.code == 200


#region A student's language

func _on_lesson_unlocks_language_change_requested(code: int) -> void:
	if not UserDataManager.teacher_settings:
		return
	student_language_popup.show_for_current_language(
			UserDataManager.teacher_settings.get_student_locale(code))


## Puts the student open in the progression panel on `new_language`.
##
## Nothing of theirs is erased: each language keeps its own progression, and going
## back to one finds the student where they left it. A pack that is not on this
## device yet is fetched first, and the screen comes back here afterwards.
func _on_student_language_popup_accepted(new_language: String) -> void:
	var code: int = int(lesson_unlocks.student)
	if not new_language or not UserDataManager.teacher_settings:
		return
	if new_language == UserDataManager.teacher_settings.get_student_locale(code):
		return
	var installed: bool = UserDataManagerClass.is_pack_installed(new_language)
	if not installed and not await _can_reach_pack(new_language):
		# A student put on a pack nobody can fetch could not play at all.
		Log.warn("SettingsTeacherSettings: No %s pack in reach; student %d keeps their language" % [new_language, code])
		change_language_error_popup.show()
		return
	if not is_inside_tree():
		return
	# The server first: the student's language is the server's, and every other
	# device takes it from there. Online only -- there is nothing to queue it in.
	if not UserDataManager.is_guest():
		var res: Dictionary = await ServerManager.set_student_language(code, new_language)
		if not is_inside_tree():
			return
		if res.code != 200:
			Log.error("SettingsTeacherSettings: Set student language request failed. Error code %d" % res.code)
			change_language_error_popup.show()
			return
	# What was unlocked in the language they leave, first.
	if int(lesson_unlocks.student) == code:
		lesson_unlocks.save_changes()
	# Saved before anything else, so the panel reloads the student in their new language.
	if not UserDataManager.set_student_language(code, new_language):
		change_language_error_popup.show()
		return
	if installed:
		lesson_unlocks.student = code
		return
	Log.info("SettingsTeacherSettings: Fetching the %s pack for student %d" % [new_language, code])
	PackageDownloader.required_language = new_language
	PackageDownloader.return_scene = SETTINGS_SCENE_PATH
	await OpeningCurtain.close()
	get_tree().change_scene_to_file(PACKAGE_LOADER_SCENE_PATH)

#endregion

func _on_student_pressed(code: int) -> void:
	lesson_unlocks.student = code
	lesson_unlocks.show()


func _on_add_student_button_pressed() -> void:
	add_student_popup.show()


func _on_add_student_popup_accepted() -> void:
	if selected_device < 0:
		Log.error("SettingsTeacherSettings: No device selected")
		return
	if UserDataManager.is_guest():
		if UserDataManager.add_guest_student(selected_device):
			show_device(selected_device)
		else:
			_report_student_limit()
		return
	var res: Dictionary = await ServerManager.add_student({"device": selected_device, "locale": UserDataManager.get_language()})
	if res.code == 200:
		UserDataManager.update_configuration(res.body as Dictionary)
		show_device(selected_device)
	else:
		_report_add_student_failure(res)


## How many students the account has, across every device.
func get_student_count() -> int:
	if not UserDataManager.teacher_settings:
		return 0
	var total: int = 0
	for device_students: Variant in UserDataManager.teacher_settings.students.values():
		total += (device_students as Array).size()
	return total


## Tells the teacher why the student was not added.
##
## Adding a device adds its first student, so both ways in end up here and both
## can run into the same ceiling.
func _report_add_student_failure(res: Dictionary) -> void:
	var body: Dictionary = res.body as Dictionary if res.body is Dictionary else {}
	# The server's error text only: the body can echo the student back, name included.
	Log.error("SettingsTeacherSettings: Request to add student failed. Error code %s, error %s"
		% [str(res.code), str(body.get("error", body.get("message", "")))])

	if body.get("error", "") == STUDENT_LIMIT_ERROR:
		_report_student_limit()
		return
	add_student_error_popup.title_text = ""
	add_student_error_popup.content_text = "ADD_STUDENT_FAILED"
	add_student_error_popup.show()


## Says the account has used every student code. Reached from the server's refusal,
## and directly by a guest, which runs out of codes on its own.
func _report_student_limit() -> void:
	add_student_error_popup.title_text = "MAXIMUM_STUDENTS_REACHED"
	# The number comes from the account rather than from a copy of the server's
	# limit kept here: a student's code is what the child taps to log in, so the
	# ceiling is however many codes exist, and an account that has just been refused
	# one is sitting exactly on it. A second copy of that number here could only
	# ever drift.
	add_student_error_popup.content_text = tr("MAXIMUM_STUDENTS_REACHED_POPUP").format(
		{"number": get_student_count()})
	add_student_error_popup.show()


func _on_add_device_button_pressed() -> void:
	add_device_popup.show()


func _on_add_device_popup_accepted() -> void:
	if UserDataManager.is_guest():
		if UserDataManager.add_guest_student(last_device_id + 1):
			selected_device = last_device_id + 1
			refresh_devices()
		else:
			_report_student_limit()
		return
	var res: Dictionary = await ServerManager.add_student({"device": last_device_id + 1, "locale": UserDataManager.get_language()})
	if res.code == 200:
		UserDataManager.update_configuration(res.body as Dictionary)
		# Show the device just created rather than leaving the teacher on the old
		# one wondering whether anything happened.
		selected_device = last_device_id + 1
		refresh_devices()
	else:
		# This path used to fail in complete silence, which is how a full account
		# looked like a broken button.
		_report_add_student_failure(res)


func _on_lesson_unlocks_student_deleted(_code: int) -> void:
	delete_student_popup.show()


func _on_delete_student_popup_accepted() -> void:
	if selected_device < 0:
		return
	if UserDataManager.is_guest():
		if not UserDataManager.remove_guest_student(int(lesson_unlocks.student)):
			_report_action_failure("DELETE_STUDENT", "GUEST_LAST_STUDENT")
			return
		lesson_unlocks.hide()
		if UserDataManager.teacher_settings.students.has(selected_device):
			show_device(selected_device)
		else:
			refresh_devices()
		return
	var res: Dictionary = await ServerManager.remove_student(int(lesson_unlocks.student))
	if res.code != 200:
		# The student is still on the account, and the panel behind stays open on
		# them. Saying so is the difference between a refused deletion and a dialog
		# that looked like it worked.
		Log.error("SettingsTeacherSettings: Remove student failed with code %d" % res.code)
		_report_action_failure("DELETE_STUDENT", "DELETE_STUDENT_FAILED")
		return
	lesson_unlocks.hide()
	UserDataManager.update_configuration(res.body as Dictionary)
	# Deleting the last student on a device removes the device too, so the
	# pills have to be rebuilt rather than just the grid.
	if UserDataManager.teacher_settings.students.has(selected_device):
		show_device(selected_device)
	else:
		refresh_devices()


## Puts up the notice that a destructive action did not happen.
##
## A destructive action's callers leave everything as it was, so the wording is about what is still
## there rather than about what went wrong -- the teacher's next question is whether
## the account, or the student, survived.
func _report_action_failure(title_key: String, message_key: String) -> void:
	action_failed_popup.title_text = title_key
	action_failed_popup.content_text = message_key
	action_failed_popup.show()


func update_student_name(student_code: int, student_name: String) -> void:
	for student_panel: StudentPanel in students_container.get_children(false):
		if student_panel.student_data.code == student_code:
			student_panel.name_label.text = student_name
			return
	Log.warn("SettingsTeacherSettings: update_student_name: student not found with code " + str(student_code))

#region Synchronization

func _on_dashboard_button_pressed() -> void:
	var res: Dictionary = await ServerManager.get_dashboard()
	if not is_inside_tree():
		return
	if res.code == 200:
		if res.has("body") and res.body is Dictionary:
			# Handed to the system to open: nothing but a web link.
			if str((res.body as Dictionary).get("url", "")).begins_with("https://"):
				OS.shell_open(res.body.url as String)
				return
		Log.error("SettingsTeacherSettings: Request to get Dashboard link has an invalid content")
	else:
		Log.error("SettingsTeacherSettings: Request to get Dashboard link failed. Error code " + str(res.code))
	_report_action_failure("DASHBOARD", "RESEARCH_REQUEST_FAILED")


func _on_synchronize_button_pressed() -> void:
	UserDataManager.user_database_synchronizer.synchronize()


func _on_loading_popup_ok() -> void:
	loading_popup.hide()


func _on_loading_popup_cancel() -> void:
	Log.warn("SettingsTeacherSettings: User wanted to cancel synchronization but it is impossible to interrupt.")


func _on_export_codes_button_pressed() -> void:
	if not UserDataManager.teacher_settings:
		Log.warn("SettingsTeacherSettings: Cannot export student codes without teacher settings")
		return

	Log.info("SettingsTeacherSettings: Saving the student codes")
	var outcome: CodeSheetSaver.Outcome = await code_sheet_saver.save(
			UserDataManager.teacher_settings)
	# A second press while the first is still going. Nothing was drawn, nothing
	# was written, and the dialog the first press put up is answer enough.
	if outcome.error == ERR_BUSY:
		return
	_say_where_the_sheet_went(outcome)


## Tells the teacher what became of the sheet, whichever way it went.
##
## The one thing this screen never did. The sheet was drawn and written with no
## sign of it on screen either way, so a save that worked, a save the tablet
## refused and a picker that never opened all looked exactly alike -- which is
## what "the button does not work" turned out to be.
func _say_where_the_sheet_went(outcome: CodeSheetSaver.Outcome) -> void:
	Log.info("SettingsTeacherSettings: The sheet ended up at '%s' (kept at '%s')"
			% [outcome.placed_path, outcome.kept_path])
	export_codes_result_popup.content_text = CodeSheetSaver.report_for(outcome)
	export_codes_result_popup.show()


func _on_code_sheet_drawing_started() -> void:
	# A page takes a couple of frames and there is one per device, so a school's
	# worth of them is seconds of a screen that would otherwise sit there.
	export_codes_button.disabled = true
	export_codes_progress_popup.show_progress_only(tr("PREPARING_CODE_SHEET"), 0.0)


func _on_code_sheet_drawing_progressed(page: int, page_count: int) -> void:
	export_codes_progress_popup.show_progress_only(tr("PREPARING_CODE_SHEET"),
			100.0 * float(page) / float(page_count))


func _on_code_sheet_drawing_finished() -> void:
	export_codes_progress_popup.hide()
	export_codes_button.disabled = false



#endregion
