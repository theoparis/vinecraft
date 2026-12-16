module network

import vinecraft.blocks

pub struct NetItemStack {
pub:
	item_id int
	count   int
}

pub fn (s NetItemStack) empty() bool {
	return s.item_id <= 0 || s.count <= 0
}

pub struct ChangedSlot {
pub:
	slot i16
	item NetItemStack
}

fn (mut r PacketReader) read_i16() !i16 {
	return i16(r.read_u16()!)
}

fn encode_i16(v i16) []u8 {
	return encode_u16(u16(v))
}

fn skip_optional_anon_nbt(mut r PacketReader) ! {
	tag := r.read_u8()!
	if tag == 0 {
		return
	}
	skip_nbt_payload(mut r, tag, 0)!
}

fn skip_id_set(mut r PacketReader) ! {
	t := int(r.read_varint()!)
	if t == 0 {
		_ := r.read_string()!
	} else {
		for _ in 0 .. (t - 1) {
			_ := r.read_varint()!
		}
	}
}

fn skip_sound_holder(mut r PacketReader) ! {
	id := int(r.read_varint()!)
	if id == 0 {
		_ := r.read_string()!
		if r.read_bool()! {
			_ := r.read_f32()!
		}
	}
}

fn skip_mob_effect_details(mut r PacketReader, depth int) ! {
	if depth > 8 {
		return error('mob effect depth exceeded')
	}
	_ := r.read_varint()! // amplifier
	_ := r.read_varint()! // duration
	_ := r.read_bool()! // ambient
	_ := r.read_bool()! // show_particles
	_ := r.read_bool()! // show_icon
	if r.read_bool()! {
		skip_mob_effect_details(mut r, depth + 1)!
	}
}

fn skip_mob_effect_instance(mut r PacketReader) ! {
	_ := r.read_varint()! // effect id
	skip_mob_effect_details(mut r, 0)!
}

fn skip_firework_explosion(mut r PacketReader) ! {
	_ := r.read_varint()! // shape
	c1 := int(r.read_varint()!)
	r.skip(c1 * 4)!
	c2 := int(r.read_varint()!)
	r.skip(c2 * 4)!
	_ := r.read_bool()! // has_trail
	_ := r.read_bool()! // has_twinkle
}

fn skip_game_profile(mut r PacketReader) ! {
	if r.read_bool()! {
		_ := r.read_string()!
	}
	if r.read_bool()! {
		r.skip(16)!
	}
	props := int(r.read_varint()!)
	for _ in 0 .. props {
		_ := r.read_string()!
		_ := r.read_string()!
		if r.read_bool()! {
			_ := r.read_string()!
		}
	}
}

fn skip_item_stack_template(mut r PacketReader, protocol int, comps &blocks.JavaComponentTable, depth int) !bool {
	if depth > 6 {
		return false
	}
	if protocol >= 775 {
		_ := r.read_varint()! // item id
		_ := r.read_varint()! // count
		added := int(r.read_varint()!)
		removed := int(r.read_varint()!)
		for _ in 0 .. added {
			cid := int(r.read_varint()!)
			if !skip_data_component(mut r, comps.name(cid), protocol, comps, depth + 1)! {
				return false
			}
		}
		for _ in 0 .. removed {
			_ := r.read_varint()!
		}
		return true
	}
	_, ok := decode_slot_depth(mut r, protocol, comps, depth + 1)!
	return ok
}

fn skip_consume_effect(mut r PacketReader) !bool {
	typ := int(r.read_varint()!)
	match typ {
		0 { // apply_effects
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				skip_mob_effect_instance(mut r)!
			}
			_ := r.read_f32()! // probability
		}
		1 { // remove_effects
			skip_id_set(mut r)!
		}
		2 {} // clear_all_effects
		3 { // teleport_randomly
			_ := r.read_f32()!
		}
		4 { // play_sound
			skip_sound_holder(mut r)!
		}
		else {
			return false
		}
	}
	return true
}

