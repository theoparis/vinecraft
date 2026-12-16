module app

import math
import vinecraft.blocks
import vinecraft.gameplay
import vinecraft.models
import vinecraft.render

pub const creative_panel_w = f32(195)
pub const creative_panel_h = f32(136)
pub const survival_panel_w = f32(176)
pub const survival_panel_h = f32(166)

pub const tab_building = 0
pub const tab_colored = 1
pub const tab_natural = 2
pub const tab_functional = 3
pub const tab_search = 4
pub const tab_survival_inv = 5
pub const creative_tab_count = 6

pub struct CreativeTabDef {
pub:
	title      string
	top        bool
	col        int
	icon_block blocks.BlockId
	is_search  bool
	is_inv     bool
	items      []blocks.BlockId
}

pub struct CreativeCatalog {
pub mut:
	tabs [6]CreativeTabDef
	all  []blocks.BlockId
}

pub struct InventoryUiState {
pub mut:
	active_tab        int
	scroll            int
	dragging_scroll   bool
	search_query      string
	gamemode_switcher bool
	switcher_index    int
}

pub fn creative_blocks(reg &blocks.Registry) []blocks.BlockId {
	mut out := []blocks.BlockId{}
	for d in blocks.builtin_defs() {
		if d.kind != .air && d.creative {
			id := reg.find(d.name)
			if id != 0 {
				out << id
			}
		}
	}
	return out
}

fn classify_creative_tab(d blocks.BlockDef) int {
	n := d.name
	if n.ends_with('_wool') || n.ends_with('_concrete') || n == 'glass' {
		return tab_colored
	}
	if n in ['crafting_table', 'bookshelf', 'torch', 'glowstone', 'tnt', 'sponge', 'bedrock']
		|| n.ends_with('_block') && n != 'grass_block' {
		return tab_functional
	}
	if d.kind in [.cross, .cactus, .grass] || n.ends_with('_leaves') || n.ends_with('_ore')
		|| n in ['dirt', 'coarse_dirt', 'sand', 'red_sand', 'gravel', 'clay', 'snow', 'ice',
			'packed_ice', 'pumpkin', 'hay_block'] {
		return tab_natural
	}
	return tab_building
}

pub fn build_creative_catalog(reg &blocks.Registry) CreativeCatalog {
	mut building := []blocks.BlockId{}
	mut colored := []blocks.BlockId{}
	mut natural := []blocks.BlockId{}
	mut functional := []blocks.BlockId{}
	mut all := []blocks.BlockId{}
	for d in blocks.builtin_defs() {
		if d.kind == .air || !d.creative {
			continue
		}
		id := reg.find(d.name)
		if id == 0 {
			continue
		}
		all << id
		match classify_creative_tab(d) {
			tab_colored { colored << id }
			tab_natural { natural << id }
			tab_functional { functional << id }
			else { building << id }
		}
	}
	return CreativeCatalog{
		all:  all
		tabs: [
			CreativeTabDef{
				title:      'Building Blocks'
				top:        true
				col:        0
				icon_block: reg.find('bricks')
				items:      building
			},
			CreativeTabDef{
				title:      'Colored Blocks'
				top:        true
				col:        1
				icon_block: reg.find('cyan_wool')
				items:      colored
			},
			CreativeTabDef{
				title:      'Natural Blocks'
				top:        true
				col:        2
				icon_block: reg.find('grass_block')
				items:      natural
			},
			CreativeTabDef{
				title:      'Functional Blocks'
				top:        true
				col:        3
				icon_block: reg.find('crafting_table')
				items:      functional
			},
			CreativeTabDef{
				title:      'Search Items'
				top:        true
				col:        6
				icon_block: reg.find('torch')
				is_search:  true
				items:      all
			},
			CreativeTabDef{
				title:      'Survival Inventory'
				top:        false
				col:        6
				icon_block: reg.find('oak_planks')
				is_inv:     true
			},
		]!
	}
}

pub fn (c &CreativeCatalog) filtered_items(tab int, query string, reg &blocks.Registry) []blocks.BlockId {
	if tab < 0 || tab >= creative_tab_count {
		return []blocks.BlockId{}
	}
	t := c.tabs[tab]
	if t.is_inv {
		return []blocks.BlockId{}
	}
	if !t.is_search || query.trim_space() == '' {
		return t.items
	}
	q := query.trim_space().to_lower()
	mut out := []blocks.BlockId{}
	for id in c.all {
		info := reg.info(id)
		if info.display.to_lower().contains(q) || info.name.to_lower().contains(q) {
			out << id
		}
	}
	return out
}

fn creative_panel_pos(ui_w f32, ui_h f32) (f32, f32) {
	return f32(math.floor((ui_w - creative_panel_w) / 2)), f32(math.floor((ui_h - creative_panel_h) / 2))
}

fn survival_panel_pos(ui_w f32, ui_h f32) (f32, f32) {
	return f32(math.floor((ui_w - survival_panel_w) / 2)), f32(math.floor((ui_h - survival_panel_h) / 2))
}

fn creative_tab_pos(px f32, py f32, tab CreativeTabDef) (f32, f32) {
	tx := px + f32(if tab.col == 6 { 169 } else { tab.col * 27 })
	ty := if tab.top { py - 28 } else { py + 132 }
	return tx, ty
}

fn creative_max_scroll(item_count int) int {
	rows := (item_count + 8) / 9
	return if rows > 5 { rows - 5 } else { 0 }
}

fn in_rect(x f32, y f32, rx f32, ry f32, rw f32, rh f32) bool {
	return x >= rx && x < rx + rw && y >= ry && y < ry + rh
}

