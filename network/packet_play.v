module network

enum PlayEventState {
	ignored
	login
}

fn sign_extend_bits(value u64, bits int) i64 {
	mask := (u64(1) << bits) - 1
	v := value & mask
	if (v & (u64(1) << (bits - 1))) != 0 {
		return i64(v) - i64(u64(1) << bits)
	}
	return i64(v)
}

pub fn encode_position(x int, y int, z int) []u8 {
	v := ((u64(x) & 0x3ffffff) << 38) | ((u64(z) & 0x3ffffff) << 12) | (u64(y) & 0xfff)
	return encode_i64(i64(v))
}

fn decode_position(value i64) (int, int, int) {
	u := u64(value)
	x := int(sign_extend_bits(u >> 38, 26))
	z := int(sign_extend_bits(u >> 12, 26))
	y := int(sign_extend_bits(u, 12))
	return x, y, z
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
	_ := r.read_bool() or { false } // reduced debug info
	_ := r.read_bool() or { false } // enable respawn screen
	_ := r.read_bool() or { false } // do limited crafting
	mut game_mode := 0
	mut dimension := if dimensions.len > 0 { dimensions[0] } else { '' }
	mut hashed_seed := i64(0)
	if r.remaining() > 0 {
		if c.protocol_version <= 765 {
			_ := r.read_string()! // world type
			name := r.read_string()!
			dimension = name
			hashed_seed = r.read_i64()!
			game_mode = int(r.read_u8()!)
		} else {
			_ := r.read_varint()! // dimension type registry id
			name := r.read_string()!
			dimension = name
			hashed_seed = r.read_i64()!
			game_mode = int(r.read_i8()!)
		}
	}
	c.entity_id = entity_id
	c.game_mode = game_mode
	c.join_info = JoinInfo{
		entity_id:           entity_id
		is_hardcore:         is_hardcore
		dimension_names:     dimensions
		max_players:         max_players
		view_distance:       view_distance
		simulation_distance: simulation_distance
		game_mode:           game_mode
		dimension:           dimension
		hashed_seed:         hashed_seed
	}
}

fn (mut c ClientConnection) handle_player_position(payload []u8) !PositionEvent {
	mut r := new_packet_reader(payload)
	mut teleport_id := i32(0)
	mut x := f64(0)
	mut y := f64(0)
	mut z := f64(0)
	mut yaw := f32(0)
	mut pitch := f32(0)
	mut rel_flags := 0
	if c.protocol_version >= 771 {
		teleport_id = r.read_varint()!
		x = r.read_f64()!
		y = r.read_f64()!
		z = r.read_f64()!
		_ := r.read_f64()! // velocity x
		_ := r.read_f64()! // velocity y
		_ := r.read_f64()! // velocity z
		yaw = r.read_f32()!
		pitch = r.read_f32()!
		rel_flags = int(r.read_i32()!)
	} else {
		x = r.read_f64()!
		y = r.read_f64()!
		z = r.read_f64()!
		yaw = r.read_f32()!
		pitch = r.read_f32()!
		_ := r.read_i8()!
		teleport_id = r.read_varint()!
	}
	if c.has_position && rel_flags != 0 {
		if rel_flags & 0x01 != 0 { x += c.player_x }
		if rel_flags & 0x02 != 0 { y += c.player_y }
		if rel_flags & 0x04 != 0 { z += c.player_z }
		if rel_flags & 0x08 != 0 { yaw += c.player_yaw }
		if rel_flags & 0x10 != 0 { pitch += c.player_pitch }
	}
	c.player_x = x
	c.player_y = y
	c.player_z = z
	c.player_yaw = yaw
	c.player_pitch = pitch
	c.has_position = true
	ids := play_ids(c.protocol_version)
	mut response := encode_varint(teleport_id)
	if c.protocol_version >= 777 {
		response << encode_f64(x)
		response << encode_f64(y)
		response << encode_f64(z)
		response << encode_f32(yaw)
		response << encode_f32(pitch)
	}
	c.send_packet(ids.sb_confirm_teleport, response)!
	return PositionEvent{
		x:              x
		y:              y
		z:              z
		yaw:            yaw
		pitch:          pitch
		teleport_id:    teleport_id
		relative_flags: rel_flags
	}
}

