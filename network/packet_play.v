module network

enum PlayEvent {
	ignored
	login
}

fn (mut c ClientConnection) parse_join_info(payload []u8) ! {
	mut r := new_packet_reader(payload)
	entity_id := int(r.read_i32()!)
	is_hardcore := r.read_bool()!
	dimension_count := int(r.read_varint()!)
	if dimension_count < 0 || dimension_count > 1024 {
		return error('invalid dimension count ${dimension_count}')
	}
	mut dimensions := []string{cap: dimension_count}
	for _ in 0 .. dimension_count {
		dimensions << r.read_string()!
	}
	max_players := int(r.read_varint()!)
	view_distance := int(r.read_varint()!)
	simulation_distance := int(r.read_varint()!)
	c.entity_id = entity_id
	c.join_info = JoinInfo{
		entity_id:           entity_id
		is_hardcore:         is_hardcore
		dimension_names:     dimensions
		max_players:         max_players
		view_distance:       view_distance
		simulation_distance: simulation_distance
	}
}

fn (mut c ClientConnection) handle_player_position(payload []u8) ! {
	mut r := new_packet_reader(payload)
	mut teleport_id := i32(0)
	mut x := f64(0)
	mut y := f64(0)
	mut z := f64(0)
	mut yaw := f32(0)
	mut pitch := f32(0)
	if c.protocol_version >= 771 {
		teleport_id = r.read_varint()!
		x = r.read_f64()!
		y = r.read_f64()!
		z = r.read_f64()!
		_ := r.read_f64()!
		_ := r.read_f64()!
		_ := r.read_f64()!
		yaw = r.read_f32()!
		pitch = r.read_f32()!
	} else {
		x = r.read_f64()!
		y = r.read_f64()!
		z = r.read_f64()!
		yaw = r.read_f32()!
		pitch = r.read_f32()!
		_ := r.read_i8()!
		teleport_id = r.read_varint()!
	}
	ids := play_ids(c.protocol_version)
	mut response := encode_varint(teleport_id)
	if c.protocol_version >= 775 {
		response << encode_f64(x)
		response << encode_f64(y)
		response << encode_f64(z)
		response << encode_f32(yaw)
		response << encode_f32(pitch)
	}
	c.send_packet(ids.sb_confirm_teleport, response)!
}

fn (mut c ClientConnection) handle_play_packet(pkt Packet) !PlayEvent {
	ids := play_ids(c.protocol_version)
	if pkt.id == ids.login {
		c.parse_join_info(pkt.payload)!
		return .login
	}
	if pkt.id == ids.keep_alive {
		c.send_packet(ids.sb_keep_alive, pkt.payload)!
		return .ignored
	}
	if pkt.id == ids.position {
		c.handle_player_position(pkt.payload)!
		return .ignored
	}
	if pkt.id == ids.start_configuration {
		c.send_packet(ids.sb_configuration_ack, []u8{})!
		c.state = .configuration
		c.run_configuration()!
		return .ignored
	}
	if pkt.id == ids.disconnect {
		reason := if c.protocol_version == 764 {
			mut r := new_packet_reader(pkt.payload)
			format_json_text(r.read_string() or { '' })
		} else {
			format_nbt_text(pkt.payload)
		}
		return error('disconnected: ${if reason != '' { reason } else { 'unknown reason' }}')
	}
	return .ignored
}

fn (mut c ClientConnection) await_play_login() ! {
	for {
		pkt := c.read_packet()!
		event := c.handle_play_packet(pkt)!
		if event == .login {
			return
		}
	}
}

// run keeps the connection alive by answering play-state keep-alives,
// teleports, and configuration requests until the server disconnects.
pub fn (mut c ClientConnection) run() ! {
	for {
		pkt := c.read_packet()!
		c.handle_play_packet(pkt)!
	}
}
