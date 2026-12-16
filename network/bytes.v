module network

import encoding.binary
import encoding.hex

pub struct PacketReader {
pub:
	data []u8
pub mut:
	pos int
}

pub fn new_packet_reader(data []u8) PacketReader {
	return PacketReader{ data: data }
}

pub fn (r &PacketReader) remaining() int {
	return r.data.len - r.pos
}

fn (mut r PacketReader) need(n int) ! {
	if n < 0 || r.pos + n > r.data.len {
		return error('packet truncated')
	}
}

pub fn (mut r PacketReader) read_u8() !u8 {
	r.need(1)!
	b := r.data[r.pos]
	r.pos++
	return b
}

pub fn (mut r PacketReader) read_i8() !i8 {
	return i8(r.read_u8()!)
}

pub fn (mut r PacketReader) read_bool() !bool {
	return r.read_u8()! != 0
}

pub fn (mut r PacketReader) read_u16() !u16 {
	r.need(2)!
	v := binary.big_endian_u16_at(r.data, r.pos)
	r.pos += 2
	return v
}

pub fn (mut r PacketReader) read_i32() !i32 {
	r.need(4)!
	v := i32(binary.big_endian_u32_at(r.data, r.pos))
	r.pos += 4
	return v
}

pub fn (mut r PacketReader) read_i64() !i64 {
	r.need(8)!
	v := i64(binary.big_endian_u64_at(r.data, r.pos))
	r.pos += 8
	return v
}

pub fn (mut r PacketReader) read_f32() !f32 {
	r.need(4)!
	v := binary.big_endian_f32_at(r.data, r.pos)
	r.pos += 4
	return v
}

pub fn (mut r PacketReader) read_f64() !f64 {
	r.need(8)!
	v := binary.big_endian_f64_at(r.data, r.pos)
	r.pos += 8
	return v
}

pub fn (mut r PacketReader) read_varint() !i32 {
	mut result := u32(0)
	for i in 0 .. 5 {
		b := r.read_u8()!
		result |= u32(b & 0x7f) << (7 * i)
		if (b & 0x80) == 0 {
			return i32(result)
		}
	}
	return error('VarInt is too big (exceeded 5 bytes)')
}

pub fn (mut r PacketReader) read_varlong() !i64 {
	mut result := u64(0)
	for i in 0 .. 10 {
		b := r.read_u8()!
		result |= u64(b & 0x7f) << (7 * i)
		if (b & 0x80) == 0 {
			return i64(result)
		}
	}
	return error('VarLong is too big (exceeded 10 bytes)')
}

pub fn (mut r PacketReader) read_bytes(n int) ![]u8 {
	r.need(n)!
	out := r.data[r.pos..r.pos + n].clone()
	r.pos += n
	return out
}

pub fn (mut r PacketReader) read_string() !string {
	n := int(r.read_varint()!)
	if n < 0 {
		return error('negative string length')
	}
	r.need(n)!
	s := r.data[r.pos..r.pos + n].bytestr()
	r.pos += n
	return s
}

pub fn (mut r PacketReader) read_byte_array() ![]u8 {
	n := int(r.read_varint()!)
	if n < 0 {
		return error('negative byte array length')
	}
	return r.read_bytes(n)!
}

pub fn (mut r PacketReader) read_uuid() !string {
	raw := r.read_bytes(16)!
	return uuid_from_bytes(raw)
}

pub fn (mut r PacketReader) skip(n int) ! {
	r.need(n)!
	r.pos += n
}

pub fn encode_u16(v u16) []u8 {
	mut b := []u8{len: 2}
	binary.big_endian_put_u16_at(mut b, v, 0)
	return b
}

pub fn encode_i32(v i32) []u8 {
	mut b := []u8{len: 4}
	binary.big_endian_put_u32_at(mut b, u32(v), 0)
	return b
}

pub fn encode_i64(v i64) []u8 {
	mut b := []u8{len: 8}
	binary.big_endian_put_u64_at(mut b, u64(v), 0)
	return b
}

pub fn encode_f32(v f32) []u8 {
	mut b := []u8{len: 4}
	binary.big_endian_put_f32_at(mut b, v, 0)
	return b
}

pub fn encode_f64(v f64) []u8 {
	mut b := []u8{len: 8}
	binary.big_endian_put_f64_at(mut b, v, 0)
	return b
}

pub fn encode_string(s string) []u8 {
	mut out := encode_varint(i32(s.len))
	out << s.bytes()
	return out
}

pub fn encode_byte_array(data []u8) []u8 {
	mut out := encode_varint(i32(data.len))
	out << data
	return out
}

pub fn normalize_uuid(raw string) !string {
	clean := raw.trim_space().to_lower().replace('-', '')
	if clean.len != 32 {
		return error('invalid UUID: ${raw}')
	}
	_ := hex.decode(clean) or { return error('invalid UUID: ${raw}') }
	return '${clean[0..8]}-${clean[8..12]}-${clean[12..16]}-${clean[16..20]}-${clean[20..32]}'
}

pub fn uuid_to_bytes(uuid string) ![]u8 {
	normalized := normalize_uuid(uuid)!
	return hex.decode(normalized.replace('-', ''))!
}

pub fn uuid_from_bytes(bytes []u8) string {
	if bytes.len != 16 {
		return ''
	}
	h := hex.encode(bytes)
	return '${h[0..8]}-${h[8..12]}-${h[12..16]}-${h[16..20]}-${h[20..32]}'
}
