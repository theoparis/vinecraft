module network

import io

pub fn encode_varint(val i32) []u8 {
	mut out := []u8{cap: 5}
	mut v := u32(val)
	for {
		if (v & ~u32(0x7F)) == 0 {
			out << u8(v)
			break
		}
		out << u8((v & 0x7F) | 0x80)
		v >>>= 7
	}
	return out
}

pub fn read_varint(r &io.Reader) !i32 {
	mut num_read := 0
	mut result := u32(0)
	mut buf := []u8{len: 1}

	for {
		n := r.read(mut buf)!
		if n == 0 {
			return error('unexpected EOF while reading VarInt')
		}
		b := buf[0]
		value := u32(b & 0x7F)
		result |= (value << (7 * num_read))

		num_read++
		if num_read > 5 {
			return error('VarInt is too big (exceeded 5 bytes)')
		}

		if (b & 0x80) == 0 {
			break
		}
	}
	return i32(result)
}

pub fn decode_varint(data []u8) !(i32, int) {
	mut num_read := 0
	mut result := u32(0)

	for b in data {
		value := u32(b & 0x7F)
		result |= (value << (7 * num_read))

		num_read++
		if num_read > 5 {
			return error('VarInt is too big (exceeded 5 bytes)')
		}

		if (b & 0x80) == 0 {
			return i32(result), num_read
		}
	}
	return error('incomplete VarInt in buffer')
}
