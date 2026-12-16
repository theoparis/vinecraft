module app

import math
import vinecraft.blocks
import vinecraft.gameplay
import vinecraft.models
import vinecraft.render

fn centered(mut ui render.Ui, text string, y f32, color u32, shadow bool) {
	ui.text(text, f32(math.floor((ui.width - ui.text_width(text, 1)) / 2)), y, color, shadow, 1)
}

const heart_pixels = ['001101100', '011111110', '111111111', '111111111', '011111110', '001111100',
	'000111000', '000010000']!

fn draw_heart_fallback(mut ui render.Ui, x f32, y f32, fill int) {
	for row, pattern in heart_pixels {
		for col in 0 .. 9 {
			if pattern[col] != `1` { continue }
			color := if fill == 0 || (fill == 1 && col >= 5) {
				u32(0xff421818)
			} else if row == 2 && (col == 2 || col == 3) {
				u32(0xffff9a9a)
			} else {
				u32(0xffff2d2d)
			}
			ui.rect(x + f32(col), y + f32(row), 1, 1, color)
		}
	}
}

fn draw_heart_sprite(mut ui render.Ui, gui render.GuiAssets, x f32, y f32, fill int) {
	if gui.heart_container.id != 0 && gui.heart_full.id != 0 && gui.heart_half.id != 0 {
		ui.sprite_full(gui.heart_container, x, y, 9, 9, 0xffffffff)
		if fill == 2 {
			ui.sprite_full(gui.heart_full, x, y, 9, 9, 0xffffffff)
		} else if fill == 1 {
			ui.sprite_full(gui.heart_half, x, y, 9, 9, 0xffffffff)
		}
		return
	}
	draw_heart_fallback(mut ui, x, y, fill)
}

fn draw_food_sprite(mut ui render.Ui, gui render.GuiAssets, x f32, y f32, fill int) {
	if gui.food_empty.id != 0 && gui.food_full.id != 0 && gui.food_half.id != 0 {
		ui.sprite_full(gui.food_empty, x, y, 9, 9, 0xffffffff)
		if fill == 2 {
			ui.sprite_full(gui.food_full, x, y, 9, 9, 0xffffffff)
		} else if fill == 1 {
			ui.sprite_full(gui.food_half, x, y, 9, 9, 0xffffffff)
		}
		return
	}
	ui.rect(x + 1, y + 1, 7, 7, 0xff3b2416)
	if fill == 2 {
		ui.rect(x + 2, y + 2, 5, 5, 0xffc67c3b)
	} else if fill == 1 {
		ui.rect(x + 2, y + 2, 3, 5, 0xffc67c3b)
	}
}

