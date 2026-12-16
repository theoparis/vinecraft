module app

import math
import sync
import vinecraft.blocks
import vinecraft.cli
import vinecraft.gameplay
import vinecraft.network
import vinecraft.render
import vinecraft.storage
import vinecraft.world
import vinecraft.worldgen

pub enum Screen {
	loading
	playing
	inventory
	pause
}

pub struct BrokenBlock {
pub:
	id blocks.BlockId
	x  int
	y  int
	z  int
}

@[heap]
pub struct Game {
pub:
	options cli.Options
pub mut:
	world                      &world.World        = unsafe { nil }
	store                      &storage.LevelStore = unsafe { nil }
	registry                   &blocks.Registry    = unsafe { nil }
	generator                  &worldgen.WorldGen  = unsafe { nil }
	player_state               gameplay.Player
	entities                   gameplay.EntityWorld
	camera                     render.Camera
	camera_mode                gameplay.CameraMode = .first_person
	hit                        gameplay.RayHit
	updates                    gameplay.BlockUpdates
	script                     Script
	screen                     Screen = .loading
	inventory                  gameplay.Inventory
	selected                   int
	radius                     int = 10
	ticks                      i64 = 1000
	time_rate                  f32 = 1
	time_drift                 f64
	frozen                     bool
	show_debug_info            bool
	show_hud                   bool = true
	spawn_pending              bool = true
	had_saved_player           bool
	quit_requested             bool
	pending_screenshot         string
	renderer_idle              bool
	broken                     []BrokenBlock
	name_timer                 f64
	toast_timer                f64
	toast                      string
	fps                        f64
	frame_ms                   f64
	threads                    int
	autosave_timer             f64
	damage_flash               f64
	physics_accum              f64
	update_accum               f64
	tick_accum                 f64
	break_cooldown             f64
	place_cooldown             f64
	last_error                 string
	health                     f32                       = 20
	food                       int                       = 20
	network_client             &network.ClientConnection = unsafe { nil }
	network_thread             thread
	network_mutex              sync.Mutex
	network_events             []network.PlayEvent
	network_error              string
	network_closing            bool
	network_has_position       bool
	network_has_time           bool
	network_player_loaded_sent bool
	network_move_accum         f64
	network_last_x             f64
	network_last_y             f64
	network_last_z             f64
	network_last_yaw           f32
	network_last_pitch         f32
	network_sent_any           bool
	network_chat               []string
	java_block_cache           []blocks.BlockId
}

pub fn (g &Game) player() &gameplay.Player { return unsafe { &g.player_state } }

pub fn (g &Game) target() gameplay.RayHit { return g.hit }

pub fn (g &Game) get_block(x int, y int, z int) blocks.BlockId { return g.world.get_block(x, y, z) }

pub fn (g &Game) block_name(id blocks.BlockId) string { return g.registry.info(id).name }

pub fn (g &Game) column_loaded(x int, z int) bool { return g.world.column_loaded(x, z) }

pub fn (g &Game) world_settled() bool {
	cx := int(math.floor(g.player_state.pos.x / 16))
	cz := int(math.floor(g.player_state.pos.z / 16))
	return g.world.all_loaded_around(cx, cz, g.radius + 1) && g.world.inflight_count() == 0 && g.renderer_idle
}

pub fn (mut g Game) set_block(x int, y int, z int, name string, states blocks.StateMap) bool {
	mut id := blocks.BlockId(0)
	if name != 'air' {
		id = if states.len == 0 {
			g.registry.find(name)
		} else {
			g.registry.lookup_or_register(name, states)
		}
	}
	if !g.world.set_block(x, y, z, id) { return false }
	g.updates.notify(x, y, z, 1)
	return true
}

pub fn (g &Game) game_mode() gameplay.GameMode {
	return g.player_state.game_mode
}

pub fn (mut g Game) set_game_mode(mode gameplay.GameMode) {
	g.player_state.game_mode = mode
	if mode.noclip() {
		g.player_state.flying = true
	} else if !mode.can_fly() {
		g.player_state.flying = false
	}
	if !mode.takes_damage() {
		g.player_state.fall_distance = 0
		g.player_state.pending_fall_damage = 0
		g.damage_flash = 0
	}
	if g.store != unsafe { nil } {
		g.store.info.game_type = int(mode)
	}
	if mode == .spectator && g.screen == .inventory {
		g.inventory.return_transient_items()
		g.screen = .playing
	}
	g.toast = 'Game mode: ${mode}'
	g.toast_timer = 2
}

pub fn (mut g Game) toggle_camera() {
	g.camera_mode = g.camera_mode.next()
}

pub fn (mut g Game) set_camera_mode(mode gameplay.CameraMode) {
	g.camera_mode = mode
}

