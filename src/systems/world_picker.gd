class_name WorldPicker
extends RefCounted

## Client-Utility: Raycast von einer Camera3D gegen die PickArea (Layer 2,
## siehe SiegeEntity._setup_pick_area) einer Einheit/eines Containers,
## um sicher an dessen network_id zu kommen. Reine Client-Interaktion -
## fuehrt keine Zustandsaenderung aus, nur Lesezugriff auf die Szene.

const PICKABLE_MASK: int = SiegeEntity.PICKABLE_LAYER
const MAX_DISTANCE: float = 1000.0

## Gibt die network_id der getroffenen Entity zurueck, oder -1 bei Fehlschlag.
static func pick_network_id(camera: Camera3D, screen_position: Vector2) -> int:
	if camera == null:
		return -1
	var world := camera.get_world_3d()
	if world == null:
		return -1
	var from := camera.project_ray_origin(screen_position)
	var to := from + camera.project_ray_normal(screen_position) * MAX_DISTANCE
	var query := PhysicsRayQueryParameters3D.create(from, to, PICKABLE_MASK)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var result := world.direct_space_state.intersect_ray(query)
	if result.is_empty():
		return -1
	var collider: Object = result.get("collider")
	if collider == null:
		return -1
	var entity := (collider as Node).get_parent()
	if entity == null or not ("entity_id" in entity):
		return -1
	return entity.entity_id
