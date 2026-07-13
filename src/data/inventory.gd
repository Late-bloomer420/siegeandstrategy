class_name Inventory
extends Resource

@export var max_slots: int = 10
@export var slots: Array[InventoryItemStack] = []

func add_item(item_type: GameEnums.ItemType, amount: int) -> int:
	var remaining := amount
	for stack in slots:
		if stack.item_type == item_type and not stack.is_full():
			var added: int = min(stack.space_left(), remaining)
			stack.quantity += added
			remaining -= added
			if remaining <= 0:
				return amount
	while remaining > 0 and slots.size() < max_slots:
		var new_stack := InventoryItemStack.new()
		new_stack.item_type = item_type
		var added: int = min(new_stack.max_stack, remaining)
		new_stack.quantity = added
		slots.append(new_stack)
		remaining -= added
	return amount - remaining

func remove_item(item_type: GameEnums.ItemType, amount: int) -> int:
	var remaining := amount
	for i in range(slots.size() - 1, -1, -1):
		var stack: InventoryItemStack = slots[i]
		if stack.item_type == item_type:
			var removed: int = min(stack.quantity, remaining)
			stack.quantity -= removed
			remaining -= removed
			if stack.quantity <= 0:
				slots.remove_at(i)
			if remaining <= 0:
				break
	return amount - remaining

func get_total_amount(item_type: GameEnums.ItemType) -> int:
	var total := 0
	for stack in slots:
		if stack.item_type == item_type:
			total += stack.quantity
	return total

func available_space_for(item_type: GameEnums.ItemType) -> int:
	var total := 0
	for stack in slots:
		if stack.item_type == item_type:
			total += stack.space_left()
	var empty_slots: int = max(0, max_slots - slots.size())
	if empty_slots > 0:
		var probe := InventoryItemStack.new()
		total += empty_slots * probe.max_stack
	return total

func can_fit(item_type: GameEnums.ItemType, amount: int) -> bool:
	return amount <= 0 or available_space_for(item_type) >= amount

## Kompakte Uebertragungsform fuer CommandBridge.request_entity_details:
## item_type (int) -> Gesamtmenge, statt roher Slot-Liste. Reicht fuer jede
## UI-Anzeige und ist unabhaengig davon, wie viele Stacks intern existieren.
func to_snapshot() -> Dictionary:
	var totals := {}
	for stack in slots:
		totals[stack.item_type] = totals.get(stack.item_type, 0) + stack.quantity
	return totals

func replace_from_snapshot(snapshot: Dictionary) -> void:
	slots.clear()
	for item_type in snapshot.keys():
		var remaining: int = int(snapshot[item_type])
		while remaining > 0 and slots.size() < max_slots:
			var new_stack := InventoryItemStack.new()
			new_stack.item_type = int(item_type)
			var added: int = min(new_stack.max_stack, remaining)
			new_stack.quantity = added
			slots.append(new_stack)
			remaining -= added