pub fn (mut g Game) break_block() {
	mode := g.player_state.game_mode
	if !mode.can_modify_blocks() {
		return
	}
	g.player_state.trigger_swing()
	if g.network_client != unsafe { nil } {
		if !g.hit.hit { return }
		mut client := g.network_client
		client.send_player_action(0, g.hit.x, g.hit.y, g.hit.z, g.hit.face) or {
			g.last_error = 'break block: ${err.msg()}'
		}
		if !mode.instant_break() {
			client.send_player_action(2, g.hit.x, g.hit.y, g.hit.z, g.hit.face) or {
				g.last_error = 'break block: ${err.msg()}'
			}
		}
		client.send_swing(0) or {}
		return
	}
	mut w := gameplay.World(g.world)
	id := break_target(mut w, mut g.updates, g.hit, mode.instant_break())
	if id != 0 {
		g.broken << BrokenBlock{ id: id, x: g.hit.x, y: g.hit.y, z: g.hit.z }
		if !mode.is_creative() {
			mut base := g.registry.find(g.registry.info(id).name)
			if base == 0 { base = id }
			if base != 0 {
				g.inventory.add_item(base, 1)
			}
		}
	}
}

pub fn (mut g Game) place_block() {
	mode := g.player_state.game_mode
	if !mode.can_modify_blocks() {
		return
	}
	g.player_state.trigger_swing()
	if g.network_client != unsafe { nil } {
		if !g.hit.hit { return }
		cx := f32(g.hit.point.x - math.floor(g.hit.point.x))
		cy := f32(g.hit.point.y - math.floor(g.hit.point.y))
		cz := f32(g.hit.point.z - math.floor(g.hit.point.z))
		mut client := g.network_client
		client.send_use_item_on(g.hit.x, g.hit.y, g.hit.z, g.hit.face, cx, cy, cz) or {
			g.last_error = 'place block: ${err.msg()}'
		}
		client.send_swing(0) or {}
		return
	}
	held := g.inventory.hotbar_id(g.selected)
	if held == 0 {
		return
	}
	mut w := gameplay.World(g.world)
	if place_target(mut w, mut g.registry, mut g.updates, g.hit, held, g.player_state) {
		if !mode.is_creative() {
			g.inventory.consume_slot(g.selected, 1)
		}
	}
}

pub fn (mut g Game) pick_block() {
	if !g.hit.hit || !g.player_state.game_mode.has_hotbar() { return }
	if g.network_client != unsafe { nil } && g.network_client.protocol_version >= 769 {
		mut client := g.network_client
		client.send_pick_item_from_block(g.hit.x, g.hit.y, g.hit.z, false) or {
			g.last_error = 'pick block: ${err.msg()}'
		}
		return
	}
	id := g.world.get_block(g.hit.x, g.hit.y, g.hit.z)
	mut base := g.registry.find(g.registry.info(id).name)
	if base == 0 { base = id }
	if base == 0 { return }
	for i in 0 .. gameplay.hotbar_slots {
		if g.inventory.hotbar_id(i) == base {
			g.select_slot(i)
			return
		}
	}
	if !g.player_state.game_mode.is_creative() {
		for i in gameplay.hotbar_slots .. gameplay.total_slots {
			if !g.inventory.slots[i].empty() && g.inventory.slots[i].id == base {
				g.inventory.swap_with_hotbar(i, g.selected)
				g.name_timer = 2
				return
			}
		}
		return
	}
	g.inventory.set_slot(g.selected, base, gameplay.max_stack_size)
	if g.network_client != unsafe { nil } {
		g.sync_network_creative_slot(player_container_slot(g.selected), g.inventory.slots[g.selected])
	}
	g.name_timer = 2
}

pub fn (mut g Game) select_slot(slot int) {
	next := ((slot % 9) + 9) % 9
	changed := next != g.selected
	g.selected = next
	g.name_timer = 2
	if changed && g.network_client != unsafe { nil } {
		mut client := g.network_client
		client.send_set_carried_item(g.selected) or {
			g.last_error = 'held slot: ${err.msg()}'
		}
	}
}

pub fn (g &Game) time_of_day() render.TimeOfDay {
	return render.TimeOfDay{ ticks: g.ticks, partial: g.tick_accum + g.time_drift }
}

pub fn (mut g Game) set_time(ticks i64) {
	g.ticks = ticks
	g.tick_accum = 0
	g.time_drift = 0
}

pub fn (mut g Game) freeze_time() { g.frozen = true }

pub fn (mut g Game) toggle_inventory() {
	if g.screen == .inventory {
		g.inventory.return_transient_items()
		g.screen = .playing
		if g.network_client != unsafe { nil } {
			mut client := g.network_client
			client.send_container_close(0) or {
				g.last_error = 'close container: ${err.msg()}'
			}
		}
	} else if g.player_state.game_mode != .spectator {
		g.screen = .inventory
	}
}

