module network

import encoding.binary

pub struct DecodedChunk {
pub:
	x        int
	z        int
	sections [][]i32
}

fn skip_paletted_container(mut r PacketReader, entries int, is_biome bool, new_format bool) ! {
	bpe := int(r.read_u8()!)
	if bpe == 0 {
		_ := r.read_varint()!
		if !new_format {
			long_count := int(r.read_varint()!)
			if long_count > 0 {
				r.skip(long_count * 8)!
			}
		}
		return
	}
	if bpe < 0 || bpe > 32 {
		return error('invalid palette bits per entry ${bpe}')
	}
	indirect := if is_biome { bpe <= 3 } else { bpe <= 8 }
	if indirect {
		palette_len := int(r.read_varint()!)
		if palette_len < 0 || palette_len > 4096 {
			return error('invalid palette length ${palette_len}')
		}
		for _ in 0 .. palette_len {
			_ := r.read_varint()!
		}
	}
	entries_per_long := 64 / bpe
	if entries_per_long <= 0 {
		return error('invalid bits per entry ${bpe}')
	}
	mut long_count := (entries + entries_per_long - 1) / entries_per_long
	if !new_format {
		long_count = int(r.read_varint()!)
	}
	if long_count < 0 || long_count > 65536 {
		return error('invalid packed data length ${long_count}')
	}
	r.skip(long_count * 8)!
}

@[direct_array_access]
fn decode_block_section(mut r PacketReader, new_format bool) ![]i32 {
	bpe := int(r.read_u8()!)
	if bpe == 0 {
		value := r.read_varint()!
		if !new_format {
			long_count := int(r.read_varint()!)
			if long_count > 0 {
				r.skip(long_count * 8)!
			}
		}
		if value == 0 {
			return []i32{}
		}
		return []i32{len: 4096, init: value}
	}
	if bpe < 0 || bpe > 32 {
		return error('invalid palette bits per entry ${bpe}')
	}
	indirect := bpe <= 8
	mut palette := []i32{}
	if indirect {
		palette_len := int(r.read_varint()!)
		if palette_len < 0 || palette_len > 4096 {
			return error('invalid palette length ${palette_len}')
		}
		palette = []i32{cap: palette_len}
		for _ in 0 .. palette_len {
			palette << r.read_varint()!
		}
	}
	entries_per_long := 64 / bpe
	if entries_per_long <= 0 {
		return error('invalid bits per entry ${bpe}')
	}
	mut long_count := (4096 + entries_per_long - 1) / entries_per_long
	if !new_format {
		long_count = int(r.read_varint()!)
	}
	if long_count < 0 || long_count > 65536 {
		return error('invalid packed data length ${long_count}')
	}
	long_base := r.pos
	r.skip(long_count * 8)!
	if long_count == 0 {
		return []i32{}
	}
	mask := (u64(1) << bpe) - 1
	// Unpack network order (x fastest, then z, then y) directly into the game
	// chunk layout (y fastest: (x << 8) | (z << 4) | y) without a second array.
	mut out := []i32{len: 4096}
	mut li := 0
	mut in_long := 0
	mut cur := binary.big_endian_u64_at(r.data, long_base)
	use_palette := palette.len > 0
	for y in 0 .. 16 {
		for z in 0 .. 16 {
			zy := (z << 4) | y
			for x in 0 .. 16 {
				if in_long >= entries_per_long {
					li++
					if li >= long_count {
						return out
					}
					cur = binary.big_endian_u64_at(r.data, long_base + li * 8)
					in_long = 0
				}
				raw := int(cur & mask)
				cur >>= bpe
				in_long++
				if use_palette {
					if raw >= 0 && raw < palette.len {
						out[(x << 8) | zy] = palette[raw]
					}
				} else {
					out[(x << 8) | zy] = i32(raw)
				}
			}
		}
	}
	return out
}

fn decode_chunk_packet(payload []u8, protocol int) !DecodedChunk {
	mut r := new_packet_reader(payload)
	x := r.read_i32()!
	z := r.read_i32()!
	if protocol <= 769 {
		tag := r.read_u8()!
		skip_nbt_payload(mut r, tag, 0)!
	} else {
		heightmap_count := int(r.read_varint()!)
		if heightmap_count < 0 || heightmap_count > 64 {
			return error('invalid heightmap count ${heightmap_count}')
		}
		for _ in 0 .. heightmap_count {
			_ := r.read_varint()! // heightmap type
			long_count := int(r.read_varint()!)
			if long_count < 0 || long_count > 1024 {
				return error('invalid heightmap length ${long_count}')
			}
			r.skip(long_count * 8)!
		}
	}
	data := r.read_byte_array()!
	mut dr := new_packet_reader(data)
	new_format := protocol >= 770
	mut sections := [][]i32{cap: 24}
	for dr.remaining() > 0 {
		_ := dr.read_u16()! // non-air block count
		if new_format {
			_ := dr.read_u16()! // fluid count
		}
		blocks := decode_block_section(mut dr, new_format)!
		skip_paletted_container(mut dr, 64, true, new_format)!
		sections << blocks
	}
	return DecodedChunk{
		x:        x
		z:        z
		sections: sections
	}
}
