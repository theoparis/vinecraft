module network

pub struct DecodedChunk {
pub:
	x        int
	z        int
	sections [][]i32
}

fn decode_paletted_container(mut r PacketReader, entries int, is_biome bool, new_format bool) ![]i32 {
	bpe := int(r.read_u8()!)
	if bpe == 0 {
		value := r.read_varint()!
		if !new_format {
			long_count := int(r.read_varint()!)
			if long_count > 0 {
				r.skip(long_count * 8)!
			}
		}
		return []i32{len: entries, init: value}
	}
	if bpe < 0 || bpe > 32 {
		return error('invalid palette bits per entry ${bpe}')
	}
	indirect := if is_biome { bpe <= 3 } else { bpe <= 8 }
	mut palette := []i32{}
	if indirect {
		palette_len := int(r.read_varint()!)
		if palette_len < 0 || palette_len > 4096 {
			return error('invalid palette length ${palette_len}')
		}
		for _ in 0 .. palette_len {
			palette << r.read_varint()!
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
	mut longs := []u64{cap: long_count}
	for _ in 0 .. long_count {
		longs << u64(r.read_i64()!)
	}
	mask := (u64(1) << bpe) - 1
	mut values := []i32{len: entries}
	for i in 0 .. entries {
		li := i / entries_per_long
		if li >= longs.len {
			break
		}
		shift := (i % entries_per_long) * bpe
		raw := int((longs[li] >> shift) & mask)
		if palette.len > 0 {
			values[i] = if raw >= 0 && raw < palette.len { palette[raw] } else { 0 }
		} else {
			values[i] = i32(raw)
		}
	}
	if is_biome || entries != 4096 {
		return values
	}
	// Network order is x fastest, then z, then y. The game chunk layout is
	// y fastest: (x << 8) | (z << 4) | y.
	mut out := []i32{len: 4096}
	for y in 0 .. 16 {
		for z in 0 .. 16 {
			base := y * 256 + z * 16
			for x in 0 .. 16 {
				out[(x << 8) | (z << 4) | y] = values[base + x]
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
	mut sections := [][]i32{}
	for dr.remaining() > 0 {
		_ := dr.read_u16()! // non-air block count
		if new_format {
			_ := dr.read_u16()! // fluid count
		}
		blocks := decode_paletted_container(mut dr, 4096, false, new_format)!
		_ := decode_paletted_container(mut dr, 64, true, new_format)!
		sections << blocks
	}
	return DecodedChunk{
		x:        x
		z:        z
		sections: sections
	}
}