pub fn (mut g Game) set_radius(radius int) { g.radius = radius }

pub fn (mut g Game) show_debug() { g.show_debug_info = true }

pub fn (mut g Game) request_screenshot(path string) { g.pending_screenshot = path }

pub fn (mut g Game) quit() { g.quit_requested = true }

pub fn (mut g Game) damage_player(amount f32) {
	if amount <= 0 || g.network_client != unsafe { nil } || !g.player_state.game_mode.takes_damage() {
		return
	}
	g.health = f32(math.max(0.0, f64(g.health - amount)))
	g.damage_flash = 0.35
	if g.health <= 0 {
		g.respawn()
	}
}

fn (mut g Game) respawn() {
	g.health = 20
	g.food = 20
	g.damage_flash = 0.5
	g.player_state.vel = gameplay.Vec3{}
	g.player_state.on_ground = false
	g.player_state.flying = false
	g.player_state.fall_distance = 0
	g.player_state.pending_fall_damage = 0
	g.physics_accum = 0
	if g.store != unsafe { nil } && g.store.info.spawn_set {
		g.player_state.pos = gameplay.Vec3{
			x: f64(g.store.info.spawn_x) + 0.5
			y: f64(g.store.info.spawn_y) + 0.01
			z: f64(g.store.info.spawn_z) + 0.5
		}
		g.screen = .loading
		g.spawn_pending = true
	}
	g.toast = 'Respawned'
	g.toast_timer = 2
}

pub fn (mut g Game) save() { g.save_all(true) or { g.last_error = err.msg() } }

pub fn (mut g Game) save_all(wait bool) ! {
	if g.network_client != unsafe { nil } || g.options.no_save { return }
	g.world.save_dirty(wait)!
	if !g.spawn_pending {
		g.store.save_player(saved_player(g.player_state, g.inventory, g.selected, g.health, g.registry))!
	}
	g.store.info.time = g.ticks
	g.store.write_level_dat()!
}