fn decode_disconnect_reason(payload []u8, protocol int) string {
	if protocol <= 764 {
		mut r := new_packet_reader(payload)
		raw := r.read_string() or { '' }
		return format_json_text(raw)
	}
	reason := format_nbt_text(payload)
	return if reason != '' { reason } else { 'unknown reason' }
}

fn (mut c ClientConnection) handle_chunk_data(payload []u8) !ChunkEvent {
	chunk := decode_chunk_packet(payload, c.protocol_version)!
	return ChunkEvent{
		x:        chunk.x
		z:        chunk.z
		sections: chunk.sections
	}
}

fn (mut c ClientConnection) handle_block_update(payload []u8) !BlockUpdateEvent {
	mut r := new_packet_reader(payload)
	raw_pos := r.read_i64()!
	state_id := r.read_varint()!
	x, y, z := decode_position(raw_pos)
	return BlockUpdateEvent{
		x:        x
		y:        y
		z:        z
		state_id: state_id
	}
}

fn (mut c ClientConnection) handle_section_blocks(payload []u8) !SectionBlocksEvent {
	mut r := new_packet_reader(payload)
	section_pos := u64(r.read_i64()!)
	section_x := int(sign_extend_bits(section_pos >> 42, 22))
	section_z := int(sign_extend_bits(section_pos >> 20, 22))
	section_y := int(sign_extend_bits(section_pos, 20))
	count := int(r.read_varint()!)
	if count < 0 || count > 65536 {
		return error('invalid section block count ${count}')
	}
	mut updates := []SectionBlockUpdate{cap: count}
	for _ in 0 .. count {
		raw := u64(r.read_varlong()!)
		state_id := i32(raw >> 12)
		lx := int((raw >> 8) & 0xf)
		lz := int((raw >> 4) & 0xf)
		ly := int(raw & 0xf)
		updates << SectionBlockUpdate{
			x:        section_x * 16 + lx
			y:        section_y * 16 + ly
			z:        section_z * 16 + lz
			state_id: state_id
		}
	}
	return SectionBlocksEvent{
		updates: updates
	}
}

fn (mut c ClientConnection) handle_system_chat(payload []u8) !ChatEvent {
	mut r := new_packet_reader(payload)
	mut message := ''
	if c.protocol_version <= 764 {
		message = format_json_text(r.read_string()!)
	} else {
		message = read_nbt_text(mut r)!
	}
	overlay := r.read_bool() or { false }
	return ChatEvent{
		message: message
		overlay: overlay
	}
}

fn (mut c ClientConnection) handle_update_time(payload []u8) !TimeEvent {
	mut r := new_packet_reader(payload)
	age := r.read_i64()!
	mut time_of_day := c.world_time
	mut partial_tick := f32(0)
	mut rate := f32(1)
	mut has_clock := false
	if c.protocol_version >= 775 {
		clock_count := int(r.read_varint()!)
		for _ in 0 .. clock_count {
			id := r.read_varint()!
			total := r.read_varlong()!
			partial := r.read_f32()!
			clock_rate := r.read_f32()!
			if !has_clock || id == 0 {
				time_of_day = total
				partial_tick = partial
				rate = clock_rate
				has_clock = true
			}
		}
	} else if c.protocol_version >= 768 {
		time_of_day = r.read_i64()!
		tick_day_time := r.read_bool()!
		rate = if tick_day_time { f32(1) } else { f32(0) }
		has_clock = true
	} else {
		raw_time := r.read_i64()!
		if raw_time < 0 {
			time_of_day = if raw_time == -1 { i64(0) } else { -raw_time }
			rate = 0
		} else {
			time_of_day = raw_time
			rate = 1
		}
		has_clock = true
	}
	c.world_age = age
	if has_clock {
		c.world_time = time_of_day
	}
	return TimeEvent{
		world_age:    age
		time_of_day:  time_of_day
		partial_tick: partial_tick
		rate:         rate
		has_clock:    has_clock
	}
}

