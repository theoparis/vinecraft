module network

import json2
import time
import net

pub struct ServerStatus {
pub:
	version     ServerVersion
	players     ServerPlayers
	description string
	favicon     string
}

pub struct ServerVersion {
pub:
	name     string
	protocol int
}

pub struct ServerPlayers {
pub:
	max    int
	online int
	sample []PlayerSample
}

pub struct PlayerSample {
pub:
	name string
	id   string
}

struct RawServerStatus {
	version     ServerVersion
	players     ServerPlayers
	description string @[raw]
	favicon     string
}

pub fn ping_server(c &net.TcpConn, host string, port u16) !ServerStatus {
	c.set_read_timeout(5 * time.second)
	c.set_write_timeout(5 * time.second)

	mut hs_payload := []u8{}
	hs_payload << encode_varint(-1)
	hs_payload << encode_string(host)
	hs_payload << [u8(port >> 8), u8(port)]
	hs_payload << encode_varint(1)

	hs_pkt := build_packet(0x00, hs_payload)
	req_pkt := build_packet(0x00, [])

	c.write(hs_pkt)!
	c.write(req_pkt)!

	pkt_len := read_varint(c)!
	if pkt_len <= 0 {
		return error('invalid status packet length')
	}

	pkt_id := read_varint(c)!
	if pkt_id != 0x00 {
		return error('unexpected packet ID: ${pkt_id}')
	}

	json_len := int(read_varint(c)!)

	mut buf := []u8{len: json_len}
	mut offset := 0
	for offset < json_len {
		n := c.read(mut buf[offset..])!
		if n == 0 {
			return error('unexpected EOF')
		}
		offset += n
	}
	json := buf.bytestr()
	return parse_status(json)!
}

fn parse_status(raw_json string) !ServerStatus {
	raw := json2.decode[RawServerStatus](raw_json)!

	desc := if raw.description.len > 0 {
		desc_node := json2.decode[json2.Any](raw.description)!
		extract_motd_text(desc_node)
	} else {
		''
	}

	return ServerStatus{
		version:     raw.version
		players:     raw.players
		description: desc
		favicon:     raw.favicon
	}
}

fn format_json_text(raw string) string {
	if doc := json2.decode[json2.Any](raw) {
		return extract_motd_text(doc)
	}
	return raw
}

fn extract_motd_text(node json2.Any) string {
	match node {
		string {
			return node
		}
		map[string]json2.Any {
			mut out := (node['text'] or { '' }).str()
			if out == '' {
				out = (node['translate'] or { '' }).str()
			}
			if extra := node['extra'] {
				for child in extra.as_array() {
					out += extract_motd_text(child)
				}
			}
			return out
		}
		[]json2.Any {
			mut out := ''
			for child in node {
				out += extract_motd_text(child)
			}
			return out
		}
		else {
			return ''
		}
	}
}
