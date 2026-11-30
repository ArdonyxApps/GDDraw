extends SceneTree

const Updater := preload("res://addons/GDDraw/gddraw_updater.gd")
const FIXTURE_BASE := "user://gddraw-update-recovery-tests"
const ICON := "icons/preview.svg"

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fixture := FIXTURE_BASE.path_join(str(Time.get_ticks_usec()))
	var installed := fixture.path_join("GDDraw")
	var updates := fixture.path_join("updates")
	var updater := Updater.new()
	root.add_child(updater)
	updater.set_paths_for_tests(updates, installed)
	var version_script := 'const PLUGIN_VERSION := "0.5.1"\n'
	check(updater._write_bytes(installed.path_join("GDDraw.gd"), version_script.to_utf8_buffer()), "Wrote the version marker")
	check(updater._write_bytes(installed.path_join(ICON), "<svg/>".to_utf8_buffer()), "Wrote the shipped icon")
	var files := updater._build_file_manifest(installed)
	for entry in files:
		entry.path = Updater.PACKAGE_PREFIX + entry.path
	var manifest := {"files": files, "target_version": "0.5.1", "package_dir": installed}
	check(updater.validate_staged_manifest(manifest).ok, "The shipped files pass strict validation")

	var sidecar := installed.path_join(ICON + ".import")
	var config := ConfigFile.new()
	config.set_value("remap", "importer", "texture")
	config.set_value("remap", "type", "CompressedTexture2D")
	config.set_value("deps", "source_file", installed.path_join("icons/unshipped.svg"))
	check(config.save(sidecar) == OK, "Wrote mismatched import metadata")
	check(not updater.validate_staged_manifest(manifest, installed, true).ok, "Recovery rejects a mismatched sidecar")
	config.set_value("deps", "source_file", installed.path_join(ICON))
	check(config.save(sidecar) == OK, "Wrote the icon's import metadata")
	check(not updater.validate_staged_manifest(manifest).ok, "Staging still rejects a generated sidecar")
	check(updater.validate_staged_manifest(manifest, installed, true).ok, "Recovery accepts the shipped icon's sidecar")

	var orphan := installed.path_join("icons/unshipped.svg.import")
	check(config.save(orphan) == OK, "Wrote an unshipped icon sidecar")
	check(not updater.validate_staged_manifest(manifest, installed, true).ok, "Recovery rejects a sidecar for an unshipped icon")
	check(DirAccess.remove_absolute(orphan) == OK, "Removed the unshipped icon sidecar")
	var extra := installed.path_join("unexpected.gd")
	check(updater._write_bytes(extra, "extends Node\n".to_utf8_buffer()), "Wrote an unexpected script")
	check(not updater.validate_staged_manifest(manifest, installed, true).ok, "Recovery rejects an unexpected script")
	check(DirAccess.remove_absolute(extra) == OK, "Removed the unexpected script")
	check(updater._write_bytes(installed.path_join(ICON), "<bad/>".to_utf8_buffer()), "Changed the shipped icon without changing its size")
	check(not updater.validate_staged_manifest(manifest, installed, true).ok, "Recovery still checks the icon hash")
	check(updater._write_bytes(installed.path_join(ICON), "<svg/>".to_utf8_buffer()), "Restored the shipped icon")

	var transaction := {
		"id": "fixture", "target_version": "0.5.1", "target_manifest": manifest,
		"plugin_root_absolute": Updater._canonical_absolute(installed),
	}
	check(updater._write_json(updates.path_join("installation-transaction.json"), transaction), "Wrote the pending transaction")
	check(updater.recover_incomplete_transaction().status == "completed", "Startup completes the update with the generated sidecar present")
	check(FileAccess.file_exists(sidecar), "Startup keeps the generated sidecar")
	check(FileAccess.file_exists(updates.path_join("completed-fixture.json")), "Startup records the completed transaction")
	updater._remove_tree_scoped(fixture, FIXTURE_BASE)
	updater.free()
	print("Update recovery: %d failures" % failures)
	quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