fn (mut c ClientConnection) handle_set_health(payload []u8) !HealthEvent {
	mut r := new_packet_reader(payload)
	health := r.read_f32()!
	food := int(r.read_varint()!)
	_ := r.read_f32()! // saturation
	c.health = health
	c.food = food
	return HealthEvent{
		health: health
		food:   food
	}
}

fn (mut c ClientConnection) handle_container_set_content(payload []u8) !ContainerContentEvent {
	mut r := new_packet_reader(payload)
	window_id := read_container_id(mut r, c.protocol_version, false)!
	state_id := int(r.read_varint()!)
	count := int(r.read_varint()!)
	if count < 0 || count > 256 {
		return error('invalid container slot count ${count}')
	}
	if window_id == 0 {
		c.container_state_id = state_id
	}
	mut items := []NetItemStack{cap: count}
	mut aligned := true
	for _ in 0 .. count {
		stack, ok := decode_slot(mut r, c.protocol_version)!
		items << stack
		if !ok {
			aligned = false
			break
		}
	}
	mut carried := NetItemStack{}
	if aligned && r.remaining() > 0 {
		carried = decode_slot_single(mut r, c.protocol_version) or { NetItemStack{} }
	}
	return ContainerContentEvent{
		window_id: window_id
		state_id:  state_id
		items:     items
		carried:   carried
	}
}

fn (mut c ClientConnection) handle_container_set_slot(payload []u8) !ContainerSlotEvent {
	mut r := new_packet_reader(payload)
	window_id := read_container_id(mut r, c.protocol_version, true)!
	state_id := int(r.read_varint()!)
	slot := int(r.read_i16()!)
	item := decode_slot_single(mut r, c.protocol_version)!
	if window_id == 0 {
		c.container_state_id = state_id
	}
	return ContainerSlotEvent{
		window_id: window_id
		state_id:  state_id
		slot:      slot
		item:      item
	}
}

fn (mut c ClientConnection) handle_set_held_slot(payload []u8) !SetHeldSlotEvent {
	mut r := new_packet_reader(payload)
	slot := if c.protocol_version >= 769 {
		int(r.read_varint()!)
	} else {
		int(i8(r.read_u8()!))
	}
	c.held_slot = slot
	return SetHeldSlotEvent{
		slot: slot
	}
}

fn (mut c ClientConnection) handle_set_cursor_item(payload []u8) !SetCursorItemEvent {
	mut r := new_packet_reader(payload)
	item := decode_slot_single(mut r, c.protocol_version)!
	return SetCursorItemEvent{
		item: item
	}
}

fn (mut c ClientConnection) handle_set_player_inventory(payload []u8) !SetPlayerInventoryEvent {
	mut r := new_packet_reader(payload)
	slot := int(r.read_varint()!)
	item := decode_slot_single(mut r, c.protocol_version)!
	return SetPlayerInventoryEvent{
		slot: slot
		item: item
	}
}

