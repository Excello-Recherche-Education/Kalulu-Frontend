class_name UserBossData
extends Resource
## Stores boss session analytics locally.

signal boss_data_changed()

## The latest `timestamp` the server has: every session from it onward is pushed in
## the next synchronization. The server knows a boss session by its start and keeps
## the copy with the most answers, so the latest one going again, still being played
## or finished since, is harmless and is how its answers catch up.
@export var last_synchronized_at: int = 0
## Each: `timestamp` (Unix seconds), `lesson` (the lesson the boss guards, -1 on a
## session recorded before it was kept), `victory`, `answers`.
@export var sessions: Array[Dictionary] = []


func start_session(timestamp: int, lesson: int = -1) -> int:
	var session: Dictionary = {
		"timestamp": timestamp,
		"lesson": lesson,
		"victory": false,
		"answers": []
	}
	sessions.append(session)
	boss_data_changed.emit()
	return sessions.size() - 1


func add_answer(session_index: int, is_real_word: bool, word_length: int, response_time_ms: int, is_correct: bool) -> void:
	if session_index < 0 or session_index >= sessions.size():
		Log.warn("UserBossData: Invalid session index %d for add_answer" % session_index)
		return
	var session: Dictionary = sessions[session_index]
	var answers: Array = session.get("answers", [])
	answers.append({
		"is_real_word": is_real_word,
		"word_length": word_length,
		"response_time_ms": response_time_ms,
		"is_correct": is_correct
	})
	session["answers"] = answers
	sessions[session_index] = session
	boss_data_changed.emit()


func finish_session(session_index: int, victory: bool) -> void:
	if session_index < 0 or session_index >= sessions.size():
		Log.warn("UserBossData: Invalid session index %d for finish_session" % session_index)
		return
	var session: Dictionary = sessions[session_index]
	session["victory"] = victory
	sessions[session_index] = session
	boss_data_changed.emit()


## The sessions the server may lack, oldest first, at most `limit`. One dated in the
## future, by a clock since corrected, waits for its date: the server would leave it
## out, and marking it would hold back every session played before that date. A mark
## already in the future is worth nothing: all go again, which is harmless.
func unsynced(limit: int, now_unix: float = Time.get_unix_time_from_system()) -> Array[Dictionary]:
	var pending: Array[Dictionary] = []
	var since: int = last_synchronized_at if last_synchronized_at <= now_unix else 0
	for session: Dictionary in sessions:
		var timestamp: int = int(session.get("timestamp", 0))
		if timestamp >= since and timestamp <= now_unix:
			pending.append(session)
	pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("timestamp", 0)) < int(b.get("timestamp", 0)))
	return pending.slice(0, limit)


## A session as the server takes it. At most `max_answers` answers: the server
## refuses a session with more.
static func payload(session: Dictionary, max_answers: int) -> Dictionary:
	var item: Dictionary = {
		"started_at": ClientTime.iso_with_offset(float(session.get("timestamp", 0))),
		"victory": bool(session.get("victory", false)),
	}
	var lesson: int = int(session.get("lesson", -1))
	if lesson >= 0:
		item["lesson"] = lesson
	var answers: Array = []
	var stored: Variant = session.get("answers", [])
	if stored is Array:
		for answer: Variant in (stored as Array).slice(0, max_answers):
			if not (answer is Dictionary):
				continue
			var entry: Dictionary = answer
			answers.append({
				"is_real_word": bool(entry.get("is_real_word", false)),
				# Within the server's bounds: one answer outside them would cost the
				# whole session.
				"word_length": clampi(int(entry.get("word_length", 0)), 0, 100),
				"response_time_ms": clampi(int(entry.get("response_time_ms", 0)), 0, 3600000),
				"is_correct": bool(entry.get("is_correct", false)),
			})
	item["answers"] = answers
	return item


## The server has every session up to `timestamp`.
func mark_synced(timestamp: int, now_unix: float = Time.get_unix_time_from_system()) -> void:
	if timestamp > last_synchronized_at or last_synchronized_at > now_unix:
		last_synchronized_at = timestamp
		boss_data_changed.emit()
