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
	add_entity              i32
	animate                 i32
	entity_position_sync    i32 = -1
	move_entity_pos         i32
	move_entity_pos_rot     i32
	move_entity_rot         i32
	player_info_remove      i32
	player_info_update      i32
	remove_entities         i32
	rotate_head             i32
	teleport_entity         i32
	login                   i32
	keep_alive              i32
	disconnect              i32
	position                i32
	start_configuration     i32
	chunk_data              i32
	unload_chunk            i32
	block_update            i32
	section_blocks_update   i32
	block_changed_ack       i32
	container_close         i32
	container_set_content   i32
	container_set_slot      i32
	set_held_slot           i32
	set_cursor_item         i32 = -1
	set_player_inventory    i32 = -1
	system_chat             i32
	update_time             i32
	set_health              i32
	game_event              i32
	respawn                 i32
	sb_keep_alive           i32
	sb_configuration_ack    i32
	sb_tick_end             i32 = -1
	sb_player_loaded        i32 = -1
	sb_confirm_teleport     i32
	sb_position             i32
	sb_position_look        i32
	sb_player_action        i32
	sb_use_item_on          i32
	sb_use_item             i32
	sb_container_click      i32
	sb_container_close      i32
	sb_set_carried_item     i32
	sb_set_creative_slot    i32
	sb_swing                i32 = -1
	sb_pick_item_from_block i32 = -1
	sb_client_status        i32
	sb_chat_message         i32
}

fn is_supported_protocol(protocol int) bool {
	return protocol >= min_protocol_version && protocol <= max_protocol_version
}

