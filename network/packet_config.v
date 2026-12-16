module network

fn (mut c ClientConnection) send_client_information() ! {
	mut payload := []u8{}
	payload << encode_string('en_US')
	payload << u8(8) // view distance
	payload << encode_varint(0) // chat mode: enabled
	payload << u8(1) // chat colors
	payload << u8(0x7f) // displayed skin parts
	payload << encode_varint(1) // main hand: right
	payload << u8(0) // text filtering
	payload << u8(1) // allow server listings
	if c.protocol_version >= 768 {
		payload << encode_varint(0) // particle status: all
	}
	c.send_packet(config_ids(c.protocol_version).sb_client_info, payload)!
}

fn (mut c ClientConnection) send_resource_pack_declined(payload []u8, ids ConfigIds) ! {
	if ids.sb_resource_pack < 0 {
		return
	}
	mut response := []u8{}
	if c.protocol_version >= 765 {
		if payload.len < 16 {
			return
		}
		response << payload[0..16]
	}
	response << encode_varint(1) // declined
	c.send_packet(ids.sb_resource_pack, response)!
}

fn (mut c ClientConnection) run_configuration() ! {
	ids := config_ids(c.protocol_version)
	c.send_client_information()!
	for {
		pkt := c.read_packet()!
		if pkt.id == ids.cb_disconnect {
			reason := if c.protocol_version == 764 {
				mut r := new_packet_reader(pkt.payload)
				format_json_text(r.read_string() or { '' })
			} else {
				format_nbt_text(pkt.payload)
			}
			return error('disconnected during configuration: ${if reason != '' {
				reason
			} else {
				'unknown reason'
			}}')
		}
		if pkt.id == ids.cb_finish_config {
			c.send_packet(ids.sb_acknowledge_finish, []u8{})!
			c.state = .play
			return
		}
		if pkt.id == ids.cb_keep_alive {
			c.send_packet(ids.sb_keep_alive, pkt.payload)!
			continue
		}
		if pkt.id == ids.cb_ping {
			c.send_packet(ids.sb_pong, pkt.payload)!
			continue
		}
		if ids.cb_select_known_packs >= 0 && pkt.id == ids.cb_select_known_packs {
			c.send_packet(ids.sb_select_known_packs, encode_varint(0))!
			continue
		}
		if ids.cb_cookie_request >= 0 && pkt.id == ids.cb_cookie_request {
			c.send_cookie_response(ids.sb_cookie_response, pkt.payload)!
			continue
		}
		if pkt.id == ids.cb_add_resource_pack {
			c.send_resource_pack_declined(pkt.payload, ids)!
			continue
		}
		if ids.cb_code_of_conduct >= 0 && pkt.id == ids.cb_code_of_conduct {
			c.send_packet(ids.sb_accept_conduct, []u8{})!
			continue
		}
	}
}
