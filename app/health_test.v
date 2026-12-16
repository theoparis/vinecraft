module app

import vinecraft.blocks
import vinecraft.gameplay
import vinecraft.world

fn test_damage_and_respawn() {
	mut g := &Game{}
	assert g.health == 20
	g.damage_player(5)
	assert g.health == 15
	assert g.damage_flash > 0
	g.damage_player(50)
	assert g.health == 20
	assert g.toast == 'Respawned'
	g.damage_player(0)
	assert g.health == 20
}

fn test_fall_update_applies_damage() {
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
	mut g := &Game{
		world:         w
		registry:      reg
		screen:        .playing
		spawn_pending: false
		radius:        2
	}
	g.player_state.pos = gameplay.Vec3{ x: 0.5, y: 105.0, z: 0.5 }
	for i in 0 .. 200 {
		g.update(1.0 / 60.0, f64(i) / 60.0, gameplay.MoveInput{}, false, false, 640, 360)
	}
	assert g.player_state.on_ground
	assert g.health == 19
}
