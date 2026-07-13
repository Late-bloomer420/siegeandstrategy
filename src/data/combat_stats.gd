class_name CombatStats
extends Resource

@export var max_health: float = 100.0
@export var current_health: float = 100.0
@export var attack_power: float = 10.0
@export var defense: float = 0.0
@export var move_speed: float = 3.0
@export var attack_range: float = 1.5

## Langfristig durch TrainingGround steigerbar (siehe GameEnums.Role.TRAINEE).
@export var strength: float = 10.0

func take_damage(amount: float) -> void:
	current_health = max(0.0, current_health - max(0.0, amount - defense))

func heal(amount: float) -> void:
	current_health = min(max_health, current_health + amount)

func is_alive() -> bool:
	return current_health > 0.0
