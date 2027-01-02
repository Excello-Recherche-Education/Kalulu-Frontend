class_name PackageDownloader
extends Control

enum DownloadError {
	DISCONNECTED,
	NO_INTERNET,
	DOWNLOAD_FAILED,
	INVALID_LOCAL_PACK,
	EXTRACTION_FAILED,
	INVALID_PACKAGE,
	REPLACE_FAILED,
	KALULU_BLOCKED,
	DNS_FILTERED,
	TLS_INTERCEPTED,
	CLOCK_SKEW,
	PROXY_REQUIRED,
	PROXY_AVAILABLE,
	CANNOT_SAVE,
	## The server is asking to be left alone for a while: too many requests from this
	## address (429). Nothing to fix but waiting.
	SERVER_BUSY,
}
## What to do about the pack download itself.
enum DownloadOutcome {
	## The archive arrived whole.
	EXTRACT,
	## Nothing came back, or not all of it.
	NO_RESPONSE,
	## S3 answered, and not with the file.
	REFUSED,
	## The bytes arrived and this device would not keep them.
	CANNOT_SAVE,
}
## What to do about the server's answer for the language pack URL.
enum PackUrlOutcome {
	## The answer carries a URL to download from.
	USE,
	## The server rejected the token.
	SIGN_OUT,
	## Nothing answered, so carry on with what is on disk.
	OFFLINE,
	## The server answered something unusable.
	FAILED,
	## The server asked to be tried again later.
	BUSY,
}

const USER_LANGUAGE_RESOURCES_PATH: String = "user://language_resources"
## The download's own name for each cause [ConnectionNotice] can produce.
##
## This screen has its own error enum -- most of its failures are about archives and
## folders and have nothing to do with the network -- so the shared slots are mapped
## in rather than replacing it. Every slot appears here: a cause with no entry would
## fall back to "you have no internet access", which is the wrong instruction for
## four of the five new ones.
const NETWORK_ERRORS: Dictionary[String, DownloadError] = {
	"offline": DownloadError.NO_INTERNET,
	"blocked": DownloadError.KALULU_BLOCKED,
	"dns": DownloadError.DNS_FILTERED,
	"intercepted": DownloadError.TLS_INTERCEPTED,
	"clock": DownloadError.CLOCK_SKEW,
	"proxy_required": DownloadError.PROXY_REQUIRED,
	"proxy_available": DownloadError.PROXY_AVAILABLE,
}
## What the dead-end notice says, for the errors that need more than one line of it.
##
## The dead end is the case with no usable pack and nowhere to send the device: the
## child's access-code screen comes straight back here, so this notice is the whole
## screen and has to say what is wrong and what would fix it. Everything not listed
## falls back to "an internet connection is required", which is right only for a
## device that genuinely has none.
const DEAD_END_NOTICES: Dictionary[int, Dictionary] = {
	DownloadError.KALULU_BLOCKED:
		{"title": "KALULU_BLOCKED_TITLE", "message": "DOWNLOAD_KALULU_BLOCKED"},
	DownloadError.DNS_FILTERED:
		{"title": "DNS_FILTERED_TITLE", "message": "DOWNLOAD_DNS_FILTERED"},
	DownloadError.TLS_INTERCEPTED:
		{"title": "TLS_INTERCEPTED_TITLE", "message": "DOWNLOAD_TLS_INTERCEPTED"},
	DownloadError.CLOCK_SKEW:
		{"title": "CLOCK_SKEW_TITLE", "message": "DOWNLOAD_CLOCK_SKEW"},
	DownloadError.PROXY_REQUIRED:
		{"title": "PROXY_REQUIRED_TITLE", "message": "DOWNLOAD_PROXY_REQUIRED"},
	DownloadError.PROXY_AVAILABLE:
		{"title": "PROXY_AVAILABLE_TITLE", "message": "DOWNLOAD_PROXY_AVAILABLE"},
	# The server answered, badly. Asking for internet would send the reader looking at
	# a connection that is doing its job.
	DownloadError.DOWNLOAD_FAILED:
		{"title": "SERVER_UNAVAILABLE_TITLE", "message": "NO_LANGUAGE_PACK_SERVER_ERROR"},
	DownloadError.CANNOT_SAVE:
		{"title": "CANNOT_SAVE_TITLE", "message": "DOWNLOAD_CANNOT_SAVE"},
	DownloadError.SERVER_BUSY:
		{"title": "SERVER_BUSY_TITLE", "message": "NO_LANGUAGE_PACK_SERVER_BUSY"},
}
## The failures somebody else has to act on, and which are therefore worth copying.
##
## A pack that will not extract or a folder gone bad are this device's own; mailing
## them to a network administrator sends the reader down a corridor for nothing.
## A wrong clock is corrected in the device's own settings, and a proxy Kalulu has
## already switched on has nobody left to tell, so neither is here.
const REPORTABLE_ERRORS: Array[DownloadError] = [
	DownloadError.NO_INTERNET,
	DownloadError.DOWNLOAD_FAILED,
	DownloadError.KALULU_BLOCKED,
	DownloadError.DNS_FILTERED,
	DownloadError.TLS_INTERCEPTED,
	DownloadError.PROXY_REQUIRED,
]
## Width the dead-end notice needs so a hostname is not broken across two lines.
const BLOCKED_CONTENT_WIDTH: float = 1700.0
# Translation key shown in the error popup for each DownloadError value
const ERROR_MESSAGES: Array[String] = [
	"DISCONNECTED_ERROR",
	"NO_INTERNET_ACCESS",
	"ERROR_DOWNLOADING",
	"INVALID_LANGUAGE_DIRECTORY",
	"ERROR_EXTRACTING_PACKAGE",
	"ERROR_INVALID_PACKAGE",
	"ERROR_REPLACING_PACKAGE",
	"DOWNLOAD_KALULU_BLOCKED",
	"DOWNLOAD_DNS_FILTERED",
	"DOWNLOAD_TLS_INTERCEPTED",
	"DOWNLOAD_CLOCK_SKEW",
	"DOWNLOAD_PROXY_REQUIRED",
	"DOWNLOAD_PROXY_AVAILABLE",
	"DOWNLOAD_CANNOT_SAVE",
	"NO_LANGUAGE_PACK_SERVER_BUSY",
]

