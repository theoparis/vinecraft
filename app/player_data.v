module app

import vinecraft.blocks
import vinecraft.gameplay
import vinecraft.storage

pub fn initial_inventory(reg &blocks.Registry, saved ?storage.PlayerData) (gameplay.Inventory, int) {
	defaults := ['grass_block', 'dirt', 'stone', 'cobblestone', 'oak_planks', 'oak_log', 'glass',
		'torch', 'sand']!
	mut inv := gameplay.Inventory{}
	mut selected := 0
	if pd := saved {
		if pd.inventory.len > 0 {
			limit := if pd.inventory.len < gameplay.total_slots {
				pd.inventory.len
			} else {
				gameplay.total_slots
			}
			for i in 0 .. limit {
				slot := pd.inventory[i]
				if slot.block != '' && slot.count > 0 {
					id := reg.find(slot.block)
					if id != 0 {
						inv.set_slot(i, id, slot.count)
					}
				}
			}
		} else if pd.hotbar.len == 9 {
			for i, slot in pd.hotbar {
				if slot.block != '' {
					id := reg.find(slot.block)
					if id != 0 {
						count := if slot.count > 0 { slot.count } else { 1 }
						inv.set_slot(i, id, count)
					}
				}
			}
		}
		selected = if pd.selected < 0 {
			0
		} else if pd.selected > 8 {
			8
		} else {
			pd.selected
		}
	} else {
		for i, block in defaults {
			id := reg.find(block)
			if id != 0 {
				inv.set_slot(i, id, 64)
			}
		}
	}
	return inv, selected
}

pub fn saved_player(player gameplay.Player, inv gameplay.Inventory, selected int, health f32, reg &blocks.Registry) storage.PlayerData {
	mut data := storage.PlayerData{
		pos:       [player.pos.x, player.pos.y, player.pos.z]!
		yaw:       player.yaw * 57.29578
		pitch:     player.pitch * 57.29578
		flying:    player.flying
		selected:  selected
		health:    health
		hotbar:    []storage.InventorySlot{cap: gameplay.hotbar_slots}
		inventory: []storage.InventorySlot{cap: gameplay.total_slots}
	}
	for i in 0 .. gameplay.total_slots {
		s := inv.slots[i]
		slot := storage.InventorySlot{
			block: if !s.empty() { reg.info(s.id).name } else { '' }
			count: if !s.empty() { s.count } else { 0 }
		}
		data.inventory << slot
		if i < gameplay.hotbar_slots {
			data.hotbar << slot
		}
	}
	return data
}
