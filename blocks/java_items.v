module blocks

import compress.zlib

const java_items_data = $embed_file('java_items.bin.z', .none).to_bytes()

pub struct JavaItemTable {
pub:
	protocol int
	items    []string
	by_name  map[string]int
}

pub fn load_java_item_table(protocol int) !JavaItemTable {
	raw := zlib.decompress(java_items_data)!
	if raw.len < 8 || raw[0..4].bytestr() != 'JVIT' {
		return error('invalid Java item data header')
	}
	mut r := JavaDataReader{
		data: raw
		pos:  4
	}
	pool_count := int(r.u16()!)
	mut pool := []string{cap: pool_count}
	for _ in 0 .. pool_count {
		pool << r.text()!
	}
	version_count := int(r.u16()!)
	for _ in 0 .. version_count {
		proto := int(r.u16()!)
		item_count := int(r.u16()!)
		if proto == protocol {
			mut items := []string{cap: item_count}
			mut by_name := map[string]int{}
			for id in 0 .. item_count {
				idx := int(r.u16()!)
				if idx < 0 || idx >= pool.len {
					return error('invalid Java item pool index ${idx}')
				}
				name := pool[idx]
				items << name
				by_name[name] = id
			}
			return JavaItemTable{
				protocol: proto
				items:    items
				by_name:  by_name
			}
		}
		// Skip this version's item indices
		r.need(item_count * 2)!
		r.pos += item_count * 2
	}
	return error('unsupported Java item protocol ${protocol}')
}

pub fn (t &JavaItemTable) name(id int) string {
	if id < 0 || id >= t.items.len {
		return ''
	}
	return t.items[id]
}

pub fn (t &JavaItemTable) id(name string) int {
	short := if name.starts_with('minecraft:') { name[10..] } else { name }
	return t.by_name[short] or { 0 }
}