pub fn draw_ui(mut ui render.Ui, mut gui render.GuiAssets, mut g Game, mut block_models models.BlockModels, atlas u32, stats render.RenderStats, mut input Input, catalog CreativeCatalog, now f64) {
	w := ui.width
	h := ui.height
	mode := g.player_state.game_mode
	if g.screen == .loading {
		label := if g.network_client != nil {
			'Loading multiplayer terrain...'
		} else {
			'Generating terrain...'
		}
		centered(mut ui, label, f32(math.floor(h / 2 - 4)), 0xffffffff, true)
		centered(mut ui, '${g.world.loaded_count()} chunks loaded', f32(math.floor(h / 2 + 8)), 0xffaaaaaa, true)
		return
	}
	if g.player_state.eyes_in_water { ui.rect(0, 0, w, h, 0x502040c0) }
	if g.damage_flash > 0 && mode.takes_damage() {
		alpha := u32(math.min(1.0, f64(g.damage_flash) / 0.35) * 96)
		ui.rect(0, 0, w, h, (alpha << 24) | 0x00ff2020)
	}
	if g.show_hud {
		// Overhead nametags for remote multiplayer players
		if g.screen == .playing || g.screen == .inventory {
			for _, e in g.entities.entities {
				if e.kind == 'player' && e.name != '' {
					sx, sy, vis := g.camera.project_screen(render.Vec3d{
						x: e.pos.x
						y: e.pos.y + 2.15
						z: e.pos.z
					}, w, h)
					if vis {
						tw := ui.text_width(e.name, 1)
						bx := f32(math.floor(sx - tw / 2))
						by := f32(math.floor(sy - 8))
						ui.rect(bx - 2, by - 1, tw + 4, 10, 0x60000000)
						ui.text(e.name, bx, by, 0xffffffff, true, 1)
					}
				}
			}
		}
		if g.screen == .playing && !input.inv_ui.gamemode_switcher {
			if gui.crosshair.id != 0 {
				ui.sprite_full(gui.crosshair, f32(math.floor((w - 15) / 2)), f32(math.floor((h - 15) / 2)), 15, 15, 0xe0ffffff)
			} else {
				ui.rect(f32(math.floor(w / 2)) - 5, f32(math.floor(h / 2)) - 1, 11, 1, 0xc0ffffff)
				ui.rect(f32(math.floor(w / 2)), f32(math.floor(h / 2)) - 6, 1, 11, 0xc0ffffff)
			}
		}
		hx := f32(math.floor((w - 182) / 2))
		hy := h - 22
		if mode.has_hotbar() {
			if gui.hotbar.id != 0 {
				ui.sprite_full(gui.hotbar, hx, hy, 182, 22, 0xffffffff)
			} else {
				ui.rect(hx, hy, 182, 22, 0xa0000000)
				ui.outline(hx, hy, 182, 22, 0xff555555, 1)
				for n in 1 .. 9 { ui.rect(hx + n * 20, hy + 2, 1, 18, 0x60ffffff) }
			}
			for n in 0 .. gameplay.hotbar_slots {
				stack := g.inventory.hotbar_stack(n)
				if !stack.empty() {
					ix := hx + 3 + f32(n * 20)
					iy := hy + 3
					ui.item_or_block_icon(mut gui, stack.id, ix, iy, 16, atlas, g.registry, mut block_models)
					if !mode.is_creative() && stack.count > 1 {
						draw_stack_count(mut ui, ix - 1, iy - 1, stack.count)
					}
				}
			}
			if gui.hotbar_selection.id != 0 {
				ui.sprite_full(gui.hotbar_selection, hx - 1 + f32(g.selected * 20), hy - 1, 24, 23, 0xffffffff)
			} else {
				ui.outline(hx + f32(g.selected * 20), hy - 1, 24, 24, 0xffffffff, 2)
			}
			// Health & food bars are ONLY shown in Survival and Adventure modes
			if mode.shows_health() && (g.screen == .playing || g.screen == .inventory) {
				status_y := hy - 10
				for i in 0 .. 10 {
					remaining := g.health - f32(i * 2)
					fill := if remaining >= 1.5 {
						2
					} else if remaining >= 0.5 {
						1
					} else {
						0
					}
					draw_heart_sprite(mut ui, gui, hx + f32(i * 8), status_y, fill)
				}
				for i in 0 .. 10 {
					remaining := g.food - i * 2
					fill := if remaining >= 2 {
						2
					} else if remaining >= 1 {
						1
					} else {
						0
					}
					draw_food_sprite(mut ui, gui, hx + 182 - 9 - f32(i * 8), status_y, fill)
				}
			}
			if g.name_timer > 0 {
				id := g.inventory.hotbar_id(g.selected)
				label := if id != 0 { g.registry.info(id).display } else { '' }
				a := u32(math.min(1, g.name_timer / 0.5) * 255)
				label_y := if mode.shows_health() { hy - 32 } else { hy - 22 }
				centered(mut ui, label, label_y, (a << 24) | 0xffffff, true)
			}
		}
		if g.toast_timer > 0 { ui.text(g.toast, 4, h - 12, 0xffffff55, true, 1) }
		if g.show_debug_info {
			p := g.player_state.pos
			bx := int(math.floor(p.x))
			by := int(math.floor(p.y))
			bz := int(math.floor(p.z))
			cx := int(math.floor(f64(bx) / 16))
			cz := int(math.floor(f64(bz) / 16))
			lx := bx - cx * 16
			lz := bz - cz * 16
			mut biome := u8(0)
			if chunk := g.world.get_chunk(cx, cz) { biome = chunk.biome[blocks.col_index(lx, lz)] }
			dirs := ['south (+Z)', 'west (-X)', 'north (-Z)', 'east (+X)']!
			direction := int(math.floor(math.fmod(g.player_state.yaw * 180 / math.pi + 3645, 360) / 90)) & 3
			mut lines := [
				'Vinecraft 0.1 (${g.fps:.0f} fps, ${g.frame_ms:.1f} ms)',
				'XYZ: ${p.x:.3f} / ${p.y:.3f} / ${p.z:.3f}',
				'Block: ${bx} ${by} ${bz}  Chunk: ${lx} ${lz} in ${cx} ${cz}',
				'Facing: ${dirs[direction]}  Biome id: ${biome}  Mode: ${mode}',
				'Chunks: ${g.world.loaded_count()} loaded, ${g.world.inflight_count()} in flight, gen ${g.world.chunks_generated()} / disk ${g.world.chunks_loaded_from_disk()}, write queue ${g.world.writer_queue()}',
				'Sections: ${stats.sections} (${stats.drawn} drawn, ${stats.quads / 1000}k quads), meshing ${stats.in_flight} / pending ${stats.pending}  Entities: ${g.entities.entities.len}',
				'Render distance: ${g.radius}  Threads: ${g.threads}  Time: ${((g.ticks % 24000) + 24000) % 24000} (${if g.frozen {
					'frozen'
				} else {
					'running'
				}})',
			]
			if g.network_client != nil {
				if mode.shows_health() {
					lines << 'Server: ${g.options.server}  protocol ${g.network_client.protocol_version}  health ${g.health:.0f} food ${g.food}'
				} else {
					lines << 'Server: ${g.options.server}  protocol ${g.network_client.protocol_version}'
				}
			} else {
				lines << 'Seed: ${g.store.info.seed}  ${if g.player_state.flying {
					'flying '
				} else {
					''
				}}${if g.player_state.on_ground {
					'on ground'
				} else {
					'airborne'
				}}'
			}
			if g.hit.hit {
				lines << 'Targeting: ${g.registry.info(g.world.get_block(g.hit.x, g.hit.y, g.hit.z)).name} (${g.hit.x} ${g.hit.y} ${g.hit.z})'
			}
			mut y := f32(3)
			for line in lines {
				ui.rect(2, y - 1, ui.text_width(line, 1) + 3, 10, 0x60000000)
				ui.text(line, 3, y, 0xffe0e0e0, true, 1)
				y += 10
			}
		}
	}
	if g.network_client != nil && g.network_chat.len > 0 && g.screen == .playing {
		start := if g.network_chat.len > 6 { g.network_chat.len - 6 } else { 0 }
		for i in start .. g.network_chat.len {
			line := g.network_chat[i]
			line_y := h - 100 + f32(i - start) * 10
			ui.rect(2, line_y - 1, ui.text_width(line, 1) + 4, 10, 0x60000000)
			ui.text(line, 4, line_y, 0xffffffff, true, 1)
		}
	}
	gx := input.mouse_x / ui.scale
	gy := input.mouse_y / ui.scale
	if g.screen == .inventory {
		draw_inventory_ui(mut ui, mut gui, mut g, mut block_models, atlas, mut input.inv_ui, catalog, gx, gy, now)
	}
	if g.screen == .playing && input.inv_ui.gamemode_switcher {
		draw_gamemode_switcher(mut ui, gui, g, mut block_models, atlas, input.inv_ui.switcher_index)
	}
	if g.screen == .pause {
		ui.rect(0, 0, w, h, 0xa0000000)
		bx := f32(math.floor((w - 200) / 2))
		centered(mut ui, 'Game Menu', h / 2 - 50, 0xffffffff, true)
		for idx, label in ['Back to Game', 'Save and Quit'] {
			y := h / 2 - 24 + f32(idx * 28)
			hov := gx >= bx && gx < bx + 200 && gy >= y && gy < y + 20
			btn_tex := if hov && gui.button_highlighted.id != 0 {
				gui.button_highlighted
			} else {
				gui.button
			}
			if btn_tex.id != 0 {
				ui.sprite_full(btn_tex, bx, y, 200, 20, 0xffffffff)
			} else {
				ui.rect(bx, y, 200, 20, 0xff000000)
				ui.rect(bx + 1, y + 1, 198, 18, if hov { u32(0xff8080a0) } else { u32(0xff6f6f6f) })
				ui.rect(bx + 1, y + 1, 198, 1, 0xffa0a0a0)
			}
			text_color := if hov { u32(0xffffffa0) } else { u32(0xffffffff) }
			ui.text(label, f32(math.floor(bx + (200 - ui.text_width(label, 1)) / 2)), y + 6, text_color, true, 1)
		}
	}
}
