module network

import encoding.hex
import math.big
import net
import time
import vinecraft.blocks

const test_pub_hex = '30819f300d06092a864886f70d010101050003818d0030818902818100c099f3d12be1da6cae0df5db6f727621ac7d85c29bb5a8d464062da583a806296c73e0b1d04cb83708ff414da412e864ff74974d7345ac657183760db920b43b2794843d1ce9d6555d61d5dd8ff4499cfaf5e79d9846588bc4098621df3b11273db246c4a47ca77d388be7c5f264a1399328d70bfd879c4c709133c5d68dc7290203010001'
const test_mod_hex = 'C099F3D12BE1DA6CAE0DF5DB6F727621AC7D85C29BB5A8D464062DA583A806296C73E0B1D04CB83708FF414DA412E864FF74974D7345AC657183760DB920B43B2794843D1CE9D6555D61D5DD8FF4499CFAF5E79D9846588BC4098621DF3B11273DB246C4A47CA77D388BE7C5F264A1399328D70BFD879C4C709133C5D68DC729'
const test_d_hex = '62cc16480c2c94f0feefe65823f92123f0e98abde345f24ed0e8626deef53803f3c01558e13319a411976e96373e03bc1b56616eb75cdc2c45685c1c7a048eae8d2b52ca470e781edcd39a0f505c14a3fecc25068e38b51b93723ebafe986b60e93ba8da5ab559bded9d3516d62a1452cd1a8314646484417509168018d443a1'

fn rsa_test_decrypt(encrypted []u8) ![]u8 {
	modulus := big.integer_from_bytes(hex.decode(test_mod_hex)!)
	d := big.integer_from_bytes(hex.decode(test_d_hex)!)
	value := big.integer_from_bytes(encrypted)
	decrypted := value.big_mod_pow(d, modulus)!
	raw, sign := decrypted.bytes()
	if sign < 0 || raw.len > 128 {
		return error('decryption failed')
	}
	mut out := []u8{len: 128}
	copy(mut out[128 - raw.len..], raw)
	if out.len < 11 || out[0] != 0 || out[1] != 2 {
		return error('invalid PKCS#1 type 2 padding')
	}
	mut i := 2
	for i < out.len && out[i] != 0 {
		i++
	}
	if i >= out.len || i < 10 {
		return error('invalid PKCS#1 padding separator')
	}
	return out[i + 1..].clone()
}

fn test_cfb8_known_vector() {
	key := hex.decode('000102030405060708090a0b0c0d0e0f')!
	plain := 'Hello Minecraft CFB8 test!'
	mut enc := new_aes_cfb8(key, key)
	mut data := plain.bytes()
	enc.encrypt(mut data)
	assert hex.encode(data) == '42ea5ed4daf436ef58207740a331560d41245aec2c307a3c9fcc'
	mut dec := new_aes_cfb8(key, key)
	dec.decrypt(mut data)
	assert data.bytestr() == plain
}

fn test_rsa_pkcs1_encryption_roundtrip() {
	public_der := hex.decode(test_pub_hex)!
	message := [u8(0xde), 0xad, 0xbe, 0xef, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09,
		0x0a, 0x0b, 0x0c]
	encrypted := rsa_encrypt_pkcs1_v15(public_der, message)!
	assert encrypted.len == 128
	decrypted := rsa_test_decrypt(encrypted) or { panic(err) }
	assert decrypted == message
}

fn test_offline_uuid_and_session_payload() {
	assert offline_uuid('Notch') == 'b50ad385-829d-3141-a216-7e7d7539ba7f'
	payload := session_join_payload('token-123', 'b50ad385-829d-3141-a216-7e7d7539ba7f',
		'-abc123')!
	assert payload.contains('"accessToken":"token-123"')
	assert payload.contains('"selectedProfile":"b50ad385829d3141a2167e7d7539ba7f"')
	assert payload.contains('"serverId":"-abc123"')
}

fn test_protocol_packet_ids() {
	assert config_ids(764).cb_finish_config == 0x02
	assert config_ids(764).sb_acknowledge_finish == 0x02
	assert config_ids(767).cb_finish_config == 0x03
	assert config_ids(767).cb_select_known_packs == 0x0e
	assert config_ids(777).cb_select_known_packs == 0x0f
	assert config_ids(777).cb_code_of_conduct == 0x14
	assert play_ids(764).login == 0x29
	assert play_ids(767).login == 0x2b
	assert play_ids(770).login == 0x2b
	assert play_ids(774).login == 0x30
	assert play_ids(777).login == 0x32
	assert play_ids(777).keep_alive == 0x2d
	assert play_ids(777).sb_keep_alive == 0x1c
}

