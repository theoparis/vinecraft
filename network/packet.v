module network

import compress.zlib

const max_packet_size = 2097151

pub struct Packet {
pub:
	id      i32
	payload []u8
}

fn build_packet(packet_id i32, payload []u8) []u8 {
	id_bytes := encode_varint(packet_id)
	total_len := i32(id_bytes.len + payload.len)

	mut pkt := encode_varint(total_len)
	pkt << id_bytes
	pkt << payload
	return pkt
}

fn (mut c ClientConnection) read_wire_exact(mut buf []u8) ! {
	mut offset := 0
	for offset < buf.len {
		if c.read_pos < c.read_end {
			avail := c.read_end - c.read_pos
			need := buf.len - offset
			take := if avail < need { avail } else { need }
			unsafe { vmemcpy(&buf[offset], &c.read_buf[c.read_pos], take) }
			c.read_pos += take
			offset += take
			continue
		}
		need := buf.len - offset
		if need >= 4096 {
			n := c.connection.read(mut buf[offset..])!
			if n <= 0 {
				return error('connection closed by server')
			}
			offset += n
			continue
		}
		if c.read_buf.len == 0 {
			c.read_buf = []u8{len: 65536}
		}
		n := c.connection.read(mut c.read_buf)!
		if n <= 0 {
			return error('connection closed by server')
		}
		c.read_pos = 0
		c.read_end = n
	}
	if c.crypto != unsafe { nil } {
		c.crypto.decrypt(mut buf)
	}
}

fn (mut c ClientConnection) read_wire_byte() !u8 {
	if c.read_pos >= c.read_end {
		if c.read_buf.len == 0 {
			c.read_buf = []u8{len: 65536}
		}
		n := c.connection.read(mut c.read_buf)!
		if n <= 0 {
			return error('connection closed by server')
		}
		c.read_pos = 0
		c.read_end = n
	}
	b := c.read_buf[c.read_pos]
	c.read_pos++
	if c.crypto != unsafe { nil } {
		return c.crypto.decrypt_byte(b)
	}
	return b
}

fn (mut c ClientConnection) read_wire_varint(max_bytes int) !i32 {
	mut result := u32(0)
	for i in 0 .. max_bytes {
		b := c.read_wire_byte()!
		result |= u32(b & 0x7f) << (7 * i)
		if (b & 0x80) == 0 {
			return i32(result)
		}
	}
	return error('VarInt is too big')
}

fn (mut c ClientConnection) write_wire_bytes(data []u8) ! {
	if c.crypto != unsafe { nil } {
		mut encrypted := data.clone()
		c.crypto.encrypt(mut encrypted)
		c.connection.write(encrypted)!
	} else {
		c.connection.write(data)!
	}
}

pub fn (mut c ClientConnection) send_packet(packet_id i32, payload []u8) ! {
	c.write_mutex.@lock()
	defer { c.write_mutex.unlock() }
	id_bytes := encode_varint(packet_id)
	if id_bytes.len + payload.len > max_packet_size {
		return error('packet too large')
	}
	mut data := []u8{cap: id_bytes.len + payload.len}
	data << id_bytes
	data << payload
	mut body := []u8{}
	if c.compression_threshold >= 0 {
		if data.len >= c.compression_threshold {
			compressed := zlib.compress(data)!
			body << encode_varint(i32(data.len))
			body << compressed
		} else {
			body << u8(0)
			body << data
		}
	} else {
		body << data
	}
	if body.len > max_packet_size {
		return error('packet too large after framing')
	}
	mut out := encode_varint(i32(body.len))
	out << body
	c.write_wire_bytes(out)!
}

pub fn (mut c ClientConnection) read_packet() !Packet {
	packet_len := int(c.read_wire_varint(3)!)
	if packet_len <= 0 || packet_len > max_packet_size {
		return error('invalid packet length ${packet_len}')
	}
	mut raw := []u8{len: packet_len}
	c.read_wire_exact(mut raw)!
	mut data := unsafe { raw }
	if c.compression_threshold >= 0 {
		mut framed := new_packet_reader(raw)
		data_len := int(framed.read_varint()!)
		if data_len == 0 {
			data = unsafe { raw[framed.pos..] }
		} else {
			if data_len < 0 || data_len > max_packet_size {
				return error('invalid uncompressed packet length ${data_len}')
			}
			decompressed := zlib.decompress(unsafe { raw[framed.pos..] })!
			if decompressed.len != data_len {
				return error('decompressed packet length mismatch: expected ${data_len}, got ${decompressed.len}')
			}
			data = unsafe { decompressed }
		}
	}
	mut reader := new_packet_reader(data)
	packet_id := reader.read_varint()!
	if packet_id < 0 {
		return error('negative packet ID ${packet_id}')
	}
	return Packet{
		id:      packet_id
		payload: unsafe { data[reader.pos..] }
	}
}
