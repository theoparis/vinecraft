module blocks

import compress.zlib

const java_entities_data = $embed_file('java_entities.bin.z', .none).to_bytes()

pub struct JavaEntityTable {
pub:
	protocol int
	entities []string
	by_name  map[string]int
}

pub fn load_java_entity_table(protocol int) !JavaEntityTable {
	raw := zlib.decompress(java_entities_data)!
	if raw.len < 8 || raw[0..4].bytestr() != 'JVEN' {
		return error('invalid Java entity data header')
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
		entity_count := int(r.u16()!)
		if proto == protocol {
			mut entities := []string{cap: entity_count}
			mut by_name := map[string]int{}
			for id in 0 .. entity_count {
				idx := int(r.u16()!)
				if idx < 0 || idx >= pool.len {
					return error('invalid Java entity pool index ${idx}')
				}
				name := pool[idx]
				entities << name
				by_name[name] = id
			}
			return JavaEntityTable{
				protocol: proto
				entities: entities
				by_name:  by_name
			}
		}
		// Skip this version's entity indices
		r.need(entity_count * 2)!
		r.pos += entity_count * 2
	}
	return error('unsupported Java entity protocol ${protocol}')
}

pub fn (t &JavaEntityTable) name(id int) string {
	if id < 0 || id >= t.entities.len {
		return ''
	}
	return t.entities[id]
}

pub fn (t &JavaEntityTable) id(name string) int {
	short := if name.starts_with('minecraft:') { name[10..] } else { name }
	return t.by_name[short] or { 0 }
}
