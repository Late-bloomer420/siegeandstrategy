class_name CombatStats
extends Resource

@export var max_health: float = 100.0
@export var current_health: float = 100.0
@export var attack_power: float = 10.0
@export var defense: float = 0.0
@export var move_speed: float = 3.0
@export var attack_range: float = 1.5
@export var weapon_type: GameEnums.WeaponType = GameEnums.WeaponType.MELEE
@export var armor_type: GameEnums.ArmorType = GameEnums.ArmorType.LIGHT
@export_range(0.0, 1.0) var crossbow_armor_penetration: float = 0.7
@export var spear_cavalry_damage_multiplier: float = 2.5

## Langfristig durch TrainingGround steigerbar (siehe GameEnums.Role.TRAINEE).
@export var strength: float = 10.0

func take_damage(amount: float, attacker_stats: CombatStats = null, target_unit_class: GameEnums.UnitClass = GameEnums.UnitClass.INFANTRY) -> void:
	var incoming_damage := amount
	if attacker_stats and attacker_stats.weapon_type == GameEnums.WeaponType.SPEAR and target_unit_class == GameEnums.UnitClass.CAVALRY:
		incoming_damage *= maxf(1.0, attacker_stats.spear_cavalry_damage_multiplier)
	var effective_defense := defense
	if attacker_stats and attacker_stats.weapon_type == GameEnums.WeaponType.CROSSBOW:
		if armor_type == GameEnums.ArmorType.HEAVY or target_unit_class == GameEnums.UnitClass.CAVALRY:
			effective_defense *= 1.0 - clampf(attacker_stats.crossbow_armor_penetration, 0.0, 1.0)
	current_health = max(0.0, current_health - max(0.0, incoming_damage - effective_defense))

func heal(amount: float) -> void:
	current_health = min(max_health, current_health + amount)

func is_alive() -> bool:
	return current_health > 0.0
