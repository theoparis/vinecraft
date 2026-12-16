module app

import math
import os
import time
import sokol.sapp
import vinecraft.gameplay

pub struct Input {
pub mut:
	keys         [512]bool
	left         bool
	right        bool
	mouse_x      f32
	mouse_y      f32
	dx           f32
	dy           f32
	last_w       f64 = -10
	last_space   f64 = -10
	sprint_latch bool
	f3_chord     bool
	inv_ui       InventoryUiState
}

fn (i Input) key(k sapp.KeyCode) bool { return i.keys[int(k)] }

fn (i Input) shift_down(e &sapp.Event) bool {
	return i.key(.left_shift) || i.key(.right_shift) || (e.modifiers & u32(sapp.Modifier.shift)) != 0
}

fn mode_to_switcher_index(mode gameplay.GameMode) int {
	modes := switcher_modes()
	for idx, m in modes {
		if m == mode {
			return idx
		}
	}
	return 0
}

pub fn (mut i Input) event(mut g Game, e &sapp.Event, now f64, ui_width f32, ui_height f32, ui_scale f32, catalog CreativeCatalog) {
	match e.@type {
		.unfocused {
			if g.screen == .playing {
				g.screen = .pause
				sapp.lock_mouse(false)
			}
			i.keys = [512]bool{}
			i.left = false
			i.right = false
			i.f3_chord = false
			i.inv_ui.dragging_scroll = false
			i.inv_ui.gamemode_switcher = false
		}
		.quit_requested { g.quit_requested = true }
		.mouse_move {
			i.mouse_x = e.mouse_x
			i.mouse_y = e.mouse_y
			if g.screen == .playing && !i.inv_ui.gamemode_switcher {
				i.dx += e.mouse_dx
				i.dy += e.mouse_dy
			} else if g.screen == .inventory && i.inv_ui.dragging_scroll {
				i.inv_ui.update_scroll_from_mouse(g, catalog, ui_width, ui_height, e.mouse_y / ui_scale)
			}
		}
		.mouse_scroll {
			if g.screen == .playing {
				if e.scroll_y > 0 {
					g.select_slot(g.selected - 1)
				} else if e.scroll_y < 0 {
					g.select_slot(g.selected + 1)
				}
			} else if g.screen == .inventory && g.player_state.game_mode.has_creative_inventory()
				&& i.inv_ui.active_tab != tab_survival_inv {
				items := catalog.filtered_items(i.inv_ui.active_tab, i.inv_ui.search_query, g.registry)
				max_sc := creative_max_scroll(items.len)
				i.inv_ui.scroll = int(math.max(0, math.min(max_sc, i.inv_ui.scroll - int(e.scroll_y))))
			}
		}
		.mouse_down {
			if g.screen == .playing {
				if i.inv_ui.gamemode_switcher {
					gx := e.mouse_x / ui_scale
					gy := e.mouse_y / ui_scale
					sw := f32(125)
					sh := f32(75)
					px := f32(math.floor((ui_width - sw) / 2))
					py := f32(math.floor((ui_height - sh) / 2))
					modes := switcher_modes()
					for idx in 0 .. 4 {
						sx := px + 6 + f32(idx * 29)
						sy := py + 28
						if in_rect(gx, gy, sx, sy, 26, 26) {
							g.set_game_mode(modes[idx])
							i.inv_ui.gamemode_switcher = false
							sapp.lock_mouse(true)
							return
						}
					}
					i.inv_ui.gamemode_switcher = false
					sapp.lock_mouse(true)
					return
				}
				match e.mouse_button {
					.left {
						i.left = true
						g.break_cooldown = 0
					}
					.right {
						i.right = true
						g.place_cooldown = 0
					}
					.middle { g.pick_block() }
					else {}
				}
			} else if g.screen == .inventory || g.screen == .pause {
				x := e.mouse_x / ui_scale
				y := e.mouse_y / ui_scale
				if g.screen == .inventory {
					if e.mouse_button == .left || e.mouse_button == .right {
						i.inv_ui.handle_click(mut g, catalog, ui_width, ui_height, x, y,
							e.mouse_button == .right, i.shift_down(e))
					}
				} else {
					bx := math.floor((ui_width - 200) / 2)
					if x >= bx && x < bx + 200 {
						if y >= ui_height / 2 - 24 && y < ui_height / 2 - 4 {
							g.screen = .playing
							sapp.lock_mouse(true)
						} else if y >= ui_height / 2 + 4 && y < ui_height / 2 + 24 {
							g.quit_requested = true
						}
					}
				}
			}
		}
		.mouse_up {
			if e.mouse_button == .left {
				i.left = false
				i.inv_ui.dragging_scroll = false
			}
			if e.mouse_button == .right { i.right = false }
		}
		.char {
			if i.inv_ui.search_focused(g) {
				i.inv_ui.handle_char(e.char_code)
			}
		}
		.key_up {
			if int(e.key_code) < i.keys.len { i.keys[int(e.key_code)] = false }
			if e.key_code == .w { i.sprint_latch = false }
			if e.key_code == .f3 {
				if i.inv_ui.gamemode_switcher {
					modes := switcher_modes()
					g.set_game_mode(modes[((i.inv_ui.switcher_index % 4) + 4) % 4])
					i.inv_ui.gamemode_switcher = false
					sapp.lock_mouse(true)
				} else if !i.f3_chord {
					g.show_debug_info = !g.show_debug_info
				}
				i.f3_chord = false
			}
		}
		.key_down {
			if int(e.key_code) < i.keys.len { i.keys[int(e.key_code)] = true }
			// Allow Backspace repeat in search field
			if e.key_code == .backspace && i.inv_ui.search_focused(g) {
				i.inv_ui.handle_backspace()
				return
			}
			if e.key_repeat { return }
			// While typing in Creative search field, only Escape closes inventory
			if i.inv_ui.search_focused(g) {
				if e.key_code == .escape {
					g.toggle_inventory()
					i.inv_ui.dragging_scroll = false
					sapp.lock_mouse(true)
				}
				return
			}
			// F3 chords in singleplayer: F3+F4 opens/cycles gamemode switcher, F3+N toggles Creative/Survival
			if i.key(.f3) && g.screen == .playing && g.network_client == unsafe { nil } {
				if e.key_code == .f4 {
					i.f3_chord = true
					if !i.inv_ui.gamemode_switcher {
						i.inv_ui.gamemode_switcher = true
						i.inv_ui.switcher_index = (mode_to_switcher_index(g.game_mode()) + 1) % 4
						sapp.lock_mouse(false)
					} else {
						i.inv_ui.switcher_index = (i.inv_ui.switcher_index + 1) % 4
					}
					return
				}
				if e.key_code == .n {
					i.f3_chord = true
					next := if g.game_mode() == .creative {
						gameplay.GameMode.survival
					} else {
						gameplay.GameMode.creative
					}
					g.set_game_mode(next)
					return
				}
			}
			if i.inv_ui.gamemode_switcher {
				match e.key_code {
					.f4 {
						i.inv_ui.switcher_index = (i.inv_ui.switcher_index + 1) % 4
					}
					.enter {
						modes := switcher_modes()
						g.set_game_mode(modes[((i.inv_ui.switcher_index % 4) + 4) % 4])
						i.inv_ui.gamemode_switcher = false
						sapp.lock_mouse(true)
					}
					.escape {
						i.inv_ui.gamemode_switcher = false
						sapp.lock_mouse(true)
					}
					else {}
				}
				return
			}
			if g.screen == .playing && e.key_code == .w {
				if now - i.last_w < 0.3 { i.sprint_latch = true }
				i.last_w = now
			}
			if g.screen == .playing && e.key_code == .space && g.player_state.game_mode.can_fly()
				&& !g.player_state.game_mode.noclip() {
				if now - i.last_space < 0.3 {
					g.player_state.flying = !g.player_state.flying
					g.player_state.vel.y = 0
				}
				i.last_space = now
			}
			match e.key_code {
				.escape {
					if g.screen == .playing {
						g.screen = .pause
						sapp.lock_mouse(false)
					} else if g.screen == .pause {
						g.screen = .playing
						sapp.lock_mouse(true)
					} else if g.screen == .inventory {
						g.toggle_inventory()
						i.inv_ui.dragging_scroll = false
						sapp.lock_mouse(true)
					}
				}
				.e {
					if g.screen == .playing || g.screen == .inventory {
						g.toggle_inventory()
						i.inv_ui.dragging_scroll = false
						sapp.lock_mouse(g.screen == .playing)
					}
				}
				.f1 { g.show_hud = !g.show_hud }
				.f3 {}
				.f4 {
					// Standalone F4 also opens/cycles gamemode switcher in singleplayer
					if g.screen == .playing && g.network_client == unsafe { nil } {
						i.inv_ui.gamemode_switcher = true
						i.inv_ui.switcher_index = (mode_to_switcher_index(g.game_mode()) + 1) % 4
						sapp.lock_mouse(false)
					}
				}
				.f2 {
					os.mkdir_all('screenshots') or { eprintln(err) }
					g.pending_screenshot = 'screenshots/${time.now().format_ss().replace(':', '.').replace(' ', '_')}.png'
					g.toast = 'Saved ${g.pending_screenshot}'
					g.toast_timer = 3
				}
				.f5 {
					if g.screen == .playing {
						g.toggle_camera()
					}
				}
				.f11 { sapp.toggle_fullscreen() }
				else {
					k := int(e.key_code)
					if k >= int(sapp.KeyCode._1) && k <= int(sapp.KeyCode._9) {
						slot := k - int(sapp.KeyCode._1)
						if g.screen == .playing {
							g.select_slot(slot)
						} else if g.screen == .inventory {
							i.inv_ui.handle_number_key(mut g, catalog, ui_width, ui_height,
								i.mouse_x / ui_scale, i.mouse_y / ui_scale, slot)
						}
					} else if g.screen == .playing {
						match e.key_code {
							.minus {
								g.radius = int(math.max(2, g.radius - 1))
								g.toast = 'Render distance: ${g.radius}'
								g.toast_timer = 2
							}
							.equal {
								g.radius = int(math.min(32, g.radius + 1))
								g.toast = 'Render distance: ${g.radius}'
								g.toast_timer = 2
							}
							.page_up { g.ticks += 1000 }
							.page_down { g.ticks -= 1000 }
							.t {
								g.frozen = !g.frozen
								g.toast = if g.frozen { 'Time frozen' } else { 'Time running' }
								g.toast_timer = 2
							}
							else {}
						}
					}
				}
			}
		}
		else {}
	}
}

pub fn (mut i Input) movement(mut g Game) gameplay.MoveInput {
	if g.screen != .playing || i.inv_ui.gamemode_switcher {
		i.dx = 0
		i.dy = 0
		return gameplay.MoveInput{}
	}
	g.player_state.yaw += i.dx * 0.0022
	g.player_state.pitch = f32(math.max(-1.553, math.min(1.553, g.player_state.pitch + i.dy * 0.0022)))
	i.dx = 0
	i.dy = 0
	return gameplay.MoveInput{
		forward: f32((if i.key(.w) { 1 } else { 0 }) - (if i.key(.s) { 1 } else { 0 }))
		strafe:  f32((if i.key(.d) { 1 } else { 0 }) - (if i.key(.a) { 1 } else { 0 }))
		jump:    i.key(.space)
		sneak:   i.key(.left_shift) || i.key(.right_shift)
		sprint:  i.key(.left_control) || i.sprint_latch
	}
}
