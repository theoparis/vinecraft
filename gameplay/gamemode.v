module gameplay

pub enum GameMode {
	survival  = 0
	creative  = 1
	adventure = 2
	spectator = 3
}

pub fn game_mode_from_int(v int) GameMode {
	return match v {
		0 { .survival }
		1 { .creative }
		2 { .adventure }
		3 { .spectator }
		else { .survival }
	}
}

pub fn parse_game_mode(s string) !GameMode {
	return match s.trim_space().to_lower() {
		'survival', 's', '0' { GameMode.survival }
		'creative', 'c', '1' { GameMode.creative }
		'adventure', 'a', '2' { GameMode.adventure }
		'spectator', 'sp', '3' { GameMode.spectator }
		else { error('unknown game mode: ${s}') }
	}
}

pub fn (m GameMode) str() string {
	return match m {
		.survival { 'Survival' }
		.creative { 'Creative' }
		.adventure { 'Adventure' }
		.spectator { 'Spectator' }
	}
}

pub fn (m GameMode) is_creative() bool {
	return m == .creative
}

pub fn (m GameMode) can_fly() bool {
	return m == .creative || m == .spectator
}

pub fn (m GameMode) shows_health() bool {
	return m == .survival || m == .adventure
}

pub fn (m GameMode) takes_damage() bool {
	return m == .survival || m == .adventure
}

pub fn (m GameMode) instant_break() bool {
	return m == .creative
}

pub fn (m GameMode) can_modify_blocks() bool {
	return m == .survival || m == .creative
}

pub fn (m GameMode) noclip() bool {
	return m == .spectator
}

pub fn (m GameMode) reach() f64 {
	return if m == .creative { 8.0 } else { 5.0 }
}

pub fn (m GameMode) has_hotbar() bool {
	return m != .spectator
}

pub fn (m GameMode) has_creative_inventory() bool {
	return m == .creative
}
