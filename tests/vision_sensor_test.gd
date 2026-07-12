extends Node3D

## Eigenstaendiger Regressionstest fuer VisionSensor.can_see(): eine Mauer
## zwischen Beobachter und Ziel muss die Sichtlinie blockieren, ein freies
## Ziel ohne Hindernis muss sichtbar bleiben. Aufruf:
## godot --headless --path <projekt> tests/vision_sensor_test.tscn

@onready var _observer: Node3D = $Observer
@onready var _hostile_behind_wall: Node3D = $HostileBehindWall
@onready var _hostile_visible: Node3D = $HostileVisible

func _ready() -> void:
	# Physik-Server braucht mindestens einen Tick, bis neu hinzugefuegte
	# StaticBody3D-Collider im Broadphase-Raycast beruecksichtigt werden.
	await get_tree().physics_frame
	await get_tree().physics_frame

	var world := get_world_3d()
	var occluded := VisionSensor.can_see(world, _observer.global_position, _hostile_behind_wall.global_position)
	var visible_clear := VisionSensor.can_see(world, _observer.global_position, _hostile_visible.global_position)

	print("[vision-test] Sicht auf verdeckten Feind (erwartet false): %s" % occluded)
	print("[vision-test] Sicht auf freien Feind (erwartet true): %s" % visible_clear)

	if occluded == false and visible_clear == true:
		print("[vision-test] RESULT: PASS")
	else:
		print("[vision-test] RESULT: FAIL")

	get_tree().quit()
