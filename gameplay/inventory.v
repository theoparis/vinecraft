module gameplay

import vinecraft.blocks

pub const max_stack_size = 64
pub const hotbar_slots = 9
pub const main_slots = 27
pub const total_slots = 36

pub struct ItemStack {
pub mut:
	id    blocks.BlockId
	count int
}

pub fn (s ItemStack) empty() bool {
	return s.id == 0 || s.count <= 0
}

pub struct Inventory {
pub mut:
	slots   [36]ItemStack
	armor   [4]ItemStack
	offhand ItemStack
	craft   [4]ItemStack
	cursor  ItemStack
}

pub fn (inv &Inventory) hotbar_id(slot int) blocks.BlockId {
	if slot < 0 || slot >= hotbar_slots {
		return 0
	}
	s := inv.slots[slot]
	return if s.empty() { blocks.BlockId(0) } else { s.id }
}

pub fn (inv &Inventory) hotbar_stack(slot int) ItemStack {
	if slot < 0 || slot >= hotbar_slots {
		return ItemStack{}
	}
	s := inv.slots[slot]
	return if s.empty() { ItemStack{} } else { s }
}

pub fn (mut inv Inventory) set_slot(slot int, id blocks.BlockId, count int) {
	if slot < 0 || slot >= total_slots {
		return
	}
	if id == 0 || count <= 0 {
		inv.slots[slot] = ItemStack{}
		return
	}
	c := if count > max_stack_size { max_stack_size } else { count }
	inv.slots[slot] = ItemStack{
		id:    id
		count: c
	}
}

fn (mut inv Inventory) add_to_range(id blocks.BlockId, count int, start int, end int) int {
	if id == 0 || count <= 0 {
		return 0
	}
	mut rem := count
	for i in start .. end {
		if !inv.slots[i].empty() && inv.slots[i].id == id && inv.slots[i].count < max_stack_size {
			space := max_stack_size - inv.slots[i].count
			add := if rem < space { rem } else { space }
			inv.slots[i].count += add
			rem -= add
			if rem == 0 {
				return 0
			}
		}
	}
	for i in start .. end {
		if inv.slots[i].empty() {
			add := if rem < max_stack_size { rem } else { max_stack_size }
			inv.slots[i] = ItemStack{
				id:    id
				count: add
			}
			rem -= add
			if rem == 0 {
				return 0
			}
		}
	}
	return rem
}

pub fn (mut inv Inventory) add_item(id blocks.BlockId, count int) int {
	if id == 0 || count <= 0 {
		return 0
	}
	mut rem := count
	// Merge into matching stacks in 0..9 then 9..36
	for i in 0 .. hotbar_slots {
		if !inv.slots[i].empty() && inv.slots[i].id == id && inv.slots[i].count < max_stack_size {
			space := max_stack_size - inv.slots[i].count
			add := if rem < space { rem } else { space }
			inv.slots[i].count += add
			rem -= add
			if rem == 0 {
				return 0
			}
		}
	}
	for i in hotbar_slots .. total_slots {
		if !inv.slots[i].empty() && inv.slots[i].id == id && inv.slots[i].count < max_stack_size {
			space := max_stack_size - inv.slots[i].count
			add := if rem < space { rem } else { space }
			inv.slots[i].count += add
			rem -= add
			if rem == 0 {
				return 0
			}
		}
	}
	// Fill empty slots in 0..9 then 9..36
	for i in 0 .. hotbar_slots {
		if inv.slots[i].empty() {
			add := if rem < max_stack_size { rem } else { max_stack_size }
			inv.slots[i] = ItemStack{
				id:    id
				count: add
			}
			rem -= add
			if rem == 0 {
				return 0
			}
		}
	}
	for i in hotbar_slots .. total_slots {
		if inv.slots[i].empty() {
			add := if rem < max_stack_size { rem } else { max_stack_size }
			inv.slots[i] = ItemStack{
				id:    id
				count: add
			}
			rem -= add
			if rem == 0 {
				return 0
			}
		}
	}
	return rem
}

