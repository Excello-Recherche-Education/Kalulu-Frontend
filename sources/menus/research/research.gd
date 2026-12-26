class_name Research
extends RefCounted
## What the app knows about research accounts: the researcher terms it carries, the
## screen a researcher works in, and how the server's refusals are put into words.
##
## A researcher has no students and never plays. The app shows them the research
## home and nothing else; every screen of the game sends a researcher back to it.

## The version of the researcher terms this app shows (RESEARCHER_TERMS_TEXT), sent
## with the registration and with /accept_researcher_terms. The server records which
## version was accepted, and when; it never knows what the text says. Change it with
## the text, and with RESEARCHER_TERMS_VERSION on the server.
const TERMS_VERSION: String = "1"
## Where a researcher's app opens, and where every other screen sends them.
const HOME_SCENE_PATH: String = "res://sources/menus/research/researcher_home.tscn"
## What a researcher's registration may hold, as the server checks it.
const DISPLAY_NAME_MAX_LENGTH: int = 100
const INSTITUTION_MAX_LENGTH: int = 150

## What the research screens send their requests through, when set: a stand-in a test
## puts there, since no request may reach a real server from the tests. Unset, it is
## ServerManager. Anything with the same methods will do.
static var api_override: Object = null


## Where the research screens send their requests: ServerManager, or a test's stand-in.
static func api() -> Object:
	return api_override if api_override != null else ServerManager


## Whether this app carries the terms of `version`, so it can show them. Newer
## terms than the app knows can only be read in a newer app.
static func can_show_terms(version: String) -> bool:
	return version == TERMS_VERSION


## The translation key that explains why the server refused a researcher's
## registration, "" for a refusal an educator's registration can get too, which the
## wizard words as it always has.
static func registration_refusal(body: Dictionary) -> String:
	match str(body.get("error_code", "")):
		"TERMS_NOT_ACCEPTED":
			# Terms newer than this app's: it cannot show them, an update can.
			return "RESEARCHER_TERMS_UPDATE_REQUIRED"
		"INVALID_DISPLAY_NAME":
			return "RESEARCHER_DISPLAY_NAME_INVALID"
		"INVALID_INSTITUTION":
			return "RESEARCHER_INSTITUTION_INVALID"
		"RATE_LIMITED":
			return "RESEARCHER_REGISTER_RATE_LIMITED"
	return ""


## The translation key for a research request that failed for a reason every route
## shares: no answer at all, the server's own failure, too many requests. A refusal
## particular to one route is that screen's to word; this is what is left.
static func failure_message(code: int, body: Dictionary) -> String:
	if code == 0:
		return "RESEARCH_OFFLINE"
	if code == 429 or str(body.get("error_code", "")) in ["RATE_LIMITED", "TRY_LATER"]:
		return "RESEARCH_TRY_LATER"
	if code >= 500:
		return "LOGIN_SERVER_ERROR"
	return "RESEARCH_REQUEST_FAILED"


## `code` as the settings show it, two groups of four: "4815 1623". Anything that is
## not 8 digits is shown as it is.
static func format_code(code: String) -> String:
	if code.length() != 8 or not code.is_valid_int():
		return code
	return "%s %s" % [code.substr(0, 4), code.substr(4)]


## What was typed in a code field, as the server reads it: the digits, with the spaces
## and dashes a code is often written with left out. "" when it is not 8 digits.
static func normalize_code(text: String) -> String:
	var digits: String = text.strip_edges().replace(" ", "").replace("-", "")
	if digits.length() != 8:
		return ""
	for character: String in digits:
		if character < "0" or character > "9":
			return ""
	return digits


## The day of an ISO 8601 UTC time the server wrote ("2026-12-21T10:00:00"), in this
## device's time zone, as every language Kalulu speaks writes a date: 21/12/2026.
## "" for nothing usable.
static func format_date(iso: Variant) -> String:
	if not iso is String or (iso as String).is_empty():
		return ""
	var unix: int = Time.get_unix_time_from_datetime_string(iso as String)
	if unix <= 0:
		return ""
	var bias_minutes: int = int(Time.get_time_zone_from_system().get("bias", 0))
	var local: Dictionary = Time.get_datetime_dict_from_unix_time(unix + bias_minutes * 60)
	return "%02d/%02d/%04d" % [local.day, local.month, local.year]


## How long the server asked to wait (`retry_after`, in seconds), in words: minutes,
## or hours past two of them.
static func wait_text(body: Dictionary) -> String:
	var minutes: int = ServerManagerClass.minutes_to_wait(body)
	if minutes >= 120:
		return TranslationServer.translate("RESEARCH_WAIT_HOURS").format({"hours": ceili(minutes / 60.0)})
	return TranslationServer.translate("RESEARCH_WAIT_MINUTES").format({"minutes": minutes})


