module network

pub const min_protocol_version = 764 // 1.20.2
pub const max_protocol_version = 777 // 26.3

pub enum ConnectionState {
	handshaking
	status
	login
	configuration
	play
}

pub struct ConfigIds {
pub:
	cb_cookie_request     i32
	cb_disconnect         i32
	cb_finish_config      i32
	cb_keep_alive         i32
	cb_ping               i32
	cb_registry_data      i32
	cb_add_resource_pack  i32
	cb_select_known_packs i32
	cb_code_of_conduct    i32
	sb_client_info        i32
	sb_cookie_response    i32
	sb_acknowledge_finish i32
	sb_keep_alive         i32
	sb_pong               i32
	sb_resource_pack      i32
	sb_select_known_packs i32
	sb_accept_conduct     i32
}

pub struct PlayIds {
pub:
	login                i32
	keep_alive           i32
	disconnect           i32
	position             i32
	start_configuration  i32
	sb_keep_alive        i32
	sb_configuration_ack i32
	sb_confirm_teleport  i32
}

fn is_supported_protocol(protocol int) bool {
	return protocol >= min_protocol_version && protocol <= max_protocol_version
}

fn config_ids(protocol int) ConfigIds {
	if protocol <= 765 {
		return ConfigIds{
			cb_cookie_request:     -1
			cb_disconnect:         0x01
			cb_finish_config:      0x02
			cb_keep_alive:         0x03
			cb_ping:               0x04
			cb_registry_data:      0x05
			cb_add_resource_pack:  if protocol == 764 { i32(0x06) } else { i32(0x07) }
			cb_select_known_packs: -1
			cb_code_of_conduct:    -1
			sb_client_info:        0x00
			sb_cookie_response:    -1
			sb_acknowledge_finish: 0x02
			sb_keep_alive:         0x03
			sb_pong:               0x04
			sb_resource_pack:      0x05
			sb_select_known_packs: -1
			sb_accept_conduct:     -1
		}
	}
	select_known := if protocol >= 775 { i32(0x0f) } else { i32(0x0e) }
	code_of_conduct := if protocol >= 775 { i32(0x14) } else { i32(-1) }
	accept_conduct := if protocol >= 775 { i32(0x09) } else { i32(-1) }
	return ConfigIds{
		cb_cookie_request:     0x00
		cb_disconnect:         0x02
		cb_finish_config:      0x03
		cb_keep_alive:         0x04
		cb_ping:               0x05
		cb_registry_data:      0x07
		cb_add_resource_pack:  0x09
		cb_select_known_packs: select_known
		cb_code_of_conduct:    code_of_conduct
		sb_client_info:        0x00
		sb_cookie_response:    0x01
		sb_acknowledge_finish: 0x03
		sb_keep_alive:         0x04
		sb_pong:               0x05
		sb_resource_pack:      0x06
		sb_select_known_packs: 0x07
		sb_accept_conduct:     accept_conduct
	}
}

fn play_ids(protocol int) PlayIds {
	if protocol == 764 {
		return PlayIds{
			login:                0x29
			keep_alive:           0x24
			disconnect:           0x1b
			position:             0x3e
			start_configuration:  0x65
			sb_keep_alive:        0x14
			sb_configuration_ack: 0x0b
			sb_confirm_teleport:  0x00
		}
	}
	if protocol == 765 {
		return PlayIds{
			login:                0x29
			keep_alive:           0x24
			disconnect:           0x1b
			position:             0x3e
			start_configuration:  0x67
			sb_keep_alive:        0x15
			sb_configuration_ack: 0x0b
			sb_confirm_teleport:  0x00
		}
	}
	if protocol <= 767 {
		return PlayIds{
			login:                0x2b
			keep_alive:           0x26
			disconnect:           0x1d
			position:             0x40
			start_configuration:  0x69
			sb_keep_alive:        0x18
			sb_configuration_ack: 0x0c
			sb_confirm_teleport:  0x00
		}
	}
	if protocol <= 769 {
		return PlayIds{
			login:                0x2c
			keep_alive:           0x27
			disconnect:           0x1d
			position:             0x42
			start_configuration:  0x70
			sb_keep_alive:        0x1a
			sb_configuration_ack: 0x0e
			sb_confirm_teleport:  0x00
		}
	}
	if protocol == 770 {
		return PlayIds{
			login:                0x2b
			keep_alive:           0x26
			disconnect:           0x1c
			position:             0x41
			start_configuration:  0x6f
			sb_keep_alive:        0x1a
			sb_configuration_ack: 0x0e
			sb_confirm_teleport:  0x00
		}
	}
	if protocol <= 772 {
		return PlayIds{
			login:                0x2b
			keep_alive:           0x26
			disconnect:           0x1c
			position:             0x41
			start_configuration:  0x6f
			sb_keep_alive:        0x1b
			sb_configuration_ack: 0x0f
			sb_confirm_teleport:  0x00
		}
	}
	if protocol <= 774 {
		return PlayIds{
			login:                0x30
			keep_alive:           0x2b
			disconnect:           0x20
			position:             0x46
			start_configuration:  0x74
			sb_keep_alive:        0x1b
			sb_configuration_ack: 0x0f
			sb_confirm_teleport:  0x00
		}
	}
	return PlayIds{
		login:                0x32
		keep_alive:           0x2d
		disconnect:           0x20
		position:             0x49
		start_configuration:  0x78
		sb_keep_alive:        0x1c
		sb_configuration_ack: 0x10
		sb_confirm_teleport:  0x00
	}
}
