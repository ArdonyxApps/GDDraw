@tool
extends RefCounted
## One owned CPU job. No scene-tree or GPU access from the worker.
var _thread: Thread
var _mutex := Mutex.new()
var _cancelled := false
var _status := {"message": "Preparing…", "value": 0.0}

func start(operation: Callable) -> Error:
	_thread = Thread.new()
	var error := _thread.start(operation.bind(self), Thread.PRIORITY_LOW)
	if error != OK: _thread = null
	return error

func report(message: String, value: float) -> bool:
	_mutex.lock()
	_status = {"message": message, "value": clampf(value, 0, 1)}
	var keep_going := not _cancelled
	_mutex.unlock()
	return keep_going

func status() -> Dictionary:
	_mutex.lock()
	var result := _status.duplicate()
	_mutex.unlock()
	return result

func cancel() -> void:
	_mutex.lock()
	_cancelled = true
	_mutex.unlock()

func cancelled() -> bool:
	_mutex.lock()
	var result := _cancelled
	_mutex.unlock()
	return result

func running() -> bool:
	return _thread != null and _thread.is_alive()

func finish() -> Dictionary:
	var result: Dictionary = _thread.wait_to_finish()
	_thread = null
	return result

static func cancellation() -> Dictionary:
	return {"ok": false, "cancelled": true, "message": "Operation cancelled."}
