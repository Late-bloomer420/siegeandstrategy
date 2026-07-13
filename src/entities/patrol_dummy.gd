class_name PatrolDummy
extends SiegeEntity

## Test-Attrappe fuer das Intel-System: patrouilliert zwischen zwei Punkten,
## damit sich Live-/Ghost-Uebergaenge im TacticalIntelHub beobachten lassen.
## Kein echter Agent - keine eigene Entscheidungsschleife.

@export var unit_class: GameEnums.UnitClass = GameEnums.UnitClass.INFANTRY
@export var patrol_distance: float = 20.0
@export var patrol_speed: float = 4.0
@export var carried_stone: int = 30

var _traveled: float = 0.0
var _direction: float = 1.0

func _ready() -> void:
	super._ready()
	inventory.add_item(GameEnums.ItemType.STONE, carried_stone)

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		_interpolate_network_position(delta)
		return
	if not stats.is_alive():
		LootContainer.spawn_from(self)
		queue_free()
		return
	var step: float = patrol_speed * delta * _direction
	position.x += step
	_traveled += absf(step)
	if _traveled >= patrol_distance:
		_traveled = 0.0
		_direction *= -1.0
