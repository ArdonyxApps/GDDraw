@tool
extends RefCounted
## Owned CPU jobs share Godot's persistent workers with bounded admission.
## The byte estimate bounds concurrent working sets, not already-owned inputs.
enum Priority { BACKGROUND, NORMAL, FOREGROUND }
static var worker_limit := 2
static var working_budget := 512 * 1024 * 1024
static var _pool_mutex := Mutex.new()
static var _queue: Array = []
static var _active_count := 0
static var _active_bytes := 0
static var _priority_turns := 0
var _task_id := -1
var _started := false
var _done := false
var _result := {}
var _completed := Semaphore.new()
var _mutex := Mutex.new()
var _cancelled := false
var _status := {"message": "Preparing…", "value": 0.0}

func start(operation: Callable, priority := Priority.NORMAL, estimated_bytes := 64 * 1024 * 1024) -> Error:
	if _started or not operation.is_valid(): return ERR_INVALID_PARAMETER
	_pool_mutex.lock()
	if _queue.size() >= 16:
		_pool_mutex.unlock()
		return ERR_BUSY
	_started = true
	_queue.append({"job": self, "operation": operation, "priority": priority, "bytes": maxi(1, estimated_bytes)})
	_dispatch_locked()
	_pool_mutex.unlock()
	return OK

static func _dispatch_locked() -> void:
	while _active_count < maxi(1, worker_limit) and not _queue.is_empty():
		var index := 0
		if _priority_turns < 3:
			for i in range(1, _queue.size()):
				if _queue[i].priority > _queue[index].priority: index = i
		var entry: Dictionary = _queue[index]
		# Oversized work runs alone. Retain the next job's place instead of
		# continually admitting smaller jobs ahead of a large waiting request.
		if _active_count > 0 and _active_bytes + int(entry.bytes) > working_budget: return
		_priority_turns = _priority_turns + 1 if index > 0 else 0
		_queue.remove_at(index)
		_active_count += 1
		_active_bytes += int(entry.bytes)
		entry.job._task_id = WorkerThreadPool.add_task(entry.job._execute.bind(entry.operation, entry.bytes), false, "GDDraw material")

func _execute(operation: Callable, bytes: int) -> void:
	var result: Dictionary = cancellation() if cancelled() else operation.call(self)
	_mutex.lock()
	_result = result
	_done = true
	_mutex.unlock()
	_pool_mutex.lock()
	_active_count -= 1
	_active_bytes -= bytes
	_dispatch_locked()
	_pool_mutex.unlock()
	_completed.post()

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
	_pool_mutex.lock()
	for i in _queue.size():
		if _queue[i].job != self: continue
		_queue.remove_at(i)
		_mutex.lock()
		_result = cancellation()
		_done = true
		_mutex.unlock()
		_completed.post()
		_dispatch_locked()
		break
	_pool_mutex.unlock()

func cancelled() -> bool:
	_mutex.lock()
	var result := _cancelled
	_mutex.unlock()
	return result

func running() -> bool:
	_mutex.lock()
	var active := _started and not _done
	_mutex.unlock()
	return active

func finish() -> Dictionary:
	if not _started: return {}
	_completed.wait()
	if _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
	_started = false
	return _result

static func cancellation() -> Dictionary:
	return {"ok": false, "cancelled": true, "message": "Operation cancelled."}

static func statistics() -> Dictionary:
	_pool_mutex.lock()
	var result := {"active": _active_count, "working_bytes": _active_bytes, "queued": _queue.size()}
	_pool_mutex.unlock()
	return result
