module network

fn (mut c ClientConnection) send_handshake() ! {
	mut payload := []u8{}
	payload << encode_varint(c.protocol_version)
	payload << encode_string(c.host)
	payload << encode_u16(c.port)
	payload << encode_varint(2)
	c.send_packet(0x00, payload)!
	c.state = .login
}
