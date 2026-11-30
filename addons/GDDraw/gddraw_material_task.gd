@tool
extends AcceptDialog
signal operation_cancelled
## Modal progress for one owned CPU job. Completion and resource uploads stay on the main thread.
const Job := preload("res://addons/GDDraw/gddraw_material_job.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
var job: Job
var _completion: Callable
var _message: Label
var _progress: ProgressBar
var cancellation_text := "Cancelling after the current map…"

func _init() -> void:
	title = "Preparing Material"
	exclusive = true
	dialog_hide_on_ok = false
	dialog_close_on_escape = false
	ok_button_text = "Cancel"
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 320
	add_child(column)
	_message = Label.new()
	column.add_child(_message)
	_progress = ProgressBar.new()
	_progress.max_value = 1
	_progress.show_percentage = false
	column.add_child(_progress)
	confirmed.connect(cancel)
	canceled.connect(cancel)
	set_process(false)

func busy() -> bool:
	return job != null

func run(operation: Callable, completion: Callable, caption: String) -> bool:
	if busy(): return false
	job = Job.new()
	var error := job.start(operation)
	if error != OK:
		job = null
		completion.call({"ok": false, "message": "Could not start background processing."})
		return false
	_completion = completion
	title = caption
	_message.text = "Preparing…"
	_progress.value = 0
	get_ok_button().disabled = false
	popup_centered()
	set_process(true)
	return true

func cancel() -> void:
	if not job: return
	job.cancel()
	_message.text = cancellation_text
	get_ok_button().disabled = true

func _process(_delta: float) -> void:
	if not job: return
	if job.running():
		if not job.cancelled():
			var progress := job.status()
			_message.text = progress.message
			_progress.value = progress.value
		return
	var was_cancelled := job.cancelled()
	var result := job.finish()
	job = null
	set_process(false)
	hide()
	var completion := _completion
	_completion = Callable()
	if was_cancelled:
		if result.get("pending", false): Library.abort_save(result)
		operation_cancelled.emit()
		return
	completion.call(result)

func _exit_tree() -> void:
	# Workers own no scene nodes. Join before releasing images or abandoning staged files.
	if job:
		job.cancel()
		var result := job.finish()
		if result.get("pending", false): Library.abort_save(result)
		job = null
	_completion = Callable()
