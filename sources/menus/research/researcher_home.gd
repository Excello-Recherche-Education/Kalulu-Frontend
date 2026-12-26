class_name ResearcherHome
extends Control
## Where a researcher's app opens, and the only screen it has.
##
## A researcher has no students and plays nothing, so there is no child's screen, no
## device and no pack behind this one: it is the account's settings and its work in
## one page. It says who the account is -- the name and institution educators see --
## and carries what the account can do: change the interface language, sign out, sign
## out everywhere, delete the account; the name and institution can be corrected
## there (ResearcherProfileForm). And it is where the researcher works: "Request my
## data" and the download link (ResearchExportCard), "Data to delete" -- what educators
## withdrew after it was downloaded (ResearchWithdrawalsCard), with a banner at the top
## while some of it is new --, then their code, the field for an educator's, the
## requests and the shares (ResearchSharingPanel).
## The researcher terms come first: while the researcher has not accepted the ones in
## force, nothing else can be done.

## Items in the overflow menu, in the order the PopupMenu lists them.
enum OverflowItem {
	CHANGE_LANGUAGE,
	LOGOUT,
	LOGOUT_EVERYWHERE,
	DELETE_ACCOUNT,
}

const SIGNED_OUT_SCENE_PATH: String = EntryFlow.WELCOME_SCENE_PATH

@onready var name_label: Label = %NameLabel
@onready var institution_label: Label = %InstitutionLabel
@onready var identifier_label: Label = %IdentifierLabel
@onready var export_card: ResearchExportCard = %ExportCard
## Corrects the name and institution educators see.
@onready var profile_form: ResearcherProfileForm = %ProfileForm
## What educators withdrew after it was downloaded, to delete from every copy.
@onready var withdrawals_card: ResearchWithdrawalsCard = %WithdrawalsCard
## At the top while some withdrawals are new: they are a duty, not a detail.
@onready var withdrawals_banner: PanelContainer = %WithdrawalsBanner
@onready var withdrawals_banner_label: Label = %WithdrawalsBannerLabel
@onready var scroll: ScrollContainer = %Scroll
## The terms of use and privacy policy the account accepted, and the newer ones.
@onready var legal_documents_card: LegalDocumentsCard = %LegalDocumentsCard
## What the account signs in with, and the form that changes it.
@onready var identifier_card: IdentifierCard = %IdentifierCard
@onready var phone_confirmation_card: PhoneConfirmationCard = %PhoneConfirmationCard
@onready var recovery_code_card: RecoveryCodeCard = %RecoveryCodeCard
## The researcher's own account data, apart from the research export above it.
@onready var data_export_card: DataExportCard = %DataExportCard
@onready var consent_overlay: ConsentOverlay = %ConsentOverlay
@onready var sharing_panel: ResearchSharingPanel = %SharingPanel
@onready var menu_button: Button = %MenuButton
@onready var overflow_menu: PopupMenu = %OverflowMenu
@onready var terms_overlay: Control = %TermsOverlay
@onready var terms_intro_label: Label = %TermsIntroLabel
@onready var terms_text: RichTextLabel = %TermsText
## Takes the room of the terms when there are none to show, so the buttons stay at the
## bottom of the card.
@onready var terms_filler: Control = %TermsFiller
@onready var terms_error_label: Label = %TermsErrorLabel
@onready var accept_terms_button: Button = %AcceptTermsButton
@onready var change_language_popup: ChangeLanguagePopup = %ChangeLanguagePopup
@onready var change_language_error_popup: ConfirmPopup = %ChangeLanguageErrorPopup
@onready var delete_popup: ConfirmPopup = %DeletePopup
@onready var logout_everywhere_popup: ConfirmPopup = %LogoutEverywherePopup
@onready var action_failed_popup: ConfirmPopup = %ActionFailedPopup


func _ready() -> void:
	if not UserDataManager.is_researcher() or UserDataManager.session_lost:
		# Reached without a researcher signed in -- a stale scene path, or a session
		# the server ended: the entry flow knows where this device belongs.
		_leave.call_deferred(EntryFlow.scene_after_greeting())
		return
	(ServerManager as ServerManagerClass).session_ended.connect(_on_session_ended)
	terms_overlay.hide()
	terms_error_label.hide()
	var banner: StyleBoxFlat = MenuTheme.flat_stylebox(Design.WARNING, Design.CARD_RADIUS)
	banner.set_content_margin_all(40)
	withdrawals_banner.add_theme_stylebox_override("panel", banner)
	withdrawals_banner_label.add_theme_color_override("font_color", Design.NAVY)
	show_account()
	OpeningCurtain.open()
	_refresh.call_deferred()