fn (mut c ClientConnection) process_play_packet(pkt Packet) !PlayEvent {
	ids := play_ids(c.protocol_version)
	batch_finished, _, batch_received := chunk_batch_ids(c.protocol_version)
	if pkt.id == ids.login {
		c.parse_join_info(pkt.payload)!
		c.logged_in_play = true
		return PlayEvent(NoEvent{})
	}
	if pkt.id == batch_finished {
		c.send_packet(batch_received, encode_f32(16.0))!
		return PlayEvent(NoEvent{})
	}
	if pkt.id == ids.keep_alive {
		c.send_packet(ids.sb_keep_alive, pkt.payload)!
		return PlayEvent(NoEvent{})
	}
	if pkt.id == ids.position {
		event := c.handle_player_position(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.chunk_data {
		event := c.handle_chunk_data(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.unload_chunk {
		mut r := new_packet_reader(pkt.payload)
		chunk_z := int(r.read_i32()!)
		chunk_x := int(r.read_i32()!)
		return PlayEvent(ChunkUnloadEvent{
			x: chunk_x
			z: chunk_z
		})
	}
	if pkt.id == ids.block_update {
		event := c.handle_block_update(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.section_blocks_update {
		event := c.handle_section_blocks(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.block_changed_ack {
		mut r := new_packet_reader(pkt.payload)
		seq := int(r.read_varint()!)
		return PlayEvent(BlockChangedAckEvent{ sequence: seq })
	}
	if pkt.id == ids.container_set_content {
		event := c.handle_container_set_content(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.container_set_slot {
		event := c.handle_container_set_slot(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.set_held_slot {
		event := c.handle_set_held_slot(pkt.payload)!
		return PlayEvent(event)
	}
	if ids.set_cursor_item >= 0 && pkt.id == ids.set_cursor_item {
		event := c.handle_set_cursor_item(pkt.payload)!
		return PlayEvent(event)
	}
	if ids.set_player_inventory >= 0 && pkt.id == ids.set_player_inventory {
		event := c.handle_set_player_inventory(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.system_chat {
		event := c.handle_system_chat(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.update_time {
		event := c.handle_update_time(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.set_health {
		event := c.handle_set_health(pkt.payload)!
		return PlayEvent(event)
	}
	if pkt.id == ids.game_event {
		mut r := new_packet_reader(pkt.payload)
		event_type := r.read_u8()!
		value := r.read_f32()!
		if event_type == 3 {
			c.game_mode = int(value)
			return PlayEvent(GameModeEvent{
				mode: int(value)
			})
		}
		return PlayEvent(NoEvent{})
	}
	if pkt.id == ids.start_configuration {
		c.send_packet(ids.sb_configuration_ack, []u8{})!
		c.state = .configuration
		c.run_configuration()!
		return PlayEvent(NoEvent{})
	}
	if pkt.id == ids.disconnect {
		reason := decode_disconnect_reason(pkt.payload, c.protocol_version)
		return error('disconnected: ${reason}')
	}
	return PlayEvent(NoEvent{})
}

pub fn (mut c ClientConnection) read_play_event() !PlayEvent {
	pkt := c.read_packet()!
	return c.process_play_packet(pkt)!
}

fn (mut c ClientConnection) await_play_login() ! {
	for {
		pkt := c.read_packet()!
		_ := c.process_play_packet(pkt)!
		if c.logged_in_play {
			return
		}
	}
}

// run keeps the connection alive by answering play-state keep-alives,
// teleports, and configuration requests until the server disconnects.
pub fn (mut c ClientConnection) run() ! {
	for {
		_ := c.read_play_event()!
	}
}

pub fn (mut c ClientConnection) send_client_tick_end() ! {
	ids := play_ids(c.protocol_version)
	if ids.sb_tick_end >= 0 {
		c.send_packet(ids.sb_tick_end, []u8{})!
	}
}

pub fn (mut c ClientConnection) send_player_loaded() ! {
	ids := play_ids(c.protocol_version)
	if ids.sb_player_loaded >= 0 {
		c.send_packet(ids.sb_player_loaded, []u8{})!
	}
}

pub fn (mut c ClientConnection) send_player_move(x f64, y f64, z f64, yaw_deg f32, pitch_deg f32, on_ground bool, rotated bool) ! {
	ids := play_ids(c.protocol_version)
	flags := u8(if on_ground { 0x01 } else { 0x00 })
	mut payload := []u8{}
	payload << encode_f64(x)
	payload << encode_f64(y)
	payload << encode_f64(z)
	if rotated {
		payload << encode_f32(yaw_deg)
		payload << encode_f32(pitch_deg)
		payload << flags
		c.send_packet(ids.sb_position_look, payload)!
	} else {
		payload << flags
		c.send_packet(ids.sb_position, payload)!
	}
}

fn (mut c ClientConnection) next_block_sequence() i32 {
	c.block_sequence++
	return c.block_sequence
}

pub fn (mut c ClientConnection) send_player_action(status int, x int, y int, z int, face int) ! {
	ids := play_ids(c.protocol_version)
	seq := if status <= 2 { c.next_block_sequence() } else { i32(0) }
	mut payload := encode_varint(i32(status))
	payload << encode_position(x, y, z)
	payload << u8(face)
	payload << encode_varint(seq)
	c.send_packet(ids.sb_player_action, payload)!
}

pub fn (mut c ClientConnection) send_use_item_on(x int, y int, z int, face int, cursor_x f32, cursor_y f32, cursor_z f32) ! {
	ids := play_ids(c.protocol_version)
	seq := c.next_block_sequence()
	mut payload := encode_varint(0) // main hand
	payload << encode_position(x, y, z)
	payload << encode_varint(i32(face))
	payload << encode_f32(cursor_x)
	payload << encode_f32(cursor_y)
	payload << encode_f32(cursor_z)
	payload << u8(0) // inside block
	if c.protocol_version >= 768 {
		payload << u8(0) // world border hit
	}
	payload << encode_varint(seq)
	c.send_packet(ids.sb_use_item_on, payload)!
}

pub fn (mut c ClientConnection) send_swing(hand int) ! {
	ids := play_ids(c.protocol_version)
	if ids.sb_swing >= 0 {
		c.send_packet(ids.sb_swing, encode_varint(i32(hand)))!
	}
}

pub fn (mut c ClientConnection) send_set_carried_item(slot int) ! {
	ids := play_ids(c.protocol_version)
	c.held_slot = slot
	c.send_packet(ids.sb_set_carried_item, encode_i16(i16(slot)))!
}

pub fn (mut c ClientConnection) send_set_creative_slot(slot int, item NetItemStack) ! {
	ids := play_ids(c.protocol_version)
	mut payload := encode_i16(i16(slot))
	payload << encode_slot(item, c.protocol_version)
	c.send_packet(ids.sb_set_creative_slot, payload)!
}

pub fn (mut c ClientConnection) send_container_click(window_id int, state_id int, slot int, button int, mode int, changed []ChangedSlot, carried NetItemStack) ! {
	ids := play_ids(c.protocol_version)
	mut payload := encode_container_id(window_id, c.protocol_version)
	payload << encode_varint(i32(state_id))
	payload << encode_i16(i16(slot))
	payload << u8(i8(button))
	payload << encode_varint(i32(mode))
	payload << encode_varint(i32(changed.len))
	for ch in changed {
		payload << encode_i16(ch.slot)
		if c.protocol_version >= 770 {
			payload << encode_hashed_slot(ch.item)
		} else {
			payload << encode_slot(ch.item, c.protocol_version)
		}
	}
	if c.protocol_version >= 770 {
		payload << encode_hashed_slot(carried)
	} else {
		payload << encode_slot(carried, c.protocol_version)
	}
	c.send_packet(ids.sb_container_click, payload)!
}

pub fn (mut c ClientConnection) send_container_close(window_id int) ! {
	ids := play_ids(c.protocol_version)
	c.send_packet(ids.sb_container_close, encode_container_id(window_id, c.protocol_version))!
}

pub fn (mut c ClientConnection) send_pick_item_from_block(x int, y int, z int, include_data bool) ! {
	ids := play_ids(c.protocol_version)
	if ids.sb_pick_item_from_block < 0 {
		return
	}
	mut payload := encode_position(x, y, z)
	payload << u8(if include_data { 1 } else { 0 })
	c.send_packet(ids.sb_pick_item_from_block, payload)!
}