pub fn (mut inv Inventory) consume_slot(slot int, count int) bool {
	if slot < 0 || slot >= total_slots || count <= 0 {
		return false
	}
	if inv.slots[slot].empty() || inv.slots[slot].count < count {
		return false
	}
	inv.slots[slot].count -= count
	if inv.slots[slot].count <= 0 {
		inv.slots[slot] = ItemStack{}
	}
	return true
}

pub fn (mut inv Inventory) click_slot(slot int, right bool, shift bool) {
	if slot < 0 || slot >= total_slots {
		return
	}
	if shift {
		if inv.slots[slot].empty() {
			return
		}
		s := inv.slots[slot]
		rem := if slot < hotbar_slots {
			inv.add_to_range(s.id, s.count, hotbar_slots, total_slots)
		} else {
			inv.add_to_range(s.id, s.count, 0, hotbar_slots)
		}
		if rem <= 0 {
			inv.slots[slot] = ItemStack{}
		} else {
			inv.slots[slot].count = rem
		}
		return
	}
	inv.click_aux_slot(mut inv.slots[slot], right, false)
}

pub fn (mut inv Inventory) click_aux_slot(mut target ItemStack, right bool, shift bool) {
	if shift {
		if target.empty() {
			return
		}
		rem := inv.add_item(target.id, target.count)
		if rem <= 0 {
			target = ItemStack{}
		} else {
			target.count = rem
		}
		return
	}
	if inv.cursor.empty() {
		if target.empty() {
			return
		}
		if right {
			take := (target.count + 1) / 2
			inv.cursor = ItemStack{
				id:    target.id
				count: take
			}
			target.count -= take
			if target.count <= 0 {
				target = ItemStack{}
			}
		} else {
			inv.cursor = target
			target = ItemStack{}
		}
		return
	}
	if target.empty() {
		if right {
			target = ItemStack{
				id:    inv.cursor.id
				count: 1
			}
			inv.cursor.count--
			if inv.cursor.count <= 0 {
				inv.cursor = ItemStack{}
			}
		} else {
			target = inv.cursor
			inv.cursor = ItemStack{}
		}
		return
	}
	if target.id == inv.cursor.id {
		if target.count >= max_stack_size {
			return
		}
		if right {
			target.count++
			inv.cursor.count--
			if inv.cursor.count <= 0 {
				inv.cursor = ItemStack{}
			}
		} else {
			space := max_stack_size - target.count
			add := if inv.cursor.count < space { inv.cursor.count } else { space }
			target.count += add
			inv.cursor.count -= add
			if inv.cursor.count <= 0 {
				inv.cursor = ItemStack{}
			}
		}
		return
	}
	// Different items: swap
	tmp := target
	target = inv.cursor
	inv.cursor = tmp
}

pub fn (mut inv Inventory) click_creative_item(id blocks.BlockId, right bool, shift bool) {
	if id == 0 {
		return
	}
	if shift {
		inv.add_item(id, max_stack_size)
		return
	}
	if inv.cursor.empty() {
		inv.cursor = ItemStack{
			id:    id
			count: if right { 1 } else { max_stack_size }
		}
	} else if inv.cursor.id == id {
		if !right && inv.cursor.count < max_stack_size {
			inv.cursor.count++
		} else {
			inv.cursor = ItemStack{}
		}
	} else {
		inv.cursor = ItemStack{}
	}
}

pub fn (mut inv Inventory) swap_with_hotbar(slot int, hotbar_idx int) {
	if slot < 0 || slot >= total_slots || hotbar_idx < 0 || hotbar_idx >= hotbar_slots {
		return
	}
	if slot == hotbar_idx {
		return
	}
	tmp := inv.slots[slot]
	inv.slots[slot] = inv.slots[hotbar_idx]
	inv.slots[hotbar_idx] = tmp
}

pub fn (mut inv Inventory) swap_aux_with_hotbar(mut target ItemStack, hotbar_idx int) {
	if hotbar_idx < 0 || hotbar_idx >= hotbar_slots {
		return
	}
	tmp := target
	target = inv.slots[hotbar_idx]
	inv.slots[hotbar_idx] = tmp
}

pub fn (mut inv Inventory) clear_all() {
	for i in 0 .. total_slots {
		inv.slots[i] = ItemStack{}
	}
	for i in 0 .. 4 {
		inv.armor[i] = ItemStack{}
		inv.craft[i] = ItemStack{}
	}
	inv.offhand = ItemStack{}
	inv.cursor = ItemStack{}
}

