extends Node3D

func _ready() -> void:
	NetworkManager.host_game()
	print("=== Siege & Strategy Online - Dev Sandbox ===")
	print("Registrierte Entities: %d" % GameState.get_entity_count())
	for id in GameState.get_all_entity_ids():
		var entity: SiegeEntity = GameState.get_entity(id)
		print(" - [%d] %s (Fraktion: %s)" % [id, entity.name, GameEnums.Faction.keys()[entity.faction]])
