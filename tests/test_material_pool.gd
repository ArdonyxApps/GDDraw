extends "res://tests/test_material_refinement.gd"

func _run() -> void:
	await admission_and_cancellation()
	await two_workers()
	if "--benchmark" in OS.get_cmdline_user_args(): await benchmark_under_input()
	print("Material worker admission: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func admission_and_cancellation() -> void:
	var job_type = Prepare.Job
	var saved_limit: int = job_type.worker_limit
	var saved_budget: int = job_type.working_budget
	job_type.worker_limit = 2
	job_type.working_budget = 100
	var gate := Semaphore.new()
	var first := Prepare.Job.new()
	first.start(func(_job):
		gate.wait()
		return {"ok": true}, job_type.Priority.NORMAL, 70)
	var low := Prepare.Job.new()
	var high := Prepare.Job.new()
	var cancelled := Prepare.Job.new()
	var order := []
	low.start(func(_job):
		order.append("low")
		return {"ok": true}, job_type.Priority.BACKGROUND, 70)
	high.start(func(_job):
		order.append("high")
		return {"ok": true}, job_type.Priority.FOREGROUND, 70)
	cancelled.start(func(_job):
		order.append("cancelled")
		return {"ok": true}, job_type.Priority.NORMAL, 70)
	check(job_type.statistics().active == 1 and job_type.statistics().queued == 3, "memory budget limits otherwise available worker slots")
	cancelled.cancel()
	check(not cancelled.running() and cancelled.finish().get("cancelled", false), "queued cancellation completes immediately without running its callable")
	gate.post()
	first.finish()
	high.finish()
	low.finish()
	check(order == ["high", "low"], "foreground preparation precedes queued background work")
	check(job_type.statistics().active == 0 and job_type.statistics().working_bytes == 0, "all working-set reservations are released")
	var oversized := Prepare.Job.new()
	oversized.start(func(_job): return {"ok": true}, job_type.Priority.BACKGROUND, 200)
	check(oversized.finish().ok, "oversized job can progress alone")
	job_type.worker_limit = saved_limit
	job_type.working_budget = saved_budget
	await process_frame

func two_workers() -> void:
	var gate := Semaphore.new()
	var a := Prepare.Job.new()
	var b := Prepare.Job.new()
	var operation := func(_job):
		gate.wait()
		return {"ok": true}
	a.start(operation, Prepare.Job.Priority.BACKGROUND, 1)
	b.start(operation, Prepare.Job.Priority.BACKGROUND, 1)
	check(Prepare.Job.statistics().active == 2, "two small detail jobs may share persistent workers")
	gate.post()
	gate.post()
	check(a.finish().ok and b.finish().ok, "both results drain successfully")
	check(Prepare.Job.statistics().active == 0, "pool remains reusable after completion")
	await process_frame

func benchmark_under_input() -> void:
	var target = base_target(Vector2i(512, 512))
	var normal := image_filled(Vector2i(31, 29), Color(0.7, 0.3, 0.9))
	for x in normal.get_width(): normal.set_pixel(x, 3, Color(float(x) / 31, 0.7, 0.9))
	target.replace_material_source(target.selected_layer_id, Source.create(Color.WHITE, 0.2, 0.8, {&"normal": normal}))
	var canvas := preload("res://addons/GDDraw/gddraw_canvas.gd").new()
	canvas.set_image(image_filled(target.size, Color.BLACK))
	canvas.stroke_overlap_enabled = true
	canvas._begin_live_stroke_state()
	var saved_limit: int = Prepare.Job.worker_limit
	for limit in [1, 2, 2, 1]:
		Prepare.Job.worker_limit = limit
		var jobs := []
		var samples := []
		var started := Time.get_ticks_usec()
		for i in 2:
			var input = Prepare.snapshot(target, true)
			var job := Prepare.Job.new()
			job.start(func(task): return {"image": Prepare.compose_channel(input, &"normal", task)}, Prepare.Job.Priority.BACKGROUND, 16 * 1024 * 1024)
			jobs.append(job)
		var frame := 0
		while jobs.any(func(job): return job.running()):
			var paint_started := Time.get_ticks_usec()
			for i in 128: canvas._paint_pixel((i + frame * 3) % 512, frame % 512, Color.RED, 0.6)
			samples.append((Time.get_ticks_usec() - paint_started) / 1000.0)
			frame += 1
			await process_frame
		var elapsed := (Time.get_ticks_usec() - started) / 1000.0
		for job in jobs: check(job.finish().image != null, "benchmark detail job completes")
		samples.sort()
		print("Detail workers=", limit, " pair_ms=", elapsed, " brush_cpu_p95_ms=", samples[mini(samples.size() - 1, int(samples.size() * 0.95))], " input_frames=", frame)
	Prepare.Job.worker_limit = saved_limit
	canvas.free()