## The account, then its requests and shares, from the server.
func _refresh() -> void:
	await _refresh_account()
	if is_inside_tree() and UserDataManager.is_researcher():
		await sharing_panel.refresh()
	if is_inside_tree() and UserDataManager.is_researcher():
		await export_card.refresh()
	if is_inside_tree() and UserDataManager.is_researcher():
		await phone_confirmation_card.refresh()
	if is_inside_tree() and UserDataManager.is_researcher():
		await recovery_code_card.refresh()
	if is_inside_tree() and UserDataManager.is_researcher():
		await data_export_card.refresh()


## Writes who the account is: the declared name and institution, which are what an
## educator sees before deciding, and what it signs in with.
func show_account() -> void:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if not settings:
		return
	name_label.text = settings.display_name
	institution_label.text = settings.institution
	institution_label.visible = not settings.institution.is_empty()
	identifier_label.text = settings.identifier()
	identifier_card.show_identifiers(settings)
	legal_documents_card.show_consents(settings)
	if not settings.researcher_terms_up_to_date():
		show_terms(settings.researcher_terms_current)
	elif ConsentOverlay.worth_offering():
		# The researcher terms come first, and block; these do not.
		consent_overlay.open_for(settings)


## Asks the server for the account as it is now: the terms in force can have changed
## since the sign-in. Nothing is said when it cannot be reached -- the screen shows
## what this device knows, and the research routes say so themselves.
func _refresh_account() -> void:
	var res: Dictionary = await Research.api().get_user_data()
	if not is_inside_tree() or not UserDataManager.teacher_settings:
		return
	if res.get("code", 0) != 200 or not res.get("body") is Dictionary:
		Log.info("ResearcherHome: The account could not be refreshed (code %d)" % int(res.get("code", 0)))
		return
	UserDataManager.teacher_settings.update_role_from_dict(res.body as Dictionary)
	UserDataManager.teacher_settings.take_consents(res.body as Dictionary)
	# The email and phone too: they can have been changed on another device.
	UserDataManager.teacher_settings.refresh_identifiers(res.body as Dictionary)
	UserDataManager.save_teacher_settings()
	if not UserDataManager.is_researcher():
		# The server says this is an educator's account after all.
		Log.warn("ResearcherHome: The account is not a researcher's on the server")
		_leave(EntryFlow.scene_after_greeting())
		return
	show_account()


#region Data to delete

func _on_withdrawals_received(withdrawals: Array) -> void:
	withdrawals_card.show_withdrawals(withdrawals)


## The banner says how many withdrawals are new, and hides when none is.
func _on_withdrawals_unseen_count_changed(count: int) -> void:
	withdrawals_banner.visible = count > 0
	withdrawals_banner_label.text = tr("RESEARCH_WITHDRAWALS_BANNER").format({"count": count})


func _on_show_withdrawals_button_pressed() -> void:
	scroll.ensure_control_visible(withdrawals_card)

#endregion

#region Researcher terms

## Puts the terms of `version` in front of everything, to be accepted before anything
## else. Terms this app does not carry cannot be shown: the researcher is told to
## update the app instead, and can only sign out.
func show_terms(version: String) -> void:
	var can_show: bool = Research.can_show_terms(version)
	terms_intro_label.text = tr("RESEARCHER_TERMS_NEW") if can_show else tr("RESEARCHER_TERMS_UPDATE_REQUIRED")
	terms_text.visible = can_show
	terms_filler.visible = not can_show
	accept_terms_button.visible = can_show
	terms_error_label.hide()
	terms_overlay.show()


## A research route answered TERMS_NOT_ACCEPTED: the terms changed since the screen
## opened. Its body names the version in force.
func on_terms_not_accepted(body: Dictionary) -> void:
	var settings: TeacherSettings = UserDataManager.teacher_settings
	if settings and body.get("researcher_terms_version") is String:
		settings.researcher_terms_current = body.researcher_terms_version
		UserDataManager.save_teacher_settings()
	show_terms(settings.researcher_terms_current if settings else "")