## Where to go once every pack is checked, instead of the child's screens. Set by a
## screen that sends a device here to install a pack and wants it back afterwards --
## the settings, after an educator gives a student a language -- and cleared on use.
static var return_scene: String = ""
## A pack someone is waiting for -- a student who cannot log in without it. A failure
## on it is reported like one on the account's own pack; on any other student's
## pack it is only logged, so one language that will not update does not hold up a
## device whose other packs are fine.
static var required_language: String = ""

## The pack being checked now.
var language: String
## The packs still to check after this one, in order.
var languages_left: Array[String] = []
## The pack the device opens on afterwards: the account's.
var primary_language: String = ""
var current_language_path: String
var mutex: Mutex
var thread: Thread
var server_language_version: Dictionary = {}
var current_language_version: Dictionary = {}
# What the internet probe found this attempt. A network that blocks Kalulu while
# leaving the rest of the internet alone gets past the probe and only fails at the
# API, so the probe's answer is half of the diagnosis and has to outlive it.
var internet_reachable: bool = false
# The engine's result for whatever failed this attempt. The three legs each carry
# their own -- the probe's, the API's, the download's -- and a report naming the
# wrong one would send its reader after the wrong thing.
var failure_result_code: int = HTTPRequest.RESULT_SUCCESS

@onready var http_request: HTTPRequest = $HTTPRequest
@onready var proxy_panel: ProxySettings = %ProxyPanel
@onready var checking_label: Label = %CheckingLabel
@onready var download_label: Label = %DownloadLabel
@onready var copy_label: Label = %CopyLabel
@onready var download_bar: ProgressBar = %DownloadProgressBar
@onready var download_info: Label = %DownloadInfo
@onready var extract_bar: ProgressBar = %ExtractProgressBar
@onready var extract_info: Label = %ExtractInfo
@onready var error_label: Label = %ErrorLabel
@onready var error_popup: ConfirmPopup = $ErrorPopup


func _ready() -> void:
	# A researcher plays nothing, so has no pack to install.
	if Research.send_researcher_home(self):
		return
	_start()


