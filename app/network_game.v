module app

import math
import vinecraft.blocks
import vinecraft.cli
import vinecraft.gameplay
import vinecraft.network
import vinecraft.world

const java_block_unmapped = u16(0xffff)

fn (mut g Game) java_block_id(state_id int) blocks.BlockId {
	if state_id <= 0 {
		return 0
	}
	if state_id < g.java_block_cache.len {
		cached := g.java_block_cache[state_id]
		if cached != java_block_unmapped {
			return cached
		}
	}
	mut id := blocks.BlockId(0)
	if state := g.network_client.java_block_state(state_id) {
		if state.name != '' && state.name !in ['air', 'cave_air', 'void_air', 'structure_void'] {
			id = g.registry.lookup_or_register_java('minecraft:${state.name}', state.props)
		}
	}
	if state_id >= g.java_block_cache.len {
		new_len := state_id + 4096
		mut grown := []blocks.BlockId{len: new_len, init: java_block_unmapped}
		if g.java_block_cache.len > 0 {
			copy(mut grown, g.java_block_cache)
		}
		g.java_block_cache = grown
	}
	g.java_block_cache[state_id] = id
	return id
}

fn (mut g Game) apply_chunk_event(ev network.ChunkEvent) {
	mut sections := [][]blocks.BlockId{len: blocks.num_subs}
	// Standard 1.18+ dimensions are 384 blocks tall (24 sections, min_y -64)
	// or 256 blocks tall (16 sections, min_y 0 -> section offset 4).
	offset := if ev.sections.len == 16 { 4 } else { 0 }
	for si, states in ev.sections {
		target := si + offset
		if target < 0 || target >= blocks.num_subs || states.len == 0 {
			continue
		}
		mut out := []blocks.BlockId{len: 4096}
		mut any_nonzero := false
		mut last_state := i32(-1)
		mut last_id := blocks.BlockId(0)
		for i, state in states {
			if state == 0 {
				continue
			}
			id := if state == last_state {
				last_id
			} else {
				mapped := g.java_block_id(int(state))
				last_state = state
				last_id = mapped
				mapped
			}
			if id != 0 {
				out[i] = id
				any_nonzero = true
			}
		}
		sections[target] = if any_nonzero {
			out
		} else {
			[]blocks.BlockId{}
		}
	}
	g.world.put_chunk(ev.x, ev.z, sections)
}

fn (mut g Game) apply_time_event(event network.TimeEvent) {
	if !event.has_clock {
		return
	}
	old_visual := f64(g.ticks) + g.tick_accum + g.time_drift
	g.ticks = event.time_of_day
	g.tick_accum = f64(event.partial_tick)
	g.time_rate = event.rate
	g.frozen = event.rate == 0
	new_base := f64(g.ticks) + g.tick_accum
	diff := old_visual - new_base
	if g.network_has_time && g.screen != .loading && !g.frozen && math.abs(diff) <= 40.0 {
		g.time_drift = diff
	} else {
		g.time_drift = 0
	}
	g.network_has_time = true
}

fn (mut g Game) apply_block_state(x int, y int, z int, state_id int) {
	id := g.java_block_id(state_id)
	g.world.set_block(x, y, z, id)
}

fn (mut g Game) push_network_chat(message string) {
	if message.trim_space() == '' {
		return
	}
	println('[chat] ${message}')
	g.network_chat << message
	if g.network_chat.len > 12 {
		g.network_chat = g.network_chat[g.network_chat.len - 12..].clone()
	}
}

