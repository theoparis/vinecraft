module network

import crypto.md5
import crypto.rand
import crypto.sha1
import json2
import math.big
import net.http

struct AesCfb8 {
mut:
	key   Aes128Key
	state [16]u8
}

fn new_aes_cfb8(key []u8, iv []u8) AesCfb8 {
	mut c := AesCfb8{
		key: aes128_expand_key(key)
	}
	copy(mut c.state[..], iv[..16])
	return c
}

@[direct_array_access]
fn (mut c AesCfb8) encrypt(mut data []u8) {
	for i in 0 .. data.len {
		ct := data[i] ^ aes128_keystream_byte(&c.key, c.state)
		data[i] = ct
		for j in 0 .. 15 {
			c.state[j] = c.state[j + 1]
		}
		c.state[15] = ct
	}
}

@[direct_array_access]
fn (mut c AesCfb8) decrypt(mut data []u8) {
	for i in 0 .. data.len {
		ct := data[i]
		data[i] = ct ^ aes128_keystream_byte(&c.key, c.state)
		for j in 0 .. 15 {
			c.state[j] = c.state[j + 1]
		}
		c.state[15] = ct
	}
}

struct CryptoState {
mut:
	enc AesCfb8
	dec AesCfb8
}

fn new_crypto_state(shared_secret []u8) !&CryptoState {
	if shared_secret.len != 16 {
		return error('invalid shared secret length: ${shared_secret.len}')
	}
	return &CryptoState{
		enc: new_aes_cfb8(shared_secret, shared_secret)
		dec: new_aes_cfb8(shared_secret, shared_secret)
	}
}

fn (mut c CryptoState) encrypt(mut data []u8) {
	c.enc.encrypt(mut data)
}

fn (mut c CryptoState) decrypt(mut data []u8) {
	c.dec.decrypt(mut data)
}

@[direct_array_access]
fn (mut c CryptoState) decrypt_byte(ct u8) u8 {
	pt := ct ^ aes128_keystream_byte(&c.dec.key, c.dec.state)
	for j in 0 .. 15 {
		c.dec.state[j] = c.dec.state[j + 1]
	}
	c.dec.state[15] = ct
	return pt
}

struct DerElement {
	tag     u8
	content []u8
	next    int
}

fn read_der(data []u8, offset int) !DerElement {
	if offset < 0 || offset >= data.len {
		return error('truncated DER element')
	}
	tag := data[offset]
	mut pos := offset + 1
	if pos >= data.len {
		return error('truncated DER length')
	}
	len_byte := data[pos]
	pos++
	mut content_len := u32(len_byte)
	if (len_byte & 0x80) != 0 {
		nbytes := int(len_byte & 0x7f)
		if nbytes == 0 || nbytes > 4 || pos + nbytes > data.len {
			return error('invalid DER length')
		}
		content_len = 0
		for i in 0 .. nbytes {
			content_len = (content_len << 8) | u32(data[pos + i])
		}
		pos += nbytes
	}
	clen := int(content_len)
	if pos + clen > data.len {
		return error('truncated DER content')
	}
	return DerElement{
		tag:     tag
		content: data[pos..pos + clen]
		next:    pos + clen
	}
}

fn strip_der_integer(data []u8) ![]u8 {
	if data.len == 0 || (data[0] & 0x80) != 0 {
		return error('negative or empty DER integer')
	}
	mut i := 0
	for i < data.len && data[i] == 0 {
		i++
	}
	if i == data.len {
		return error('empty DER integer')
	}
	return data[i..]
}

fn bytes_to_u64(data []u8) !u64 {
	if data.len > 8 {
		return error('DER integer too large')
	}
	mut v := u64(0)
	for b in data {
		v = (v << 8) | u64(b)
	}
	return v
}

