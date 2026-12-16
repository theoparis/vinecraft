module app

import net
import time
import vinecraft.blocks
import vinecraft.cli
import vinecraft.gameplay
import vinecraft.network

fn net_read_varint(mut conn net.TcpConn) !i32 {
	mut result := u32(0)
	for i in 0 .. 5 {
		mut buf := []u8{len: 1}
		n := conn.read(mut buf)!
		if n == 0 {
			return error('eof')
		}
		b := buf[0]
		result |= u32(b & 0x7f) << (7 * i)
		if (b & 0x80) == 0 {
			return i32(result)
		}
	}
	return error('varint too big')
}

fn net_read_packet(mut conn net.TcpConn) !(i32, []u8) {
	length := int(net_read_varint(mut conn)!)
	if length <= 0 || length > 2097151 {
		return error('bad packet length ${length}')
	}
	mut data := []u8{len: length}
	mut offset := 0
	for offset < length {
		n := conn.read(mut data[offset..])!
		if n == 0 {
			return error('eof')
		}
		offset += n
	}
	mut r := network.new_packet_reader(data)
	id := r.read_varint()!
	return id, data[r.pos..].clone()
}

fn net_send_packet(mut conn net.TcpConn, id i32, payload []u8) ! {
	mut data := network.encode_varint(id)
	data << payload
	mut out := network.encode_varint(i32(data.len))
	out << data
	conn.write(out)!
}

fn net_chunk_payload(x int, z int) []u8 {
	mut data := []u8{}
	for si in 0 .. 24 {
		stone := si == 8
		data << network.encode_u16(if stone { u16(4096) } else { u16(0) })
		data << network.encode_u16(0) // fluid count
		data << u8(0) // single-valued block palette
		data << network.encode_varint(if stone { i32(1) } else { i32(0) })
		data << u8(0) // single-valued biome palette
		data << network.encode_varint(0)
	}
	mut payload := []u8{}
	payload << network.encode_i32(x)
	payload << network.encode_i32(z)
	payload << network.encode_varint(0) // heightmaps
	payload << network.encode_byte_array(data)
	return payload
}

fn net_server_send_login_play(mut conn net.TcpConn) ! {
	mut p := []u8{}
	p << network.encode_i32(99)
	p << u8(0) // hardcore
	p << network.encode_varint(1)
	p << network.encode_string('minecraft:overworld')
	p << network.encode_varint(20)
	p << network.encode_varint(10)
	p << network.encode_varint(10)
	p << [u8(0), 0, 0] // reduced debug, respawn screen, limited crafting
	p << network.encode_varint(0) // dimension type
	p << network.encode_string('minecraft:overworld')
	p << network.encode_i64(42) // hashed seed
	p << u8(1) // creative
	p << u8(0) // previous game mode
	p << [u8(0), 0] // debug, flat
	p << u8(0) // no death location
	p << network.encode_varint(0) // portal cooldown
	p << network.encode_varint(63) // sea level
	p << u8(0) // secure chat
	net_send_packet(mut conn, 0x32, p)!
}