fn (mut g Game) drain_network_events() {
	g.network_mutex.@lock()
	events := g.network_events.clone()
	g.network_events.clear()
	error_text := g.network_error
	g.network_error = ''
	g.network_mutex.unlock()
	if error_text != '' {
		g.last_error = 'server: ${error_text}'
		g.quit_requested = true
	}
	for event in events {
		match event {
			network.ChunkEvent {
				g.apply_chunk_event(event)
			}
			network.BlockUpdateEvent {
				g.apply_block_state(event.x, event.y, event.z, int(event.state_id))
			}
			network.SectionBlocksEvent {
				for update in event.updates {
					g.apply_block_state(update.x, update.y, update.z, int(update.state_id))
				}
			}
			network.ChunkUnloadEvent {
				g.world.remove_chunk(event.x, event.z)
			}
			network.PositionEvent {
				g.player_state.pos = gameplay.Vec3{
					x: event.x
					y: event.y
					z: event.z
				}
				g.player_state.vel = gameplay.Vec3{}
				g.player_state.yaw = f32(event.yaw * math.pi / 180.0)
				g.player_state.pitch = f32(event.pitch * math.pi / 180.0)
				g.network_has_position = true
				g.network_last_yaw = event.yaw
				g.network_last_pitch = event.pitch
			}
			network.ChatEvent {
				if event.overlay {
					g.toast = event.message
					g.toast_timer = 3
				} else {
					g.push_network_chat(event.message)
				}
			}
			network.TimeEvent {
				g.apply_time_event(event)
			}
			network.HealthEvent {
				if event.health < g.health && g.player_state.game_mode.takes_damage() {
					g.damage_flash = 0.35
				}
				g.health = event.health
				g.food = event.food
			}
			network.GameModeEvent {
				g.set_game_mode(gameplay.game_mode_from_int(event.mode))
			}
			network.DisconnectEvent {
				g.last_error = 'disconnected: ${event.reason}'
				g.quit_requested = true
			}
			network.NoEvent {}
		}
	}
}

fn (mut g Game) send_network_movement(dt f64) {
	if g.network_client == unsafe { nil } || !g.network_has_position {
		return
	}
	g.network_move_accum += dt
	if g.network_move_accum < 0.05 {
		return
	}
	g.network_move_accum = 0
	yaw_deg := f32(g.player_state.yaw * 180.0 / math.pi)
	pitch_deg := f32(g.player_state.pitch * 180.0 / math.pi)
	rotated := math.abs(yaw_deg - g.network_last_yaw) > 0.01
		|| math.abs(pitch_deg - g.network_last_pitch) > 0.01
	moved := math.abs(g.player_state.pos.x - g.network_last_x) > 0.0005
		|| math.abs(g.player_state.pos.y - g.network_last_y) > 0.0005
		|| math.abs(g.player_state.pos.z - g.network_last_z) > 0.0005
	if !g.network_sent_any || rotated || moved {
		mut client := g.network_client
		client.send_player_move(g.player_state.pos.x, g.player_state.pos.y, g.player_state.pos.z,
			yaw_deg, pitch_deg, g.player_state.on_ground, rotated || !g.network_sent_any) or {
			g.last_error = 'send position: ${err.msg()}'
		}
		g.network_last_x = g.player_state.pos.x
		g.network_last_y = g.player_state.pos.y
		g.network_last_z = g.player_state.pos.z
		g.network_last_yaw = yaw_deg
		g.network_last_pitch = pitch_deg
		g.network_sent_any = true
	}
	mut client := g.network_client
	client.send_client_tick_end() or { g.last_error = 'send tick end: ${err.msg()}' }
}

fn network_reader(mut g Game) {
	mut client := g.network_client
	for {
		play_event := client.read_play_event() or {
			g.network_mutex.@lock()
			if !g.network_closing {
				g.network_error = err.msg()
			}
			g.network_mutex.unlock()
			return
		}
		g.network_mutex.@lock()
		g.network_events << play_event
		g.network_mutex.unlock()
	}
}

pub fn new_network_game(opt cli.Options) !&Game {
	reg := blocks.new_registry()
	mut client := network.connect(opt.server, network.ConnectConfig{
		username: opt.username
	})!
	mut w := world.new_network_world(reg)
	inventory, selected := initial_inventory(reg, none)
	raw_mode := if client.game_mode != 0 { client.game_mode } else { client.join_info.game_mode }
	mode := gameplay.game_mode_from_int(raw_mode)
	mut g := &Game{
		options:          opt
		registry:         reg
		world:            w
		network_client:   client
		inventory:        inventory
		selected:         selected
		radius:           if opt.render_distance < 2 {
			2
		} else if opt.render_distance > 32 {
			32
		} else {
			opt.render_distance
		}
		ticks:            6000
		spawn_pending:    false
		had_saved_player: true
		script:           new_script(opt.script)
		java_block_cache: []blocks.BlockId{len: 32768, init: java_block_unmapped}
	}
	g.player_state.game_mode = mode
	if mode.noclip() {
		g.player_state.flying = true
	} else if !mode.can_fly() {
		g.player_state.flying = false
	}
	g.network_thread = spawn network_reader(mut g)
	return g
}