## Checks the pack and downloads it if need be.
##
## Separate from _ready so a failure can be tried again without leaving the
## screen -- which for a device with no usable pack is the only recoverable
## place to be.
func _start() -> void:
	# This screen is reached with the curtain in either state, so it raises it
	# itself rather than trusting whoever sent it here. A device that is already
	# signed in comes from the splash, which never lowered it; a teacher who has
	# just typed their password comes from the welcome screen, which lowers it
	# before leaving and has nothing on the way here to raise it again. Without
	# this the download, the extraction and every error popup happen behind a
	# closed curtain, and a pack that takes a minute to install looks like a
	# freeze. Started rather than awaited: the check below has no reason to wait
	# on an animation, and a pack that is already up to date hands over while the
	# curtain is still rising, which is what the signed-in path already does.
	OpeningCurtain.open()
	
	await get_tree().process_frame
	
	_forget_the_previous_failure()
	language = UserDataManager.get_device_settings().language
	Log.trace("PackageDownloader: Starting with device language %s" % language)
	
	# Check the teacher settings, if we are logged in (this scene should not be accessible otherwise)
	var teacher_settings: TeacherSettings = UserDataManager.teacher_settings
	if not teacher_settings:
		UserDataManager.logout()
		_show_error(DownloadError.DISCONNECTED)
		return
	
	if teacher_settings.server_language_validated:
		language = teacher_settings.language
		Log.trace("PackageDownloader: Using language from teacherSettings: %s" % language)
	primary_language = language
	languages_left = languages_to_check(language, teacher_settings,
			UserDataManager.get_device_settings().device_id, required_language)
	languages_left.pop_front()
	if not languages_left.is_empty():
		Log.trace("PackageDownloader: Students here also play in %s" % ", ".join(languages_left))
	_select_language(language)
	
	Log.trace("PackageDownloader: Checking internet access")
	internet_reachable = await ServerManager.check_internet_access()
	if not internet_reachable:
		var server: ServerManagerClass = ServerManager as ServerManagerClass
		failure_result_code = server.last_internet_result_code
		# The probe's own status goes with it. A proxy wanting credentials answers it
		# 407 -- a completed exchange, so the result code says success -- and without
		# the status this reads as a healthy request, which is diagnosed as nothing
		# being wrong and then shown as the general "this network blocks Kalulu".
		# A fresh install behind such a proxy would never see the notice written for it.
		_continue_without_the_server(await _no_server_error(failure_result_code,
				server.last_internet_response_code))
		return
	await _check_language()


## The packs a device needs: `primary`, the account's, first, then every language
## the students of `device` play in (every student's when `device` is 0), and `required`,
## the one somebody asked for: it may be for a student of another device.
static func languages_to_check(primary: String, settings: TeacherSettings, device: int,
		required: String = "") -> Array[String]:
	var languages: Array[String] = [primary]
	if settings == null:
		return languages
	var asked: Array[String] = settings.get_locales_in_use(device)
	if not required.is_empty():
		asked.append(required)
	for locale: String in asked:
		if not languages.has(locale) and locale in Utils.SUPPORTED_LOCALES.keys():
			languages.append(locale)
	return languages


## Makes `locale` the pack being checked.
func _select_language(locale: String) -> void:
	language = locale
	current_language_path = USER_LANGUAGE_RESOURCES_PATH.path_join(language)
	current_language_version = UserDataManager.get_device_settings().language_versions.get(language, {})
	server_language_version = {}


## True when a failure on the pack being checked must be shown, rather than skipped.
func _failure_matters() -> bool:
	return language == primary_language or language == required_language


## Checks the pack being checked against the server, and downloads it if need be.
func _check_language() -> void:
	var teacher_settings: TeacherSettings = UserDataManager.teacher_settings
	if not teacher_settings:
		UserDataManager.logout()
		_show_error(DownloadError.DISCONNECTED)
		return
	# Gets the info of the language pack on the server
	var res: Dictionary = await ServerManager.get_language_pack_url(language)
	if not is_inside_tree():
		return
	Log.trace("PackageDownloader: Language pack info received with code %d" % res.code)
	match outcome_for_pack_url(res.code as int, teacher_settings.is_guest):
		PackUrlOutcome.USE:
			server_language_version = Time.get_datetime_dict_from_datetime_string(res.body.last_modified as String, false)
			Log.trace("PackageDownloader: Server language version parsed as %s" % str(server_language_version))
		PackUrlOutcome.SIGN_OUT:
			UserDataManager.logout()
			Log.warn("PackageDownloader: Authentication failed while fetching language pack URL")
			_show_error(DownloadError.DISCONNECTED)
			return
		PackUrlOutcome.OFFLINE:
			Log.warn("PackageDownloader: No answer from the server while fetching the language pack URL")
			failure_result_code = (ServerManager as ServerManagerClass).last_result_code
			_continue_without_the_server(await _no_server_error(failure_result_code))
			return
		PackUrlOutcome.BUSY:
			Log.warn("PackageDownloader: The server asked to wait (%d) before fetching the language pack URL" % res.code)
			_continue_without_the_server(DownloadError.SERVER_BUSY)
			return
		_:
			Log.warn("PackageDownloader: Unusable response %d while fetching language pack URL" % res.code)
			_continue_without_the_server(DownloadError.DOWNLOAD_FAILED)
			return
	
	# If the language pack is not already downloaded or an update is needed
	if not DirAccess.dir_exists_absolute(current_language_path) or current_language_version != server_language_version:
		Log.trace("PackageDownloader: A new version of the language pack has been detected.\n    Current version = " + str(current_language_version) + "\n    Server version = " + str(server_language_version))
		
		checking_label.hide()
		download_label.show()
		download_bar.show()
		download_info.show()
		extract_bar.show()
		extract_info.show()
		
		# Create the language_resources folder
		if not DirAccess.dir_exists_absolute(USER_LANGUAGE_RESOURCES_PATH):
			DirAccess.make_dir_recursive_absolute(USER_LANGUAGE_RESOURCES_PATH)

		# Download the pack. The previous pack is kept on disk so the app can
		# still run offline if the download fails; it is only removed during
		# extraction, once the new pack has been fully downloaded.
		http_request.set_download_file(USER_LANGUAGE_RESOURCES_PATH.path_join(language + ".zip"))
		# The archive comes straight from S3 through this screen's own node, so the
		# proxy ServerManager was given -- by the panel on this very dialog, most
		# likely -- has to be put on it as well. Without this the API answers through
		# the proxy and the pack alone keeps failing directly, which on a fresh
		# install with nothing on disk is a dead end.
		(ServerManager as ServerManagerClass).apply_proxy_to(http_request)
		# Without the query: a presigned URL's query is its signature and session token.
		Log.trace("PackageDownloader: Downloading pack from %s" % (res.body.url as String).get_slice("?", 0))
		var request_error: Error = http_request.request(res.body.url as String)
		if request_error != OK:
			Log.error("PackageDownloader: Cannot start language pack download: %s" % error_string(request_error))
			_show_error(DownloadError.DOWNLOAD_FAILED)
	else:
		download_bar.value = 1
		extract_bar.value = 1
		Log.trace("PackageDownloader: Language pack already up to date, moving to next scene")
		_go_to_next_scene()