enum InvHitKind {
	none
	tab
	catalog
	slot
	armor
	offhand
	craft
	craft_out
	delete_slot
	scrollbar
}

struct InvHit {
	kind  InvHitKind
	index int
	id    blocks.BlockId
	x     f32
	y     f32
}

fn hit_test_inventory(g &Game, state &InventoryUiState, catalog &CreativeCatalog, ui_w f32, ui_h f32, gx f32, gy f32) InvHit {
	if g.player_state.game_mode.has_creative_inventory() {
		px, py := creative_panel_pos(ui_w, ui_h)
		for i in 0 .. creative_tab_count {
			t := catalog.tabs[i]
			tx, ty := creative_tab_pos(px, py, t)
			hy := if t.top { ty } else { ty + 4 }
			if in_rect(gx, gy, tx, hy, 26, 28) {
				return InvHit{ kind: .tab, index: i, x: tx, y: ty }
			}
		}
		if state.active_tab == tab_survival_inv {
			armor_pos := [[f32(53), 5]!, [f32(53), 32]!, [f32(107), 5]!, [f32(107), 32]!]!
			for i, ap in armor_pos {
				sx := px + ap[0]
				sy := py + ap[1]
				if in_rect(gx, gy, sx, sy, 18, 18) {
					return InvHit{ kind: .armor, index: i, x: sx, y: sy }
				}
			}
			if in_rect(gx, gy, px + 34, py + 19, 18, 18) {
				return InvHit{ kind: .offhand, index: 0, x: px + 34, y: py + 19 }
			}
			for r in 0 .. 3 {
				for c in 0 .. 9 {
					sx := px + 8 + f32(c * 18)
					sy := py + 53 + f32(r * 18)
					if in_rect(gx, gy, sx, sy, 18, 18) {
						return InvHit{ kind: .slot, index: 9 + r * 9 + c, x: sx, y: sy }
					}
				}
			}
			for c in 0 .. 9 {
				sx := px + 8 + f32(c * 18)
				sy := py + 111
				if in_rect(gx, gy, sx, sy, 18, 18) {
					return InvHit{ kind: .slot, index: c, x: sx, y: sy }
				}
			}
			if in_rect(gx, gy, px + 172, py + 111, 18, 18) {
				return InvHit{ kind: .delete_slot, index: 0, x: px + 172, y: py + 111 }
			}
			return InvHit{}
		}
		items := catalog.filtered_items(state.active_tab, state.search_query, g.registry)
		max_sc := creative_max_scroll(items.len)
		sc := if state.scroll > max_sc {
			max_sc
		} else if state.scroll < 0 {
			0
		} else {
			state.scroll
		}
		for r in 0 .. 5 {
			for c in 0 .. 9 {
				sx := px + 8 + f32(c * 18)
				sy := py + 17 + f32(r * 18)
				if in_rect(gx, gy, sx, sy, 18, 18) {
					idx := (r + sc) * 9 + c
					id := if idx < items.len { items[idx] } else { blocks.BlockId(0) }
					return InvHit{ kind: .catalog, index: idx, id: id, x: sx, y: sy }
				}
			}
		}
		for c in 0 .. 9 {
			sx := px + 8 + f32(c * 18)
			sy := py + 111
			if in_rect(gx, gy, sx, sy, 18, 18) {
				return InvHit{ kind: .slot, index: c, x: sx, y: sy }
			}
		}
		if in_rect(gx, gy, px + 174, py + 17, 14, 114) {
			return InvHit{ kind: .scrollbar, index: 0, x: px + 175, y: py + 18 }
		}
		return InvHit{}
	}
	// Survival / Adventure inventory (176x166)
	px, py := survival_panel_pos(ui_w, ui_h)
	for i in 0 .. 4 {
		sx := px + 7
		sy := py + 7 + f32(i * 18)
		if in_rect(gx, gy, sx, sy, 18, 18) {
			return InvHit{ kind: .armor, index: i, x: sx, y: sy }
		}
	}
	if in_rect(gx, gy, px + 76, py + 61, 18, 18) {
		return InvHit{ kind: .offhand, index: 0, x: px + 76, y: py + 61 }
	}
	for r in 0 .. 2 {
		for c in 0 .. 2 {
			sx := px + 97 + f32(c * 18)
			sy := py + 17 + f32(r * 18)
			if in_rect(gx, gy, sx, sy, 18, 18) {
				return InvHit{ kind: .craft, index: r * 2 + c, x: sx, y: sy }
			}
		}
	}
	if in_rect(gx, gy, px + 153, py + 27, 18, 18) {
		return InvHit{ kind: .craft_out, index: 0, x: px + 153, y: py + 27 }
	}
	for r in 0 .. 3 {
		for c in 0 .. 9 {
			sx := px + 7 + f32(c * 18)
			sy := py + 83 + f32(r * 18)
			if in_rect(gx, gy, sx, sy, 18, 18) {
				return InvHit{ kind: .slot, index: 9 + r * 9 + c, x: sx, y: sy }
			}
		}
	}
	for c in 0 .. 9 {
		sx := px + 7 + f32(c * 18)
		sy := py + 141
		if in_rect(gx, gy, sx, sy, 18, 18) {
			return InvHit{ kind: .slot, index: c, x: sx, y: sy }
		}
	}
	return InvHit{}
}

