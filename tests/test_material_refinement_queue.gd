extends "res://tests/test_material_refinement.gd"

const PendingSource := preload("res://addons/GDDraw/gddraw_material_pending_source.gd")

class FailedJob extends Prepare.Job:
	func running() -> bool: return false
	func finish() -> Dictionary: return {"ok": false, "message": "Fixture failure"}

func _run() -> void:
	dependencies_and_failures()
	priority_and_fairness()
	await coalescing_active_work()
	retry_after_failure()
	await source_failure_keeps_albedo()
	print("Material refinement queue: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func ticket():
	var source := PendingSource.new()
	source.current = Source.create(Color.RED)
	return source

func recorder(worker, id: String, key: String, builds: Array, sources: Array = []) -> void:
	worker.request(id, key, func():
		builds.append([id, key])
		return {}, sources)

func dependencies_and_failures() -> void:
	var worker := Refinement.new()
	worker.accepts = func(_id, _key): return true
	var builds := []
	var errors := []
	worker.failed.connect(func(id, key, message): errors.append([id, key, message]))
	var first = ticket()
	var second = ticket()
	var target = base_target(Vector2i(8, 8))
	var group: String = target.add_group("Hidden group")
	target.set_node_visible(group, false)
	target.add_material_layer(Payload.create_uniform(first, target.size, 255), group)
	target.add_material_layer(Payload.create_uniform(first, target.size, 255))
	target.add_material_layer(Payload.create_uniform(second, target.size, 255))
	var dependencies := Refinement.pending_sources(target.nodes)
	check(dependencies.size() == 2 and first in dependencies and second in dependencies, "nested and repeated tickets are collected once, including hidden layers")
	recorder(worker, "waiting", "old", builds, dependencies)
	recorder(worker, "ready", "ready", builds)
	worker._process(0.0)
	check(builds == [["ready", "ready"]], "waiting target cannot block another ready target")
	for i in 20:
		recorder(worker, "waiting", "revision%d" % i, builds, dependencies)
		worker._process(0.0)
	check(worker.pending.size() == 1 and worker.pending.waiting.key == "revision19", "waiting edits retain only the latest revision")
	check(builds.size() == 1 and worker._job == null and worker._upload.is_empty(), "waiting sources create no snapshots, CPU jobs or uploads")
	first.finish(Source.create(Color.RED, 0.2))
	worker._process(0.0)
	check(builds.size() == 1 and worker.busy(), "all source dependencies must finish before baking")
	second.finish(Source.create(Color.BLUE, 0.3))
	worker._process(0.0)
	check(builds.back() == ["waiting", "revision19"] and not worker.busy(), "final source builds only the newest revision")
	check(Refinement.pending_sources(target.nodes).is_empty(), "resolved tickets no longer block requests")
	var failed_source = ticket()
	var waiting_source = ticket()
	recorder(worker, "failed", "failed", builds, [waiting_source, failed_source])
	failed_source.fail("Interrupted source")
	for i in 5: worker._process(0.0)
	check(errors.size() == 1 and str(errors[0][2]).contains("Interrupted source"), "failure is reported once even when another dependency is still loading")
	check(not worker.busy() and builds.size() == 2, "failed request retires without baking a partial source")
	recorder(worker, "removed", "old", builds, [waiting_source])
	worker.accepts = func(_id, _key): return false
	worker._process(0.0)
	check(not worker.busy(), "deleted targets and stale revisions retire while their sources are still loading")
	worker.accepts = func(_id, _key): return true
	recorder(worker, "cancelled", "old", builds, [waiting_source])
	worker.clear()
	waiting_source.finish(Source.create())
	worker._process(0.0)
	check(not worker.busy() and builds.size() == 2, "late source completion cannot revive cleared work")
	worker.free()

func priority_and_fairness() -> void:
	var worker := Refinement.new()
	var builds := []
	var state := {"preferred": "active", "start": false}
	worker.accepts = func(_id, _key): return true
	worker.can_start = func(): return state.start
	worker.preferred_target = func(): return state.preferred
	recorder(worker, "older", "v1", builds)
	recorder(worker, "other", "v1", builds)
	recorder(worker, "active", "v1", builds)
	worker._process(0.0)
	check(builds.is_empty() and worker._job == null, "source publication gate prevents acquiring another reader")
	state.start = true
	worker._process(0.0)
	check(builds == [["active", "v1"]], "active target is refined before older background targets")
	recorder(worker, "older", "v2", builds)
	recorder(worker, "active", "v2", builds)
	worker._process(0.0)
	check(builds.back() == ["active", "v2"], "active target can receive a second priority turn")
	recorder(worker, "active", "v3", builds)
	worker._process(0.0)
	check(builds.back() == ["older", "v2"], "bounded bypass gives oldest ready target its turn, preserving age through revision updates")
	state.preferred = "other"
	worker._process(0.0)
	check(builds.back() == ["other", "v1"], "priority follows the current active target rather than request-time selection")
	worker._process(0.0)
	check(builds.back() == ["active", "v3"] and not worker.busy(), "remaining ready target completes")
	state.preferred = "waiting"
	recorder(worker, "waiting", "v1", builds, [ticket()])
	recorder(worker, "ready", "v1", builds)
	worker._process(0.0)
	check(builds.back() == ["ready", "v1"], "active target with unfinished sources cannot starve ready work")
	worker.clear()
	check(worker._priority_bypasses == 0, "session cancellation resets fairness state")
	worker.free()

func coalescing_active_work() -> void:
	var worker := Refinement.new()
	var state := {"publish": true}
	var builds := []
	var publications := []
	var target = base_target(Vector2i(8, 8))
	var input := {"target": Prepare.snapshot(target), "baseline": {}, "region": Rect2i()}
	var build := func():
		builds.append(true)
		return input
	worker.accepts = func(_id, _key): return true
	worker.can_publish = func(): return state.publish
	worker.completed.connect(func(_id, key, channels): publications.append([key, channels]))
	worker.request("target", "v1", build)
	worker.request("target", "v1", build)
	check(worker.pending.size() == 1, "identical pending requests coalesce")
	worker._process(0.0)
	var job = worker._job
	for i in 10: worker.request("target", "v1", build)
	check(worker._job == job and not job.cancelled() and worker.pending.is_empty(), "identical requests preserve the active CPU job")
	state.publish = false
	var deadline := Time.get_ticks_msec() + 5000
	while worker._job and Time.get_ticks_msec() < deadline:
		worker._process(0.0)
		await process_frame
	check(worker._job == null and worker._channels.size() == 5, "completed detail batch waits for upload permission")
	for i in 10: worker.request("target", "v1", build)
	check(worker._channels.size() == 5 and worker.pending.is_empty() and builds.size() == 1, "identical requests retain completed CPU work awaiting upload")
	state.publish = true
	while worker.busy() and Time.get_ticks_msec() < deadline:
		worker._process(0.0)
		await process_frame
	check(not worker.busy() and publications.size() == 1 and publications[0][0] == "v1", "coalesced revision publishes once")
	worker.request("target", "v2", build)
	worker._process(0.0)
	job = worker._job
	worker.request("target", "v3", build)
	worker.request("target", "v2", build)
	check(job.cancelled() and worker.pending.target.key == "v2", "undo back to a cancelled active revision still queues replacement work")
	deadline = Time.get_ticks_msec() + 5000
	while worker.busy() and Time.get_ticks_msec() < deadline:
		worker._process(0.0)
		await process_frame
	check(not worker.busy() and publications.size() == 2 and publications[1][0] == "v2", "only newest replacement publishes after cancelled worker drains")
	check(builds.size() == 3, "intermediate superseded revision never snapshots or bakes")
	worker.clear()
	if worker._job: worker._job.finish()
	worker.free()

func retry_after_failure() -> void:
	var worker := Refinement.new()
	var builds := []
	worker.accepts = func(_id, _key): return true
	worker._active = {"id": "target", "key": "revision"}
	worker._job = FailedJob.new()
	worker.failed.connect(func(id, key, _message): recorder(worker, id, key, builds))
	worker._process(0.0)
	check(worker.pending.has("target") and worker._active.is_empty(), "failure callback may retry the same revision without being coalesced into failed work")
	worker._process(0.0)
	check(builds == [["target", "revision"]] and not worker.busy(), "failure recovery request starts on the next scheduler turn")
	worker.free()

func source_failure_keeps_albedo() -> void:
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	await process_frame
	var target = base_target(Vector2i(8, 8))
	target.target_id = "failed-source-target"
	var source = ticket()
	target.replace_material_source(target.selected_layer_id, source)
	dock._layer_session.paint_targets.append(target)
	var image: Image = target.composite()
	var albedo := {"image": image, "texture": ImageTexture.create_from_image(image)}
	var cache := {&"albedo": albedo, "deferred": true}
	dock._material_3d_channels[target.target_id] = cache
	dock._promote_deferred_material_preview(target)
	source.fail("Source changed while loading")
	dock._material_refinement._process(0.0)
	check(not dock._material_refinement.busy(), "failed source removes pending refinement from busy state")
	check(dock._material_3d_channels.get(target.target_id, {}).get(&"albedo") == albedo and cache.get("deferred", false), "dependency failure retains usable albedo without marking details complete")
	check(not Source.CHANNELS.any(func(channel): return channel != &"albedo" and cache.has(channel)), "dependency failure does not enter synchronous detail fallback")
	check(not dock.MaterialExport.loading_message(target.nodes).is_empty(), "failed source remains explicit to save/export validation")
	dock.free()
	await process_frame