pub fn (mut inv Inventory) return_transient_items() {
	if !inv.cursor.empty() {
		inv.add_item(inv.cursor.id, inv.cursor.count)
		inv.cursor = ItemStack{}
	}
	for i in 0 .. 4 {
		if !inv.craft[i].empty() {
			inv.add_item(inv.craft[i].id, inv.craft[i].count)
			inv.craft[i] = ItemStack{}
		}
	}
}

fn (inv &Inventory) craft_names(reg &blocks.Registry) ([4]string, int) {
	mut names := [4]string{}
	mut non_empty := 0
	for i in 0 .. 4 {
		if !inv.craft[i].empty() {
			names[i] = reg.info(inv.craft[i].id).name.trim_string_left('minecraft:')
			non_empty++
		}
	}
	return names, non_empty
}

pub fn (inv &Inventory) craft_result(reg &blocks.Registry) ItemStack {
	names, non_empty := inv.craft_names(reg)
	if non_empty == 0 {
		return ItemStack{}
	}
	if non_empty == 1 {
		for n in names {
			if n != '' && n.ends_with('_log') {
				wood := n.trim_string_right('_log')
				if wood in ['oak', 'spruce', 'birch', 'jungle', 'acacia', 'dark_oak'] {
					out_id := reg.find('minecraft:${wood}_planks')
					if out_id != 0 {
						return ItemStack{
							id:    out_id
							count: 4
						}
					}
				}
			}
		}
		return ItemStack{}
	}
	if non_empty == 4 {
		// 2x2 same item recipes
		if names[0] == names[1] && names[1] == names[2] && names[2] == names[3] {
			n := names[0]
			if n.ends_with('_planks') {
				out_id := reg.find('minecraft:crafting_table')
				if out_id != 0 {
					return ItemStack{
						id:    out_id
						count: 1
					}
				}
			} else if n == 'sand' {
				out_id := reg.find('minecraft:sandstone')
				if out_id != 0 {
					return ItemStack{
						id:    out_id
						count: 1
					}
				}
			} else if n == 'red_sand' {
				out_id := reg.find('minecraft:red_sandstone')
				if out_id != 0 {
					return ItemStack{
						id:    out_id
						count: 1
					}
				}
			} else if n == 'stone' {
				out_id := reg.find('minecraft:stone_bricks')
				if out_id != 0 {
					return ItemStack{
						id:    out_id
						count: 4
					}
				}
			}
		}
		// 2 dirt + 2 gravel checkerboard -> 4x coarse_dirt
		if (names[0] == 'dirt' && names[3] == 'dirt' && names[1] == 'gravel' && names[2] == 'gravel')
			|| (names[0] == 'gravel' && names[3] == 'gravel' && names[1] == 'dirt'
				&& names[2] == 'dirt') {
			out_id := reg.find('minecraft:coarse_dirt')
			if out_id != 0 {
				return ItemStack{
					id:    out_id
					count: 4
				}
			}
		}
	}
	return ItemStack{}
}

pub fn (mut inv Inventory) take_craft_result(reg &blocks.Registry, shift bool) {
	if shift {
		for {
			res := inv.craft_result(reg)
			if res.empty() {
				break
			}
			rem := inv.add_item(res.id, res.count)
			if rem == res.count {
				break
			}
			for i in 0 .. 4 {
				if !inv.craft[i].empty() {
					inv.craft[i].count--
					if inv.craft[i].count <= 0 {
						inv.craft[i] = ItemStack{}
					}
				}
			}
			if rem > 0 {
				break
			}
		}
		return
	}
	res := inv.craft_result(reg)
	if res.empty() {
		return
	}
	if inv.cursor.empty() {
		inv.cursor = res
	} else if inv.cursor.id == res.id && inv.cursor.count + res.count <= max_stack_size {
		inv.cursor.count += res.count
	} else {
		return
	}
	for i in 0 .. 4 {
		if !inv.craft[i].empty() {
			inv.craft[i].count--
			if inv.craft[i].count <= 0 {
				inv.craft[i] = ItemStack{}
			}
		}
	}
}
