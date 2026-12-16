module network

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

// decode_slot decodes a Slot inside a sequence (such as ContainerSetContent).
// Returns (stack, aligned): if an item has structured data components in >= 766
// that cannot be skipped without full component schemas, aligned is false so
// callers can keep all slots parsed up to this point without disconnecting.
pub fn decode_slot(mut r PacketReader, protocol int) !(NetItemStack, bool) {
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
	if added > 0 {
		return NetItemStack{
			item_id: item_id
			count:   count
		}, false
	}
	for _ in 0 .. removed {
		_ := r.read_varint()!
	}
	return NetItemStack{
		item_id: item_id
		count:   count
	}, true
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