pub fn (mut state InventoryUiState) update_scroll_from_mouse(g &Game, catalog &CreativeCatalog, ui_w f32, ui_h f32, gy f32) {
	if !g.player_state.game_mode.has_creative_inventory() || state.active_tab == tab_survival_inv {
		return
	}
	items := catalog.filtered_items(state.active_tab, state.search_query, g.registry)
	max_sc := creative_max_scroll(items.len)
	if max_sc <= 0 {
		state.scroll = 0
		return
	}
	_, py := creative_panel_pos(ui_w, ui_h)
	rel := (gy - (py + 18 + 7.5)) / 97.0
	clamped := math.max(0.0, math.min(1.0, f64(rel)))
	state.scroll = int(math.round(clamped * f64(max_sc)))
}

pub fn (mut state InventoryUiState) handle_click(mut g Game, catalog &CreativeCatalog, ui_w f32, ui_h f32, gx f32, gy f32, right bool, shift bool) {
	hit := hit_test_inventory(g, state, catalog, ui_w, ui_h, gx, gy)
	match hit.kind {
		.tab {
			if !right {
				state.active_tab = hit.index
				state.scroll = 0
				state.dragging_scroll = false
			}
		}
		.scrollbar {
			if !right {
				state.dragging_scroll = true
				state.update_scroll_from_mouse(g, catalog, ui_w, ui_h, gy)
			}
		}
		.catalog {
			if hit.id != 0 {
				before := g.inventory.slots
				g.inventory.click_creative_item(hit.id, right, shift)
				g.name_timer = 2
				if shift && g.network_client != unsafe { nil } {
					for i in 0 .. gameplay.total_slots {
						if g.inventory.slots[i] != before[i] {
							g.sync_network_creative_slot(player_container_slot(i), g.inventory.slots[i])
						}
					}
				}
			} else if !g.inventory.cursor.empty() {
				g.inventory.cursor = gameplay.ItemStack{}
			}
		}
		.slot {
			before := g.inventory.slots
			g.inventory.click_slot(hit.index, right, shift)
			if g.network_client != unsafe { nil } {
				ws := player_container_slot(hit.index)
				if g.player_state.game_mode.is_creative() {
					for i in 0 .. gameplay.total_slots {
						if g.inventory.slots[i] != before[i] {
							g.sync_network_creative_slot(player_container_slot(i), g.inventory.slots[i])
						}
					}
				} else {
					mut changed := []int{}
					for i in 0 .. gameplay.total_slots {
						if g.inventory.slots[i] != before[i] {
							changed << player_container_slot(i)
						}
					}
					mode := if shift { 1 } else { 0 }
					btn := if right { 1 } else { 0 }
					g.sync_network_container_click(ws, btn, mode, changed)
				}
			}
		}
		.armor {
			before := g.inventory.slots
			g.inventory.click_aux_slot(mut g.inventory.armor[hit.index], right, shift)
			if g.network_client != unsafe { nil } {
				ws := 5 + hit.index
				if g.player_state.game_mode.is_creative() {
					g.sync_network_creative_slot(ws, g.inventory.armor[hit.index])
					for i in 0 .. gameplay.total_slots {
						if g.inventory.slots[i] != before[i] {
							g.sync_network_creative_slot(player_container_slot(i), g.inventory.slots[i])
						}
					}
				} else {
					mut changed := [ws]
					for i in 0 .. gameplay.total_slots {
						if g.inventory.slots[i] != before[i] {
							changed << player_container_slot(i)
						}
					}
					g.sync_network_container_click(ws, if right { 1 } else { 0 }, if shift {
						1
					} else {
						0
					}, changed)
				}
			}
		}
		.offhand {
			before := g.inventory.slots
			g.inventory.click_aux_slot(mut g.inventory.offhand, right, shift)
			if g.network_client != unsafe { nil } {
				if g.player_state.game_mode.is_creative() {
					g.sync_network_creative_slot(45, g.inventory.offhand)
					for i in 0 .. gameplay.total_slots {
						if g.inventory.slots[i] != before[i] {
							g.sync_network_creative_slot(player_container_slot(i), g.inventory.slots[i])
						}
					}
				} else {
					mut changed := [45]
					for i in 0 .. gameplay.total_slots {
						if g.inventory.slots[i] != before[i] {
							changed << player_container_slot(i)
						}
					}
					g.sync_network_container_click(45, if right { 1 } else { 0 }, if shift {
						1
					} else {
						0
					}, changed)
				}
			}
		}
		.craft {
			before := g.inventory.slots
			g.inventory.click_aux_slot(mut g.inventory.craft[hit.index], right, shift)
			if g.network_client != unsafe { nil } && !g.player_state.game_mode.is_creative() {
				ws := 1 + hit.index
				mut changed := [ws]
				for i in 0 .. gameplay.total_slots {
					if g.inventory.slots[i] != before[i] {
						changed << player_container_slot(i)
					}
				}
				g.sync_network_container_click(ws, if right { 1 } else { 0 }, if shift {
					1
				} else {
					0
				}, changed)
			}
		}
		.craft_out {
			before := g.inventory.slots
			before_craft := g.inventory.craft
			g.inventory.take_craft_result(g.registry, shift)
			if g.network_client != unsafe { nil } && !g.player_state.game_mode.is_creative() {
				mut changed := [0]
				for i in 0 .. 4 {
					if g.inventory.craft[i] != before_craft[i] {
						changed << (1 + i)
					}
				}
				for i in 0 .. gameplay.total_slots {
					if g.inventory.slots[i] != before[i] {
						changed << player_container_slot(i)
					}
				}
				g.sync_network_container_click(0, if right { 1 } else { 0 }, if shift {
					1
				} else {
					0
				}, changed)
			}
		}
		.delete_slot {
			if shift {
				g.inventory.clear_all()
				if g.network_client != unsafe { nil } {
					for ws in 5 .. 46 {
						g.sync_network_creative_slot(ws, gameplay.ItemStack{})
					}
				}
			} else {
				g.inventory.cursor = gameplay.ItemStack{}
			}
		}
		.none {
			// Clicking outside panel in creative clears held cursor stack (vanilla behavior)
			if g.player_state.game_mode.is_creative() && !g.inventory.cursor.empty() {
				px, py := creative_panel_pos(ui_w, ui_h)
				if !in_rect(gx, gy, px, py - 28, creative_panel_w, creative_panel_h + 56) {
					g.inventory.cursor = gameplay.ItemStack{}
				}
			}
		}
	}
}

