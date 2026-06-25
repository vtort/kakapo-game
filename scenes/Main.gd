## Main.gd — Root scene coordinator
extends Node2D

func _ready():
	# HUD is a CanvasLayer child, GameWorld is inside SubViewport
	# Everything wired via signals to Sim autoload
	pass

func _input(event):
	# ESC to deselect (also handled in HUD, but just in case)
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