fn test_network_nbt_text() {
	// Network NBT string tag containing "hello".
	nbt_string := [u8(0x08), u8(0x00), u8(0x05), `h`, `e`, `l`, `l`, `o`]
	assert format_nbt_text(nbt_string) == 'hello'

	// Compound: {text:"hi", extra:[{text:" there"}]}.
	mut compound := []u8{}
	compound << u8(0x0a) // root compound, unnamed
	compound << u8(0x08)
	compound << encode_u16(4)
	compound << 'text'.bytes()
	compound << encode_u16(2)
	compound << 'hi'.bytes()
	compound << u8(0x09)
	compound << encode_u16(5)
	compound << 'extra'.bytes()
	compound << u8(0x0a) // list element type: compound
	compound << encode_i32(1)
	compound << u8(0x08)
	compound << encode_u16(4)
	compound << 'text'.bytes()
	compound << encode_u16(6)
	compound << ' there'.bytes()
	compound << u8(0x00) // end of list compound element
	compound << u8(0x00) // end of root compound
	assert format_nbt_text(compound) == 'hi there'
}

fn read_test_handshake(pkt Packet) !(int, string, u16, int) {
	if pkt.id != 0x00 {
		return error('expected handshake, got packet ${pkt.id}')
	}
	mut r := new_packet_reader(pkt.payload)
	protocol := r.read_varint()!
	host := r.read_string()!
	port := r.read_u16()!
	intent := r.read_varint()!
	return protocol, host, port, intent
}

fn send_test_status(mut listener net.TcpListener, protocol int) ! {
	conn := listener.accept()!
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(5 * time.second)
	mut srv := ClientConnection{
		connection: conn
	}
	hs := srv.read_packet()!
	_, _, _, intent := read_test_handshake(hs)!
	if intent != 1 {
		return error('status handshake intent ${intent}')
	}
	req := srv.read_packet()!
	if req.id != 0x00 {
		return error('status request packet id ${req.id}')
	}
	status_json := '{"version":{"name":"1.21.1","protocol":${protocol}},"players":{"max":20,"online":0,"sample":[]},"description":"Test server"}'
	srv.send_packet(0x00, encode_string(status_json))!
}

fn read_test_login_start(pkt Packet) !(string, string) {
	if pkt.id != 0x00 {
		return error('expected login start, got packet ${pkt.id}')
	}
	mut r := new_packet_reader(pkt.payload)
	name := r.read_string()!
	uuid := r.read_uuid()!
	return name, uuid
}

fn send_test_login_success(mut srv ClientConnection, username string, strict_error bool) ! {
	uuid := offline_uuid(username)
	mut payload := []u8{}
	payload << uuid_to_bytes(uuid)!
	payload << encode_string(username)
	payload << encode_varint(0) // properties
	if strict_error {
		payload << u8(0)
	}
	srv.send_packet(0x02, payload)!
}

fn test_offline_server_login() ! {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	results := chan string{cap: 4}
	spawn fn [mut listener, results] () {
		res := offline_test_server(mut listener, 767) or { err.msg() }
		results <- res
	}()
	mut client := connect('127.0.0.1:${port}', ConnectConfig{
		username: 'Tester'
	})!
	assert client.protocol_version == 767
	assert client.profile.name == 'Tester'
	assert client.profile.uuid == offline_uuid('Tester')
	assert client.entity_id == 99
	assert client.join_info.entity_id == 99
	assert client.join_info.dimension_names == ['minecraft:overworld']
	assert client.join_info.max_players == 20
	assert client.join_info.view_distance == 10
	assert client.join_info.simulation_distance == 10
	client.close()
	result := <-results
	assert result == 'ok', result
}