pub fn (mut state InventoryUiState) handle_number_key(mut g Game, catalog &CreativeCatalog, ui_w f32, ui_h f32, gx f32, gy f32, hotbar_idx int) {
	if hotbar_idx < 0 || hotbar_idx >= gameplay.hotbar_slots {
		return
	}
	hit := hit_test_inventory(g, state, catalog, ui_w, ui_h, gx, gy)
	match hit.kind {
		.catalog {
			if hit.id != 0 {
				g.inventory.set_slot(hotbar_idx, hit.id, gameplay.max_stack_size)
				if g.network_client != unsafe { nil } {
					g.sync_network_creative_slot(player_container_slot(hotbar_idx), g.inventory.slots[hotbar_idx])
				}
				g.select_slot(hotbar_idx)
			}
		}
		.slot {
			g.inventory.swap_with_hotbar(hit.index, hotbar_idx)
			if g.network_client != unsafe { nil } {
				ws := player_container_slot(hit.index)
				hw := player_container_slot(hotbar_idx)
				if g.player_state.game_mode.is_creative() {
					g.sync_network_creative_slot(ws, g.inventory.slots[hit.index])
					g.sync_network_creative_slot(hw, g.inventory.slots[hotbar_idx])
				} else {
					g.sync_network_container_click(ws, hotbar_idx, 2, [ws, hw])
				}
			}
		}
		.armor {
			g.inventory.swap_aux_with_hotbar(mut g.inventory.armor[hit.index], hotbar_idx)
		}
		.offhand {
			g.inventory.swap_aux_with_hotbar(mut g.inventory.offhand, hotbar_idx)
		}
		.craft {
			g.inventory.swap_aux_with_hotbar(mut g.inventory.craft[hit.index], hotbar_idx)
		}
		else {}
	}
}

pub fn (state &InventoryUiState) search_focused(g &Game) bool {
	return g.screen == .inventory && g.player_state.game_mode.has_creative_inventory()
		&& state.active_tab == tab_search
}

pub fn (mut state InventoryUiState) handle_char(code u32) {
	if code < 32 || code > 126 || state.search_query.len >= 32 {
		return
	}
	state.search_query += u8(code).ascii_str()
	state.scroll = 0
}

pub fn (mut state InventoryUiState) handle_backspace() {
	if state.search_query.len > 0 {
		state.search_query = state.search_query[..state.search_query.len - 1]
		state.scroll = 0
	}
}

fn draw_stack_count(mut ui render.Ui, x f32, y f32, count int) {
	if count <= 1 {
		return
	}
	label := '${count}'
	tw := ui.text_width(label, 1)
	ui.text(label, x + 17 - tw, y + 9, 0xffffffff, true, 1)
}

fn draw_slot_item(mut ui render.Ui, mut gui render.GuiAssets, stack gameplay.ItemStack, sx f32, sy f32, atlas u32, reg &blocks.Registry, mut block_models models.BlockModels) {
	if stack.empty() {
		return
	}
	ui.item_or_block_icon(mut gui, stack.id, sx + 1, sy + 1, 16, atlas, reg, mut block_models)
	draw_stack_count(mut ui, sx, sy, stack.count)
}

fn draw_slot_highlight_back(mut ui render.Ui, gui render.GuiAssets, sx f32, sy f32) {
	if gui.slot_highlight_back.id != 0 {
		ui.sprite_full(gui.slot_highlight_back, sx - 3, sy - 3, 24, 24, 0xffffffff)
	}
}

fn draw_slot_highlight_front(mut ui render.Ui, gui render.GuiAssets, sx f32, sy f32) {
	if gui.slot_highlight_front.id != 0 {
		ui.sprite_full(gui.slot_highlight_front, sx - 3, sy - 3, 24, 24, 0xffffffff)
	} else {
		ui.rect(sx + 1, sy + 1, 16, 16, 0x80ffffff)
	}
}

fn draw_fallback_slot(mut ui render.Ui, x f32, y f32) {
	ui.rect(x, y, 18, 18, 0xff373737)
	ui.rect(x + 1, y + 1, 17, 17, 0xffffffff)
	ui.rect(x + 1, y + 1, 16, 16, 0xff8b8b8b)
}

fn draw_fallback_panel(mut ui render.Ui, x f32, y f32, w f32, h f32) {
	ui.rect(x, y, w, h, 0xff000000)
	ui.rect(x + 1, y + 1, w - 2, h - 2, 0xffffffff)
	ui.rect(x + 2, y + 2, w - 3, h - 3, 0xff555555)
	ui.rect(x + 2, y + 2, w - 4, h - 4, 0xffc6c6c6)
}

