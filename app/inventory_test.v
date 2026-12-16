module app

import vinecraft.blocks

fn test_creative_catalog_and_search() {
	reg := blocks.new_registry()
	cat := build_creative_catalog(reg)
	assert cat.all.len > 100
	assert cat.tabs[tab_building].items.len > 0
	assert cat.tabs[tab_colored].items.len > 0
	assert cat.tabs[tab_natural].items.len > 0
	assert cat.tabs[tab_functional].items.len > 0

	oak := cat.filtered_items(tab_search, 'oak', reg)
	assert oak.len > 0
	for id in oak {
		info := reg.info(id)
		assert info.display.to_lower().contains('oak') || info.name.to_lower().contains('oak')
	}
}

fn test_creative_inventory_ui_clicks_and_tabs() {
	reg := blocks.new_registry()
	cat := build_creative_catalog(reg)
	mut g := &Game{
		registry: reg
		screen:   .inventory
	}
	g.player_state.game_mode = .creative
	mut ui_state := InventoryUiState{}
	w := f32(640)
	h := f32(360)
	px, py := creative_panel_pos(w, h)

	// Left-click first item in Building Blocks picks up a stack of 64.
	first_id := cat.tabs[tab_building].items[0]
	ui_state.handle_click(mut g, &cat, w, h, px + 10, py + 20, false, false)
	assert g.inventory.cursor.id == first_id
	assert g.inventory.cursor.count == 64

	// Left-click hotbar slot 0 places it there.
	ui_state.handle_click(mut g, &cat, w, h, px + 10, py + 115, false, false)
	assert g.inventory.cursor.empty()
	assert g.inventory.slots[0].id == first_id
	assert g.inventory.slots[0].count == 64

	// Right-click hotbar slot 0 splits stack in half (32 in cursor, 32 in slot).
	ui_state.handle_click(mut g, &cat, w, h, px + 10, py + 115, true, false)
	assert g.inventory.cursor.count == 32
	assert g.inventory.slots[0].count == 32

	// Switch to Survival Inventory tab (bottom col 6).
	tx, ty := creative_tab_pos(px, py, cat.tabs[tab_survival_inv])
	ui_state.handle_click(mut g, &cat, w, h, tx + 10, ty + 10, false, false)
	assert ui_state.active_tab == tab_survival_inv

	// Click Delete Item slot clears cursor, Shift+Click clears all slots.
	ui_state.handle_click(mut g, &cat, w, h, px + 176, py + 115, false, false)
	assert g.inventory.cursor.empty()
	assert g.inventory.slots[0].count == 32
	ui_state.handle_click(mut g, &cat, w, h, px + 176, py + 115, false, true)
	assert g.inventory.slots[0].empty()
}

fn test_survival_inventory_ui_crafting_and_quickmove() {
	reg := blocks.new_registry()
	cat := build_creative_catalog(reg)
	oak_log := reg.find('oak_log')
	oak_planks := reg.find('oak_planks')
	assert oak_log != 0 && oak_planks != 0

	mut g := &Game{
		registry: reg
		screen:   .inventory
	}
	g.set_game_mode(.survival)
	g.inventory.set_slot(0, oak_log, 2)
	mut ui_state := InventoryUiState{}
	w := f32(640)
	h := f32(360)
	px, py := survival_panel_pos(w, h)

	// Shift-click hotbar slot 0 quick-moves to main inventory slot 9.
	ui_state.handle_click(mut g, &cat, w, h, px + 10, py + 145, false, true)
	assert g.inventory.slots[0].empty()
	assert g.inventory.slots[9].id == oak_log && g.inventory.slots[9].count == 2

	// Pick up from slot 9 and right-click place 1 into crafting grid slot 0.
	ui_state.handle_click(mut g, &cat, w, h, px + 10, py + 87, false, false)
	assert g.inventory.cursor.id == oak_log && g.inventory.cursor.count == 2
	ui_state.handle_click(mut g, &cat, w, h, px + 100, py + 20, true, false)
	assert g.inventory.craft[0].id == oak_log && g.inventory.craft[0].count == 1
	assert g.inventory.cursor.count == 1

	// Return leftover cursor to slot 0, verify craft result is 4 oak_planks, take it!
	ui_state.handle_click(mut g, &cat, w, h, px + 10, py + 145, false, false)
	assert g.inventory.cursor.empty()
	out := g.inventory.craft_result(reg)
	assert out.id == oak_planks && out.count == 4
	ui_state.handle_click(mut g, &cat, w, h, px + 158, py + 32, false, true)
	assert g.inventory.craft[0].empty()
	assert g.inventory.slots[1].id == oak_planks && g.inventory.slots[1].count == 4
}