fn skip_data_component(mut r PacketReader, name string, protocol int, comps &blocks.JavaComponentTable, depth int) !bool {
	if depth > 8 || name == '' {
		return false
	}
	match name {
		'unbreakable' {
			if protocol <= 769 {
				_ := r.read_bool()!
			}
		}
		'creative_slot_lock', 'glider', 'hide_tooltip', 'hide_additional_tooltip' {}
		'enchantment_glint_override' {
			_ := r.read_bool()!
		}
		'max_stack_size', 'max_damage', 'damage', 'rarity', 'repair_cost', 'enchantable',
		'map_id', 'map_post_processing', 'ominous_bottle_amplifier', 'base_color', 'dye',
		'additional_trade_cost', 'villager/variant', 'wolf/variant', 'wolf/sound_variant',
		'wolf/collar', 'fox/variant', 'salmon/size', 'parrot/variant', 'tropical_fish/pattern',
		'tropical_fish/base_color', 'tropical_fish/pattern_color', 'mooshroom/variant',
		'rabbit/variant', 'pig/variant', 'pig/sound_variant', 'cow/variant', 'cow/sound_variant',
		'frog/variant', 'horse/variant', 'llama/variant', 'axolotl/variant', 'cat/variant',
		'cat/collar', 'cat/sound_variant', 'sheep/color', 'shulker/color' {
			_ := r.read_varint()!
		}
		'dyed_color' {
			_ := r.read_i32()!
			if protocol <= 769 {
				_ := r.read_bool()!
			}
		}
		'map_color' {
			_ := r.read_i32()!
		}
		'potion_duration_scale', 'minimum_attack_charge' {
			_ := r.read_f32()!
		}
		'item_model', 'tooltip_style', 'damage_resistant', 'provides_banner_patterns',
		'note_block_sound' {
			_ := r.read_string()!
		}
		'custom_data', 'custom_name', 'item_name', 'intangible_projectile', 'map_decorations',
		'debug_stick_state', 'bucket_entity_data', 'recipes', 'lock', 'container_loot' {
			skip_optional_anon_nbt(mut r)!
		}
		'entity_data', 'block_entity_data' {
			if protocol >= 775 {
				_ := r.read_varint()! // entity/block_entity type
			}
			skip_optional_anon_nbt(mut r)!
		}
		'lore' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				skip_optional_anon_nbt(mut r)!
			}
		}
		'enchantments', 'stored_enchantments' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				_ := r.read_varint()!
				_ := r.read_varint()!
			}
			if protocol <= 769 {
				_ := r.read_bool()!
			}
		}
		'tooltip_display' {
			_ := r.read_bool()!
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				_ := r.read_varint()!
			}
		}
		'attribute_modifiers' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				_ := r.read_varint()! // attribute id
				if protocol <= 766 {
					r.skip(16)! // uuid
					_ := r.read_string()! // name
				} else {
					_ := r.read_string()! // modifier id
				}
				_ := r.read_f64()! // amount
				_ := r.read_varint()! // operation
				_ := r.read_varint()! // slot group
				if protocol >= 771 {
					disp := int(r.read_varint()!)
					if disp == 2 {
						skip_optional_anon_nbt(mut r)!
					}
				}
			}
			if protocol <= 769 {
				_ := r.read_bool()!
			}
		}
		'custom_model_data' {
			if protocol <= 768 {
				_ := r.read_varint()!
			} else {
				nf := int(r.read_varint()!)
				r.skip(nf * 4)!
				nb := int(r.read_varint()!)
				r.skip(nb)!
				ns := int(r.read_varint()!)
				for _ in 0 .. ns {
					_ := r.read_string()!
				}
				nc := int(r.read_varint()!)
				r.skip(nc * 4)!
			}
		}
		'food' {
			_ := r.read_varint()!
			_ := r.read_f32()!
			_ := r.read_bool()!
			if protocol <= 767 {
				_ := r.read_f32()! // eat_seconds
				if protocol == 767 && r.read_bool()! {
					_, ok := decode_slot_depth(mut r, protocol, comps, depth + 1)!
					if !ok { return false }
				}
				ne := int(r.read_varint()!)
				for _ in 0 .. ne {
					skip_mob_effect_instance(mut r)!
					_ := r.read_f32()!
				}
			}
		}
		'consumable' {
			_ := r.read_f32()!
			_ := r.read_varint()!
			skip_sound_holder(mut r)!
			_ := r.read_bool()!
			ne := int(r.read_varint()!)
			for _ in 0 .. ne {
				if !skip_consume_effect(mut r)! { return false }
			}
		}
		'death_protection' {
			ne := int(r.read_varint()!)
			for _ in 0 .. ne {
				if !skip_consume_effect(mut r)! { return false }
			}
		}
		'use_remainder' {
			return skip_item_stack_template(mut r, protocol, comps, depth + 1)!
		}
		'use_cooldown' {
			_ := r.read_f32()!
			if r.read_bool()! {
				_ := r.read_string()!
			}
		}
		'use_effects' {
			_ := r.read_bool()!
			_ := r.read_bool()!
			_ := r.read_f32()!
		}
		'swing_animation' {
			_ := r.read_varint()!
			_ := r.read_varint()!
		}
		'weapon' {
			_ := r.read_varint()!
			_ := r.read_f32()!
		}
		'attack_range' {
			r.skip(20)!
		}
		'tool' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				skip_id_set(mut r)!
				if r.read_bool()! { _ := r.read_f32()! }
				if r.read_bool()! { _ := r.read_bool()! }
			}
			_ := r.read_f32()! // default_mining_speed
			_ := r.read_varint()! // damage_per_block
			if protocol >= 770 {
				_ := r.read_bool()! // can_destroy_blocks_in_creative
			}
		}
		'equippable' {
			_ := r.read_varint()! // slot
			skip_sound_holder(mut r)!
			if r.read_bool()! { _ := r.read_string()! } // asset_id
			if r.read_bool()! { _ := r.read_string()! } // camera_overlay
			if r.read_bool()! { skip_id_set(mut r)! } // allowed_entities
			_ := r.read_bool()! // dispensable
			_ := r.read_bool()! // swappable
			_ := r.read_bool()! // damage_on_hurt
			if protocol >= 770 {
				_ := r.read_bool()! // equip_on_interact
			}
			if protocol >= 771 {
				_ := r.read_bool()! // can_be_sheared
				skip_sound_holder(mut r)! // shearing_sound
			}
		}
		'repairable' {
			skip_id_set(mut r)!
		}
		'break_sound' {
			skip_sound_holder(mut r)!
		}
		'potion_contents' {
			if r.read_bool()! { _ := r.read_varint()! }
			if r.read_bool()! { _ := r.read_i32()! }
			ne := int(r.read_varint()!)
			for _ in 0 .. ne {
				skip_mob_effect_instance(mut r)!
			}
			if protocol >= 768 && r.read_bool()! {
				_ := r.read_string()!
			}
		}
		'suspicious_stew_effects' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				_ := r.read_varint()!
				_ := r.read_varint()!
			}
		}
		'writable_book_content' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				_ := r.read_string()!
				if r.read_bool()! { _ := r.read_string()! }
			}
		}
		'written_book_content' {
			_ := r.read_string()!
			if r.read_bool()! { _ := r.read_string()! }
			_ := r.read_string()!
			_ := r.read_varint()!
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				skip_optional_anon_nbt(mut r)!
				if r.read_bool()! { skip_optional_anon_nbt(mut r)! }
			}
			_ := r.read_bool()!
		}
		'pot_decorations' {
			n := int(r.read_varint()!)
			for _ in 0 .. n { _ := r.read_varint()! }
		}
		'block_state' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				_ := r.read_string()!
				_ := r.read_string()!
			}
		}
		'lodestone_tracker' {
			if r.read_bool()! {
				_ := r.read_string()!
				_ := r.read_i64()!
			}
			_ := r.read_bool()!
		}
		'firework_explosion' {
			skip_firework_explosion(mut r)!
		}
		'fireworks' {
			_ := r.read_varint()!
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				skip_firework_explosion(mut r)!
			}
		}
		'profile' {
			if protocol >= 773 {
				kind := int(r.read_varint()!)
				if kind == 1 {
					r.skip(16)!
					_ := r.read_string()!
					props := int(r.read_varint()!)
					for _ in 0 .. props {
						_ := r.read_string()!
						_ := r.read_string()!
						if r.read_bool()! { _ := r.read_string()! }
					}
				} else {
					skip_game_profile(mut r)!
				}
				// Optional skin patch (texture, cape, elytra, model)
				if r.read_bool()! { _ := r.read_string()! }
				if r.read_bool()! { _ := r.read_string()! }
				if r.read_bool()! { _ := r.read_string()! }
				if r.read_bool()! { _ := r.read_varint()! }
			} else {
				skip_game_profile(mut r)!
			}
		}
		'charged_projectiles', 'bundle_contents' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				if !skip_item_stack_template(mut r, protocol, comps, depth + 1)! {
					return false
				}
			}
		}
		'container' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				if protocol >= 775 {
					if r.read_bool()! {
						if !skip_item_stack_template(mut r, protocol, comps, depth + 1)! {
							return false
						}
					}
				} else {
					_, ok := decode_slot_depth(mut r, protocol, comps, depth + 1)!
					if !ok { return false }
				}
			}
		}
		'bees' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				if protocol >= 775 { _ := r.read_varint()! }
				skip_optional_anon_nbt(mut r)!
				_ := r.read_varint()!
				_ := r.read_varint()!
			}
		}
		'banner_patterns' {
			n := int(r.read_varint()!)
			for _ in 0 .. n {
				pid := int(r.read_varint()!)
				if pid == 0 {
					_ := r.read_string()!
					_ := r.read_string()!
				}
				_ := r.read_varint()!
			}
		}
		'chicken/variant', 'chicken/sound_variant', 'zombie_nautilus/variant', 'damage_type',
		'jukebox_playable', 'provides_trim_material' {
			if protocol >= 775 {
				id := int(r.read_varint()!)
				if id == 0 { _ := r.read_string()! }
			} else {
				if r.read_bool()! {
					_ := r.read_varint()!
				} else {
					_ := r.read_string()!
				}
			}
		}
		else {
			return false
		}
	}
	return true
}