fn draw_player_portrait(mut ui render.Ui, x f32, y f32, w f32, h f32) {
	// Stylized Steve silhouette inside the inventory portrait box
	cx := f32(math.floor(x + w / 2))
	scale := if h >= 60 { f32(2.0) } else { f32(1.25) }
	head := 8 * scale
	body_w := 8 * scale
	body_h := 12 * scale
	arm_w := 4 * scale
	leg_h := 12 * scale
	total_h := head + body_h + leg_h
	top := f32(math.floor(y + (h - total_h) / 2))
	// Head
	ui.rect(cx - head / 2, top, head, head, 0xffc69674)
	ui.rect(cx - head / 2, top, head, head * 0.28, 0xff3b2618)
	ui.rect(cx - head * 0.28, top + head * 0.48, head * 0.18, head * 0.14, 0xffffffff)
	ui.rect(cx + head * 0.10, top + head * 0.48, head * 0.18, head * 0.14, 0xffffffff)
	ui.rect(cx - head * 0.19, top + head * 0.48, head * 0.09, head * 0.14, 0xff3b3b98)
	ui.rect(cx + head * 0.10, top + head * 0.48, head * 0.09, head * 0.14, 0xff3b3b98)
	// Torso & arms
	by := top + head
	ui.rect(cx - body_w / 2, by, body_w, body_h, 0xff00a8a8)
	ui.rect(cx - body_w / 2 - arm_w, by, arm_w, body_h * 0.42, 0xff009090)
	ui.rect(cx - body_w / 2 - arm_w, by + body_h * 0.42, arm_w, body_h * 0.58, 0xffb88766)
	ui.rect(cx + body_w / 2, by, arm_w, body_h * 0.42, 0xff009090)
	ui.rect(cx + body_w / 2, by + body_h * 0.42, arm_w, body_h * 0.58, 0xffb88766)
	// Legs
	ly := by + body_h
	ui.rect(cx - body_w / 2, ly, body_w / 2 - 0.5, leg_h, 0xff38388a)
	ui.rect(cx + 0.5, ly, body_w / 2 - 0.5, leg_h, 0xff2f2f78)
}

fn draw_tooltip(mut ui render.Ui, lines []string, gx f32, gy f32) {
	if lines.len == 0 {
		return
	}
	mut max_w := f32(0)
	for l in lines {
		w := ui.text_width(l, 1)
		if w > max_w {
			max_w = w
		}
	}
	bw := max_w + 8
	bh := f32(lines.len * 10 + 6)
	mut tx := gx + 10
	mut ty := gy - 12
	if tx + bw + 4 > ui.width {
		tx = gx - bw - 8
	}
	if tx < 4 {
		tx = 4
	}
	if ty < 4 {
		ty = 4
	}
	if ty + bh + 4 > ui.height {
		ty = ui.height - bh - 4
	}
	// Vanilla Minecraft purple-framed dark tooltip
	ui.rect(tx - 1, ty, bw + 2, bh, 0xf0100010)
	ui.rect(tx, ty - 1, bw, bh + 2, 0xf0100010)
	ui.outline(tx, ty, bw, bh, 0x505000ff, 1)
	ui.rect(tx, ty + bh - 1, bw, 1, 0x5028007f)
	for i, l in lines {
		color := if i == 0 { u32(0xffffffff) } else { u32(0xffaaaaaa) }
		ui.text(l, tx + 4, ty + 4 + f32(i * 10), color, true, 1)
	}
}

fn draw_creative_tab(mut ui render.Ui, gui render.GuiAssets, tab CreativeTabDef, px f32, py f32, selected bool, atlas u32, reg &blocks.Registry, mut block_models models.BlockModels) {
	tx, ty := creative_tab_pos(px, py, tab)
	tex := if tab.top {
		if selected { gui.tab_top_selected[tab.col] } else { gui.tab_top_unselected[tab.col] }
	} else {
		if selected { gui.tab_bottom_selected[tab.col] } else { gui.tab_bottom_unselected[tab.col] }
	}
	if tex.id != 0 {
		ui.sprite_full(tex, tx, ty, 26, 32, 0xffffffff)
	} else {
		bg := if selected { u32(0xffc6c6c6) } else { u32(0xff8b8b8b) }
		ui.rect(tx, ty + 2, 26, 28, 0xff000000)
		ui.rect(tx + 1, ty + 3, 24, 26, bg)
	}
	ix := tx + 5
	iy := if tab.top {
		ty + if selected { f32(8) } else { f32(9) }
	} else {
		ty + if selected { f32(8) } else { f32(7) }
	}
	if tab.is_search && gui.icon_compass.id != 0 {
		ui.sprite_full(gui.icon_compass, ix, iy, 16, 16, 0xffffffff)
	} else if tab.icon_block != 0 {
		ui.block_icon(tab.icon_block, ix, iy, 16, atlas, reg, mut block_models)
	}
}