## What the answer for the language pack URL means, given its HTTP code.
##
## Extracted so all four answers can be checked without a server, and so the two that
## used to be wrong stay frozen. Both signed the device out, and logout() clears the
## token from disk: a device could then not be signed back in from the network it was
## on, which put the pack already installed out of reach with it.
##
## Only 401 is about the account. The backend says so itself -- core/auth.py catches
## nothing around its database call on purpose, "so an outage must surface as a 500,
## not be mistaken for an invalid token" -- and this end was undoing that by treating
## the 500 as a rejected token anyway. Code 0 is not even an answer: no HTTP response
## came back at all, which is the network, and is what a school firewall produces.
##
## A guest sends no token, so a 401 cannot be about its account -- it is a server
## that still wants one for packs (the backend before Kalulu-Backend#99). Signing the
## guest out over it would hide its only account behind "Continue as guest" for
## nothing; it is a failed download like any other.
static func outcome_for_pack_url(code: int, guest: bool = false) -> PackUrlOutcome:
	if code == 200:
		return PackUrlOutcome.USE
	if code == 401:
		return PackUrlOutcome.FAILED if guest else PackUrlOutcome.SIGN_OUT
	if code == 0:
		return PackUrlOutcome.OFFLINE
	# What the backend answers an anonymous caller over its limit: a wait, not a fault,
	# and not worth a network diagnosis either. A 503 stays a server failure -- for a
	# signed-in device it is an outage, and the server-error notice already says so.
	if code == 429:
		return PackUrlOutcome.BUSY
	return PackUrlOutcome.FAILED


## What the pack download amounts to, given how it ended.
##
## An HTTP 200 is not enough on its own: a result code that is not SUCCESS means the
## body never arrived whole, and a truncated archive used to go to the extraction
## thread anyway, to fail there as a corrupt package. A proxy cutting the download
## short produces exactly that.
##
## Two of the result codes are not about the network at all. HTTPRequest writes the
## archive to disk as it arrives, so a device with no room left, or a language folder
## it cannot write to, fails here -- and swept in with the rest it was diagnosed as a
## network problem, which produced a notice about firewalls and a retry that could
## only ever fail the same way. Nothing on the network can make a full disk writable.
static func outcome_for_pack_download(result_code: int, response_code: int) -> DownloadOutcome:
	if result_code in [HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN,
			HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR]:
		return DownloadOutcome.CANNOT_SAVE
	if result_code != HTTPRequest.RESULT_SUCCESS:
		return DownloadOutcome.NO_RESPONSE
	if response_code == 200:
		return DownloadOutcome.EXTRACT
	return DownloadOutcome.REFUSED


