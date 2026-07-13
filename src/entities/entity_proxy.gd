class_name EntityProxy
extends SiegeEntity

## Clientseitiger Stellvertreter fuer serverseitig dynamisch gespawnte
## Entities (Loot, kuenftig Projektile/temporaere Effekte). Enthaelt
## BEWUSST keine Gameplay-/KI-Logik - nur Positions-Interpolation und eine
## rein visuelle Darstellung je nach entity_type. So kann auf dem Client
## prinzipbedingt nie KI-Logik fuer dynamische Entities laufen, selbst wenn
## die echte Server-Szene spaeter mehr Verhalten bekommt.
##
## Neue dynamische Entity-Typen brauchen hier nur einen weiteren Zweig in
## _build_visual(), keine Kopie ihrer Serverlogik.

var entity_type: String = ""

@onready var _mesh_instance: MeshInstance3D = $MeshInstance3D

func _ready() -> void:
	super._ready()
	_build_visual()

func _process(delta: float) -> void:
	_interpolate_network_position(delta)

func _build_visual() -> void:
	match entity_type:
		"loot_container":
			var mesh := BoxMesh.new()
			mesh.size = Vector3(0.5, 0.35, 0.5)
			_mesh_instance.mesh = mesh
			_mesh_instance.position = Vector3(0, 0.175, 0)
			var material := StandardMaterial3D.new()
			material.albedo_color = Color(0.45, 0.3, 0.12, 1)
			_mesh_instance.material_override = material
		_:
			var mesh := BoxMesh.new()
			mesh.size = Vector3(0.4, 0.4, 0.4)
			_mesh_instance.mesh = mesh
