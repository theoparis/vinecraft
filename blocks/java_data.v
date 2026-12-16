module blocks

import compress.zlib

const java_blocks_data = $embed_file('java_blocks.bin.z', .none).to_bytes()

pub struct JavaPropertyDef {
pub:
	name   string
	values []string
}

pub struct JavaBlockEntry {
pub:
	name        string
	min_state   int
	state_count int
	props       []JavaPropertyDef
}

pub struct JavaBlockTable {
pub:
	protocol int
	blocks   []JavaBlockEntry
}

pub struct JavaBlockState {
pub:
	name  string
	props []JavaProp
}

struct JavaDataReader {
	data []u8
mut:
	pos int
}

fn (mut r JavaDataReader) need(n int) ! {
	if n < 0 || r.pos + n > r.data.len {
		return error('Java block data truncated')
	}
}

fn (mut r JavaDataReader) u8() !u8 {
	r.need(1)!
	b := r.data[r.pos]
	r.pos++
	return b
}

fn (mut r JavaDataReader) u16() !u16 {
	r.need(2)!
	v := u16(r.data[r.pos]) << 8 | u16(r.data[r.pos + 1])
	r.pos += 2
	return v
}

fn (mut r JavaDataReader) u32() !u32 {
	r.need(4)!
	v := u32(r.data[r.pos]) << 24 | u32(r.data[r.pos + 1]) << 16 | u32(r.data[r.pos + 2]) << 8 | u32(r.data[r.pos + 3])
	r.pos += 4
	return v
}

fn (mut r JavaDataReader) text() !string {
	n := int(r.u16()!)
	r.need(n)!
	s := r.data[r.pos..r.pos + n].bytestr()
	r.pos += n
	return s
}

fn (mut r JavaDataReader) block_entry() !JavaBlockEntry {
	min_state := int(r.u32()!)
	state_count := int(r.u32()!)
	name := r.text()!
	prop_count := int(r.u8()!)
	mut props := []JavaPropertyDef{cap: prop_count}
	for _ in 0 .. prop_count {
		pname := r.text()!
		value_count := int(r.u8()!)
		mut values := []string{cap: value_count}
		for _ in 0 .. value_count {
			values << r.text()!
		}
		props << JavaPropertyDef{
			name:   pname
			values: values
		}
	}
	return JavaBlockEntry{
		name:        name
		min_state:   min_state
		state_count: state_count
		props:       props
	}
}

fn parse_java_blocks(target_protocol int, collect_names bool) !(JavaBlockTable, []string) {
	raw := zlib.decompress(java_blocks_data)!
	if raw.len < 6 || raw[0..4].bytestr() != 'JVBL' {
		return error('invalid Java block data header')
	}
	mut r := JavaDataReader{
		data: raw
		pos:  4
	}
	version_count := int(r.u16()!)
	mut found := JavaBlockTable{}
	mut has_found := false
	mut names_map := map[string]bool{}
	for _ in 0 .. version_count {
		protocol := int(r.u16()!)
		block_count := int(r.u16()!)
		keep := protocol == target_protocol
		mut entries := if keep { []JavaBlockEntry{cap: block_count} } else { []JavaBlockEntry{} }
		for _ in 0 .. block_count {
			be := r.block_entry()!
			if keep {
				entries << be
			}
			if collect_names {
				names_map[be.name] = true
			}
		}
		if keep && !has_found {
			found = JavaBlockTable{
				protocol: protocol
				blocks:   entries
			}
			has_found = true
		}
	}
	mut names := names_map.keys()
	names.sort()
	return found, names
}

pub fn load_java_block_table(protocol int) !JavaBlockTable {
	table, _ := parse_java_blocks(protocol, false)!
	if table.blocks.len == 0 {
		return error('unsupported Java block protocol ${protocol}')
	}
	return table
}

pub fn all_java_block_names() []string {
	_, names := parse_java_blocks(-1, true) or { return []string{} }
	return names
}

pub fn (t JavaBlockTable) state(state_id int) ?JavaBlockState {
	if state_id < 0 || t.blocks.len == 0 {
		return none
	}
	mut lo := 0
	mut hi := t.blocks.len - 1
	for lo <= hi {
		mid := (lo + hi) / 2
		be := t.blocks[mid]
		if state_id < be.min_state {
			hi = mid - 1
		} else if state_id >= be.min_state + be.state_count {
			lo = mid + 1
		} else {
			offset := state_id - be.min_state
			mut indices := []int{len: be.props.len}
			mut rem := offset
			for i := be.props.len - 1; i >= 0; i-- {
				n := be.props[i].values.len
				if n <= 0 {
					return none
				}
				indices[i] = rem % n
				rem /= n
			}
			if rem != 0 {
				return none
			}
			mut props := []JavaProp{cap: be.props.len}
			for i, def in be.props {
				props << JavaProp{
					key:   def.name
					value: def.values[indices[i]]
				}
			}
			return JavaBlockState{
				name:  be.name
				props: props
			}
		}
	}
	return none
}

pub fn (t JavaBlockTable) names() []string {
	mut out := []string{cap: t.blocks.len}
	for b in t.blocks {
		out << b.name
	}
	return out
}