fn offline_test_server(mut listener net.TcpListener, protocol int) !string {
	send_test_status(mut listener, protocol)!
	conn := listener.accept()!
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(5 * time.second)
	mut srv := ClientConnection{
		connection: conn
	}
	hs := srv.read_packet()!
	hs_protocol, host, port, intent := read_test_handshake(hs)!
	if hs_protocol != protocol || host != '127.0.0.1' || intent != 2 {
		return error('bad handshake: ${hs_protocol} ${host} ${port} ${intent}')
	}
	start := srv.read_packet()!
	name, uuid := read_test_login_start(start)!
	if name != 'Tester' || uuid != offline_uuid('Tester') {
		return error('unexpected login start ${name} ${uuid}')
	}

	// Set compression, then switch the server framing to compressed packets.
	srv.send_packet(0x03, encode_varint(64))!
	srv.compression_threshold = 64
	send_test_login_success(mut srv, 'Tester', true)!

	ack := srv.read_packet()!
	if ack.id != 0x03 {
		return error('expected login acknowledged, got ${ack.id}')
	}
	info := srv.read_packet()!
	if info.id != 0x00 {
		return error('expected client information, got ${info.id}')
	}

	// Configuration keep alive and known packs negotiation.
	srv.send_packet(0x04, encode_i64(111))!
	ka := srv.read_packet()!
	if ka.id != 0x04 || ka.payload != encode_i64(111) {
		return error('bad config keep alive response')
	}
	srv.send_packet(0x0e, encode_varint(0))!
	kp := srv.read_packet()!
	if kp.id != 0x07 || kp.payload != encode_varint(0) {
		return error('bad known packs response')
	}
	mut registry_data := encode_string('minecraft:dimension_type')
	registry_data << encode_varint(0)
	srv.send_packet(0x07, registry_data)!
	srv.send_packet(0x03, []u8{})!
	finish := srv.read_packet()!
	if finish.id != 0x03 {
		return error('expected finish configuration ack, got ${finish.id}')
	}
	// Play state.
	srv.send_packet(0x26, encode_i64(222))!
	pka := srv.read_packet()!
	if pka.id != 0x18 || pka.payload != encode_i64(222) {
		return error('bad play keep alive response')
	}
	mut position := []u8{}
	position << encode_f64(1.5)
	position << encode_f64(64.0)
	position << encode_f64(-3.25)
	position << encode_f32(90.0)
	position << encode_f32(0.0)
	position << u8(0)
	position << encode_varint(42)
	srv.send_packet(0x40, position)!
	confirm := srv.read_packet()!
	if confirm.id != 0x00 || confirm.payload != encode_varint(42) {
		return error('bad teleport confirmation')
	}

	mut login_play := []u8{}
	login_play << encode_i32(99)
	login_play << u8(0) // hardcore
	login_play << encode_varint(1)
	login_play << encode_string('minecraft:overworld')
	login_play << encode_varint(20)
	login_play << encode_varint(10)
	login_play << encode_varint(10)
	login_play << [u8(0), 0, 0] // ignored trailing fields
	srv.send_packet(0x2b, login_play)!
	return 'ok'
}

fn test_encrypted_compressed_login() ! {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	results := chan string{cap: 4}
	spawn fn [mut listener, results] () {
		res := encrypted_test_server(mut listener, 767) or { err.msg() }
		results <- res
	}()
	mut client := connect('127.0.0.1:${port}', ConnectConfig{
		username: 'CryptUser'
	})!
	assert client.profile.name == 'CryptUser'
	assert client.entity_id == 7
	client.close()
	result := <-results
	assert result == 'ok', result
}

fn encrypted_test_server(mut listener net.TcpListener, protocol int) !string {
	send_test_status(mut listener, protocol)!
	conn := listener.accept()!
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(5 * time.second)
	mut srv := ClientConnection{
		connection: conn
	}
	hs := srv.read_packet()!
	hs_protocol, _, _, intent := read_test_handshake(hs)!
	if hs_protocol != protocol || intent != 2 {
		return error('bad encrypted handshake')
	}
	start := srv.read_packet()!
	name, uuid := read_test_login_start(start)!
	if name != 'CryptUser' || uuid != offline_uuid('CryptUser') {
		return error('bad encrypted login start')
	}
	public_der := hex.decode(test_pub_hex)!
	verify_token := [u8(0x11), 0x22, 0x33, 0x44]
	mut encryption_request := []u8{}
	encryption_request << encode_string('')
	encryption_request << encode_byte_array(public_der)
	encryption_request << encode_byte_array(verify_token)
	encryption_request << u8(0) // should authenticate = false
	srv.send_packet(0x01, encryption_request)!
	response := srv.read_packet()!
	if response.id != 0x01 {
		return error('expected encryption response, got ${response.id}')
	}
	mut r := new_packet_reader(response.payload)
	secret_encrypted := r.read_byte_array()!
	token_encrypted := r.read_byte_array()!
	shared_secret := rsa_test_decrypt(secret_encrypted)!
	decrypted_token := rsa_test_decrypt(token_encrypted)!
	if shared_secret.len != 16 {
		return error('shared secret length ${shared_secret.len}')
	}
	if decrypted_token != verify_token {
		return error('verify token mismatch')
	}
	srv.crypto = new_crypto_state(shared_secret)!
	srv.send_packet(0x03, encode_varint(64))!
	srv.compression_threshold = 64
	send_test_login_success(mut srv, 'CryptUser', true)!
	ack := srv.read_packet()!
	if ack.id != 0x03 {
		return error('encrypted login ack missing')
	}
	info := srv.read_packet()!
	if info.id != 0x00 {
		return error('encrypted client info missing')
	}
	srv.send_packet(0x03, []u8{})!
	finish := srv.read_packet()!
	if finish.id != 0x03 {
		return error('encrypted finish ack missing')
	}
	srv.send_packet(0x26, encode_i64(555))!
	pka := srv.read_packet()!
	if pka.id != 0x18 || pka.payload != encode_i64(555) {
		return error('encrypted keep alive response mismatch')
	}
	mut login_play := []u8{}
	login_play << encode_i32(7)
	login_play << u8(1)
	login_play << encode_varint(1)
	login_play << encode_string('minecraft:overworld')
	login_play << encode_varint(20)
	login_play << encode_varint(8)
	login_play << encode_varint(8)
	srv.send_packet(0x2b, login_play)!
	return 'ok'
}

