module network

import crypto.aes
import encoding.hex
import math.big
import net
import time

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
	block := aes.new_cipher(key)!
	mut enc := new_aes_cfb8(block, key)
	mut data := plain.bytes()
	enc.encrypt(mut data)
	assert hex.encode(data) == '42ea5ed4daf436ef58207740a331560d41245aec2c307a3c9fcc'
	mut dec := new_aes_cfb8(block, key)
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
