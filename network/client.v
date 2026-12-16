module network

import net
import rand
import sync
import time
import vinecraft.auth
import vinecraft.blocks

pub struct GameProfile {
pub:
	uuid string
	name string
}

pub struct JoinInfo {
pub:
	entity_id           int
	is_hardcore         bool
	dimension_names     []string
	max_players         int
	view_distance       int
	simulation_distance int
	game_mode           int
	dimension           string
	hashed_seed         i64
}

pub struct ConnectConfig {
pub:
	username         string
	uuid             string
	access_token     string
	protocol_version int
}

struct Identity {
	username     string
	uuid         string
	access_token string
}

@[heap]
pub struct ClientConnection {
pub mut:
	connection            &net.TcpConn
	host                  string
	port                  u16
	protocol_version      int
	state                 ConnectionState
	compression_threshold int = -1
	profile               GameProfile
	entity_id             int
	join_info             JoinInfo
	player_x              f64
	player_y              f64
	player_z              f64
	player_yaw            f32
	player_pitch          f32
	has_position          bool
	on_ground             bool
	health                f32 = 20
	food                  int = 20
	game_mode             int
	world_time            i64
	world_age             i64
	logged_in_play        bool
	java_blocks           blocks.JavaBlockTable
	java_items            blocks.JavaItemTable
	java_entities         blocks.JavaEntityTable
	java_components       blocks.JavaComponentTable
	container_state_id    int
	held_slot             int
mut:
	crypto         &CryptoState = unsafe { nil }
	access_token   string
	write_mutex    sync.Mutex
	read_buf       []u8
	read_pos       int
	read_end       int
	block_sequence i32
}

pub fn (c &ClientConnection) close() {
	net.shutdown(c.connection.handle, how: .read_and_write)
	c.connection.close() or {}
}

pub fn (c &ClientConnection) free() {
	c.close()
}

pub fn (c &ClientConnection) java_block_state(state_id int) ?blocks.JavaBlockState {
	return c.java_blocks.state(state_id)
}

pub fn (c &ClientConnection) java_item_name(item_id int) string {
	return c.java_items.name(item_id)
}

pub fn (c &ClientConnection) java_item_id(name string) int {
	return c.java_items.id(name)
}

pub fn (c &ClientConnection) java_entity_name(entity_type int) string {
	return c.java_entities.name(entity_type)
}

pub fn new(addr string) !&ClientConnection {
	return connect(addr, ConnectConfig{})
}

pub fn connect(addr string, config ConnectConfig) !&ClientConnection {
	mut address := addr.trim_space()

	if !is_valid_host(address) {
		if is_valid_hostname(address) && !net.is_ip(address) {
			address = resolve_minecraft_srv(address) or { '${address}:25565' }
		} else {
			address = '${address}:25565'
		}
	}

	if !is_valid_host(address) {
		return error('Invalid server address: ${address}')
	}

	host, port := net.split_address(address)!

	ping_conn := net.dial_tcp(address) or {
		return error('Failed to connect to ${address}: ${err.msg()}')
	}
	server_status := ping_server(ping_conn, host, port) or {
		ping_conn.close() or {}
		return error('Failed to query ${address}: ${err.msg()}')
	}
	ping_conn.close() or {}
	println('Connecting to ${address} with version ${server_status.version.name} and protocol version ${server_status.version.protocol}')

	protocol := if config.protocol_version > 0 {
		config.protocol_version
	} else {
		server_status.version.protocol
	}
	if !is_supported_protocol(protocol) {
		return error('Unsupported server protocol version ${protocol} (supported: ${min_protocol_version}-${max_protocol_version}, Minecraft 1.20.2-26.3)')
	}
	java_blocks := blocks.load_java_block_table(protocol) or {
		return error('failed to load Java block registry: ${err.msg()}')
	}
	java_items := blocks.load_java_item_table(protocol) or {
		return error('failed to load Java item registry: ${err.msg()}')
	}
	java_entities := blocks.load_java_entity_table(protocol) or {
		return error('failed to load Java entity registry: ${err.msg()}')
	}
	java_components := blocks.load_java_component_table(protocol) or {
		return error('failed to load Java component registry: ${err.msg()}')
	}

	identity := resolve_identity(config)!
	connection := net.dial_tcp(address) or {
		return error('Failed to connect to ${address}: ${err.msg()}')
	}
	connection.set_read_timeout(30 * time.second)
	connection.set_write_timeout(30 * time.second)

	mut client := &ClientConnection{
		connection:       connection
		host:             host
		port:             port
		protocol_version: protocol
		state:            .handshaking
		java_blocks:      java_blocks
		java_items:       java_items
		java_entities:    java_entities
		java_components:  java_components
		profile:          GameProfile{
			uuid: identity.uuid
			name: identity.username
		}
		access_token:     identity.access_token
	}

	client.send_handshake() or {
		client.close()
		return error('handshake failed: ${err.msg()}')
	}
	client.send_login_start() or {
		client.close()
		return error('login start failed: ${err.msg()}')
	}
	client.run_login() or {
		client.close()
		return error('login failed: ${err.msg()}')
	}
	client.await_play_login() or {
		client.close()
		return error('play login failed: ${err.msg()}')
	}
	println('Connected to ${host}:${port} as ${client.profile.name} (${client.profile.uuid})')
	return client
}