fn test_late_protocol_777_flow() ! {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	results := chan string{cap: 4}
	spawn fn [mut listener, results] () {
		res := late_test_server(mut listener) or { err.msg() }
		results <- res
	}()
	mut client := connect('127.0.0.1:${port}', ConnectConfig{
		username: 'LateUser'
	})!
	assert client.protocol_version == 777
	assert client.entity_id == 777
	assert client.profile.name == 'LateUser'
	client.close()
	result := <-results
	assert result == 'ok', result
}

fn late_test_server(mut listener net.TcpListener) !string {
	send_test_status(mut listener, 777)!
	conn := listener.accept()!
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(5 * time.second)
	mut srv := ClientConnection{
		connection: conn
	}
	hs := srv.read_packet()!
	hs_protocol, _, _, intent := read_test_handshake(hs)!
	if hs_protocol != 777 || intent != 2 {
		return error('bad 777 handshake')
	}
	start := srv.read_packet()!
	name, uuid := read_test_login_start(start)!
	if name != 'LateUser' || uuid != offline_uuid('LateUser') {
		return error('bad 777 login start')
	}
	srv.send_packet(0x03, encode_varint(64))!
	srv.compression_threshold = 64
	mut login_payload := []u8{}
	login_payload << uuid_to_bytes(offline_uuid('LateUser'))!
	login_payload << encode_string('LateUser')
	login_payload << encode_varint(0)
	srv.send_packet(0x02, login_payload)!
	ack := srv.read_packet()!
	if ack.id != 0x03 {
		return error('expected 777 login acknowledged')
	}
	info := srv.read_packet()!
	if info.id != 0x00 {
		return error('expected 777 client information')
	}

	srv.send_packet(0x14, encode_string('code of conduct'))!
	accept := srv.read_packet()!
	if accept.id != 0x09 {
		return error('expected accept code of conduct, got ${accept.id}')
	}
	srv.send_packet(0x0f, encode_varint(0))!
	kp := srv.read_packet()!
	if kp.id != 0x07 || kp.payload != encode_varint(0) {
		return error('bad 777 known packs response')
	}
	srv.send_packet(0x03, []u8{})!
	finish := srv.read_packet()!
	if finish.id != 0x03 {
		return error('expected 777 finish configuration ack')
	}

	srv.send_packet(0x2d, encode_i64(777))!
	pka := srv.read_packet()!
	if pka.id != 0x1c || pka.payload != encode_i64(777) {
		return error('bad 777 keep alive response')
	}
	mut position := encode_varint(5)
	position << encode_f64(10.0)
	position << encode_f64(20.0)
	position << encode_f64(30.0)
	position << encode_f64(0.0)
	position << encode_f64(0.0)
	position << encode_f64(0.0)
	position << encode_f32(45.0)
	position << encode_f32(10.0)
	position << encode_i32(0)
	srv.send_packet(0x49, position)!
	confirm := srv.read_packet()!
	mut expected := encode_varint(5)
	expected << encode_f64(10.0)
	expected << encode_f64(20.0)
	expected << encode_f64(30.0)
	expected << encode_f32(45.0)
	expected << encode_f32(10.0)
	if confirm.id != 0x00 || confirm.payload != expected {
		return error('bad 777 teleport confirmation')
	}
	mut login_play := []u8{}
	login_play << encode_i32(777)
	login_play << u8(0)
	login_play << encode_varint(1)
	login_play << encode_string('minecraft:overworld')
	login_play << encode_varint(20)
	login_play << encode_varint(10)
	login_play << encode_varint(10)
	srv.send_packet(0x32, login_play)!
	return 'ok'
}

fn test_early_protocol_764_flow() ! {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	results := chan string{cap: 4}
	spawn fn [mut listener, results] () {
		res := early_test_server(mut listener) or { err.msg() }
		results <- res
	}()
	mut client := connect('127.0.0.1:${port}', ConnectConfig{
		username: 'EarlyUser'
	})!
	assert client.protocol_version == 764
	assert client.entity_id == 764
	assert client.profile.name == 'EarlyUser'
	client.close()
	result := <-results
	assert result == 'ok', result
}

