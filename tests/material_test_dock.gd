extends "res://addons/GDDraw/gddraw_dock.gd"

func _ready() -> void:
	super._ready()
	preload("res://tests/material_fixtures.gd").install(_material_panel)