fn rsa_encrypt_pkcs1_v15(public_key_der []u8, message []u8) ![]u8 {
	outer := read_der(public_key_der, 0)!
	if outer.tag != 0x30 {
		return error('invalid RSA public key: expected SEQUENCE')
	}
	algorithm := read_der(outer.content, 0)!
	if algorithm.tag != 0x30 {
		return error('invalid RSA public key: missing AlgorithmIdentifier')
	}
	bit_string := read_der(outer.content, algorithm.next)!
	if bit_string.tag != 0x03 || bit_string.content.len < 2 || bit_string.content[0] != 0 {
		return error('invalid RSA public key: expected BIT STRING')
	}
	key_seq := read_der(bit_string.content[1..], 0)!
	if key_seq.tag != 0x30 {
		return error('invalid RSA public key: expected RSAPublicKey SEQUENCE')
	}
	modulus_elem := read_der(key_seq.content, 0)!
	exponent_elem := read_der(key_seq.content, modulus_elem.next)!
	if modulus_elem.tag != 0x02 || exponent_elem.tag != 0x02 {
		return error('invalid RSA public key: expected modulus and exponent')
	}
	modulus_bytes := strip_der_integer(modulus_elem.content)!
	exponent_bytes := strip_der_integer(exponent_elem.content)!
	modulus_len := modulus_bytes.len
	if modulus_len < message.len + 11 {
		return error('RSA key too small for message')
	}
	exponent := bytes_to_u64(exponent_bytes)!
	if exponent == 0 {
		return error('invalid RSA exponent')
	}
	modulus := big.integer_from_bytes(modulus_bytes)
	padding_len := modulus_len - message.len - 3
	mut padding := []u8{cap: padding_len}
	for padding.len < padding_len {
		chunk := rand.bytes(padding_len - padding.len)!
		for b in chunk {
			if b != 0 {
				padding << b
				if padding.len == padding_len {
					break
				}
			}
		}
	}
	mut encoded := []u8{cap: modulus_len}
	encoded << [u8(0x00), u8(0x02)]
	encoded << padding
	encoded << u8(0x00)
	encoded << message
	value := big.integer_from_bytes(encoded)
	encrypted := value.mod_pow(exponent, modulus)
	encrypted_bytes, sign := encrypted.bytes()
	if sign < 0 || encrypted_bytes.len > modulus_len {
		return error('RSA encryption failed')
	}
	mut out := []u8{len: modulus_len}
	copy(mut out[modulus_len - encrypted_bytes.len..], encrypted_bytes)
	return out
}

// minecraft_server_hash computes the signed SHA-1 hash sent to the session server.
pub fn minecraft_server_hash(server_id string, shared_secret []u8, public_key []u8) string {
	mut data := []u8{}
	data << server_id.bytes()
	data << shared_secret
	data << public_key
	hash := sha1.sum(data)
	mut bytes := hash.clone()
	negative := (bytes[0] & 0x80) != 0
	if negative {
		mut carry := 1
		for i := bytes.len - 1; i >= 0; i-- {
			v := int(bytes[i] ^ 0xff) + carry
			bytes[i] = u8(v & 0xff)
			carry = if v > 0xff { 1 } else { 0 }
		}
	}
	mut out := if negative { '-' } else { '' }
	for b in bytes {
		out += '${b:02x}'
	}
	return out
}

// offline_uuid returns the UUID v3 derived from an offline-mode username.
pub fn offline_uuid(username string) string {
	mut hash := md5.sum('OfflinePlayer:${username}'.bytes()).clone()
	hash[6] = (hash[6] & 0x0f) | 0x30
	hash[8] = (hash[8] & 0x3f) | 0x80
	return uuid_from_bytes(hash)
}

pub fn session_join_payload(access_token string, uuid string, server_hash string) !string {
	profile_id := normalize_uuid(uuid)!.replace('-', '')
	return json2.encode(map[string]json2.Any{
		'accessToken':     json2.Any(access_token)
		'selectedProfile': json2.Any(profile_id)
		'serverId':        json2.Any(server_hash)
	})
}

pub fn join_minecraft_session(access_token string, uuid string, server_hash string) ! {
	body := session_join_payload(access_token, uuid, server_hash)!
	header := http.new_custom_header_from_map({
		'Content-Type': 'application/json'
		'Accept':       'application/json'
		'User-Agent':   'Vinecraft/0.1.0'
	})!
	resp := http.fetch(
		method:   .post
		url:      'https://sessionserver.mojang.com/session/minecraft/join'
		header:   header
		data:     body
		validate: true
	)!
	if resp.status_code < 200 || resp.status_code >= 300 {
		return error('Minecraft session join failed (HTTP ${resp.status_code}): ${resp.body.trim_space()}')
	}
}
