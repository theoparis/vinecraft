module gameplay

import math

pub enum CameraMode {
	first_person
	third_person_back
	third_person_front
}

pub fn (m CameraMode) next() CameraMode {
	return match m {
		.first_person { .third_person_back }
		.third_person_back { .third_person_front }
		.third_person_front { .first_person }
	}
}

pub struct Entity {
pub mut:
	id                int
	uuid              string
	kind              string
	name              string
	pos               Vec3
	target_pos        Vec3
	yaw               f32
	target_yaw        f32
	pitch             f32
	target_pitch      f32
	head_yaw          f32
	target_head_yaw   f32
	body_yaw          f32
	on_ground         bool
	sneaking          bool
	limb_swing        f32
	limb_swing_amount f32
	swing_time        f32
	age               f32
}

pub struct EntityWorld {
pub mut:
	entities     map[int]&Entity
	player_names map[string]string
}

pub fn wrap_rad(a f32) f32 {
	tau := f32(2.0 * math.pi)
	mut r := f32(math.fmod(f64(a) + math.pi, f64(tau)))
	if r < 0 {
		r += tau
	}
	return r - f32(math.pi)
}

pub fn lerp_angle(cur f32, target f32, alpha f32) f32 {
	return wrap_rad(cur + wrap_rad(target - cur) * alpha)
}

fn deg_to_rad(deg f32) f32 {
	return deg * f32(math.pi / 180.0)
}

pub fn (mut ew EntityWorld) spawn(id int, uuid string, kind string, pos Vec3, yaw_deg f32, pitch_deg f32, head_yaw_deg f32) {
	yaw := wrap_rad(deg_to_rad(yaw_deg))
	pitch := deg_to_rad(pitch_deg)
	head_yaw := wrap_rad(deg_to_rad(head_yaw_deg))
	name := if kind == 'player' { ew.player_names[uuid] } else { '' }
	ew.entities[id] = &Entity{
		id:              id
		uuid:            uuid
		kind:            kind
		name:            name
		pos:             pos
		target_pos:      pos
		yaw:             yaw
		target_yaw:      yaw
		pitch:           pitch
		target_pitch:    pitch
		head_yaw:        head_yaw
		target_head_yaw: head_yaw
		body_yaw:        yaw
	}
}

pub fn (mut ew EntityWorld) remove(ids []int) {
	for id in ids {
		ew.entities.delete(id)
	}
}

pub fn (mut ew EntityWorld) move_delta(id int, dx f64, dy f64, dz f64, has_pos bool, has_rot bool, yaw_deg f32, pitch_deg f32, on_ground bool) {
	mut e := ew.entities[id] or { return }
	if has_pos {
		e.target_pos.x += dx
		e.target_pos.y += dy
		e.target_pos.z += dz
	}
	if has_rot {
		e.target_yaw = wrap_rad(deg_to_rad(yaw_deg))
		e.target_pitch = deg_to_rad(pitch_deg)
	}
	e.on_ground = on_ground
}

pub fn (mut ew EntityWorld) teleport(id int, x f64, y f64, z f64, yaw_deg f32, pitch_deg f32, on_ground bool, relative_flags i32) {
	mut e := ew.entities[id] or { return }
	nx := if (relative_flags & 1) != 0 { e.target_pos.x + x } else { x }
	ny := if (relative_flags & 2) != 0 { e.target_pos.y + y } else { y }
	nz := if (relative_flags & 4) != 0 { e.target_pos.z + z } else { z }
	yaw_rad := deg_to_rad(yaw_deg)
	pitch_rad := deg_to_rad(pitch_deg)
	nyaw := if (relative_flags & 8) != 0 {
		wrap_rad(e.target_yaw + yaw_rad)
	} else {
		wrap_rad(yaw_rad)
	}
	npitch := if (relative_flags & 16) != 0 { e.target_pitch + pitch_rad } else { pitch_rad }

	e.target_pos = Vec3{ x: nx, y: ny, z: nz }
	e.target_yaw = nyaw
	e.target_pitch = npitch
	e.on_ground = on_ground

	dx := nx - e.pos.x
	dy := ny - e.pos.y
	dz := nz - e.pos.z
	if dx * dx + dy * dy + dz * dz > 64.0 {
		e.pos = e.target_pos
		e.yaw = nyaw
		e.pitch = npitch
	}
}

pub fn (mut ew EntityWorld) set_head_yaw(id int, head_yaw_deg f32) {
	mut e := ew.entities[id] or { return }
	e.target_head_yaw = wrap_rad(deg_to_rad(head_yaw_deg))
}

pub fn (mut ew EntityWorld) trigger_swing(id int) {
	mut e := ew.entities[id] or { return }
	e.swing_time = 0.25
}

pub fn (mut ew EntityWorld) set_player_name(uuid string, name string) {
	ew.player_names[uuid] = name
	for _, mut e in ew.entities {
		if e.uuid == uuid {
			e.name = name
		}
	}
}

pub fn (mut ew EntityWorld) remove_player_names(uuids []string) {
	for uuid in uuids {
		ew.player_names.delete(uuid)
	}
}

pub fn (mut ew EntityWorld) update(dt f64) {
	if dt <= 0 {
		return
	}
	alpha := f32(1.0 - math.exp(-dt * 14.0))
	for _, mut e in ew.entities {
		prev_x := e.pos.x
		prev_z := e.pos.z

		e.pos.x += (e.target_pos.x - e.pos.x) * f64(alpha)
		e.pos.y += (e.target_pos.y - e.pos.y) * f64(alpha)
		e.pos.z += (e.target_pos.z - e.pos.z) * f64(alpha)
		e.yaw = lerp_angle(e.yaw, e.target_yaw, alpha)
		e.pitch += (e.target_pitch - e.pitch) * alpha
		e.head_yaw = lerp_angle(e.head_yaw, e.target_head_yaw, alpha)

		horiz := math.hypot(e.pos.x - prev_x, e.pos.z - prev_z)
		target_limb := f32(math.min(1.0, horiz / (dt * 4.5)))
		e.limb_swing_amount += (target_limb - e.limb_swing_amount) * alpha
		e.limb_swing += f32(horiz * 4.0)

		if horiz > 0.002 {
			move_yaw := f32(math.atan2(-(e.pos.x - prev_x), e.pos.z - prev_z))
			e.body_yaw = lerp_angle(e.body_yaw, move_yaw, alpha)
		}
		diff := wrap_rad(e.head_yaw - e.body_yaw)
		if diff > 0.87 {
			e.body_yaw = wrap_rad(e.head_yaw - 0.87)
		} else if diff < -0.87 {
			e.body_yaw = wrap_rad(e.head_yaw + 0.87)
		}

		e.age += f32(dt)
		e.swing_time = f32(math.max(0.0, f64(e.swing_time) - dt))
	}
}
