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
