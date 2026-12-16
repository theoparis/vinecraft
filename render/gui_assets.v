module render

import sokol.gfx
import vinecraft.assets

pub struct GuiAssets {
pub mut:
	// Containers (256x256 sheets)
	inventory          UiTexture
	creative_items     UiTexture
	creative_search    UiTexture
	creative_inventory UiTexture
	gamemode_switcher  UiTexture

	// Creative sprites
	scroller              UiTexture
	scroller_disabled     UiTexture
	tab_top_selected      [7]UiTexture
	tab_top_unselected    [7]UiTexture
	tab_bottom_selected   [7]UiTexture
	tab_bottom_unselected [7]UiTexture
	slot_highlight_back   UiTexture
	slot_highlight_front  UiTexture

	// Empty slot silhouettes
	slot_helmet     UiTexture
	slot_chestplate UiTexture
	slot_leggings   UiTexture
	slot_boots      UiTexture
	slot_shield     UiTexture

	// HUD sprites
	hotbar           UiTexture
	hotbar_selection UiTexture
	crosshair        UiTexture
	heart_container  UiTexture
	heart_full       UiTexture
	heart_half       UiTexture
	food_empty       UiTexture
	food_full        UiTexture
	food_half        UiTexture

	// Widgets & Gamemode switcher
	button             UiTexture
	button_highlighted UiTexture
	gamemode_slot      UiTexture
	gamemode_selection UiTexture

	// Item icons
	icon_compass    UiTexture
	icon_iron_sword UiTexture
	icon_filled_map UiTexture
	icon_ender_eye  UiTexture

	packs      &assets.PackStack = unsafe { nil }
	item_cache map[string]UiTexture
}

fn load_optional_ui_texture(packs &assets.PackStack, paths ...string) UiTexture {
	for path in paths {
		data := packs.read(path) or { continue }
		img := assets.decode_png(data) or { continue }
		return ui_texture(img)
	}
	return UiTexture{}
}

pub fn load_gui_assets(packs &assets.PackStack) GuiAssets {
	mut g := GuiAssets{
		// Containers (256x256 sheets)
		inventory:          load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/container/inventory.png')
		creative_items:     load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/container/creative_inventory/tab_items.png')
		creative_search:    load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/container/creative_inventory/tab_item_search.png')
		creative_inventory: load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/container/creative_inventory/tab_inventory.png')
		gamemode_switcher:  load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/container/gamemode_switcher.png')

		// Creative sprites
		scroller:             load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/creative_inventory/scroller.png')
		scroller_disabled:    load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/creative_inventory/scroller_disabled.png')
		slot_highlight_back:  load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/slot_highlight_back.png')
		slot_highlight_front: load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/slot_highlight_front.png')

		// Empty slot silhouettes
		slot_helmet:     load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/slot/helmet.png')
		slot_chestplate: load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/slot/chestplate.png')
		slot_leggings:   load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/slot/leggings.png')
		slot_boots:      load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/slot/boots.png')
		slot_shield:     load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/slot/shield.png')

		// HUD sprites
		hotbar:           load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/hud/hotbar.png')
		hotbar_selection: load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/hud/hotbar_selection.png')
		crosshair:        load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/hud/crosshair.png')
		heart_container:  load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/hud/heart/container.png')
		heart_full:       load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/hud/heart/full.png')
		heart_half:       load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/hud/heart/half.png')
		food_empty:       load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/hud/food_empty.png')
		food_full:        load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/hud/food_full.png')
		food_half:        load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/hud/food_half.png')

		// Widgets & Gamemode switcher
		button:             load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/widget/button.png')
		button_highlighted: load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/widget/button_highlighted.png')
		gamemode_slot:      load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/gamemode_switcher/slot.png')
		gamemode_selection: load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/gamemode_switcher/selection.png')

		// Item icons
		icon_compass:    load_optional_ui_texture(packs, 'assets/minecraft/textures/item/compass_16.png',
			'assets/minecraft/textures/item/compass_00.png')
		icon_iron_sword: load_optional_ui_texture(packs, 'assets/minecraft/textures/item/iron_sword.png')
		icon_filled_map: load_optional_ui_texture(packs, 'assets/minecraft/textures/item/filled_map.png',
			'assets/minecraft/textures/item/map.png')
		icon_ender_eye:  load_optional_ui_texture(packs, 'assets/minecraft/textures/item/ender_eye.png')
		packs:           packs
	}

	for i in 0 .. 7 {
		idx := i + 1
		g.tab_top_selected[i] = load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/creative_inventory/tab_top_selected_${idx}.png')
		g.tab_top_unselected[i] = load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/creative_inventory/tab_top_unselected_${idx}.png')
		g.tab_bottom_selected[i] = load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/creative_inventory/tab_bottom_selected_${idx}.png')
		g.tab_bottom_unselected[i] = load_optional_ui_texture(packs, 'assets/minecraft/textures/gui/sprites/container/creative_inventory/tab_bottom_unselected_${idx}.png')
	}

	return g
}

