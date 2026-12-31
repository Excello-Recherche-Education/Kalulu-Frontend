class_name DataExportCard
extends PanelContainer
## "Download my data": everything the server holds about the account, as one ZIP --
## the right of access and of portability, for an educator and a researcher alike.
##
## The server builds the file in the background. While it is being built the card
## asks where it stands every few seconds; once it is ready, the download button asks
## for the status again, whose answer carries a link valid a few minutes, and opens it
## in the system browser at once. The link is never kept or logged, and the file
## itself never passes through the app: the browser downloads it.
##
## A researcher's own export holds their account only; the educators' data they
## received is the research export's (ResearchExportCard).

## How often the card asks about an export being built.
const POLL_SECONDS: float = 5.0
## How long it waits after a check that got no usable answer: no network, or a server
## asking for less.
const RETRY_SECONDS: float = 30.0
const BYTES_PER_MEGABYTE: float = 1048576.0

## The export on screen, 0 for none yet.
var export_id: int = 0
## Its status as the server last said: "" for none, then building, ready, failed,
## expired or deleted.
var export_status: String = ""
## What opens the download link: OS.shell_open, unless a test put a stand-in here.
var link_opener: Callable = Callable()
var _busy: bool = false

@onready var info_label: Label = %DataExportInfoLabel
@onready var status_label: Label = %DataExportStatusLabel
@onready var message_label: Label = %DataExportMessageLabel
@onready var request_button: Button = %DownloadMyDataButton
@onready var download_button: Button = %DataExportDownloadButton
@onready var poll_timer: Timer = %DataExportPollTimer


func _ready() -> void:
	poll_timer.wait_time = POLL_SECONDS
	poll_timer.one_shot = true
	poll_timer.timeout.connect(_on_poll_timer_timeout)
	info_label.text = "DATA_EXPORT_INFO_RESEARCHER" if UserDataManager.is_researcher() else "DATA_EXPORT_INFO_EDUCATOR"
	show_status({})


## Asks the server about the account's latest export, and shows it.
func refresh() -> void:
	var res: Dictionary = await AccountApi.api().data_export_status(export_id)
	if not is_inside_tree():
		return
	var code: int = int(res.get("code", 0))
	var body: Dictionary = _body_of(res)
	if code == 200:
		message_label.hide()
		show_status(body)
		return
	if code == 404 and str(body.get("error_code", "")) == "EXPORT_NOT_FOUND":
		# None yet, or one the server no longer has.
		export_id = 0
		message_label.hide()
		show_status({})
		return
	Log.info("DataExportCard: The export's status could not be read (code %d)" % code)
	_show_message(tr(Research.failure_message(code, body)))
	if export_status == "building" and is_visible_in_tree():
		# Still being built, for all the card knows: the watch goes on.
		poll_timer.start(RETRY_SECONDS)


## Shows an export as /data_export_status describes it; {} for none.
func show_status(body: Dictionary) -> void:
	export_id = int(body.get("export_id", export_id)) if not body.is_empty() else 0
	export_status = str(body.get("status", ""))
	download_button.visible = export_status == "ready"
	# One export at a time: none is asked for while one is being built.
	request_button.disabled = export_status == "building"
	status_label.text = status_text(body)
	# Nothing is watched behind a closed page: opening it asks again.
	if export_status == "building" and is_visible_in_tree():
		poll_timer.start(POLL_SECONDS)
	else:
		poll_timer.stop()


## What the card says about an export in `body`.
static func status_text(body: Dictionary) -> String:
	match str(body.get("status", "")):
		"building":
			return TranslationServer.translate("RESEARCH_EXPORT_BUILDING")
		"ready":
			var megabytes: float = float(body.get("size", 0)) / BYTES_PER_MEGABYTE if body.get("size") != null else 0.0
			return TranslationServer.translate("DATA_EXPORT_READY").format({
				"date": Research.format_date(body.get("expires_at")),
				# Every language Kalulu speaks writes a decimal comma.
				"size": TranslationServer.translate("RESEARCH_EXPORT_SIZE").format(
						{"size": ("%.1f" % maxf(megabytes, 0.1)).replace(".", ",")}),
			})
		"failed":
			return TranslationServer.translate("RESEARCH_EXPORT_FAILED")
		"expired":
			return TranslationServer.translate("DATA_EXPORT_EXPIRED")
		"deleted":
			return TranslationServer.translate("DATA_EXPORT_DELETED")
	return TranslationServer.translate("RESEARCH_EXPORT_NONE")


## Why no export was started, from the server's answer.
static func request_refusal(code: int, body: Dictionary) -> String:
	match str(body.get("error_code", "")):
		"RATE_LIMITED":
			return TranslationServer.translate("RESEARCH_EXPORT_LIMIT").format({"wait": Research.wait_text(body)})
		"EXPORTS_DISABLED", "TRY_LATER":
			return TranslationServer.translate("RESEARCH_EXPORT_DISABLED")
	return TranslationServer.translate(Research.failure_message(code, body))


func _on_poll_timer_timeout() -> void:
	if export_status == "building" and is_inside_tree():
		await refresh()


## Asks the server to build the account's export.
func _on_download_my_data_button_pressed() -> void:
	if _busy:
		return
	_busy = true
	request_button.disabled = true
	message_label.hide()
	var res: Dictionary = await AccountApi.api().request_data_export()
	if not is_inside_tree():
		return
	_busy = false
	request_button.disabled = false
	var code: int = int(res.get("code", 0))
	var body: Dictionary = _body_of(res)
	if code == 202 or code == 200:
		Log.info("DataExportCard: Export %s is being built" % str(body.get("export_id", "")))
		export_id = int(body.get("export_id", 0))
		show_status({"export_id": export_id, "status": str(body.get("status", "building"))})
		return
	Log.info("DataExportCard: The export was not started (code %d, %s)" % [code, str(body.get("error_code", ""))])
	_show_message(request_refusal(code, body))


## Asks the status again, for a fresh link, and opens it in the system browser straight
## away: it works a few minutes only, so it is never kept.
func _on_download_button_pressed() -> void:
	if _busy or export_id <= 0:
		return
	_busy = true
	download_button.disabled = true
	message_label.hide()
	var res: Dictionary = await AccountApi.api().data_export_status(export_id)
	if not is_inside_tree():
		return
	_busy = false
	download_button.disabled = false
	var body: Dictionary = _body_of(res)
	var download: Dictionary = body.download if body.get("download") is Dictionary else {}
	var url: String = str(download.get("url", "")) if download.get("url") is String else ""
	if int(res.get("code", 0)) == 200 and str(body.get("status", "")) == "ready" and url.begins_with("https://"):
		Log.info("DataExportCard: Opening the download link of export %d" % export_id)
		var error: Error = link_opener.call(url) if link_opener.is_valid() else OS.shell_open(url)
		if error != OK:
			Log.warn("DataExportCard: The system could not open the link: %s" % error_string(error))
			_show_message(tr("RESEARCH_DOWNLOAD_NOT_OPENED"))
			return
		_show_message(tr("DATA_EXPORT_DOWNLOAD_OPENED"))
		return
	if int(res.get("code", 0)) == 200:
		# Expired, deleted or failed since the card last looked.
		show_status(body)
		return
	_show_message(tr(Research.failure_message(int(res.get("code", 0)), body)))


func _show_message(text: String) -> void:
	message_label.text = text
	message_label.show()


static func _body_of(res: Dictionary) -> Dictionary:
	return res.body if res.get("body") is Dictionary else {}
