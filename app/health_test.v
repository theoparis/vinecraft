module app

import vinecraft.blocks
import vinecraft.gameplay
import vinecraft.world

fn test_damage_and_respawn_by_gamemode() {
	mut g := &Game{}
	// Default singleplayer mode is creative: health is unused and damage is ignored.
	assert g.game_mode() == .creative
	assert !g.game_mode().shows_health()
	assert !g.game_mode().takes_damage()
	g.damage_player(10)
	assert g.health == 20
	assert g.damage_flash == 0

	// Spectator also ignores damage and hides health.
	g.set_game_mode(.spectator)
	assert !g.game_mode().shows_health()
	assert !g.game_mode().takes_damage()
	g.damage_player(10)
	assert g.health == 20

	// Survival shows health, takes damage, and respawns at 0 HP.
	g.set_game_mode(.survival)
	assert g.game_mode().shows_health()
	assert g.game_mode().takes_damage()
	g.damage_player(5)
	assert g.health == 15
	assert g.damage_flash > 0
	g.damage_player(50)
	assert g.health == 20
	assert g.toast == 'Respawned'
	g.damage_player(0)
	assert g.health == 20

	// Adventure shows health and takes damage.
	g.set_game_mode(.adventure)
	assert g.game_mode().shows_health()
	assert g.game_mode().takes_damage()
	g.damage_player(4)
	assert g.health == 16
}

fn test_fall_update_applies_damage_only_in_survival() {
	reg := blocks.new_registry()
	mut w := world.new_network_world(reg)
	mut sections := [][]blocks.BlockId{len: blocks.num_subs}
	mut sec := []blocks.BlockId{len: 4096}
	stone := reg.find('stone')
	for x in 0 .. 16 {
		for z in 0 .. 16 {
			sec[blocks.sub_index(x, 4, z)] = stone
		}
	}
	sections[10] = sec // y = 96..111; block at local y=4 is y=100
	w.put_chunk(0, 0, sections)

	// Creative fall: lands cleanly with zero fall damage.
	mut gc := &Game{
		world:         w
		registry:      reg
		screen:        .playing
		spawn_pending: false
		radius:        2
	}
	assert gc.game_mode() == .creative
	gc.player_state.pos = gameplay.Vec3{ x: 0.5, y: 105.0, z: 0.5 }
	for i in 0 .. 200 {
		gc.update(1.0 / 60.0, f64(i) / 60.0, gameplay.MoveInput{}, false, false, 640, 360)
	}
	assert gc.player_state.on_ground
	assert gc.health == 20
	assert gc.damage_flash == 0

	// Survival fall: takes 1 HP fall damage from 4-block drop.
	mut gs := &Game{
		world:         w
		registry:      reg
		screen:        .playing
		spawn_pending: false
		radius:        2
	}
	gs.set_game_mode(.survival)
	gs.player_state.pos = gameplay.Vec3{ x: 0.5, y: 105.0, z: 0.5 }
	for i in 0 .. 200 {
		gs.update(1.0 / 60.0, f64(i) / 60.0, gameplay.MoveInput{}, false, false, 640, 360)
	}
	assert gs.player_state.on_ground
	assert gs.health == 19
}
