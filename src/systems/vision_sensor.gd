class_name VisionSensor
extends RefCounted

## Wiederverwendbare "On-Sight"-Sensorik: Distanz + Sichtlinienpruefung per
## Raycast. Von NPC und Outpost genutzt, damit Sichtkontakte nur dann an den
## TacticalIntelHub gemeldet werden, wenn wirklich freie Sicht besteht -
## eine Mauer zwischen Beobachter und Ziel blockiert die Meldung.

const EYE_HEIGHT: float = 1.5
const STRUCTURE_COLLISION_MASK: int = 1

static func can_see(world: World3D, from_position: Vector3, to_position: Vector3) -> bool:
	if world == null:
		return true
	var from: Vector3 = from_position + Vector3(0, EYE_HEIGHT, 0)
	var to: Vector3 = to_position + Vector3(0, EYE_HEIGHT, 0)
	var query := PhysicsRayQueryParameters3D.create(from, to, STRUCTURE_COLLISION_MASK)
	var result: Dictionary = world.direct_space_state.intersect_ray(query)
	return result.is_empty()

## Scannt alle registrierten Entities auf feindliche, klassifizierte Einheiten
## (alles mit einem "unit_class"-Feld) in Reichweite und mit freier Sicht,
## und meldet Treffer an den TacticalIntelHub. Tick-basiert aufzurufen,
## nicht pro Frame.
static func scan_and_report(observer: SiegeEntity, vision_range: float) -> void:
	TacticalIntelHub.report_visibility(observer.global_position, vision_range, observer.faction)
	var world: World3D = observer.get_world_3d()
	for id in GameState.get_all_entity_ids():
		var entity: Variant = GameState.get_entity(id)
		if entity == observer or entity == null:
			continue
		if not ("unit_class" in entity):
			continue
		if not GameEnums.is_hostile(entity.faction, observer.faction):
			continue
		if observer.global_position.distance_to(entity.global_position) > vision_range:
			continue
		if can_see(world, observer.global_position, entity.global_position):
			TacticalIntelHub.report_sighting(entity, observer.faction)