fn resolve_identity(config ConnectConfig) !Identity {
	if config.username != '' || config.access_token != '' {
		if config.username == '' {
			return error('an access token requires a username and UUID')
		}
		if config.username.len > 16 {
			return error('username must be at most 16 characters')
		}
		uuid := if config.uuid != '' {
			normalize_uuid(config.uuid)!
		} else if config.access_token == '' {
			offline_uuid(config.username)
		} else {
			return error('an access token requires a profile UUID')
		}
		return Identity{
			username:     config.username
			uuid:         uuid
			access_token: config.access_token
		}
	}

	if path := auth.default_account_path() {
		if auth.account_exists(path) {
			saved := auth.load_account(path) or { return error('account: ${err.msg()}') }
			mut auth_client := auth.new_client_with_client_id(saved.client_id)
			session := auth_client.ensure_session(saved) or {
				return error('account: ${err.msg()}')
			}
			if session.refresh_token != saved.refresh_token
				|| session.minecraft_access_token != saved.minecraft_access_token
				|| session.expires_at != saved.expires_at || session.profile.id != saved.profile.id
				|| session.profile.name != saved.profile.name {
				auth.save_account(path, session) or {
					return error('failed to save refreshed account: ${err.msg()}')
				}
			}
			uuid := normalize_uuid(session.profile.id) or { session.profile.id }
			return Identity{
				username:     session.profile.name
				uuid:         uuid
				access_token: session.minecraft_access_token
			}
		}
	}

	username := 'Player'
	return Identity{
		username: username
		uuid:     offline_uuid(username)
	}
}

fn is_valid_hostname(host string) bool {
	h := host.trim_right('.')
	if h.len == 0 || h.len > 253 {
		return false
	}

	labels := h.split('.')
	for label in labels {
		if label.len == 0 || label.len > 63 {
			return false
		}
		if label.starts_with('-') || label.ends_with('-') {
			return false
		}
		for ch in label.bytes() {
			if !ch.is_alnum() && ch != `-` {
				return false
			}
		}
	}
	return true
}

fn is_valid_host(addr string) bool {
	if !addr.contains(':') {
		return false
	}
	port_str := addr.all_after_last(':')
	if port_str.len == 0 || !port_str.bytes().all(it.is_digit()) {
		return false
	}

	host, _ := net.split_address(addr) or { return false }

	return net.is_ip(host) || is_valid_hostname(host)
}

struct SrvRecord {
	priority u16
	weight   u16
	port     u16
	target   string
}

fn resolve_minecraft_srv(host string) !string {
	qname := '_minecraft._tcp.${host.trim_right('.')}'
	tx_id := rand.u16()

	mut pkt := []u8{cap: 128}
	pkt << [u8(tx_id >> 8), u8(tx_id), 0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]

	for label in qname.split('.') {
		if label.len == 0 || label.len > 63 {
			return error('invalid label in SRV query')
		}
		pkt << u8(label.len)
		pkt << label.bytes()
	}
	pkt << 0x00

	pkt << [u8(0x00), 0x21, 0x00, 0x01]

	mut udp := net.dial_udp('1.1.1.1:53')!
	defer {
		udp.close() or {}
	}
	udp.set_read_timeout(2 * time.second)
	udp.write(pkt)!

	mut buf := []u8{len: 512}
	n, _ := udp.read(mut buf)!
	if n < 12 {
		return error('short DNS response')
	}

	ancount := (u16(buf[6]) << 8) | u16(buf[7])
	if ancount == 0 {
		return error('no SRV records found')
	}

	mut pos := 12
	for pos < n && buf[pos] != 0 {
		if (buf[pos] & 0xC0) == 0xC0 {
			pos += 2
			break
		}
		pos += int(buf[pos]) + 1
	}
	if pos < n && buf[pos] == 0 {
		pos++
	}
	pos += 4

	mut records := []SrvRecord{}
	for _ in 0 .. ancount {
		if pos + 12 > n {
			break
		}
		if (buf[pos] & 0xC0) == 0xC0 {
			pos += 2
		} else {
			for pos < n && buf[pos] != 0 {
				pos += int(buf[pos]) + 1
			}
			pos++
		}

		rtype := (u16(buf[pos]) << 8) | u16(buf[pos + 1])
		rdlength := int((u16(buf[pos + 8]) << 8) | u16(buf[pos + 9]))
		pos += 10

		if rtype == 33 && pos + rdlength <= n && rdlength > 6 {
			priority := (u16(buf[pos]) << 8) | u16(buf[pos + 1])
			weight := (u16(buf[pos + 2]) << 8) | u16(buf[pos + 3])
			port := (u16(buf[pos + 4]) << 8) | u16(buf[pos + 5])
			target := read_dns_name(buf[..n], pos + 6)
			if target.len > 0 {
				records << SrvRecord{priority, weight, port, target}
			}
		}
		pos += rdlength
	}

	if records.len == 0 {
		return error('no valid SRV records')
	}

	records.sort(a.priority < b.priority)
	best := records[0]
	return '${best.target}:${best.port}'
}

fn read_dns_name(buf []u8, start int) string {
	mut labels := []string{}
	mut pos := start
	mut jumps := 0
	for pos < buf.len && jumps < 10 {
		len := buf[pos]
		if len == 0 {
			break
		}
		if (len & 0xC0) == 0xC0 {
			if pos + 1 >= buf.len {
				break
			}
			pos = ((int(len) & 0x3F) << 8) | int(buf[pos + 1])
			jumps++
			continue
		}
		pos++
		if pos + int(len) > buf.len {
			break
		}
		labels << buf[pos..pos + int(len)].bytestr()
		pos += int(len)
	}
	return labels.join('.')
}