fn early_test_server(mut listener net.TcpListener) !string {
	send_test_status(mut listener, 764)!
	conn := listener.accept()!
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(5 * time.second)
	mut srv := ClientConnection{
		connection: conn
	}
	hs := srv.read_packet()!
	hs_protocol, _, _, intent := read_test_handshake(hs)!
	if hs_protocol != 764 || intent != 2 {
		return error('bad 764 handshake')
	}
	start := srv.read_packet()!
	name, uuid := read_test_login_start(start)!
	if name != 'EarlyUser' || uuid != offline_uuid('EarlyUser') {
		return error('bad 764 login start')
	}
	srv.send_packet(0x03, encode_varint(64))!
	srv.compression_threshold = 64
	mut login_payload := []u8{}
	login_payload << uuid_to_bytes(offline_uuid('EarlyUser'))!
	login_payload << encode_string('EarlyUser')
	login_payload << encode_varint(0)
	srv.send_packet(0x02, login_payload)!
	ack := srv.read_packet()!
	if ack.id != 0x03 {
		return error('expected 764 login acknowledged')
	}
	info := srv.read_packet()!
	if info.id != 0x00 {
		return error('expected 764 client information')
	}
	srv.send_packet(0x03, encode_i64(111))!
	ka := srv.read_packet()!
	if ka.id != 0x03 || ka.payload != encode_i64(111) {
		return error('bad 764 config keep alive')
	}
	srv.send_packet(0x02, []u8{})!
	finish := srv.read_packet()!
	if finish.id != 0x02 {
		return error('expected 764 finish configuration ack')
	}
	srv.send_packet(0x24, encode_i64(222))!
	pka := srv.read_packet()!
	if pka.id != 0x14 || pka.payload != encode_i64(222) {
		return error('bad 764 play keep alive')
	}
	mut login_play := []u8{}
	login_play << encode_i32(764)
	login_play << u8(0)
	login_play << encode_varint(1)
	login_play << encode_string('minecraft:overworld')
	login_play << encode_varint(20)
	login_play << encode_varint(10)
	login_play << encode_varint(10)
	srv.send_packet(0x29, login_play)!
	return 'ok'
}

fn encode_test_varlong(val i64) []u8 {
	mut v := u64(val)
	mut out := []u8{}
	for {
		if (v & ~u64(0x7f)) == 0 {
			out << u8(v)
			break
		}
		out << u8((v & 0x7f) | 0x80)
		v >>>= 7
	}
	return out
}

fn encode_test_section_pos(sx int, sy int, sz int) []u8 {
	v := ((u64(sx) & 0x3fffff) << 42) | ((u64(sz) & 0x3fffff) << 20) | (u64(sy) & 0xfffff)
	return encode_i64(i64(v))
}

fn test_java_block_state_names() ! {
	table := blocks.load_java_block_table(777)!
	air := table.state(0) or { panic('missing air') }
	assert air.name == 'air'
	assert (table.state(1) or { panic('1') }).name == 'stone'
	assert (table.state(8) or { panic('8') }).name == 'grass_block'
	assert (table.state(10) or { panic('10') }).name == 'dirt'
	assert (table.state(31147) or { panic('31147') }).name == 'copper_ore'
	assert (table.state(33774) or { panic('33774') }).name == 'deepslate'
	assert table.state(-1) == none
	assert table.state(999999) == none
	stairs := table.state(5463) or { panic('5463') }
	assert stairs.name == 'oak_stairs'
	assert stairs.props[0].key == 'facing' && stairs.props[0].value == 'north'
	old := blocks.load_java_block_table(764)!
	assert (old.state(1) or { panic('old stone') }).name == 'stone'
	assert (old.state(8) or { panic('old grass') }).name == 'grass_block'
	reg := blocks.new_registry()
	assert reg.lookup_or_register_java('minecraft:light', []) == 0
	assert reg.lookup_or_register_java('minecraft:barrier', []) == 0
}

fn test_decode_chunk_new_format() ! {
	mut section := []u8{}
	section << encode_u16(1)
	section << encode_u16(0)
	section << u8(4) // bits per entry, indirect palette
	section << encode_varint(2)
	section << encode_varint(0)
	section << encode_varint(1)
	mut longs := []u64{len: 256}
	target := 2 * 256 + 3 * 16 + 1 // y=2, z=3, x=1 in network order
	long_index := target / 16
	shift := (target % 16) * 4
	longs[long_index] = u64(1) << shift
	for value in longs {
		section << encode_i64(i64(value))
	}
	section << u8(0) // biome single valued
	section << encode_varint(0)
	mut payload := []u8{}
	payload << encode_i32(4)
	payload << encode_i32(-2)
	payload << encode_varint(0) // heightmaps
	payload << encode_byte_array(section)
	chunk := decode_chunk_packet(payload, 777)!
	assert chunk.x == 4 && chunk.z == -2
	assert chunk.sections.len == 1
	assert chunk.sections[0].len == 4096
	idx := (1 << 8) | (3 << 4) | 2
	assert chunk.sections[0][idx] == 1
	assert chunk.sections[0][(2 << 8) | (3 << 4) | 2] == 0
}

