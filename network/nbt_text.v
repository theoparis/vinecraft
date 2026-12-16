module network

fn read_nbt_string(mut r PacketReader) !string {
	n := int(r.read_u16()!)
	return r.read_bytes(n)!.bytestr()
}

fn skip_nbt_payload(mut r PacketReader, tag u8, depth int) ! {
	if depth > 64 {
		return error('NBT nesting too deep')
	}
	match tag {
		0 { return }
		1 { r.skip(1)! }
		2 { r.skip(2)! }
		3 { r.skip(4)! }
		4 { r.skip(8)! }
		5 { r.skip(4)! }
		6 { r.skip(8)! }
		7 {
			n := int(r.read_i32()!)
			if n < 0 { return error('negative NBT byte array') }
			r.skip(n)!
		}
		8 { _ := read_nbt_string(mut r)! }
		9 {
			elem := r.read_u8()!
			n := int(r.read_i32()!)
			if n < 0 { return error('negative NBT list length') }
			for _ in 0 .. n {
				skip_nbt_payload(mut r, elem, depth + 1)!
			}
		}
		10 {
			for {
				child := r.read_u8()!
				if child == 0 { break }
				_ := read_nbt_string(mut r)!
				skip_nbt_payload(mut r, child, depth + 1)!
			}
		}
		11 {
			n := int(r.read_i32()!)
			if n < 0 { return error('negative NBT int array') }
			r.skip(n * 4)!
		}
		12 {
			n := int(r.read_i32()!)
			if n < 0 { return error('negative NBT long array') }
			r.skip(n * 8)!
		}
		else { return error('unknown NBT tag ${tag}') }
	}
}

fn extract_nbt_text(mut r PacketReader, tag u8, depth int) !string {
	if depth > 64 {
		return error('NBT nesting too deep')
	}
	match tag {
		8 { return read_nbt_string(mut r)! }
		9 {
			elem := r.read_u8()!
			n := int(r.read_i32()!)
			if n < 0 { return error('negative NBT list length') }
			mut out := ''
			for _ in 0 .. n {
				out += extract_nbt_text(mut r, elem, depth + 1)!
			}
			return out
		}
		10 {
			mut text := ''
			mut translate := ''
			mut extras := ''
			for {
				child := r.read_u8()!
				if child == 0 { break }
				name := read_nbt_string(mut r)!
				if child == 8 {
					value := read_nbt_string(mut r)!
					if name == 'text' {
						text = value
					} else if name == 'translate' {
						translate = value
					}
				} else if child == 9 && name == 'extra' {
					extras += extract_nbt_text(mut r, child, depth + 1)!
				} else {
					skip_nbt_payload(mut r, child, depth + 1)!
				}
			}
			if text != '' { return text + extras }
			if translate != '' { return translate + extras }
			return extras
		}
		else {
			skip_nbt_payload(mut r, tag, depth + 1)!
			return ''
		}
	}
}

fn read_nbt_text(mut r PacketReader) !string {
	tag := r.read_u8()!
	return extract_nbt_text(mut r, tag, 0)!
}

fn format_nbt_text(data []u8) string {
	mut r := new_packet_reader(data)
	tag := r.read_u8() or { return '' }
	return extract_nbt_text(mut r, tag, 0) or { '' }
}
