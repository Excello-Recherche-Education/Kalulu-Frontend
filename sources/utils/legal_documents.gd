class_name LegalDocuments
extends RefCounted
## The two documents every account accepts -- the terms of use and the privacy
## policy -- as this app knows them: their versions, where they are read, and what
## the server's consent records say about them.
##
## The server never knows what a document says. It records which version the app
## showed, and when (`consent_records`); the app sends the versions below with a
## registration and with /accept_terms. A researcher accepts the researcher terms
## too, which are Research's.

## What the server calls each document, in `consents` and in its refusals.
const TERMS: String = "terms"
const PRIVACY_POLICY: String = "privacy_policy"
const DOCUMENTS: Array[String] = [TERMS, PRIVACY_POLICY]
## 🔴 PLACEHOLDER -- the documents of this version are not written yet. The versions
## this app shows and sends. They must move together with the documents and with the
## server's TERMS_VERSION / PRIVACY_POLICY_VERSION: a registration that sends another
## version than the server's is refused (CONSENT_REQUIRED), and an acceptance too
## (VERSION_NOT_CURRENT).
const TERMS_VERSION: String = "1"
const PRIVACY_POLICY_VERSION: String = "1"
## 🔴 PLACEHOLDER. Where each document is read, opened in the system browser. The
## terms of use are the address their current text gives; the privacy policy has no
## published address yet. Replace both with the addresses of the documents of the
## versions above once they are published.
const TERMS_URL: String = "https://excellolab.org/cgu"
const PRIVACY_POLICY_URL: String = "https://excellolab.org/politique-de-confidentialite"

## What opens a document's address: OS.shell_open, unless a test put a stand-in here.
static var link_opener: Callable = Callable()


## The version of `document` this app shows.
static func version_of(document: String) -> String:
	return PRIVACY_POLICY_VERSION if document == PRIVACY_POLICY else TERMS_VERSION


## Where `document` is read.
static func url_of(document: String) -> String:
	return PRIVACY_POLICY_URL if document == PRIVACY_POLICY else TERMS_URL


## The translation key of `document`'s name with its version, "{version}" to fill.
static func title_key_of(document: String) -> String:
	return "PRIVACY_POLICY_VERSION" if document == PRIVACY_POLICY else "TERMS_OF_USE_VERSION"


## `document`'s name with `version`, as the screens list them.
static func title_of(document: String, version: String) -> String:
	return TranslationServer.translate(title_key_of(document)).format({"version": version})


## Whether this app can show `document` at `version` -- the only version it can
## accept on the account's behalf. A newer one can only be read in a newer app.
static func can_show(document: String, version: String) -> bool:
	return version == version_of(document)


## Opens `document` in the system browser. Only an https address is opened.
static func open(document: String) -> Error:
	var url: String = url_of(document)
	if not url.begins_with("https://"):
		Log.error("LegalDocuments: Refused to open a document that is not on https")
		return ERR_INVALID_PARAMETER
	Log.info("LegalDocuments: Opening the %s" % document.replace("_", " "))
	var error: Error = link_opener.call(url) if link_opener.is_valid() else OS.shell_open(url)
	if error != OK:
		Log.warn("LegalDocuments: The system could not open the %s: %s" % [document.replace("_", " "), error_string(error)])
	return error


## What to say when `document` could not be opened: the address, to type elsewhere.
static func not_opened_text(document: String) -> String:
	return TranslationServer.translate("LEGAL_DOCUMENT_NOT_OPENED").format({"url": url_of(document)})


## The translation key that explains why the server refused a registration over the
## documents, "" for any other refusal. CONSENT_REQUIRED means the versions sent are
## not the ones in force: newer documents than this app's, which only an update shows.
static func registration_refusal(body: Dictionary) -> String:
	if str(body.get("error_code", "")) == "CONSENT_REQUIRED":
		return "LEGAL_DOCUMENTS_UPDATE_REQUIRED_REGISTER"
	return ""


## The day `iso` (ISO 8601 UTC, as the server writes it) falls on here, 21/12/2026.
static func format_date(iso: Variant) -> String:
	return Research.format_date(iso)