fn test_decode_chunk_old_format() ! {
	mut section := []u8{}
	section << encode_u16(0)
	section << u8(0) // single valued block palette
	section << encode_varint(1)
	section << encode_varint(0) // old format data length
	section << u8(0) // single valued biome palette
	section << encode_varint(0)
	section << encode_varint(0)
	mut payload := []u8{}
	payload << encode_i32(1)
	payload << encode_i32(2)
	payload << [u8(10), 0] // empty anonymous NBT compound heightmaps
	payload << encode_byte_array(section)
	chunk := decode_chunk_packet(payload, 767)!
	assert chunk.x == 1 && chunk.z == 2
	assert chunk.sections.len == 1
	assert chunk.sections[0][0] == 1
	assert chunk.sections[0][4095] == 1
}

fn test_play_block_position_and_chat_events() ! {
	mut client := ClientConnection{
		connection:       unsafe { nil }
		protocol_version: 767
	}
	mut block_payload := encode_position(10, -5, 3)
	block_payload << encode_varint(1)
	block := client.handle_block_update(block_payload)!
	assert block.x == 10 && block.y == -5 && block.z == 3 && block.state_id == 1

	mut section_payload := encode_test_section_pos(-1, 3, -2)
	section_payload << encode_varint(1)
	record := (u64(1) << 12) | (u64(2) << 8) | (u64(7) << 4) | u64(5)
	section_payload << encode_test_varlong(i64(record))
	section_event := client.handle_section_blocks(section_payload)!
	assert section_event.updates.len == 1
	update := section_event.updates[0]
	assert update.x == -14 && update.y == 53 && update.z == -25 && update.state_id == 1

	client.protocol_version = 777
	mut time_payload := encode_i64(1000)
	time_payload << encode_varint(1)
	time_payload << encode_varint(0)
	time_payload << encode_test_varlong(6000)
	time_payload << encode_f32(0)
	time_payload << encode_f32(1)
	time_event := client.handle_update_time(time_payload)!
	assert time_event.world_age == 1000 && time_event.time_of_day == 6000
	assert time_event.has_clock && time_event.rate == 1.0

	// 26.1+ periodic sync with zero clock updates must not reset time_of_day to 0.
	mut empty_time := encode_i64(1020)
	empty_time << encode_varint(0)
	empty_event := client.handle_update_time(empty_time)!
	assert !empty_event.has_clock
	assert empty_event.time_of_day == 6000

	// 26.1+ paused clock (rate == 0) with partial tick.
	mut paused_time := encode_i64(1040)
	paused_time << encode_varint(1)
	paused_time << encode_varint(0)
	paused_time << encode_test_varlong(12000)
	paused_time << encode_f32(0.25)
	paused_time << encode_f32(0.0)
	paused_event := client.handle_update_time(paused_time)!
	assert paused_event.has_clock && paused_event.time_of_day == 12000
	assert paused_event.partial_tick == f32(0.25) && paused_event.rate == 0.0

	// 1.21.2 (protocol 768) tick_day_time flag.
	client.protocol_version = 768
	mut v768_time := encode_i64(2000)
	v768_time << encode_i64(8000)
	v768_time << u8(0) // frozen
	v768_event := client.handle_update_time(v768_time)!
	assert v768_event.has_clock && v768_event.time_of_day == 8000 && v768_event.rate == 0.0

	// 1.21.1 (protocol 767) negative dayTime indicates frozen time.
	client.protocol_version = 767
	mut v767_time := encode_i64(2100)
	v767_time << encode_i64(-9000)
	v767_event := client.handle_update_time(v767_time)!
	assert v767_event.has_clock && v767_event.time_of_day == 9000 && v767_event.rate == 0.0

	chat_payload := [u8(8), 0, 2, `h`, `i`, 0]
	chat_event := client.handle_system_chat(chat_payload)!
	assert chat_event.message == 'hi'
	assert !chat_event.overlay
}

fn test_player_move_and_tick_end_packets() ! {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	mut results := chan string{cap: 1}
	spawn fn [mut listener, results] () {
		mut conn := listener.accept() or {
			results <- err.msg()
			return
		}
		mut srv := ClientConnection{
			connection:       conn
			protocol_version: 777
		}
		first := srv.read_packet() or {
			results <- err.msg()
			return
		}
		second := srv.read_packet() or {
			results <- err.msg()
			return
		}
		third := srv.read_packet() or {
			results <- err.msg()
			return
		}
		results <- '${first.id},${first.payload.len},${second.id},${third.id},${third.payload.len}'
		conn.close() or {}
	}()
	conn := net.dial_tcp('127.0.0.1:${port}')!
	mut client := &ClientConnection{
		connection:       conn
		protocol_version: 777
	}
	client.send_player_move(1.5, 64.0, -2.5, 10.0, 20.0, true, true)!
	client.send_client_tick_end()!
	client.send_player_loaded()!
	got := <-results
	assert got == '31,33,13,44,0', got
	client.close()
	listener.close() or {}
}