## Explains a download that did not arrive, and offers a way out of the screen.
##
## It used to show a label and stop there, which left the reader on the progress bars
## with nothing to press: the popup is what carries both the retry and the way back to
## the pack already installed.
func _report_failed_download(result_code: int, response_code: int) -> void:
	error_label.show()
	failure_result_code = result_code
	var outcome: DownloadOutcome = outcome_for_pack_download(result_code, response_code)
	if outcome == DownloadOutcome.CANNOT_SAVE:
		# The bytes were arriving and this device would not keep them. Diagnosing the
		# network here would name a cause that has nothing to do with it, and offer a
		# retry that cannot come out differently.
		Log.error("PackageDownloader: The pack could not be written to disk (%s)"
				% ServerManagerClass.http_result_name(result_code))
		_show_error(DownloadError.CANNOT_SAVE)
		return
	if outcome == DownloadOutcome.REFUSED:
		# S3 answered, so the network is fine and the URL is not. It is presigned and
		# short-lived, and asking again mints a new one, which is what the retry does.
		Log.warn("PackageDownloader: The pack download was refused with HTTP code %d" % response_code)
		_show_error(DownloadError.DOWNLOAD_FAILED)
		return
	Log.warn("PackageDownloader: The pack download got no usable response (%s)"
			% ServerManagerClass.http_result_name(result_code))
	# The pack is large and the probe from the start of the attempt is minutes old by
	# now, so a connection that died halfway through would still be remembered as
	# reachable. The diagnosis runs its own probes, which is what asking again means
	# here.
	#
	# Those probes look at the API's host, not the bucket the pack itself comes from.
	# Three of the answers are about the device rather than the destination -- a wrong
	# clock, an intercepting antivirus, a proxy -- and hold either way; only a DNS
	# filter is per-domain, and a bucket blocked while the API is not falls back to
	# the general notice, which names both hosts.
	_show_error(await _no_server_error(result_code))


## Carries on with what is on disk, the server's answer being unusable.
##
## Reached from three failures -- no internet, no answer, and an answer that is not a
## pack URL -- because they have the same consequence here: the pack cannot be checked
## for an update, so the installed one is all there is. A device that already has a
## usable pack does not care which of the three it was, and none of them is a reason
## to strand it.
##
## `no_pack_error` is what to report when there is nothing installed to fall back on,
## and it is the one thing the three do not share: a network story for the first two,
## the server's own for the third.
func _continue_without_the_server(no_pack_error: DownloadError) -> void:
	if not _failure_matters():
		# Another student's pack: whatever is installed stays as it is, and the check
		# moves on. A pack that is missing altogether is asked for again when that
		# student tries to log in.
		Log.warn("PackageDownloader: Cannot check the %s pack now, skipping it" % language)
		_skip_language()
		return
	if DirAccess.dir_exists_absolute(current_language_path):
		if is_language_directory_valid(current_language_path):
			Log.trace("PackageDownloader: No server, but a valid language directory is installed at %s" % current_language_path)
			_go_to_next_scene()
		else:
			Log.warn("PackageDownloader: No server and language directory %s is invalid" % current_language_path)
			_show_error(DownloadError.INVALID_LOCAL_PACK)
		return
	Log.warn("PackageDownloader: No server and no language directory to fall back on")
	_show_error(no_pack_error)


## Clears the result code, so an attempt only ever reports its own failure.
##
## Every retry comes back through _start, and the three legs each set this when they
## fail -- but the leg that gets an unusable answer out of the server has no result
## code of its own to set: the request succeeded, an HTTP 500 came back. Left over
## from the previous attempt, a RESULT_CANT_CONNECT would then be pasted under a
## message about the server answering badly, and sent to a network administrator to
## chase a connection that was working. RESULT_SUCCESS is also what makes
## Utils.support_report leave the line out altogether, which is right for a failure
## that happened above that level.
func _forget_the_previous_failure() -> void:
	failure_result_code = HTTPRequest.RESULT_SUCCESS


## The notice, written out for a mail to somebody who can act on it.
##
## Read off the dialog rather than rebuilt, so what is sent is what was on screen --
## including the heading, which is the line that tells its reader in four words what
## they are being asked about.
func _report_for(_error: DownloadError) -> String:
	var heading: String = tr(error_popup.title_text) if not error_popup.title_text.is_empty() else ""
	var message: String = tr(error_popup.content_text)
	if not heading.is_empty():
		message = "%s\n\n%s" % [heading, message]
	return Utils.support_report(message, failure_result_code)


