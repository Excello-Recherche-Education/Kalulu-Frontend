class_name ResearchExportCard
extends PanelContainer
## "Request my data": the researcher's export, on the research home.
##
## One ZIP covers every accepted share -- CSV files and the raw logs, every student
## under a pseudonym, no names -- built by the server in the background. While it is
## being built the card asks where it stands every few seconds; once it is ready, the
## download button asks for a link valid a few minutes and opens it in the system
## browser at once. When the account has an email the server mails a link too, which
## the card says.
##
## The file itself never passes through the app: the browser downloads it.

## A research route answered TERMS_NOT_ACCEPTED: the researcher terms changed.
signal terms_required(body: Dictionary)
## The `withdrawals` a status answer carries: the data to delete from the exports
## already downloaded, as in /research_shares.
signal withdrawals_received(withdrawals: Array)

## How often the card asks about an export being built. The server builds most in
## seconds, and a year of a school's raw logs in minutes.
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

@onready var status_label: Label = %ExportStatusLabel
@onready var emailed_label: Label = %ExportEmailedLabel
@onready var message_label: Label = %ExportMessageLabel
@onready var request_button: Button = %RequestDataButton
@onready var download_button: Button = %DownloadButton
@onready var poll_timer: Timer = %PollTimer


func _ready() -> void:
	poll_timer.wait_time = POLL_SECONDS
	poll_timer.one_shot = true
	poll_timer.timeout.connect(_on_poll_timer_timeout)
	show_status({})


## Asks the server about the researcher's latest export, and shows it.
func refresh() -> void:
	var res: Dictionary = await Research.api().research_export_status(export_id)
	if not is_inside_tree():
		return
	_take_status(res)


func _take_status(res: Dictionary) -> void:
	var code: int = int(res.get("code", 0))
	var body: Dictionary = _body_of(res)
	if _refused_for_terms(res):
		return
	if code == 200:
		message_label.hide()
		show_status(body)
		if body.get("withdrawals") is Array:
			withdrawals_received.emit(body.withdrawals as Array)
		return
	if code == 404 and str(body.get("error_code", "")) == "EXPORT_NOT_FOUND":
		# None yet, or one the server no longer has: either way, nothing to download.
		export_id = 0
		message_label.hide()
		show_status({})
		return
	Log.info("ResearchExportCard: The export's status could not be read (code %d)" % code)
	_show_message(tr(Research.failure_message(code, body)))
	if export_status == "building":
		# Still being built, for all the card knows: the watch goes on.
		poll_timer.start(RETRY_SECONDS)


## Shows an export as /research_export_status describes it; {} for none.
func show_status(body: Dictionary) -> void:
	export_id = int(body.get("export_id", export_id)) if not body.is_empty() else 0
	export_status = str(body.get("status", ""))
	emailed_label.visible = export_status == "ready" and body.get("emailed") == true
	download_button.visible = export_status == "ready"
	# One export at a time: none is asked for while one is being built.
	request_button.disabled = export_status == "building"
	status_label.text = status_text(body)
	if export_status == "building":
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
			return TranslationServer.translate("RESEARCH_EXPORT_READY").format({
				"date": Research.format_date(body.get("expires_at")),
				"educators": int(body.get("educator_count", 0)) if body.get("educator_count") != null else 0,
				"students": int(body.get("student_count", 0)) if body.get("student_count") != null else 0,
				# Every language Kalulu speaks writes a decimal comma.
				"size": TranslationServer.translate("RESEARCH_EXPORT_SIZE").format(
						{"size": ("%.1f" % maxf(megabytes, 0.1)).replace(".", ",")}),
			})
		"failed":
			return TranslationServer.translate("RESEARCH_EXPORT_FAILED")
		"expired":
			return TranslationServer.translate("RESEARCH_EXPORT_EXPIRED")
		"deleted":
			return TranslationServer.translate("RESEARCH_EXPORT_DELETED")
	return TranslationServer.translate("RESEARCH_EXPORT_NONE")


func _on_poll_timer_timeout() -> void:
	if export_status == "building" and is_inside_tree():
		await refresh()


## Asks the server to build an export of every accepted share.
func _on_request_data_button_pressed() -> void:
	if _busy:
		return
	_busy = true
	request_button.disabled = true
	message_label.hide()
	var res: Dictionary = await Research.api().request_research_export()
	if not is_inside_tree():
		return
	_busy = false
	request_button.disabled = false
	if _refused_for_terms(res):
		return
	var code: int = int(res.get("code", 0))
	var body: Dictionary = _body_of(res)
	if code == 202 or code == 200:
		Log.info("ResearchExportCard: Export %s is being built" % str(body.get("export_id", "")))
		export_id = int(body.get("export_id", 0))
		show_status({"export_id": export_id, "status": str(body.get("status", "building"))})
		return
	Log.info("ResearchExportCard: The export was not started (code %d, %s)" % [code, str(body.get("error_code", ""))])
	_show_message(request_refusal(code, body))


## Why no export was started, from the server's answer.
static func request_refusal(code: int, body: Dictionary) -> String:
	match str(body.get("error_code", "")):
		"NO_SHARES":
			return TranslationServer.translate("RESEARCH_EXPORT_NO_SHARES")
		"RATE_LIMITED":
			return TranslationServer.translate("RESEARCH_EXPORT_LIMIT").format({"wait": Research.wait_text(body)})
		"EXPORTS_DISABLED", "TRY_LATER":
			return TranslationServer.translate("RESEARCH_EXPORT_DISABLED")
	return TranslationServer.translate(Research.failure_message(code, body))


## Asks for a fresh link to the file and opens it in the system browser straight away:
## it works a few minutes only, so it is never kept.
func _on_download_button_pressed() -> void:
	if _busy or export_id <= 0:
		return
	_busy = true
	download_button.disabled = true
	message_label.hide()
	var res: Dictionary = await Research.api().research_export_download(export_id)
	if not is_inside_tree():
		return
	_busy = false
	download_button.disabled = false
	if _refused_for_terms(res):
		return
	var body: Dictionary = _body_of(res)
	var url: String = str(body.get("url", "")) if body.get("url") is String else ""
	if int(res.get("code", 0)) == 200 and url.begins_with("https://"):
		Log.info("ResearchExportCard: Opening the download link of export %d" % export_id)
		var error: Error = link_opener.call(url) if link_opener.is_valid() else OS.shell_open(url)
		if error != OK:
			Log.warn("ResearchExportCard: The system could not open the link: %s" % error_string(error))
			_show_message(tr("RESEARCH_DOWNLOAD_NOT_OPENED"))
			return
		_show_message(tr("RESEARCH_DOWNLOAD_OPENED"))
		return
	if str(body.get("error_code", "")) == "EXPORT_NOT_READY":
		# Expired, deleted or failed since the card last looked.
		await refresh()
		return
	_show_message(tr(Research.failure_message(int(res.get("code", 0)), body)))


func _show_message(text: String) -> void:
	message_label.text = text
	message_label.show()


func _refused_for_terms(res: Dictionary) -> bool:
	var body: Dictionary = _body_of(res)
	if int(res.get("code", 0)) != 403 or str(body.get("error_code", "")) != "TERMS_NOT_ACCEPTED":
		return false
	_busy = false
	terms_required.emit(body)
	return true


static func _body_of(res: Dictionary) -> Dictionary:
	return res.body if res.get("body") is Dictionary else {}