// decode_slot_single decodes a single Slot packet payload where trailing
// component bytes do not need to be aligned for subsequent slots.
pub fn decode_slot_single(mut r PacketReader, protocol int) !NetItemStack {
	if protocol <= 765 {
		present := r.read_bool()!
		if !present {
			return NetItemStack{}
		}
		item_id := int(r.read_varint()!)
		count := int(r.read_u8()!)
		return NetItemStack{
			item_id: item_id
			count:   count
		}
	}
	count := int(r.read_varint()!)
	if count <= 0 {
		return NetItemStack{}
	}
	item_id := int(r.read_varint()!)
	return NetItemStack{
		item_id: item_id
		count:   count
	}
}

fn decode_slot_depth(mut r PacketReader, protocol int, comps &blocks.JavaComponentTable, depth int) !(NetItemStack, bool) {
	if protocol <= 765 {
		present := r.read_bool()!
		if !present {
			return NetItemStack{}, true
		}
		item_id := int(r.read_varint()!)
		count := int(r.read_u8()!)
		skip_optional_anon_nbt(mut r)!
		return NetItemStack{
			item_id: item_id
			count:   count
		}, true
	}
	count := int(r.read_varint()!)
	if count <= 0 {
		return NetItemStack{}, true
	}
	item_id := int(r.read_varint()!)
	added := int(r.read_varint()!)
	removed := int(r.read_varint()!)
	if added < 0 || removed < 0 || added > 256 || removed > 256 {
		return error('invalid slot component counts: +${added} -${removed}')
	}
	for _ in 0 .. added {
		cid := int(r.read_varint()!)
		cname := if comps != unsafe { nil } { comps.name(cid) } else { '' }
		if !skip_data_component(mut r, cname, protocol, comps, depth)! {
			return NetItemStack{
				item_id: item_id
				count:   count
			}, false
		}
	}
	for _ in 0 .. removed {
		_ := r.read_varint()!
	}
	return NetItemStack{
		item_id: item_id
		count:   count
	}, true
}