## Which no-server error this is, so the popup can say something true.
##
## "You are not connected to the internet" is the wrong instruction for five of the
## seven answers: a filtered resolver, an antivirus decrypting HTTPS, a clock two
## years out and a proxy all leave a working connection, and each needs a different
## thing done about it. ServerManager owns the diagnosis; this only names it here.
##
## The result code is passed rather than left to be read off ServerManager, because
## this screen can give up before it ever calls the API -- its own internet probe
## fails first -- and the code sitting there then belongs to whatever ran last.
func _no_server_error(request_result: int, http_code: int = 0) -> DownloadError:
	var failure: ServerManagerClass.ConnectionFailure = \
			await (ServerManager as ServerManagerClass).diagnose_connection_failure(
					http_code, request_result)
	Log.info("PackageDownloader: No server, diagnosed %s" % ServerManagerClass.ConnectionFailure.keys()[failure])
	return error_for(ConnectionNotice.slot_for(failure))


## The download's name for a diagnosed cause. Extracted so the mapping can be checked
## against every slot without a network.
static func error_for(slot: String) -> DownloadError:
	return NETWORK_ERRORS.get(slot, DownloadError.KALULU_BLOCKED)


# Check that folder is not empty and contains a file language.db
func is_language_directory_valid(path: String) -> bool:
	var dir: DirAccess = DirAccess.open(path)
	var error: Error = DirAccess.get_open_error()
	if error != OK:
		Log.error("PackageDownloader: Is language directory valid: Cannot open directory %s. Error: %s" % [path, error_string(error)])
		return false
	if not dir:
		Log.error("PackageDownloader: Is language directory valid: Cannot open directory %s. dir is null" % path)
		return false
	
	if dir.list_dir_begin() != OK:
		dir.list_dir_end()
		return false
	
	var file_name: String = dir.get_next()
	dir.list_dir_end()
	return file_name != "" and dir.file_exists("language.db")


func _process(_delta: float) -> void:
	if http_request.get_body_size() > 0:
		var maximum: int = int(http_request.get_body_size()/1024.0)
		var current: int = int(http_request.get_downloaded_bytes()/1024.0)
		download_bar.max_value = maximum
		download_bar.value = current
		download_info.text = str(current) + "KB/" + str(maximum) + "KB"


func _exit_tree() -> void:
	_release_extraction_thread()


func _copy_data(this: PackageDownloader) -> void:
	# Check if a zip exists for the complete locale
	if not FileAccess.file_exists(USER_LANGUAGE_RESOURCES_PATH.path_join(language + ".zip")):
		Log.warn("PackageDownloader: No downloaded archive found for %s" % language)
		this.call_thread_safe("_show_error", DownloadError.EXTRACTION_FAILED)
		return
	
	Log.trace("PackageDownloader: Extracting downloaded package")
	
	var language_zip: String = language + ".zip"
	var language_zip_path: String = USER_LANGUAGE_RESOURCES_PATH.path_join(language_zip)
	
	# Create and connect the unzipper to the UI
	var unzipper: FolderUnzipper = FolderUnzipper.new()
	unzipper.file_count.connect(
		func(count: int) -> void:
			mutex.lock()
			this.extract_bar.set_deferred("max_value", count)
			mutex.unlock()
	)
	unzipper.file_copied.connect(
		func(count: int, filename: String) -> void:
			mutex.lock()
			this.extract_info.set_deferred("text", filename)
			this.extract_bar.set_deferred("value", count)
			mutex.unlock()
	)
	
	# Extract to a temporary directory so the current pack stays usable if
	# the extraction fails or is interrupted
	var temp_extract_path: String = USER_LANGUAGE_RESOURCES_PATH.path_join(language + "_tmp")
	if DirAccess.dir_exists_absolute(temp_extract_path):
		Utils.delete_directory_recursive(ProjectSettings.globalize_path(temp_extract_path))

	var subfolder: String = unzipper.extract(language_zip_path, temp_extract_path, false)
	if subfolder == "":
		Log.error("PackageDownloader: Extraction failed for %s" % language_zip_path)
		this.call_thread_safe("_show_error", DownloadError.EXTRACTION_FAILED)
		return

	# Check the new pack before replacing the current one
	var new_pack_path: String = temp_extract_path.path_join(subfolder)
	if not is_language_directory_valid(new_pack_path):
		Log.error("PackageDownloader: Extracted package at %s is invalid, keeping the current language pack" % new_pack_path)
		Utils.delete_directory_recursive(ProjectSettings.globalize_path(temp_extract_path))
		DirAccess.remove_absolute(language_zip_path)
		this.call_thread_safe("_show_error", DownloadError.INVALID_PACKAGE)
		return

	# Replace the previous pack, now that the new one is fully extracted
	if DirAccess.dir_exists_absolute(current_language_path):
		Log.trace("PackageDownloader: Removing previous language directory")
		Utils.delete_directory_recursive(ProjectSettings.globalize_path(current_language_path))
		if DirAccess.dir_exists_absolute(current_language_path):
			# Keep the temporary directory so the new pack is not lost
			Log.error("PackageDownloader: Cannot remove the previous language directory, aborting swap")
			this.call_thread_safe("_show_error", DownloadError.REPLACE_FAILED)
			return

	var error: Error = DirAccess.rename_absolute(new_pack_path, current_language_path)
	if error != OK:
		# Keep the temporary directory so the data is not lost; the next
		# launch will detect the missing pack and download it again
		Log.error("PackageDownloader: Error " + error_string(error) + " while renaming folder from %s to %s" % [new_pack_path, current_language_path])
		this.call_thread_safe("_show_error", DownloadError.REPLACE_FAILED)
		return
	Log.trace("PackageDownloader: Package extracted to %s" % current_language_path)

	# Cleanup unnecessary files
	Utils.delete_directory_recursive(ProjectSettings.globalize_path(temp_extract_path))
	DirAccess.remove_absolute(language_zip_path)
	Log.trace("PackageDownloader: Removed temporary archive %s" % language_zip_path)

	# Go to main menu
	this.call_thread_safe("_go_to_next_scene")


