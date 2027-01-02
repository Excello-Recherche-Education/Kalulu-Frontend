class_name AppAttestation
extends RefCounted
## Proof, for the server, that a request for a reset code comes from this app on a
## real device: a Play Integrity token on Android, an App Attest assertion on iOS.
## The server serves requests that carry none -- the desktop builds -- under a
## stricter limit, so the app works without it, only with fewer codes per network.
##
## STUB. Neither platform API can be reached from GDScript: both need a native
## plugin (the Play Integrity library on Android; DCAppAttestService on iOS), which
## this project does not have. Until one is written, is_available() answers false
## and no attestation is sent. The server's verifier is a stub too, for now: it
## never answers "valid".
##
## Where a plugin plugs in, request_token() gets the platform's proof bound to
## `binding` -- hex(SHA-256("<challenge>|<phone in E.164>")): Play Integrity's
## requestHash (standard request) on Android, the assertion's clientDataHash on iOS.


## Whether this build can prove itself. False everywhere until a plugin exists.
static func is_available() -> bool:
	return false


## "android" or "ios", what the server's `attestation.platform` takes; "" elsewhere.
static func platform() -> String:
	match OS.get_name():
		"Android":
			return "android"
		"iOS":
			return "ios"
	return ""


## What the platform's proof must be bound to, for `challenge` and the number in E.164.
static func binding_for(challenge: String, phone_e164: String) -> String:
	return ("%s|%s" % [challenge, phone_e164]).sha256_text()


## The platform's proof bound to `binding`, "" when there is none. STUB: the
## Play Integrity / App Attest call goes here.
static func request_token(_binding: String) -> String:
	return ""