## What to say when entering a code did not send a request, from the server's answer.
## Translated already, since some carry a number or a date.
static func share_request_refusal(code: int, body: Dictionary) -> String:
	match str(body.get("error_code", "")):
		"INVALID_CODE":
			return TranslationServer.translate("RESEARCH_CODE_INVALID")
		"OWN_CODE":
			return TranslationServer.translate("RESEARCH_CODE_OWN")
		"CODE_NOT_FOUND":
			return TranslationServer.translate("RESEARCH_CODE_NOT_FOUND")
		"MESSAGE_TOO_LONG":
			return TranslationServer.translate("RESEARCH_MESSAGE_TOO_LONG")
		"ALREADY_REQUESTED":
			return TranslationServer.translate("RESEARCH_ALREADY_REQUESTED")
		"ALREADY_SHARED":
			return TranslationServer.translate("RESEARCH_ALREADY_SHARED")
		"REQUEST_BLOCKED":
			return TranslationServer.translate("RESEARCH_REQUEST_BLOCKED").format({"date": format_date(body.get("until"))})
		"TOO_MANY_ATTEMPTS":
			return TranslationServer.translate("RESEARCH_TOO_MANY_ATTEMPTS").format({"wait": wait_text(body)})
		"TOO_MANY_PENDING":
			return TranslationServer.translate("RESEARCH_TOO_MANY_PENDING").format({"max": int(body.get("max_pending", 20))})
	return TranslationServer.translate(failure_message(code, body))


## `person`, a researcher's declared `display_name` and `institution`, on one line:
## "Dr Dupont (CNRS)".
static func researcher_label(person: Dictionary) -> String:
	var display_name: String = _text(person, "display_name")
	var institution: String = _text(person, "institution")
	return display_name if institution.is_empty() else "%s (%s)" % [display_name, institution]


## What an educator is told when the researcher of `share` changed name or institution
## since the request was made or accepted, from the `previous` values the server sends
## with a live share; "" when nothing changed. Translated.
static func rename_text(share: Dictionary) -> String:
	if not share.get("researcher") is Dictionary or not (share.researcher as Dictionary).get("previous") is Dictionary:
		return ""
	var now: Dictionary = share.researcher
	var before: Dictionary = now.previous
	if researcher_label(before) == researcher_label(now):
		return ""
	var same_name: bool = _text(before, "display_name") == _text(now, "display_name")
	if same_name and not _text(before, "institution").is_empty() and not _text(now, "institution").is_empty():
		return TranslationServer.translate("RESEARCH_INSTITUTION_CHANGED").format({"name": _text(now, "display_name"),
				"before": _text(before, "institution"), "after": _text(now, "institution")})
	return TranslationServer.translate("RESEARCH_RESEARCHER_RENAMED").format(
			{"before": researcher_label(before), "after": researcher_label(now)})


## The changes of name in `body`, a /research_shares answer: by share, a fingerprint of
## the values the researcher has now. A fingerprint, so that remembering what was seen
## keeps no researcher's name on the device.
static func renames(body: Dictionary) -> Dictionary[int, String]:
	var found: Dictionary[int, String] = {}
	for list_name: String in ["incoming", "outgoing", "active"]:
		if not body.get(list_name) is Array:
			continue
		for share: Variant in body[list_name]:
			if share is Dictionary and not rename_text(share as Dictionary).is_empty():
				var now: Dictionary = share.researcher
				found[int(share.get("share_id", 0))] = \
						JSON.stringify([_text(now, "display_name"), _text(now, "institution")]).sha256_text()
	return found


## The changes of name in `body` that `seen`, an earlier renames(), does not hold: the
## share IDs.
static func unseen_renames(body: Dictionary, seen: Dictionary[int, String]) -> Array[int]:
	var unseen: Array[int] = []
	var found: Dictionary[int, String] = renames(body)
	for share_id: int in found:
		if seen.get(share_id, "") != found[share_id]:
			unseen.append(share_id)
	return unseen


static func _text(person: Dictionary, field: String) -> String:
	return person[field] if person.get(field) is String else ""


## Sends a researcher who reached a screen of the game -- the child's code, the
## devices, the educator's settings, the packs -- to the research home, and says so.
## False, and nothing done, for any other account.
##
## Deferred: it is called from the screen's _ready, where the tree is busy.
static func send_researcher_home(screen: Node) -> bool:
	if not UserDataManager.is_researcher():
		return false
	Log.warn("Research: %s is not for a researcher's account; going to the research home" % screen.name)
	screen.get_tree().change_scene_to_file.call_deferred(HOME_SCENE_PATH)
	return true