pub fn draw_inventory_ui(mut ui render.Ui, mut gui render.GuiAssets, mut g Game, mut block_models models.BlockModels, atlas u32, mut state InventoryUiState, catalog CreativeCatalog, gx f32, gy f32, now f64) {
	w := ui.width
	h := ui.height
	ui.rect(0, 0, w, h, 0x90000000)
	hit := hit_test_inventory(g, state, catalog, w, h, gx, gy)
	mut tooltip := []string{}

	if g.player_state.game_mode.has_creative_inventory() {
		px, py := creative_panel_pos(w, h)
		// 1. Draw unselected tabs behind panel
		for i in 0 .. creative_tab_count {
			if i != state.active_tab {
				draw_creative_tab(mut ui, gui, catalog.tabs[i], px, py, false, atlas, g.registry, mut block_models)
			}
		}
		// 2. Draw main creative panel background
		active := catalog.tabs[state.active_tab]
		bg_tex := if active.is_inv {
			gui.creative_inventory
		} else if active.is_search {
			gui.creative_search
		} else {
			gui.creative_items
		}
		if bg_tex.id != 0 {
			ui.sprite_region(bg_tex, px, py, creative_panel_w, creative_panel_h, 0, 0, int(creative_panel_w), int(creative_panel_h), 0xffffffff)
		} else {
			draw_fallback_panel(mut ui, px, py, creative_panel_w, creative_panel_h)
		}
		// 3. Draw selected tab on top so it merges into panel border
		draw_creative_tab(mut ui, gui, active, px, py, true, atlas, g.registry, mut block_models)

		if active.is_inv {
			draw_player_portrait(mut ui, px + 73, py + 6, 32, 43)
			// Armor slots & empty silhouettes
			armor_pos := [[f32(53), 5]!, [f32(53), 32]!, [f32(107), 5]!, [f32(107), 32]!]!
			armor_icons := [gui.slot_helmet, gui.slot_chestplate, gui.slot_leggings, gui.slot_boots]!
			for i, ap in armor_pos {
				sx := px + ap[0]
				sy := py + ap[1]
				if bg_tex.id == 0 { draw_fallback_slot(mut ui, sx, sy) }
				hovered := hit.kind == .armor && hit.index == i
				if hovered { draw_slot_highlight_back(mut ui, gui, sx, sy) }
				if g.inventory.armor[i].empty() {
					if armor_icons[i].id != 0 {
						ui.sprite_full(armor_icons[i], sx + 1, sy + 1, 16, 16, 0xffffffff)
					}
				} else {
					draw_slot_item(mut ui, mut gui, g.inventory.armor[i], sx, sy, atlas, g.registry, mut block_models)
				}
				if hovered { draw_slot_highlight_front(mut ui, gui, sx, sy) }
			}
			// Offhand slot
			ox := px + 34
			oy := py + 19
			if bg_tex.id == 0 { draw_fallback_slot(mut ui, ox, oy) }
			oh_hov := hit.kind == .offhand
			if oh_hov { draw_slot_highlight_back(mut ui, gui, ox, oy) }
			if g.inventory.offhand.empty() {
				if gui.slot_shield.id != 0 {
					ui.sprite_full(gui.slot_shield, ox + 1, oy + 1, 16, 16, 0xffffffff)
				}
			} else {
				draw_slot_item(mut ui, mut gui, g.inventory.offhand, ox, oy, atlas, g.registry, mut block_models)
			}
			if oh_hov { draw_slot_highlight_front(mut ui, gui, ox, oy) }

			// 3x9 main inventory
			for r in 0 .. 3 {
				for c in 0 .. 9 {
					idx := 9 + r * 9 + c
					sx := px + 8 + f32(c * 18)
					sy := py + 53 + f32(r * 18)
					if bg_tex.id == 0 { draw_fallback_slot(mut ui, sx, sy) }
					hov := hit.kind == .slot && hit.index == idx
					if hov { draw_slot_highlight_back(mut ui, gui, sx, sy) }
					draw_slot_item(mut ui, mut gui, g.inventory.slots[idx], sx, sy, atlas, g.registry, mut block_models)
					if hov { draw_slot_highlight_front(mut ui, gui, sx, sy) }
				}
			}
			// Hotbar
			for c in 0 .. 9 {
				sx := px + 8 + f32(c * 18)
				sy := py + 111
				if bg_tex.id == 0 { draw_fallback_slot(mut ui, sx, sy) }
				hov := hit.kind == .slot && hit.index == c
				if hov { draw_slot_highlight_back(mut ui, gui, sx, sy) }
				draw_slot_item(mut ui, mut gui, g.inventory.slots[c], sx, sy, atlas, g.registry, mut block_models)
				if hov { draw_slot_highlight_front(mut ui, gui, sx, sy) }
			}
			// Delete item slot (X)
			dx := px + 172
			dy := py + 111
			if bg_tex.id == 0 {
				draw_fallback_slot(mut ui, dx, dy)
				ui.rect(dx + 1, dy + 1, 16, 16, 0xffaa5555)
				ui.text('X', dx + 6, dy + 5, 0xffffffff, true, 1)
			}
			if hit.kind == .delete_slot {
				draw_slot_highlight_front(mut ui, gui, dx, dy)
				tooltip = ['Destroy Item', 'Shift+Click to clear inventory']
			}
		} else {
			// Item tab or Search tab
			ui.text(active.title, px + 8, py + 6, 0xff404040, false, 1)
			if active.is_search {
				if bg_tex.id == 0 {
					ui.rect(px + 80, py + 4, 90, 11, 0xff373737)
					ui.rect(px + 81, py + 5, 88, 9, 0xff8b8b8b)
				}
				cursor_on := int(math.floor(now * 2)) % 2 == 0
				mut display := state.search_query
				for ui.text_width(display, 1) > 80 && display.len > 1 {
					display = display[1..]
				}
				if cursor_on {
					display += '_'
				}
				ui.text(display, px + 82, py + 6, 0xffffffff, false, 1)
			}
			items := catalog.filtered_items(state.active_tab, state.search_query, g.registry)
			max_sc := creative_max_scroll(items.len)
			if state.scroll > max_sc {
				state.scroll = max_sc
			}
			if state.scroll < 0 {
				state.scroll = 0
			}
			for r in 0 .. 5 {
				for c in 0 .. 9 {
					idx := (r + state.scroll) * 9 + c
					sx := px + 8 + f32(c * 18)
					sy := py + 17 + f32(r * 18)
					if bg_tex.id == 0 { draw_fallback_slot(mut ui, sx, sy) }
					hov := hit.kind == .catalog && hit.index == idx
					if hov { draw_slot_highlight_back(mut ui, gui, sx, sy) }
					if idx < items.len {
						ui.item_or_block_icon(mut gui, items[idx], sx + 1, sy + 1, 16, atlas, g.registry, mut block_models)
					}
					if hov { draw_slot_highlight_front(mut ui, gui, sx, sy) }
				}
			}
			// Scrollbar
			sb_x := px + 175
			sb_y := py + 18
			if bg_tex.id == 0 {
				ui.rect(sb_x - 1, sb_y - 1, 14, 114, 0xff373737)
				ui.rect(sb_x, sb_y, 12, 112, 0xff8b8b8b)
			}
			thumb_y := if max_sc > 0 {
				sb_y + f32(97) * f32(state.scroll) / f32(max_sc)
			} else {
				sb_y
			}
			thumb_tex := if max_sc > 0 { gui.scroller } else { gui.scroller_disabled }
			if thumb_tex.id != 0 {
				ui.sprite_full(thumb_tex, sb_x, thumb_y, 12, 15, 0xffffffff)
			} else {
				ui.rect(sb_x, thumb_y, 12, 15, if max_sc > 0 {
					u32(0xffd0d0d0)
				} else {
					u32(0xff6b6b6b)
				})
			}
			// Hotbar row
			for c in 0 .. 9 {
				sx := px + 8 + f32(c * 18)
				sy := py + 111
				if bg_tex.id == 0 { draw_fallback_slot(mut ui, sx, sy) }
				hov := hit.kind == .slot && hit.index == c
				if hov { draw_slot_highlight_back(mut ui, gui, sx, sy) }
				draw_slot_item(mut ui, mut gui, g.inventory.slots[c], sx, sy, atlas, g.registry, mut block_models)
				if hov { draw_slot_highlight_front(mut ui, gui, sx, sy) }
			}
		}
	} else {
		// Survival / Adventure inventory (176x166)
		px, py := survival_panel_pos(w, h)
		if gui.inventory.id != 0 {
			ui.sprite_region(gui.inventory, px, py, survival_panel_w, survival_panel_h, 0, 0, int(survival_panel_w), int(survival_panel_h), 0xffffffff)
		} else {
			draw_fallback_panel(mut ui, px, py, survival_panel_w, survival_panel_h)
			ui.rect(px + 26, py + 8, 49, 70, 0xff000000)
		}
		draw_player_portrait(mut ui, px + 26, py + 8, 49, 70)
		ui.text('Crafting', px + 97, py + 6, 0xff404040, false, 1)

		armor_icons := [gui.slot_helmet, gui.slot_chestplate, gui.slot_leggings, gui.slot_boots]!
		for i in 0 .. 4 {
			sx := px + 7
			sy := py + 7 + f32(i * 18)
			if gui.inventory.id == 0 { draw_fallback_slot(mut ui, sx, sy) }
			hov := hit.kind == .armor && hit.index == i
			if hov { draw_slot_highlight_back(mut ui, gui, sx, sy) }
			if g.inventory.armor[i].empty() {
				if armor_icons[i].id != 0 {
					ui.sprite_full(armor_icons[i], sx + 1, sy + 1, 16, 16, 0xffffffff)
				}
			} else {
				draw_slot_item(mut ui, mut gui, g.inventory.armor[i], sx, sy, atlas, g.registry, mut block_models)
			}
			if hov { draw_slot_highlight_front(mut ui, gui, sx, sy) }
		}
		// Offhand
		ox := px + 76
		oy := py + 61
		if gui.inventory.id == 0 { draw_fallback_slot(mut ui, ox, oy) }
		oh_hov := hit.kind == .offhand
		if oh_hov { draw_slot_highlight_back(mut ui, gui, ox, oy) }
		if g.inventory.offhand.empty() {
			if gui.slot_shield.id != 0 {
				ui.sprite_full(gui.slot_shield, ox + 1, oy + 1, 16, 16, 0xffffffff)
			}
		} else {
			draw_slot_item(mut ui, mut gui, g.inventory.offhand, ox, oy, atlas, g.registry, mut block_models)
		}
		if oh_hov { draw_slot_highlight_front(mut ui, gui, ox, oy) }

		// 2x2 Crafting grid
		for r in 0 .. 2 {
			for c in 0 .. 2 {
				idx := r * 2 + c
				sx := px + 97 + f32(c * 18)
				sy := py + 17 + f32(r * 18)
				if gui.inventory.id == 0 { draw_fallback_slot(mut ui, sx, sy) }
				hov := hit.kind == .craft && hit.index == idx
				if hov { draw_slot_highlight_back(mut ui, gui, sx, sy) }
				draw_slot_item(mut ui, mut gui, g.inventory.craft[idx], sx, sy, atlas, g.registry, mut block_models)
				if hov { draw_slot_highlight_front(mut ui, gui, sx, sy) }
			}
		}
		// Crafting output
		out_x := px + 153
		out_y := py + 27
		if gui.inventory.id == 0 { draw_fallback_slot(mut ui, out_x, out_y) }
		out_hov := hit.kind == .craft_out
		if out_hov { draw_slot_highlight_back(mut ui, gui, out_x, out_y) }
		craft_out := g.inventory.craft_result(g.registry)
		draw_slot_item(mut ui, mut gui, craft_out, out_x, out_y, atlas, g.registry, mut block_models)
		if out_hov { draw_slot_highlight_front(mut ui, gui, out_x, out_y) }

		// 3x9 main inventory
		for r in 0 .. 3 {
			for c in 0 .. 9 {
				idx := 9 + r * 9 + c
				sx := px + 7 + f32(c * 18)
				sy := py + 83 + f32(r * 18)
				if gui.inventory.id == 0 { draw_fallback_slot(mut ui, sx, sy) }
				hov := hit.kind == .slot && hit.index == idx
				if hov { draw_slot_highlight_back(mut ui, gui, sx, sy) }
				draw_slot_item(mut ui, mut gui, g.inventory.slots[idx], sx, sy, atlas, g.registry, mut block_models)
				if hov { draw_slot_highlight_front(mut ui, gui, sx, sy) }
			}
		}
		// 1x9 hotbar
		for c in 0 .. 9 {
			sx := px + 7 + f32(c * 18)
			sy := py + 141
			if gui.inventory.id == 0 { draw_fallback_slot(mut ui, sx, sy) }
			hov := hit.kind == .slot && hit.index == c
			if hov { draw_slot_highlight_back(mut ui, gui, sx, sy) }
			draw_slot_item(mut ui, mut gui, g.inventory.slots[c], sx, sy, atlas, g.registry, mut block_models)
			if hov { draw_slot_highlight_front(mut ui, gui, sx, sy) }
		}
	}

	// Build tooltip for hovered item or tab (only when cursor is empty, or on tab/delete)
	if tooltip.len == 0 {
		match hit.kind {
			.tab {
				tooltip = [catalog.tabs[hit.index].title]
			}
			.catalog {
				if g.inventory.cursor.empty() && hit.id != 0 {
					tooltip = [g.registry.info(hit.id).display]
				}
			}
			.slot {
				if g.inventory.cursor.empty() && !g.inventory.slots[hit.index].empty() {
					tooltip = [g.registry.info(g.inventory.slots[hit.index].id).display]
				}
			}
			.armor {
				if g.inventory.cursor.empty() && !g.inventory.armor[hit.index].empty() {
					tooltip = [g.registry.info(g.inventory.armor[hit.index].id).display]
				}
			}
			.offhand {
				if g.inventory.cursor.empty() && !g.inventory.offhand.empty() {
					tooltip = [g.registry.info(g.inventory.offhand.id).display]
				}
			}
			.craft {
				if g.inventory.cursor.empty() && !g.inventory.craft[hit.index].empty() {
					tooltip = [g.registry.info(g.inventory.craft[hit.index].id).display]
				}
			}
			.craft_out {
				out := g.inventory.craft_result(g.registry)
				if g.inventory.cursor.empty() && !out.empty() {
					tooltip = [g.registry.info(out.id).display]
				}
			}
			else {}
		}
	}

	// Render held cursor item on top of slots
	if !g.inventory.cursor.empty() {
		draw_slot_item(mut ui, mut gui, g.inventory.cursor, gx - 9, gy - 9, atlas, g.registry, mut block_models)
	}
	if tooltip.len > 0 {
		draw_tooltip(mut ui, tooltip, gx, gy)
	}
}