fn free_ui_texture(mut t UiTexture) {
	if t.id != 0 {
		gfx.destroy_image(gfx.Image{ id: t.id })
		t = UiTexture{}
	}
}

pub fn (mut g GuiAssets) free() {
	free_ui_texture(mut g.inventory)
	free_ui_texture(mut g.creative_items)
	free_ui_texture(mut g.creative_search)
	free_ui_texture(mut g.creative_inventory)
	free_ui_texture(mut g.gamemode_switcher)

	free_ui_texture(mut g.scroller)
	free_ui_texture(mut g.scroller_disabled)
	for i in 0 .. 7 {
		free_ui_texture(mut g.tab_top_selected[i])
		free_ui_texture(mut g.tab_top_unselected[i])
		free_ui_texture(mut g.tab_bottom_selected[i])
		free_ui_texture(mut g.tab_bottom_unselected[i])
	}
	free_ui_texture(mut g.slot_highlight_back)
	free_ui_texture(mut g.slot_highlight_front)

	free_ui_texture(mut g.slot_helmet)
	free_ui_texture(mut g.slot_chestplate)
	free_ui_texture(mut g.slot_leggings)
	free_ui_texture(mut g.slot_boots)
	free_ui_texture(mut g.slot_shield)

	free_ui_texture(mut g.hotbar)
	free_ui_texture(mut g.hotbar_selection)
	free_ui_texture(mut g.crosshair)
	free_ui_texture(mut g.heart_container)
	free_ui_texture(mut g.heart_full)
	free_ui_texture(mut g.heart_half)
	free_ui_texture(mut g.food_empty)
	free_ui_texture(mut g.food_full)
	free_ui_texture(mut g.food_half)

	free_ui_texture(mut g.button)
	free_ui_texture(mut g.button_highlighted)
	free_ui_texture(mut g.gamemode_slot)
	free_ui_texture(mut g.gamemode_selection)

	free_ui_texture(mut g.icon_compass)
	free_ui_texture(mut g.icon_iron_sword)
	free_ui_texture(mut g.icon_filled_map)
	free_ui_texture(mut g.icon_ender_eye)
	for _, tex in g.item_cache {
		mut t := tex
		free_ui_texture(mut t)
	}
	g.item_cache.clear()
}

fn item_texture_candidates(short_name string) []string {
	base := 'assets/minecraft/textures/item/'
	return match short_name {
		'compass' { ['${base}compass_16.png', '${base}compass_00.png'] }
		'recovery_compass' { ['${base}recovery_compass_16.png', '${base}recovery_compass_00.png'] }
		'clock' { ['${base}clock_00.png'] }
		'crossbow' { ['${base}crossbow_standby.png'] }
		'tipped_arrow' { ['${base}tipped_arrow_base.png', '${base}arrow.png'] }
		'shield' { ['assets/minecraft/textures/gui/sprites/container/slot/shield.png'] }
		else { ['${base}${short_name}.png'] }
	}
}

pub fn (mut g GuiAssets) item_texture(short_name string) UiTexture {
	if short_name == '' || g.packs == unsafe { nil } {
		return UiTexture{}
	}
	if short_name in g.item_cache {
		return g.item_cache[short_name]
	}
	mut tex := UiTexture{}
	for path in item_texture_candidates(short_name) {
		data := g.packs.read(path) or { continue }
		img := assets.decode_png(data) or { continue }
		tex = ui_texture(img)
		break
	}
	g.item_cache[short_name] = tex
	return tex
}

pub fn (mut ui Ui) sprite_region(tex UiTexture, x f32, y f32, w f32, h f32, sx int, sy int, sw int, sh int, argb u32) {
	if tex.id == 0 || tex.w <= 0 || tex.h <= 0 {
		return
	}
	u0 := f32(sx) / f32(tex.w)
	v0 := f32(sy) / f32(tex.h)
	u1 := f32(sx + sw) / f32(tex.w)
	v1 := f32(sy + sh) / f32(tex.h)
	ui.sprite(tex, x, y, w, h, argb, u0, v0, u1, v1)
}

pub fn (mut ui Ui) sprite_full(tex UiTexture, x f32, y f32, w f32, h f32, argb u32) {
	if tex.id == 0 || tex.w <= 0 || tex.h <= 0 {
		return
	}
	ui.sprite(tex, x, y, w, h, argb, 0.0, 0.0, 1.0, 1.0)
}