fn test_tick_end_packet_ids() {
	assert play_ids(767).sb_tick_end == -1
	assert play_ids(768).sb_tick_end == 0x0b
	assert play_ids(770).sb_tick_end == 0x0b
	assert play_ids(771).sb_tick_end == 0x0c
	assert play_ids(774).sb_tick_end == 0x0c
	assert play_ids(775).sb_tick_end == 0x0d
	assert play_ids(777).sb_tick_end == 0x0d
}

fn test_chunk_batch_finished_sends_received() ! {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	mut results := chan string{cap: 1}
	spawn fn [mut listener, results] () {
		mut conn := listener.accept() or {
			results <- err.msg()
			return
		}
		mut srv := ClientConnection{
			connection:       conn
			protocol_version: 777
		}
		pkt := srv.read_packet() or {
			results <- err.msg()
			return
		}
		results <- '${pkt.id},${pkt.payload.len}'
		conn.close() or {}
	}()
	conn := net.dial_tcp('127.0.0.1:${port}')!
	mut client := &ClientConnection{
		connection:       conn
		protocol_version: 777
	}
	client.process_play_packet(Packet{
		id:      0x0b
		payload: encode_varint(9)
	})!
	got := <-results
	assert got == '11,4', got
	client.close()
	listener.close() or {}
}

fn test_java_item_tables_and_slot_codecs() ! {
	for proto in [764, 767, 770, 775, 777] {
		table := blocks.load_java_item_table(proto)!
		assert table.name(0) == 'air'
		assert table.name(1) == 'stone'
		assert table.id('stone') == 1
		assert table.id('minecraft:stone') == 1
		assert table.id('dirt') > 1
	}

	// Slot round-trip on 764 (1.20.2 NBT format) and 777 (26.3 component format).
	for proto in [764, 777] {
		empty_bytes := encode_slot(NetItemStack{}, proto)
		mut er := new_packet_reader(empty_bytes)
		comps := blocks.load_java_component_table(proto)!
		es, ok0 := decode_slot(mut er, proto, &comps)!
		assert ok0 && es.empty()

		item := NetItemStack{ item_id: 1, count: 16 }
		bytes := encode_slot(item, proto)
		mut ir := new_packet_reader(bytes)
		ds, ok1 := decode_slot(mut ir, proto, &comps)!
		assert ok1 && ds.item_id == 1 && ds.count == 16
	}

	// ContainerSetContent + ContainerSetSlot + SetHeldSlot + SetCursorItem + SetPlayerInventory on 777.
	mut c777 := ClientConnection{
		connection:       unsafe { nil }
		protocol_version: 777
	}
	mut content := encode_container_id(0, 777)
	content << encode_varint(42) // state_id
	content << encode_varint(2) // 2 slots
	content << encode_slot(NetItemStack{}, 777)
	content << encode_slot(NetItemStack{ item_id: 1, count: 32 }, 777)
	content << encode_slot(NetItemStack{ item_id: 2, count: 5 }, 777) // carried
	ce := c777.handle_container_set_content(content)!
	assert ce.window_id == 0 && ce.state_id == 42 && c777.container_state_id == 42
	assert ce.items.len == 2 && ce.items[0].empty() && ce.items[1].item_id == 1 && ce.items[1].count == 32
	assert ce.carried.item_id == 2 && ce.carried.count == 5

	mut slot_pkt := encode_container_id(0, 777)
	slot_pkt << encode_varint(43)
	slot_pkt << encode_i16(36)
	slot_pkt << encode_slot(NetItemStack{ item_id: 1, count: 64 }, 777)
	se := c777.handle_container_set_slot(slot_pkt)!
	assert se.window_id == 0 && se.state_id == 43 && se.slot == 36 && se.item.item_id == 1 && se.item.count == 64

	he := c777.handle_set_held_slot(encode_varint(4))!
	assert he.slot == 4 && c777.held_slot == 4

	cur := c777.handle_set_cursor_item(encode_slot(NetItemStack{ item_id: 3, count: 7 }, 777))!
	assert cur.item.item_id == 3 && cur.item.count == 7

	mut pinv := encode_varint(2)
	pinv << encode_slot(NetItemStack{ item_id: 4, count: 12 }, 777)
	pe := c777.handle_set_player_inventory(pinv)!
	assert pe.slot == 2 && pe.item.item_id == 4 && pe.item.count == 12

	// Protocol 764 uses i8 for SetHeldSlot.
	mut c764 := ClientConnection{
		connection:       unsafe { nil }
		protocol_version: 764
	}
	he764 := c764.handle_set_held_slot([u8(6)])!
	assert he764.slot == 6
}