// decode_slot decodes a Slot inside a sequence (such as ContainerSetContent).
pub fn decode_slot(mut r PacketReader, protocol int, comps &blocks.JavaComponentTable) !(NetItemStack, bool) {
	return decode_slot_depth(mut r, protocol, comps, 0)
}

pub fn encode_slot(item NetItemStack, protocol int) []u8 {
	if protocol <= 765 {
		if item.empty() {
			return [u8(0)]
		}
		mut out := [u8(1)]
		out << encode_varint(i32(item.item_id))
		out << u8(item.count)
		out << u8(0) // empty anonymous NBT
		return out
	}
	if item.empty() {
		return encode_varint(0)
	}
	mut out := encode_varint(i32(item.count))
	out << encode_varint(i32(item.item_id))
	out << encode_varint(0) // added components
	out << encode_varint(0) // removed components
	return out
}

pub fn encode_hashed_slot(item NetItemStack) []u8 {
	if item.empty() {
		return [u8(0)]
	}
	mut out := [u8(1)]
	out << encode_varint(i32(item.item_id))
	out << encode_varint(i32(item.count))
	out << encode_varint(0) // added component hashes
	out << encode_varint(0) // removed component types
	return out
}

pub fn encode_container_id(window_id int, protocol int) []u8 {
	if protocol <= 767 {
		return [u8(window_id)]
	}
	return encode_varint(i32(window_id))
}

pub fn read_container_id(mut r PacketReader, protocol int, signed bool) !int {
	if protocol <= 767 {
		b := r.read_u8()!
		return if signed { int(i8(b)) } else { int(b) }
	}
	return int(r.read_varint()!)
}
