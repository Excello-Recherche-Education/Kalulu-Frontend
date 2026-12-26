class_name AccountApi
extends RefCounted
## Where the account screens -- the documents accepted, the data export, the
## identifier, and at registration whether a phone number can be given -- send their
## requests.
##
## ServerManager, unless a test put a stand-in in `override`, or in
## Research.api_override (the research home carries account screens too): no request
## may reach a real server from the tests. Anything with the same methods will do.

static var override: Object = null


static func api() -> Object:
	return override if override != null else Research.api()