fn net_server_run(mut listener net.TcpListener) !string {
	// Status ping connection.
	mut status_conn := listener.accept()!
	status_conn.set_read_timeout(5 * time.second)
	status_id, _ := net_read_packet(mut status_conn)!
	request_id, _ := net_read_packet(mut status_conn)!
	if status_id != 0 || request_id != 0 {
		return error('bad status request')
	}
	status_json := '{"version":{"name":"26.3","protocol":777},"players":{"max":20,"online":0,"sample":[]},"description":"Test server"}'
	net_send_packet(mut status_conn, 0x00, network.encode_string(status_json))!
	status_conn.close() or {}

	// Login connection.
	mut conn := listener.accept()!
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(5 * time.second)
	handshake_id, _ := net_read_packet(mut conn)!
	if handshake_id != 0 {
		return error('expected handshake')
	}
	start_id, start_payload := net_read_packet(mut conn)!
	if start_id != 0 {
		return error('expected login start')
	}
	mut start_reader := network.new_packet_reader(start_payload)
	name := start_reader.read_string()!
	mut success := []u8{}
	success << network.uuid_to_bytes(network.offline_uuid(name))!
	success << network.encode_string(name)
	success << network.encode_varint(0)
	net_send_packet(mut conn, 0x02, success)!
	ack_id, _ := net_read_packet(mut conn)!
	if ack_id != 0x03 {
		return error('expected login acknowledged')
	}
	info_id, _ := net_read_packet(mut conn)!
	if info_id != 0x00 {
		return error('expected client information')
	}
	net_send_packet(mut conn, 0x0f, network.encode_varint(0))!
	packs_id, _ := net_read_packet(mut conn)!
	if packs_id != 0x07 {
		return error('expected known packs response')
	}
	net_send_packet(mut conn, 0x03, []u8{})!
	finish_id, _ := net_read_packet(mut conn)!
	if finish_id != 0x03 {
		return error('expected finish configuration ack')
	}

	net_server_send_login_play(mut conn)!
	mut pos := network.encode_varint(1)
	pos << network.encode_f64(0.5)
	pos << network.encode_f64(65.0)
	pos << network.encode_f64(0.5)
	pos << network.encode_f64(0.0)
	pos << network.encode_f64(0.0)
	pos << network.encode_f64(0.0)
	pos << network.encode_f32(0.0)
	pos << network.encode_f32(0.0)
	pos << network.encode_i32(0)
	net_send_packet(mut conn, 0x49, pos)!
	net_send_packet(mut conn, 0x2e, net_chunk_payload(0, 0))!
	// Clear one block through a Block Update packet.
	mut block_update := network.encode_position(0, 65, 0)
	block_update << network.encode_varint(0)
	net_send_packet(mut conn, 0x08, block_update)!
	mut chat := [u8(8), 0, 5]
	chat << 'hello'.bytes()
	chat << u8(0)
	net_send_packet(mut conn, 0x7c, chat)!

	// Read until the client closes the connection.
	for {
		_id, _payload := net_read_packet(mut conn) or { break }
	}
	return 'ok'
}

fn test_network_game_loads_server_world() ! {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	results := chan string{cap: 4}
	spawn fn [mut listener, results] () {
		res := net_server_run(mut listener) or { err.msg() }
		results <- res
	}()
	mut g := new_network_game(cli.Options{
		server:          '127.0.0.1:${port}'
		username:        'NetUser'
		render_distance: 2
	})!
	mut frames := 0
	for frames < 200 {
		g.update(0.016, f64(frames) * 0.016, gameplay.MoveInput{}, false, false, 640, 360)
		if g.screen == .playing {
			break
		}
		time.sleep(5 * time.millisecond)
		frames++
	}
	assert g.screen == .playing
	assert g.network_has_position
	assert g.world.get_block(0, 64, 0) == g.registry.find('stone')
	assert g.world.get_block(0, 65, 0) == 0
	assert g.player_state.pos.x == 0.5 && g.player_state.pos.y == 65.0
	assert g.network_chat.len > 0 && g.network_chat[0] == 'hello'
	assert g.player_state.game_mode == .creative
	g.shutdown() or { panic(err) }
	result := <-results
	assert result == 'ok', result
}