fn test_container_content_with_components_reaches_hotbar() ! {
	comps := blocks.load_java_component_table(775)!
	mut c := ClientConnection{
		connection:       unsafe { nil }
		protocol_version: 775
		java_components:  comps
	}
	mut damage_id := -1
	mut ench_id := -1
	mut custom_name_id := -1
	for i, n in comps.components {
		if n == 'damage' { damage_id = i }
		if n == 'enchantments' { ench_id = i }
		if n == 'custom_name' { custom_name_id = i }
	}
	assert damage_id >= 0 && ench_id >= 0 && custom_name_id >= 0

	mut pkt := encode_container_id(0, 775)
	pkt << encode_varint(9) // state_id
	pkt << encode_varint(46) // full player container 0..45
	for slot in 0 .. 46 {
		if slot == 5 {
			// Damaged + enchanted helmet in armor slot 5
			pkt << encode_varint(1) // count
			pkt << encode_varint(100) // item_id
			pkt << encode_varint(2) // 2 added components
			pkt << encode_varint(0) // 0 removed
			pkt << encode_varint(i32(damage_id))
			pkt << encode_varint(17)
			pkt << encode_varint(i32(ench_id))
			pkt << encode_varint(1) // 1 enchantment
			pkt << encode_varint(5) // ench id
			pkt << encode_varint(3) // level 3
		} else if slot == 9 {
			// Custom-named item in main slot 9 (NBT string tag 8)
			pkt << encode_varint(1)
			pkt << encode_varint(101)
			pkt << encode_varint(1)
			pkt << encode_varint(0)
			pkt << encode_varint(i32(custom_name_id))
			pkt << u8(8) // TAG_String
			pkt << encode_u16(5)
			pkt << 'Blade'.bytes()
		} else if slot == 36 {
			// Hotbar slot 0 (window slot 36) MUST still be decoded!
			pkt << encode_slot(NetItemStack{ item_id: 1, count: 64 }, 775)
		} else if slot == 44 {
			// Hotbar slot 8 (window slot 44)
			pkt << encode_slot(NetItemStack{ item_id: 2, count: 12 }, 775)
		} else {
			pkt << encode_slot(NetItemStack{}, 775)
		}
	}
	pkt << encode_slot(NetItemStack{ item_id: 3, count: 4 }, 775) // carried
	ev := c.handle_container_set_content(pkt)!
	assert ev.items.len == 46
	assert ev.items[5].item_id == 100 && ev.items[5].count == 1
	assert ev.items[9].item_id == 101 && ev.items[9].count == 1
	assert ev.items[36].item_id == 1 && ev.items[36].count == 64
	assert ev.items[44].item_id == 2 && ev.items[44].count == 12
	assert ev.carried.item_id == 3 && ev.carried.count == 4
}

fn test_entity_tables_and_packets() ! {
	for proto in [764, 768, 773, 775, 777] {
		et := blocks.load_java_entity_table(proto)!
		pid := et.id('player')
		assert pid > 0 && et.name(pid) == 'player'
		assert et.id('zombie') > 0
	}

	mut c := ClientConnection{
		connection:       unsafe { nil }
		protocol_version: 777
	}
	// ADD_ENTITY on 777 with LpVec3 zero byte (0x00)
	mut sp := encode_varint(55)
	for i in 0 .. 16 { sp << u8(i + 1) }
	sp << encode_varint(159) // player
	sp << encode_f64(10.5)
	sp << encode_f64(64.0)
	sp << encode_f64(-3.25)
	sp << u8(0) // LpVec3 zero velocity
	sp << u8(0) // pitch
	sp << u8(64) // yaw = 90 deg
	sp << u8(64) // head_yaw = 90 deg
	sp << encode_varint(0) // data
	sev := c.handle_add_entity(sp)!
	assert sev.entity_id == 55 && sev.entity_type == 159
	assert sev.x == 10.5 && sev.y == 64.0 && sev.z == -3.25
	assert sev.yaw > 89.0 && sev.yaw < 91.0

	// MOVE_ENTITY_POS_ROT
	mut mv := encode_varint(55)
	mv << encode_i16(4096) // +1.0 X
	mv << encode_i16(0)
	mv << encode_i16(-2048) // -0.5 Z
	mv << u8(128)
	mv << u8(0)
	mv << u8(1)
	mev := c.handle_move_entity_pos_rot(mv)!
	assert mev.entity_id == 55 && mev.has_pos && mev.has_rot
	assert mev.dx == 1.0 && mev.dz == -0.5

	// REMOVE_ENTITIES
	mut rm := encode_varint(2)
	rm << encode_varint(55)
	rm << encode_varint(56)
	rev := c.handle_remove_entities(rm)!
	assert rev.entity_ids == [55, 56]
}