// update advances streaming, script, fixed-step physics, ticks and targeting.
pub fn (mut g Game) update(dt f64, now f64, input gameplay.MoveInput, left bool, right bool, width int, height int) {
	if g.network_client != unsafe { nil } {
		g.drain_network_events()
	}
	g.world.update(g.player_state.pos.x, g.player_state.pos.z, g.radius)
	for e in g.world.take_errors() { eprintln('world: ${e}') }
	if g.screen == .loading {
		eye := g.player_state.eye()
		g.camera.pos = render.Vec3d{ x: eye.x, y: eye.y, z: eye.z }
		g.camera.yaw = g.player_state.yaw
		g.camera.pitch = g.player_state.pitch
		cx := int(math.floor(g.player_state.pos.x / 16))
		cz := int(math.floor(g.player_state.pos.z / 16))
		if g.network_client != unsafe { nil } {
			if g.network_has_position && g.world.column_loaded(cx, cz) {
				g.screen = .playing
				if !g.network_player_loaded_sent {
					mut client := g.network_client
					client.send_player_loaded() or { g.last_error = 'send player loaded: ${err.msg()}' }
					g.network_player_loaded_sent = true
				}
			}
			return
		}
		mut ready := true
		for x := cx - 1; x <= cx + 1; x++ {
			for z := cz - 1; z <= cz + 1; z++ { if !g.world.column_loaded(x, z) { ready = false } }
		}
		if ready && g.spawn_pending {
			if !g.had_saved_player && g.options.start_pos == none {
				x := int(math.floor(g.player_state.pos.x))
				z := int(math.floor(g.player_state.pos.z))
				for y := gameplay.max_y - 1; y > gameplay.min_y; y-- {
					bi := g.registry.info(g.world.get_block(x, y, z))
					if bi.solid() && bi.flags & blocks.bf_leaves == 0 {
						g.player_state.pos.y = y + 1.001
						break
					}
				}
			}
			g.spawn_pending = false
			g.screen = .playing
		}
		return
	}
	mut host := ScriptHost(g)
	scripted := g.script.advance(mut host, now, g.pending_screenshot != '')
	movement := if forced := scripted { forced } else { input }
	g.physics_accum += dt
	mut steps := 0
	for g.physics_accum >= 1.0 / 60.0 && steps < 6 {
		g.player_state.update(1.0 / 60.0, movement, gameplay.World(g.world))
		if g.player_state.pending_fall_damage > 0 {
			damage := g.player_state.pending_fall_damage
			g.player_state.pending_fall_damage = 0
			g.damage_player(damage)
		}
		g.physics_accum -= 1.0 / 60.0
		steps++
	}
	if steps == 6 { g.physics_accum = 0 }
	if g.network_client == unsafe { nil } && g.player_state.pos.y < gameplay.min_y - 64 {
		g.player_state.pos.y = 200
		g.player_state.vel = gameplay.Vec3{}
	}
	if g.network_client != unsafe { nil } {
		g.send_network_movement(dt)
	} else {
		g.update_accum += dt
		mut w := gameplay.World(g.world)
		for _ in 0 .. 4 {
			if g.update_accum < 0.05 { break }
			g.updates.tick(mut w)
			g.update_accum -= 0.05
		}
	}
	if g.update_accum > 0.2 { g.update_accum = 0 }
	if !g.frozen && g.time_rate != 0 {
		g.tick_accum += dt * 20.0 * f64(g.time_rate)
		whole := i64(math.floor(g.tick_accum))
		if whole != 0 {
			g.ticks += whole
			g.tick_accum -= f64(whole)
		}
	}
	if g.time_drift != 0 {
		g.time_drift *= math.exp(-dt * 4.0)
		if math.abs(g.time_drift) < 0.001 {
			g.time_drift = 0
		}
	}
	g.entities.update(dt)
	eye := g.player_state.eye()
	pf := gameplay.Vec3{
		x: -math.sin(f64(g.player_state.yaw)) * math.cos(f64(g.player_state.pitch))
		y: -math.sin(f64(g.player_state.pitch))
		z: math.cos(f64(g.player_state.yaw)) * math.cos(f64(g.player_state.pitch))
	}
	g.camera.aspect = f32(width) / f32(if height > 0 { height } else { 1 })
	g.camera.fovy = f32((70 + if g.player_state.sprinting { 6 } else { 0 }) * math.pi / 180)
	g.camera.zfar = f32(math.max(160, g.radius * 32))
	match g.camera_mode {
		.first_person {
			g.camera.pos = render.Vec3d{ x: eye.x, y: eye.y, z: eye.z }
			g.camera.yaw = g.player_state.yaw
			g.camera.pitch = g.player_state.pitch
		}
		.third_person_back, .third_person_front {
			sign := if g.camera_mode == .third_person_back { f64(-1.0) } else { f64(1.0) }
			cam_dir := gameplay.Vec3{ x: pf.x * sign, y: pf.y * sign, z: pf.z * sign }
			mut dist := f64(4.0)
			if g.network_client == unsafe { nil } || g.world.column_loaded(int(math.floor(eye.x / 16)), int(math.floor(eye.z / 16))) {
				for step := 0.2; step <= 4.0; step += 0.1 {
					px := int(math.floor(eye.x + cam_dir.x * step))
					py := int(math.floor(eye.y + cam_dir.y * step))
					pz := int(math.floor(eye.z + cam_dir.z * step))
					if g.registry.info(g.world.get_block(px, py, pz)).solid() {
						dist = math.max(0.5, step - 0.25)
						break
					}
				}
			}
			g.camera.pos = render.Vec3d{
				x: eye.x + cam_dir.x * dist
				y: eye.y + cam_dir.y * dist
				z: eye.z + cam_dir.z * dist
			}
			if g.camera_mode == .third_person_back {
				g.camera.yaw = g.player_state.yaw
				g.camera.pitch = g.player_state.pitch
			} else {
				g.camera.yaw = g.player_state.yaw + f32(math.pi)
				g.camera.pitch = -g.player_state.pitch
			}
		}
	}
	if g.player_state.game_mode == .spectator {
		g.hit = gameplay.RayHit{}
	} else if g.network_client == unsafe { nil } || g.world.column_loaded(int(math.floor(eye.x / 16)), int(math.floor(eye.z / 16))) {
		g.hit = gameplay.raycast(gameplay.World(g.world), eye, pf, g.player_state.game_mode.reach())
	} else {
		g.hit = gameplay.RayHit{}
	}
	g.break_cooldown = math.max(0, g.break_cooldown - dt)
	g.place_cooldown = math.max(0, g.place_cooldown - dt)
	if g.screen == .playing {
		if left && g.break_cooldown <= 0 {
			g.break_block()
			g.break_cooldown = 0.2
		}
		if right && g.place_cooldown <= 0 {
			g.place_block()
			g.place_cooldown = 0.2
		}
	}
	g.name_timer = math.max(0, g.name_timer - dt)
	g.toast_timer = math.max(0, g.toast_timer - dt)
	g.damage_flash = math.max(0, g.damage_flash - dt)
	g.autosave_timer += dt
	if g.autosave_timer > 30 {
		g.autosave_timer = 0
		g.save_all(false) or { g.last_error = err.msg() }
	}
}
