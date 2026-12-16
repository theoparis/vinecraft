module network

import crypto.rand

fn (mut c ClientConnection) send_login_start() ! {
	mut payload := []u8{}
	payload << encode_string(c.profile.name)
	payload << uuid_to_bytes(c.profile.uuid)!
	c.send_packet(0x00, payload)!
}

fn (mut c ClientConnection) send_cookie_response(packet_id i32, request_payload []u8) ! {
	mut payload := request_payload.clone()
	payload << u8(0)
	c.send_packet(packet_id, payload)!
}

fn (mut c ClientConnection) handle_encryption_request(payload []u8) ! {
	mut r := new_packet_reader(payload)
	server_id := r.read_string()!
	public_key := r.read_byte_array()!
	verify_token := r.read_byte_array()!
	should_authenticate := if c.protocol_version >= 766 { r.read_bool()! } else { true }
	if public_key.len == 0 || verify_token.len == 0 {
		return error('empty encryption key or verify token')
	}
	shared_secret := rand.bytes(16)!
	server_hash := minecraft_server_hash(server_id, shared_secret, public_key)
	if should_authenticate {
		if c.access_token == '' {
			return error('server requires Microsoft authentication (online mode); run `vinecraft auth login`')
		}
		join_minecraft_session(c.access_token, c.profile.uuid, server_hash)!
	}
	secret_encrypted := rsa_encrypt_pkcs1_v15(public_key, shared_secret)!
	token_encrypted := rsa_encrypt_pkcs1_v15(public_key, verify_token)!
	mut response := []u8{}
	response << encode_byte_array(secret_encrypted)
	response << encode_byte_array(token_encrypted)
	c.send_packet(0x01, response)!
	c.crypto = new_crypto_state(shared_secret)!
}

fn (mut c ClientConnection) handle_login_success(payload []u8) ! {
	mut r := new_packet_reader(payload)
	uuid := r.read_uuid()!
	name := r.read_string()!
	c.profile = GameProfile{
		uuid: uuid
		name: name
	}
	c.send_packet(0x03, []u8{})!
	c.state = .configuration
	c.run_configuration()!
}

fn (mut c ClientConnection) handle_login_plugin_request(payload []u8) ! {
	mut r := new_packet_reader(payload)
	message_id := r.read_varint()!
	_ := r.read_string()! // channel
	mut response := encode_varint(message_id)
	response << u8(0) // not understood
	c.send_packet(0x02, response)!
}

fn (mut c ClientConnection) run_login() ! {
	for {
		pkt := c.read_packet()!
		match pkt.id {
			0x00 {
				mut r := new_packet_reader(pkt.payload)
				reason := r.read_string() or { pkt.payload.bytestr() }
				return error('disconnected during login: ${format_json_text(reason)}')
			}
			0x01 {
				c.handle_encryption_request(pkt.payload)!
			}
			0x02 {
				c.handle_login_success(pkt.payload)!
				return
			}
			0x03 {
				mut r := new_packet_reader(pkt.payload)
				threshold := r.read_varint()!
				c.compression_threshold = if threshold >= 0 { int(threshold) } else { -1 }
			}
			0x04 {
				c.handle_login_plugin_request(pkt.payload)!
			}
			0x05 {
				c.send_cookie_response(0x04, pkt.payload)!
			}
			else {}
		}
	}
}