pub fn switcher_modes() [4]gameplay.GameMode {
	return [gameplay.GameMode.creative, .survival, .adventure, .spectator]!
}

pub fn draw_gamemode_switcher(mut ui render.Ui, gui render.GuiAssets, g &Game, mut block_models models.BlockModels, atlas u32, selected int) {
	sw := f32(125)
	sh := f32(75)
	px := f32(math.floor((ui.width - sw) / 2))
	py := f32(math.floor((ui.height - sh) / 2))
	if gui.gamemode_switcher.id != 0 {
		ui.sprite_region(gui.gamemode_switcher, px, py, sw, sh, 0, 0, int(sw), int(sh), 0xffffffff)
	} else {
		ui.rect(px, py, sw, sh, 0xd0181818)
		ui.outline(px, py, sw, sh, 0xff555555, 1)
	}
	modes := switcher_modes()
	sel := ((selected % 4) + 4) % 4
	title := modes[sel].str()
	ui.text(title, f32(math.floor(px + (sw - ui.text_width(title, 1)) / 2)), py + 7, 0xffffffff, true, 1)
	hint := '[ F4 ] Next'
	ui.text(hint, f32(math.floor(px + (sw - ui.text_width(hint, 1)) / 2)), py + 60, 0xffaaaaaa, true, 1)
	grass := g.registry.find('grass_block')
	for i in 0 .. 4 {
		sx := px + 6 + f32(i * 29)
		sy := py + 28
		if gui.gamemode_slot.id != 0 {
			ui.sprite_full(gui.gamemode_slot, sx, sy, 26, 26, 0xffffffff)
		} else {
			ui.rect(sx, sy, 26, 26, 0xff3a3a3a)
		}
		if i == sel {
			if gui.gamemode_selection.id != 0 {
				ui.sprite_full(gui.gamemode_selection, sx, sy, 26, 26, 0xffffffff)
			} else {
				ui.outline(sx, sy, 26, 26, 0xffffffff, 1)
			}
		}
		ix := sx + 5
		iy := sy + 5
		match modes[i] {
			.creative {
				if grass != 0 {
					ui.block_icon(grass, ix, iy, 16, atlas, g.registry, mut block_models)
				}
			}
			.survival {
				if gui.icon_iron_sword.id != 0 {
					ui.sprite_full(gui.icon_iron_sword, ix, iy, 16, 16, 0xffffffff)
				} else {
					ui.text('S', ix + 5, iy + 4, 0xffffffff, true, 1)
				}
			}
			.adventure {
				if gui.icon_filled_map.id != 0 {
					ui.sprite_full(gui.icon_filled_map, ix, iy, 16, 16, 0xffffffff)
				} else {
					ui.text('A', ix + 5, iy + 4, 0xffffffff, true, 1)
				}
			}
			.spectator {
				if gui.icon_ender_eye.id != 0 {
					ui.sprite_full(gui.icon_ender_eye, ix, iy, 16, 16, 0xffffffff)
				} else {
					ui.text('P', ix + 5, iy + 4, 0xffffffff, true, 1)
				}
			}
		}
	}
}