fn test_day_night_cycle_smooth_and_no_reset() {
	mut g := &Game{
		screen:        .playing
		spawn_pending: false
		ticks:         6000
	}
	// Initial server sync sets time and rate.
	g.apply_time_event(network.TimeEvent{
		world_age:    100
		time_of_day:  1000
		partial_tick: 0.25
		rate:         1.0
		has_clock:    true
	})
	assert g.ticks == 1000
	assert !g.frozen
	a0 := g.time_of_day().sun_angle()

	// Advance by a small sub-tick frame (1/120 s = 1/6 tick) — angle must change smoothly.
	g.tick_accum += (1.0 / 120.0) * 20.0
	a1 := g.time_of_day().sun_angle()
	assert a1 > a0

	// Periodic sync with has_clock == false (26.1+ empty clock map) must NOT reset time.
	g.apply_time_event(network.TimeEvent{
		world_age:   120
		time_of_day: 0
		has_clock:   false
	})
	assert g.ticks == 1000
	assert g.time_of_day().sun_angle() == a1

	// Small drift update should not cause a sudden visual snap.
	before := g.time_of_day().exact_ticks()
	g.apply_time_event(network.TimeEvent{
		world_age:    120
		time_of_day:  1000
		partial_tick: 0.0
		rate:         1.0
		has_clock:    true
	})
	after := g.time_of_day().exact_ticks()
	assert after > before - 0.001 && after < before + 0.001

	// Frozen clock (rate == 0) stops local advancement.
	g.apply_time_event(network.TimeEvent{
		world_age:   140
		time_of_day: 6000
		rate:        0.0
		has_clock:   true
	})
	assert g.ticks == 6000
	assert g.frozen
	assert g.time_of_day().exact_ticks() == 6000.0
}

fn test_network_inventory_sync_and_slot_mapping() ! {
	reg := blocks.new_registry()
	items := blocks.load_java_item_table(777)!
	stone_item_id := items.id('stone')
	dirt_item_id := items.id('dirt')
	assert stone_item_id > 0 && dirt_item_id > 0

	mut client := &network.ClientConnection{
		connection:       unsafe { nil }
		protocol_version: 777
		java_items:       items
	}
	mut g := &Game{
		registry:       reg
		network_client: client
	}

	// Window 0 slot 36 maps to hotbar 0, slot 9 maps to main 9, slot 45 maps to offhand.
	assert player_container_slot(0) == 36
	assert player_container_slot(8) == 44
	assert player_container_slot(9) == 9

	g.apply_container_slot(0, 36, network.NetItemStack{ item_id: stone_item_id, count: 16 })
	g.apply_container_slot(0, 9, network.NetItemStack{ item_id: dirt_item_id, count: 8 })
	g.apply_container_slot(0, 45, network.NetItemStack{ item_id: stone_item_id, count: 1 })
	g.apply_container_slot(-1, -1, network.NetItemStack{ item_id: dirt_item_id, count: 3 })

	stone_id := reg.find('stone')
	dirt_id := reg.find('dirt')
	assert g.inventory.slots[0].id == stone_id && g.inventory.slots[0].count == 16
	assert g.inventory.slots[9].id == dirt_id && g.inventory.slots[9].count == 8
	assert g.inventory.offhand.id == stone_id && g.inventory.offhand.count == 1
	assert g.inventory.cursor.id == dirt_id && g.inventory.cursor.count == 3

	// Round-trip back to NetItemStack.
	net_back := g.stack_to_net_item(g.inventory.slots[0])
	assert net_back.item_id == stone_item_id && net_back.count == 16
}

fn test_entity_world_interpolation_and_camera_toggle() {
	mut ew := gameplay.EntityWorld{}
	ew.set_player_name('uuid-1', 'Alex')
	ew.spawn(7, 'uuid-1', 'player', gameplay.Vec3{ x: 0, y: 64, z: 0 }, 0, 0, 0)
	e0 := ew.entities[7] or { panic('entity 7 missing') }
	assert e0.name == 'Alex'

	ew.move_delta(7, 2.0, 0, 0, true, false, 0, 0, true)
	for _ in 0 .. 20 {
		ew.update(0.05)
	}
	e1 := ew.entities[7] or { panic('entity 7 missing') }
	assert e1.pos.x > 1.9 && e1.pos.x <= 2.001
	assert e1.limb_swing > 0

	ew.remove([7])
	assert 7 !in ew.entities

	mut g := &Game{}
	assert g.camera_mode == .first_person
	g.toggle_camera()
	assert g.camera_mode == .third_person_back
	g.toggle_camera()
	assert g.camera_mode == .third_person_front
	g.toggle_camera()
	assert g.camera_mode == .first_person
}