func _show_error(error: DownloadError) -> void:
	if error != DownloadError.DISCONNECTED and not _failure_matters():
		# Another student's pack failed to update. Whatever of it is installed stays,
		# and the other packs are still checked; that student's login asks for it
		# again if it is missing.
		Log.warn("PackageDownloader: The %s pack failed (%s), skipping it" % [language, ERROR_MESSAGES[error]])
		error_label.hide()
		_skip_language()
		return
	Log.warn("PackageDownloader: Displaying error %d (%s)" % [error, ERROR_MESSAGES[error]])
	# Whether there is somewhere to go is read off the open pack, which an earlier
	# extraction in this pass may have closed. A worker that reported this has
	# nothing left to do but return, so it is joined first.
	_release_extraction_thread()
	_reopen_primary_pack()
	if EntryFlow.scene_when_offline().is_empty():
		# Nothing to fall back on: no connection and no usable pack, so there is no
		# screen to send the device to -- the child's access-code screen comes
		# straight back here. Say what is wrong and what would fix it, and make the
		# button another go rather than a way out that does not exist.
		if DEAD_END_NOTICES.has(error):
			# The generic notice asks for an internet connection these devices already
			# have, so it would read as nonsense and point at the wrong thing to fix.
			var notice: Dictionary = DEAD_END_NOTICES[error]
			error_popup.title_text = str(notice["title"])
			error_popup.content_text = str(notice["message"])
		else:
			error_popup.title_text = "NO_LANGUAGE_PACK_TITLE"
			error_popup.content_text = "NO_LANGUAGE_PACK_POPUP"
		error_popup.confirm_text_override = "TRY_AGAIN"
		error_popup.acknowledge_only = true
		# Wide enough that the hostnames in it are not broken mid-name: split, they
		# are no use to the person the notice is written for.
		error_popup.content_min_width = BLOCKED_CONTENT_WIDTH
	else:
		# The same dialog is reused for every error, so anything set for the case
		# above has to be put back.
		error_popup.title_text = ""
		error_popup.content_text = ERROR_MESSAGES[error]
		error_popup.confirm_text_override = ""
		error_popup.acknowledge_only = false
		error_popup.content_min_width = 0.0
	# Offered on the failures somebody else has to act on, and cleared on the rest:
	# one dialog is reused for every error here, so what is set for one message has
	# to be taken back for the next.
	error_popup.copy_text = _report_for(error) if error in REPORTABLE_ERRORS else ""
	# Only under a network notice: the same dialog also reports an archive that will
	# not extract and a folder gone bad, and neither is helped by a proxy.
	# A proxy already in use is the exception: one that has started answering with its
	# own pages turns every request into a server error, which is not a network
	# message -- so the one control that could switch it back off would be hidden on
	# exactly the screens where it is needed. There must always be a way out of it.
	var server: ServerManagerClass = ServerManager as ServerManagerClass
	if error in NETWORK_ERRORS.values() or server.proxy_enabled:
		proxy_panel.refresh(server.last_diagnosis)
	else:
		proxy_panel.hide()
	error_popup.show()


func _go_to_offline_scene() -> void:
	# Whoever asked for a pack and a way back gave up on it with this; the next visit
	# here must not carry either.
	return_scene = ""
	required_language = ""
	var next_scene: String = EntryFlow.scene_when_offline()
	if next_scene.is_empty():
		# Nowhere to go: without a usable pack the child's access-code screen sends
		# the device straight back here, so leaving would bounce between the two
		# screens forever. Stay and try again -- each attempt costs a tap on the
		# error, so it cannot spin on its own.
		Log.warn("PackageDownloader: No usable language pack and nowhere to go; trying again")
		_retry()
		return
	get_tree().change_scene_to_file(next_scene)


