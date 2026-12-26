class_name UserSessions
extends Resource
## A student's play sessions in one language, until the server has them.
##
## A session is one sitting: from the student's login on the device to their logout,
## or the app leaving the foreground for good. The server takes it twice through
## /submit_student_session, at the start and at the end; whatever either call missed
## (offline, the app killed) goes in the next synchronization. A session the server
## has whole is dropped from here: sessions are history for research, never pulled
## back, so this file only ever holds the few the server is still missing.
##
## Each entry:
## - `id`: the session's own id, generated on the device
## - `started_at`, `ended_at`: device time with its offset; `ended_at` is "" until the
##   session ends, and moves on each pause, so a session whose app was killed still
##   has the end of its last checkpoint
## - `duration_s`: time actually played, pauses excluded, -1 without an end
## - `start_synced`: the server has the session
## - `synced_end`: the `ended_at` the server has, "" for none

signal sessions_changed()

@export var sessions: Array[Dictionary] = []


func start(session_id: String, started_at: String) -> void:
	sessions.append({
		"id": session_id,
		"started_at": started_at,
		"ended_at": "",
		"duration_s": -1,
		"start_synced": false,
		"synced_end": "",
	})
	sessions_changed.emit()


## Records where `session_id` stands: ended at `ended_at` after `duration_s` seconds
## of play. Called at the end and at every pause; the last call wins.
func checkpoint(session_id: String, ended_at: String, duration_s: int) -> void:
	var session: Dictionary = find(session_id)
	if session.is_empty():
		return
	session["ended_at"] = ended_at
	session["duration_s"] = maxi(0, duration_s)
	sessions_changed.emit()


func find(session_id: String) -> Dictionary:
	for session: Dictionary in sessions:
		if str(session.get("id", "")) == session_id:
			return session
	return {}


## The session as the server takes it, in a synchronization and on the route.
static func payload(session: Dictionary) -> Dictionary:
	var item: Dictionary = {"id": str(session.get("id", "")), "started_at": str(session.get("started_at", ""))}
	var ended_at: String = str(session.get("ended_at", ""))
	if not ended_at.is_empty():
		item["ended_at"] = ended_at
		var duration: int = int(session.get("duration_s", -1))
		if duration >= 0:
			item["duration_s"] = duration
	return item


## The sessions the server is missing something of, oldest first, at most `limit`.
## The one being played is among them until the server has its start and its last
## checkpoint.
func unsynced(limit: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for session: Dictionary in sessions:
		if result.size() >= limit:
			break
		if _needs_push(session):
			result.append(session)
	return result


## The server took `pushed` (payloads): what they carried is synchronised, and the
## sessions it now has whole are dropped, except `current_id`'s.
func mark_synced(pushed: Array, current_id: String) -> void:
	for item: Variant in pushed:
		if not (item is Dictionary):
			continue
		var session: Dictionary = find(str((item as Dictionary).get("id", "")))
		if session.is_empty():
			continue
		session["start_synced"] = true
		session["synced_end"] = str((item as Dictionary).get("ended_at", ""))
	prune(current_id)
	sessions_changed.emit()


## Drops the sessions the server has whole: every session but `current_id` that the
## server has with its last end, or with no end where none was ever recorded.
func prune(current_id: String) -> void:
	var kept: Array[Dictionary] = []
	for session: Dictionary in sessions:
		if str(session.get("id", "")) == current_id or _needs_push(session):
			kept.append(session)
	sessions = kept


static func _needs_push(session: Dictionary) -> bool:
	if not bool(session.get("start_synced", false)):
		return true
	return str(session.get("ended_at", "")) != str(session.get("synced_end", ""))