func _on_accept_terms_button_pressed() -> void:
	accept_terms_button.disabled = true
	terms_error_label.hide()
	var res: Dictionary = await Research.api().accept_researcher_terms(Research.TERMS_VERSION)
	if not is_inside_tree():
		return
	accept_terms_button.disabled = false
	var body: Dictionary = res.body as Dictionary if res.get("body") is Dictionary else {}
	if res.get("code", 0) == 200:
		var settings: TeacherSettings = UserDataManager.teacher_settings
		settings.researcher_terms_version = str(body.get("researcher_terms_version", Research.TERMS_VERSION))
		settings.researcher_terms_current = settings.researcher_terms_version
		UserDataManager.save_teacher_settings()
		Log.info("ResearcherHome: Researcher terms %s accepted" % settings.researcher_terms_version)
		terms_overlay.hide()
		if ConsentOverlay.worth_offering():
			consent_overlay.open_for(settings)
		# What the terms held back can be read now.
		await sharing_panel.refresh()
		if is_inside_tree():
			await export_card.refresh()
		return
	if str(body.get("error_code", "")) == "TERMS_VERSION_MISMATCH":
		# Newer again than this app's: only an update can show them.
		var current: Variant = body.get("researcher_terms_version", body.get("current_version", ""))
		show_terms(str(current) if current != null else "")
		return
	Log.warn("ResearcherHome: Accepting the researcher terms failed with code %d" % int(res.get("code", 0)))
	terms_error_label.text = tr(Research.failure_message(int(res.get("code", 0)), body))
	terms_error_label.show()

#endregion

#region Terms of use and privacy policy

func _on_consent_review_requested() -> void:
	consent_overlay.open_for(UserDataManager.teacher_settings)


func _on_consent_overlay_closed(_accepted: bool) -> void:
	legal_documents_card.show_consents(UserDataManager.teacher_settings)

#endregion

#region Account menu

func _on_menu_button_pressed() -> void:
	var below: Vector2 = menu_button.global_position + Vector2(0, menu_button.size.y)
	overflow_menu.position = Vector2i((get_window().position as Vector2) + below)
	overflow_menu.reset_size()
	overflow_menu.popup()


func _on_overflow_menu_id_pressed(id: int) -> void:
	match id:
		OverflowItem.CHANGE_LANGUAGE:
			change_language_popup.show_for_current_language(UserDataManager.get_language())
		OverflowItem.LOGOUT:
			_on_logout_pressed()
		OverflowItem.LOGOUT_EVERYWHERE:
			logout_everywhere_popup.show()
		OverflowItem.DELETE_ACCOUNT:
			delete_popup.show()
		_:
			Log.warn("ResearcherHome: Unknown overflow menu item %d" % id)


## The interface language: a researcher has no students to move along, and no pack.
func _on_change_language_popup_accepted(new_language: String) -> void:
	if new_language.is_empty() or new_language == UserDataManager.get_language():
		return
	var res: Dictionary = await Research.api().set_user_language(new_language)
	if not is_inside_tree():
		return
	if res.get("code", 0) != 200:
		Log.error("ResearcherHome: Set language request failed. Error code %d" % int(res.get("code", 0)))
		change_language_error_popup.show()
		return
	UserDataManager.change_account_language(new_language, false, true)
	_leave(Research.HOME_SCENE_PATH)


func _on_logout_pressed() -> void:
	await OpeningCurtain.close()
	await Research.api().logout()
	UserDataManager.sign_out()
	_leave(SIGNED_OUT_SCENE_PATH)


func _on_logout_everywhere_popup_accepted() -> void:
	var res: Dictionary = await Research.api().logout(true)
	if not is_inside_tree():
		return
	if res.get("code", 0) != 200:
		Log.error("ResearcherHome: Sign-out of every device failed with code %d" % int(res.get("code", 0)))
		_report_action_failure("LOGOUT_EVERYWHERE", "LOGOUT_EVERYWHERE_FAILED")
		return
	await OpeningCurtain.close()
	UserDataManager.sign_out()
	_leave(SIGNED_OUT_SCENE_PATH)


func _on_delete_popup_accepted() -> void:
	var res: Dictionary = await Research.api().delete_account()
	if not is_inside_tree():
		return
	if res.get("code", 0) != 200:
		Log.error("ResearcherHome: Delete account failed with code %d" % int(res.get("code", 0)))
		_report_action_failure("DELETE_ACCOUNT", "DELETE_ACCOUNT_FAILED")
		return
	UserDataManager.delete_teacher_data()
	UserDataManager.logout()
	_leave(SIGNED_OUT_SCENE_PATH)


func _report_action_failure(title_key: String, message_key: String) -> void:
	action_failed_popup.title_text = title_key
	action_failed_popup.content_text = message_key
	action_failed_popup.show()

#endregion

func _on_session_ended(_reason: String) -> void:
	_sign_in_again.call_deferred()


## Back to the welcome screen, which says the session ended.
func _sign_in_again() -> void:
	if not is_inside_tree():
		return
	UserDataManager.logout()
	_leave(SIGNED_OUT_SCENE_PATH)


func _leave(path: String) -> void:
	if not is_inside_tree():
		return
	var error: Error = get_tree().change_scene_to_file(path)
	if error != OK:
		Log.error("ResearcherHome: Could not open %s: %s" % [path, error_string(error)])
