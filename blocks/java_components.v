module blocks

import compress.zlib

const java_components_data = $embed_file('java_components.bin.z', .none).to_bytes()

pub struct JavaComponentTable {
pub:
	protocol   int
	components []string
}

pub fn load_java_component_table(protocol int) !JavaComponentTable {
	if protocol < 766 {
		return JavaComponentTable{
			protocol: protocol
		}
	}
	raw := zlib.decompress(java_components_data)!
	if raw.len < 8 || raw[0..4].bytestr() != 'JVCP' {
		return error('invalid Java component data header')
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
		comp_count := int(r.u16()!)
		if proto == protocol {
			mut comps := []string{cap: comp_count}
			for _ in 0 .. comp_count {
				idx := int(r.u16()!)
				if idx < 0 || idx >= pool.len {
					return error('invalid Java component pool index ${idx}')
				}
				comps << pool[idx]
			}
			return JavaComponentTable{
				protocol:   proto
				components: comps
			}
		}
		r.need(comp_count * 2)!
		r.pos += comp_count * 2
	}
	return error('unsupported Java component protocol ${protocol}')
}

pub fn (t &JavaComponentTable) name(id int) string {
	if id < 0 || id >= t.components.len {
		return ''
	}
	return t.components[id]
}