fn chunk_batch_ids(protocol int) (i32, i32, i32) {
	if protocol <= 765 {
		return 0x0c, 0x0d, 0x07
	}
	if protocol <= 767 {
		return 0x0c, 0x0d, 0x08
	}
	if protocol <= 769 {
		return 0x0c, 0x0d, 0x09
	}
	if protocol == 770 {
		return 0x0b, 0x0c, 0x09
	}
	if protocol <= 774 {
		return 0x0b, 0x0c, 0x0a
	}
	return 0x0b, 0x0c, 0x0b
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
	select_known := if protocol >= 776 { i32(0x0f) } else { i32(0x0e) }
	code_of_conduct := if protocol >= 776 {
		i32(0x14)
	} else if protocol >= 773 {
		i32(0x13)
	} else {
		i32(-1)
	}
	accept_conduct := if protocol >= 773 { i32(0x09) } else { i32(-1) }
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
			add_entity:            0x01
			animate:               0x03
			move_entity_pos:       0x2c
			move_entity_pos_rot:   0x2d
			move_entity_rot:       0x2e
			player_info_remove:    0x3b
			player_info_update:    0x3c
			remove_entities:       0x40
			rotate_head:           0x44
			teleport_entity:       0x6b
			login:                 0x29
			keep_alive:            0x24
			disconnect:            0x1b
			position:              0x3e
			start_configuration:   0x65
			chunk_data:            0x25
			unload_chunk:          0x1f
			block_update:          0x09
			section_blocks_update: 0x45
			block_changed_ack:     0x05
			container_close:       0x12
			container_set_content: 0x13
			container_set_slot:    0x15
			set_held_slot:         0x4f
			system_chat:           0x67
			update_time:           0x60
			set_health:            0x59
			game_event:            0x20
			respawn:               0x43
			sb_keep_alive:         0x14
			sb_configuration_ack:  0x0b
			sb_confirm_teleport:   0x00
			sb_position:           0x16
			sb_position_look:      0x17
			sb_player_action:      0x20
			sb_use_item_on:        0x34
			sb_use_item:           0x35
			sb_container_click:    0x0d
			sb_container_close:    0x0e
			sb_set_carried_item:   0x2b
			sb_set_creative_slot:  0x2e
			sb_swing:              0x32
			sb_client_status:      0x08
			sb_chat_message:       0x05
		}
	}
	if protocol == 765 {
		return PlayIds{
			add_entity:            0x01
			animate:               0x03
			move_entity_pos:       0x2c
			move_entity_pos_rot:   0x2d
			move_entity_rot:       0x2e
			player_info_remove:    0x3b
			player_info_update:    0x3c
			remove_entities:       0x40
			rotate_head:           0x46
			teleport_entity:       0x6d
			login:                 0x29
			keep_alive:            0x24
			disconnect:            0x1b
			position:              0x3e
			start_configuration:   0x67
			chunk_data:            0x25
			unload_chunk:          0x1f
			block_update:          0x09
			section_blocks_update: 0x47
			block_changed_ack:     0x05
			container_close:       0x12
			container_set_content: 0x13
			container_set_slot:    0x15
			set_held_slot:         0x51
			system_chat:           0x69
			update_time:           0x62
			set_health:            0x5b
			game_event:            0x20
			respawn:               0x45
			sb_keep_alive:         0x15
			sb_configuration_ack:  0x0b
			sb_confirm_teleport:   0x00
			sb_position:           0x17
			sb_position_look:      0x18
			sb_player_action:      0x21
			sb_use_item_on:        0x35
			sb_use_item:           0x36
			sb_container_click:    0x0d
			sb_container_close:    0x0e
			sb_set_carried_item:   0x2c
			sb_set_creative_slot:  0x2f
			sb_swing:              0x33
			sb_client_status:      0x08
			sb_chat_message:       0x05
		}
	}
	if protocol <= 767 {
		return PlayIds{
			add_entity:            0x01
			animate:               0x03
			move_entity_pos:       0x2e
			move_entity_pos_rot:   0x2f
			move_entity_rot:       0x30
			player_info_remove:    0x3d
			player_info_update:    0x3e
			remove_entities:       0x42
			rotate_head:           0x48
			teleport_entity:       0x70
			login:                 0x2b
			keep_alive:            0x26
			disconnect:            0x1d
			position:              0x40
			start_configuration:   0x69
			chunk_data:            0x27
			unload_chunk:          0x21
			block_update:          0x09
			section_blocks_update: 0x49
			block_changed_ack:     0x05
			container_close:       0x12
			container_set_content: 0x13
			container_set_slot:    0x15
			set_held_slot:         0x53
			system_chat:           0x6c
			update_time:           0x64
			set_health:            0x5d
			game_event:            0x22
			respawn:               0x47
			sb_keep_alive:         0x18
			sb_configuration_ack:  0x0c
			sb_confirm_teleport:   0x00
			sb_position:           0x1a
			sb_position_look:      0x1b
			sb_player_action:      0x24
			sb_use_item_on:        0x38
			sb_use_item:           0x39
			sb_container_click:    0x0e
			sb_container_close:    0x0f
			sb_set_carried_item:   0x2f
			sb_set_creative_slot:  0x32
			sb_swing:              0x36
			sb_client_status:      0x09
			sb_chat_message:       0x06
		}
	}
	if protocol == 768 {
		return PlayIds{
			add_entity:            0x01
			animate:               0x03
			entity_position_sync:  0x20
			move_entity_pos:       0x2f
			move_entity_pos_rot:   0x30
			move_entity_rot:       0x32
			player_info_remove:    0x3f
			player_info_update:    0x40
			remove_entities:       0x47
			rotate_head:           0x4d
			teleport_entity:       0x77
			login:                 0x2c
			keep_alive:            0x27
			disconnect:            0x1d
			position:              0x42
			start_configuration:   0x70
			chunk_data:            0x28
			unload_chunk:          0x22
			block_update:          0x09
			section_blocks_update: 0x4e
			block_changed_ack:     0x05
			container_close:       0x12
			container_set_content: 0x13
			container_set_slot:    0x15
			set_cursor_item:       0x5a
			set_held_slot:         0x63
			set_player_inventory:  0x66
			system_chat:           0x73
			update_time:           0x6b
			set_health:            0x62
			game_event:            0x23
			respawn:               0x4c
			sb_keep_alive:         0x1a
			sb_configuration_ack:  0x0e
			sb_tick_end:           0x0b
			sb_confirm_teleport:   0x00
			sb_position:           0x1c
			sb_position_look:      0x1d
			sb_player_action:      0x26
			sb_use_item_on:        0x3a
			sb_use_item:           0x3b
			sb_container_click:    0x10
			sb_container_close:    0x11
			sb_set_carried_item:   0x31
			sb_set_creative_slot:  0x34
			sb_swing:              0x38
			sb_client_status:      0x0a
			sb_chat_message:       0x07
		}
	}
	if protocol == 769 {
		return PlayIds{
			add_entity:              0x01
			animate:                 0x03
			entity_position_sync:    0x20
			move_entity_pos:         0x2f
			move_entity_pos_rot:     0x30
			move_entity_rot:         0x32
			player_info_remove:      0x3f
			player_info_update:      0x40
			remove_entities:         0x47
			rotate_head:             0x4d
			teleport_entity:         0x77
			login:                   0x2c
			keep_alive:              0x27
			disconnect:              0x1d
			position:                0x42
			start_configuration:     0x70
			chunk_data:              0x28
			unload_chunk:            0x22
			block_update:            0x09
			section_blocks_update:   0x4e
			block_changed_ack:       0x05
			container_close:         0x12
			container_set_content:   0x13
			container_set_slot:      0x15
			set_cursor_item:         0x5a
			set_held_slot:           0x63
			set_player_inventory:    0x66
			system_chat:             0x73
			update_time:             0x6b
			set_health:              0x62
			game_event:              0x23
			respawn:                 0x4c
			sb_keep_alive:           0x1a
			sb_configuration_ack:    0x0e
			sb_tick_end:             0x0b
			sb_confirm_teleport:     0x00
			sb_position:             0x1c
			sb_position_look:        0x1d
			sb_player_action:        0x27
			sb_use_item_on:          0x3c
			sb_use_item:             0x3d
			sb_container_click:      0x10
			sb_container_close:      0x11
			sb_pick_item_from_block: 0x22
			sb_set_carried_item:     0x33
			sb_set_creative_slot:    0x36
			sb_swing:                0x3a
			sb_client_status:        0x0a
			sb_chat_message:         0x07
			sb_player_loaded:        0x2a
		}
	}
	if protocol == 770 {
		return PlayIds{
			add_entity:              0x01
			animate:                 0x02
			entity_position_sync:    0x1f
			move_entity_pos:         0x2e
			move_entity_pos_rot:     0x2f
			move_entity_rot:         0x31
			player_info_remove:      0x3e
			player_info_update:      0x3f
			remove_entities:         0x46
			rotate_head:             0x4c
			teleport_entity:         0x76
			login:                   0x2b
			keep_alive:              0x26
			disconnect:              0x1c
			position:                0x41
			start_configuration:     0x6f
			chunk_data:              0x27
			unload_chunk:            0x21
			block_update:            0x08
			section_blocks_update:   0x4d
			block_changed_ack:       0x04
			container_close:         0x11
			container_set_content:   0x12
			container_set_slot:      0x14
			set_cursor_item:         0x59
			set_held_slot:           0x62
			set_player_inventory:    0x65
			system_chat:             0x72
			update_time:             0x6a
			set_health:              0x61
			game_event:              0x22
			respawn:                 0x4b
			sb_keep_alive:           0x1a
			sb_configuration_ack:    0x0e
			sb_tick_end:             0x0b
			sb_player_loaded:        0x2a
			sb_confirm_teleport:     0x00
			sb_position:             0x1c
			sb_position_look:        0x1d
			sb_player_action:        0x27
			sb_use_item_on:          0x3e
			sb_use_item:             0x3f
			sb_container_click:      0x10
			sb_container_close:      0x11
			sb_pick_item_from_block: 0x22
			sb_set_carried_item:     0x33
			sb_set_creative_slot:    0x36
			sb_swing:                0x3b
			sb_client_status:        0x0a
			sb_chat_message:         0x07
		}
	}
	if protocol <= 772 {
		return PlayIds{
			add_entity:              0x01
			animate:                 0x02
			entity_position_sync:    0x1f
			move_entity_pos:         0x2e
			move_entity_pos_rot:     0x2f
			move_entity_rot:         0x31
			player_info_remove:      0x3e
			player_info_update:      0x3f
			remove_entities:         0x46
			rotate_head:             0x4c
			teleport_entity:         0x76
			login:                   0x2b
			keep_alive:              0x26
			disconnect:              0x1c
			position:                0x41
			start_configuration:     0x6f
			chunk_data:              0x27
			unload_chunk:            0x21
			block_update:            0x08
			section_blocks_update:   0x4d
			block_changed_ack:       0x04
			container_close:         0x11
			container_set_content:   0x12
			container_set_slot:      0x14
			set_cursor_item:         0x59
			set_held_slot:           0x62
			set_player_inventory:    0x65
			system_chat:             0x72
			update_time:             0x6a
			set_health:              0x61
			game_event:              0x22
			respawn:                 0x4b
			sb_keep_alive:           0x1b
			sb_configuration_ack:    0x0f
			sb_tick_end:             0x0c
			sb_player_loaded:        0x2b
			sb_confirm_teleport:     0x00
			sb_position:             0x1d
			sb_position_look:        0x1e
			sb_player_action:        0x28
			sb_use_item_on:          0x3f
			sb_use_item:             0x40
			sb_container_click:      0x11
			sb_container_close:      0x12
			sb_pick_item_from_block: 0x23
			sb_set_carried_item:     0x34
			sb_set_creative_slot:    0x37
			sb_swing:                0x3c
			sb_client_status:        0x0b
			sb_chat_message:         0x08
		}
	}
	if protocol <= 774 {
		return PlayIds{
			add_entity:              0x01
			animate:                 0x02
			entity_position_sync:    0x23
			move_entity_pos:         0x33
			move_entity_pos_rot:     0x34
			move_entity_rot:         0x36
			player_info_remove:      0x43
			player_info_update:      0x44
			remove_entities:         0x4b
			rotate_head:             0x51
			teleport_entity:         0x7b
			login:                   0x30
			keep_alive:              0x2b
			disconnect:              0x20
			position:                0x46
			start_configuration:     0x74
			chunk_data:              0x2c
			unload_chunk:            0x25
			block_update:            0x08
			section_blocks_update:   0x52
			block_changed_ack:       0x04
			container_close:         0x11
			container_set_content:   0x12
			container_set_slot:      0x14
			set_cursor_item:         0x5e
			set_held_slot:           0x67
			set_player_inventory:    0x6a
			system_chat:             0x77
			update_time:             0x6f
			set_health:              0x66
			game_event:              0x26
			respawn:                 0x50
			sb_keep_alive:           0x1b
			sb_configuration_ack:    0x0f
			sb_tick_end:             0x0c
			sb_player_loaded:        0x2b
			sb_confirm_teleport:     0x00
			sb_position:             0x1d
			sb_position_look:        0x1e
			sb_player_action:        0x28
			sb_use_item_on:          0x3f
			sb_use_item:             0x40
			sb_container_click:      0x11
			sb_container_close:      0x12
			sb_pick_item_from_block: 0x23
			sb_set_carried_item:     0x34
			sb_set_creative_slot:    0x37
			sb_swing:                0x3c
			sb_client_status:        0x0b
			sb_chat_message:         0x08
		}
	}
	if protocol <= 776 {
		return PlayIds{
			add_entity:              0x01
			animate:                 0x02
			entity_position_sync:    0x23
			move_entity_pos:         0x35
			move_entity_pos_rot:     0x36
			move_entity_rot:         0x38
			player_info_remove:      0x45
			player_info_update:      0x46
			remove_entities:         0x4d
			rotate_head:             0x53
			teleport_entity:         0x7d
			login:                   0x31
			keep_alive:              0x2c
			disconnect:              0x20
			position:                0x48
			start_configuration:     0x76
			chunk_data:              0x2d
			unload_chunk:            0x25
			block_update:            0x08
			section_blocks_update:   0x54
			block_changed_ack:       0x04
			container_close:         0x11
			container_set_content:   0x12
			container_set_slot:      0x14
			set_cursor_item:         0x60
			set_held_slot:           0x69
			set_player_inventory:    0x6c
			system_chat:             0x79
			update_time:             0x71
			set_health:              0x68
			game_event:              0x26
			respawn:                 0x52
			sb_keep_alive:           0x1c
			sb_configuration_ack:    0x10
			sb_tick_end:             0x0d
			sb_player_loaded:        0x2c
			sb_confirm_teleport:     0x00
			sb_position:             0x1e
			sb_position_look:        0x1f
			sb_player_action:        0x29
			sb_use_item_on:          0x42
			sb_use_item:             0x43
			sb_container_click:      0x12
			sb_container_close:      0x13
			sb_pick_item_from_block: 0x24
			sb_set_carried_item:     0x35
			sb_set_creative_slot:    0x38
			sb_swing:                0x3f
			sb_client_status:        0x0c
			sb_chat_message:         0x09
		}
	}
	return PlayIds{
		add_entity:              0x01
		animate:                 0x02
		entity_position_sync:    0x23
		move_entity_pos:         0x36
		move_entity_pos_rot:     0x37
		move_entity_rot:         0x39
		player_info_remove:      0x46
		player_info_update:      0x47
		remove_entities:         0x4e
		rotate_head:             0x55
		teleport_entity:         0x80
		login:                   0x32
		keep_alive:              0x2d
		disconnect:              0x20
		position:                0x49
		start_configuration:     0x78
		chunk_data:              0x2e
		unload_chunk:            0x26
		block_update:            0x08
		section_blocks_update:   0x56
		block_changed_ack:       0x04
		container_close:         0x11
		container_set_content:   0x12
		container_set_slot:      0x14
		set_cursor_item:         0x62
		set_held_slot:           0x6b
		set_player_inventory:    0x6e
		system_chat:             0x7c
		update_time:             0x73
		set_health:              0x6a
		game_event:              0x27
		respawn:                 0x54
		sb_keep_alive:           0x1c
		sb_configuration_ack:    0x10
		sb_tick_end:             0x0d
		sb_player_loaded:        0x2c
		sb_confirm_teleport:     0x00
		sb_position:             0x1e
		sb_position_look:        0x1f
		sb_player_action:        0x29
		sb_use_item_on:          0x42
		sb_use_item:             0x43
		sb_container_click:      0x12
		sb_container_close:      0x13
		sb_pick_item_from_block: 0x24
		sb_set_carried_item:     0x36
		sb_set_creative_slot:    0x39
		sb_swing:                -1
		sb_client_status:        0x0c
		sb_chat_message:         0x09
	}
}