## Runs the check again after a failure the user has acknowledged.
func _retry() -> void:
	if thread and thread.is_alive():
		# Starting over on top of a running extraction would have two of them writing
		# the same folder, and waiting for it here would freeze the screen that is
		# drawing its progress. So put the notice back rather than returning to
		# nothing: on a device with no usable pack this is the only way forward, and
		# a dialog that closes onto a dead screen leaves nothing left to press.
		Log.trace("PackageDownloader: Extraction still running, leaving the notice up")
		error_popup.show()
		return
	# The finished worker is joined before its reference can be replaced by the next
	# attempt. The engine warns when a Thread is destroyed without it -- "A Thread
	# object is being destroyed without its completion having been realized" -- and
	# leaks it until the process ends.
	_release_extraction_thread()
	error_label.hide()
	_start()


## Joins the extraction thread, if there is one, and lets go of it.
##
## Costs nothing once the worker has returned, and blocks until it does otherwise --
## which is what leaving the scene needs, since the worker writes to its nodes.
func _release_extraction_thread() -> void:
	if not thread:
		return
	thread.wait_to_finish()
	thread = null


## Opens the account's pack again if it is installed and closed. Not while an
## extraction may be swapping a folder: only between packs and on a failure.
func _reopen_primary_pack() -> void:
	if primary_language.is_empty() or (thread and thread.is_alive()):
		return
	if UserDataManagerClass.is_pack_installed(primary_language):
		UserDataManager.open_pack(primary_language)


## Moves on from a pack that could not be updated, without recording the server's
## version for it: that version is known as soon as the server hands over the URL,
## before anything is downloaded, and recorded it would make the pack look up to
## date at the next check, which would then never fetch it again.
func _skip_language() -> void:
	server_language_version = {}
	_go_to_next_scene()


## Done with the pack being checked: on to the next one, or to the next screen.
func _go_to_next_scene() -> void:
	if not server_language_version.is_empty():
		UserDataManager.set_language_version(language, server_language_version)
	if not languages_left.is_empty():
		_release_extraction_thread()
		# An extraction closes the database, and the account's pack has to be open
		# again before the next one is checked: a failure on that next one decides
		# where the device can go by whether a pack is usable.
		_reopen_primary_pack()
		_select_language(languages_left.pop_front())
		_reset_progress()
		Log.trace("PackageDownloader: Checking the %s pack" % language)
		_check_language()
		return

	language = primary_language
	required_language = ""
	UserDataManager.open_pack(primary_language)
	if not Database.is_open:
		Database.connect_to_db()
	
	var next_scene: String = EntryFlow.device_scene()
	if not return_scene.is_empty():
		next_scene = return_scene
		return_scene = ""
	Log.trace("PackageDownloader: Handing over to %s" % next_scene)
	get_tree().change_scene_to_file(next_scene)


## Puts the progress bars back to the start of a pack.
func _reset_progress() -> void:
	checking_label.show()
	download_label.hide()
	copy_label.hide()
	download_bar.value = 0
	extract_bar.value = 0
	download_info.text = ""
	extract_info.text = ""


func _on_http_request_request_completed(result_code: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	# The pack comes from S3, not from api.kalulu.org, so a network can block this
	# leg alone. The result code was being thrown away, which left a download that
	# never got a response looking like an HTTP 0 in the log.
	Log.trace("PackageDownloader: Download completed with result %s and HTTP code %d" % [
			ServerManagerClass.http_result_name(result_code), response_code])
	if outcome_for_pack_download(result_code, response_code) != DownloadOutcome.EXTRACT:
		_report_failed_download(result_code, response_code)
		return

	mutex = Mutex.new()
	# Nothing should be holding a worker by now, but this is the one line that
	# replaces the reference, so it is where the invariant is worth stating.
	_release_extraction_thread()
	thread = Thread.new()
	download_label.hide()
	copy_label.show()
	# Close the language database on the main thread before the extraction
	# thread swaps the language_resources folder. On Windows the OS locks
	# open files, so an open language.db would make the removal of the
	# previous pack fail (ERROR_REPLACING_PACKAGE). It is reopened in
	# _go_to_next_scene once the swap is done.
	Database.close()
	Log.trace("PackageDownloader: Starting extraction thread")
	thread.start(_copy_data.bind(self))


func _on_disconnected_popup_accepted() -> void:
	_go_to_offline_scene()
