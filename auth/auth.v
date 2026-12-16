module auth

import json2
import net.http
import os
import time

// Public OAuth client used by PrismLauncher and other Minecraft launchers.
// The Minecraft Launcher's v1 client id only works on login.live.com; this
// v2 id works with the consumers device-code and token endpoints.
pub const default_client_id = 'c36a9fb6-4f2a-41ff-90bd-ae7cc92031eb'
pub const client_id_env = 'VINECRAFT_CLIENT_ID'

const oauth_scope = 'XboxLive.signin offline_access'
const device_code_url = 'https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode'
const token_url = 'https://login.microsoftonline.com/consumers/oauth2/v2.0/token'
const xbl_user_url = 'https://user.auth.xboxlive.com/user/authenticate'
const xsts_url = 'https://xsts.auth.xboxlive.com/xsts/authorize'
const mc_login_url = 'https://api.minecraftservices.com/authentication/login_with_xbox'
const mc_profile_url = 'https://api.minecraftservices.com/minecraft/profile'
const user_agent = 'Vinecraft/0.1.0'
const max_error_body = 512

pub enum HttpMethod {
	get
	post
}

pub struct HttpRequest {
pub:
	method  HttpMethod
	url     string
	headers map[string]string
	body    string
}

pub struct HttpResponse {
pub:
	status int
	body   string
}

pub interface HttpTransport {
mut:
	send(req HttpRequest) !HttpResponse
}

pub struct NetTransport {}

fn (mut t NetTransport) send(req HttpRequest) !HttpResponse {
	mut headers := map[string]string{}
	for k, v in req.headers {
		headers[k] = v
	}
	if 'User-Agent' !in headers && 'user-agent' !in headers {
		headers['User-Agent'] = user_agent
	}
	header := http.new_custom_header_from_map(headers)!
	method := match req.method {
		.get { http.Method.get }
		.post { http.Method.post }
	}
	resp := http.fetch(
		method:        method
		url:           req.url
		header:        header
		data:          req.body
		read_timeout:  30 * time.second
		write_timeout: 30 * time.second
	)!
	return HttpResponse{
		status: resp.status_code
		body:   resp.body
	}
}

pub struct AuthError {
	Error
pub:
	kind        string
	status      int
	code        string
	description string
}

pub fn (e AuthError) msg() string {
	mut parts := []string{}
	if e.kind != '' {
		parts << e.kind
	}
	if e.status > 0 {
		parts << 'HTTP ${e.status}'
	}
	if e.code != '' {
		parts << e.code
	}
	if e.description != '' {
		parts << e.description
	}
	return parts.join(': ')
}

pub struct DeviceCode {
pub:
	device_code      string
	user_code        string
	verification_uri string
	expires_in       int
	interval         int
	message          string
}

pub struct MsaTokens {
pub:
	access_token  string
	refresh_token string
	expires_at    i64
}

pub struct XboxToken {
pub:
	token      string
	user_hash  string
	expires_at i64
}

pub struct MinecraftToken {
pub:
	access_token string
	token_type   string
	expires_at   i64
}

pub struct Profile {
pub:
	id   string
	name string
}

// uuid returns the canonical dashed form of the profile id.
pub fn (p Profile) uuid() string {
	if p.id.len == 32 && !p.id.contains('-') {
		return '${p.id[0..8]}-${p.id[8..12]}-${p.id[12..16]}-${p.id[16..20]}-${p.id[20..32]}'
	}
	return p.id
}

pub struct Session {
pub:
	client_id              string
	refresh_token          string
	minecraft_access_token string
	expires_at             i64
	profile                Profile
}

pub type DeviceCodeCallback = fn (DeviceCode)

pub struct Client {
pub mut:
	client_id string
	transport HttpTransport
	// now overrides the Unix clock; zero uses the system time.
	now i64
}

pub fn new_client() Client {
	env_id := os.getenv(client_id_env)
	return new_client_with_client_id(if env_id != '' { env_id } else { default_client_id })
}

pub fn new_client_with_client_id(client_id string) Client {
	return Client{
		client_id: if client_id != '' { client_id } else { default_client_id }
		transport: &NetTransport{}
	}
}

pub fn new_client_with_transport(transport HttpTransport) Client {
	return Client{
		client_id: default_client_id
		transport: transport
	}
}

fn (c Client) timestamp() i64 {
	if c.now > 0 {
		return c.now
	}
	return time.now().unix()
}

fn (mut c Client) send(req HttpRequest) !HttpResponse {
	return c.transport.send(req)!
}

fn (mut c Client) post_form(url string, form map[string]string) !HttpResponse {
	return c.send(HttpRequest{
		method:  .post
		url:     url
		headers: {
			'Content-Type': 'application/x-www-form-urlencoded'
			'Accept':       'application/json'
		}
		body:    http.url_encode_form_data(form)
	})!
}

fn (mut c Client) post_json(url string, body string, extra map[string]string) !HttpResponse {
	mut headers := map[string]string{}
	headers['Content-Type'] = 'application/json'
	headers['Accept'] = 'application/json'
	for k, v in extra {
		headers[k] = v
	}
	return c.send(HttpRequest{
		method:  .post
		url:     url
		headers: headers
		body:    body
	})!
}

fn (mut c Client) get_json(url string, extra map[string]string) !HttpResponse {
	mut headers := map[string]string{}
	headers['Accept'] = 'application/json'
	for k, v in extra {
		headers[k] = v
	}
	return c.send(HttpRequest{
		method:  .get
		url:     url
		headers: headers
	})!
}

fn clip(text string) string {
	if text.len <= max_error_body {
		return text
	}
	return text[..max_error_body] + '...'
}

fn parse_json_object(body string, kind string) !map[string]json2.Any {
	doc := json2.decode[json2.Any](body) or {
		return AuthError{
			kind:        kind
			description: 'invalid JSON response: ${err.msg()}'
		}
	}
	if doc is map[string]json2.Any {
		return doc
	}
	return AuthError{
		kind:        kind
		description: 'expected a JSON object'
	}
}

fn any_field(o map[string]json2.Any, key string) json2.Any {
	if key in o {
		return o[key] or { json2.Any(json2.Null{}) }
	}
	return json2.Any(json2.Null{})
}

fn object_from(v json2.Any) map[string]json2.Any {
	if v is map[string]json2.Any {
		return v
	}
	return map[string]json2.Any{}
}

fn array_from(v json2.Any) []json2.Any {
	if v is []json2.Any {
		return v
	}
	return []json2.Any{}
}

fn string_field(o map[string]json2.Any, key string) string {
	v := any_field(o, key)
	if v is string {
		return v
	}
	return ''
}

fn require_string(o map[string]json2.Any, key string, kind string) !string {
	if key !in o {
		return AuthError{
			kind:        kind
			description: 'response is missing `${key}`'
		}
	}
	v := o[key] or {
		return AuthError{
			kind:        kind
			description: 'response is missing `${key}`'
		}
	}
	if v is string {
		if v == '' {
			return AuthError{
				kind:        kind
				description: 'response has an empty `${key}`'
			}
		}
		return v
	}
	return AuthError{
		kind:        kind
		description: 'response field `${key}` is not a string'
	}
}

fn i64_field(o map[string]json2.Any, key string, fallback i64) i64 {
	if key !in o {
		return fallback
	}
	v := o[key] or { return fallback }
	if v is json2.Null {
		return fallback
	}
	if v is string {
		if v == '' {
			return fallback
		}
		return v.i64()
	}
	return v.i64()
}

fn oauth_error(status int, body string) AuthError {
	kind := 'microsoft oauth'
	doc := json2.decode[json2.Any](body) or {
		return AuthError{
			kind:        kind
			status:      status
			description: if body.trim_space() != '' {
				clip(body.trim_space())
			} else {
				'request failed'
			}
		}
	}
	if doc is map[string]json2.Any {
		code := string_field(doc, 'error')
		mut desc := string_field(doc, 'error_description')
		if desc == '' {
			desc = clip(body.trim_space())
		}
		return AuthError{
			kind:        kind
			status:      status
			code:        code
			description: desc
		}
	}
	return AuthError{
		kind:        kind
		status:      status
		description: clip(body.trim_space())
	}
}

fn xbox_error_text(xerr i64) string {
	return match xerr {
		2148916227 { 'this account is banned from Xbox Live' }
		2148916229 { 'online play is restricted by the account guardian' }
		2148916233 {
			'this Microsoft account does not have an Xbox profile; create one at https://signup.live.com/signup'
		}
		2148916234 { "Xbox Live's terms of service have not been accepted" }
		2148916235 { 'Xbox Live is not available in this account region' }
		2148916236 { 'this account requires proof of age' }
		2148916237 { 'this account has reached its playtime limit' }
		2148916238 { 'this account is a child account; an adult must add it to a Microsoft family' }
		2148916262 { 'the Xbox request was invalid or the token expired' }
		else { '' }
	}
}

fn xbox_error(kind string, status int, body string) AuthError {
	doc := json2.decode[json2.Any](body) or {
		return AuthError{
			kind:        kind
			status:      status
			description: if body.trim_space() != '' {
				clip(body.trim_space())
			} else {
				'request failed'
			}
		}
	}
	if doc is map[string]json2.Any {
		mut code := ''
		mut desc := ''
		if 'XErr' in doc {
			xerr := doc['XErr'] or { json2.Any(0) }.i64()
			code = '${xerr}'
			desc = xbox_error_text(xerr)
		}
		msg := string_field(doc, 'Message')
		if desc == '' {
			desc = msg
		} else if msg != '' && !desc.contains(msg) {
			desc = '${desc}: ${msg}'
		}
		if desc == '' {
			desc = clip(body.trim_space())
		}
		return AuthError{
			kind:        kind
			status:      status
			code:        code
			description: desc
		}
	}
	return AuthError{
		kind:        kind
		status:      status
		description: clip(body.trim_space())
	}
}

fn minecraft_error(kind string, status int, body string) AuthError {
	doc := json2.decode[json2.Any](body) or {
		return AuthError{
			kind:        kind
			status:      status
			description: if body.trim_space() != '' {
				clip(body.trim_space())
			} else {
				'request failed'
			}
		}
	}
	if doc is map[string]json2.Any {
		code := string_field(doc, 'error')
		mut desc := string_field(doc, 'errorMessage')
		if desc == '' {
			desc = clip(body.trim_space())
		}
		return AuthError{
			kind:        kind
			status:      status
			code:        code
			description: desc
		}
	}
	return AuthError{
		kind:        kind
		status:      status
		description: clip(body.trim_space())
	}
}

fn parse_xbox_token(body string, kind string) !XboxToken {
	o := parse_json_object(body, kind)!
	token := require_string(o, 'Token', kind)!
	claims := object_from(any_field(o, 'DisplayClaims'))
	xui := array_from(any_field(claims, 'xui'))
	if xui.len == 0 {
		return AuthError{
			kind:        kind
			description: 'response has no DisplayClaims.xui entry'
		}
	}
	first := object_from(xui[0])
	user_hash := require_string(first, 'uhs', kind)!
	mut expires_at := i64(0)
	not_after := string_field(o, 'NotAfter')
	if not_after != '' {
		if t := time.parse_rfc3339(not_after) {
			expires_at = t.unix()
		}
	}
	return XboxToken{
		token:      token
		user_hash:  user_hash
		expires_at: expires_at
	}
}

fn parse_msa_token(body string, now i64) !MsaTokens {
	o := parse_json_object(body, 'microsoft oauth')!
	access_token := require_string(o, 'access_token', 'microsoft oauth')!
	refresh_token := string_field(o, 'refresh_token')
	expires_in := i64_field(o, 'expires_in', 0)
	if expires_in <= 0 {
		return AuthError{
			kind:        'microsoft oauth'
			description: 'token response has no valid expires_in'
		}
	}
	return MsaTokens{
		access_token:  access_token
		refresh_token: refresh_token
		expires_at:    now + expires_in
	}
}

// request_device_code asks Microsoft for a device code and user instructions.
pub fn (mut c Client) request_device_code() !DeviceCode {
	resp := c.post_form(device_code_url, {
		'client_id': c.client_id
		'scope':     oauth_scope
	})!
	if resp.status < 200 || resp.status >= 300 {
		return oauth_error(resp.status, resp.body)
	}
	o := parse_json_object(resp.body, 'microsoft device code')!
	return DeviceCode{
		device_code:      require_string(o, 'device_code', 'microsoft device code')!
		user_code:        require_string(o, 'user_code', 'microsoft device code')!
		verification_uri: require_string(o, 'verification_uri', 'microsoft device code')!
		expires_in:       int(i64_field(o, 'expires_in', 900))
		interval:         int(i64_field(o, 'interval', 5))
		message:          string_field(o, 'message')
	}
}

// poll_device_code waits until the user completes the device-code sign-in.
pub fn (mut c Client) poll_device_code(device DeviceCode) !MsaTokens {
	mut interval := device.interval
	expires_in := if device.expires_in > 0 { device.expires_in } else { 900 }
	deadline := c.timestamp() + expires_in
	for {
		time.sleep(interval * time.second)
		resp := c.post_form(token_url, {
			'client_id':   c.client_id
			'grant_type':  'urn:ietf:params:oauth:grant-type:device_code'
			'device_code': device.device_code
		})!
		if resp.status >= 200 && resp.status < 300 {
			return parse_msa_token(resp.body, c.timestamp())!
		}
		err := oauth_error(resp.status, resp.body)
		match err.code {
			'authorization_pending' {}
			'slow_down' {
				interval += 5
			}
			'authorization_declined', 'access_denied' {
				return AuthError{
					kind:        err.kind
					status:      err.status
					code:        err.code
					description: if err.description != '' {
						err.description
					} else {
						'sign-in was declined'
					}
				}
			}
			'expired_token', 'bad_verification_code' {
				return AuthError{
					kind:        err.kind
					status:      err.status
					code:        err.code
					description: if err.description != '' {
						err.description
					} else {
						'device code expired'
					}
				}
			}
			else {
				return err
			}
		}
		if c.timestamp() >= deadline {
			return AuthError{
				kind:        'microsoft oauth'
				code:        'expired_token'
				description: 'device code expired before sign-in completed'
			}
		}
	}
}

fn (mut c Client) refresh_msa(client_id string, refresh_token string) !MsaTokens {
	resp := c.post_form(token_url, {
		'client_id':     client_id
		'scope':         oauth_scope
		'grant_type':    'refresh_token'
		'refresh_token': refresh_token
	})!
	if resp.status < 200 || resp.status >= 300 {
		return oauth_error(resp.status, resp.body)
	}
	return parse_msa_token(resp.body, c.timestamp())!
}

// authenticate_xbox exchanges a Microsoft access token for an Xbox Live user token.
pub fn (mut c Client) authenticate_xbox(msa_access_token string) !XboxToken {
	body := json2.encode(map[string]json2.Any{
		'Properties':   json2.Any(map[string]json2.Any{
			'AuthMethod': json2.Any('RPS')
			'SiteName':   json2.Any('user.auth.xboxlive.com')
			'RpsTicket':  json2.Any('d=${msa_access_token}')
		})
		'RelyingParty': json2.Any('http://auth.xboxlive.com')
		'TokenType':    json2.Any('JWT')
	})
	resp := c.post_json(xbl_user_url, body, {
		'x-xbl-contract-version': '1'
	})!
	if resp.status < 200 || resp.status >= 300 {
		return xbox_error('xbox live authentication', resp.status, resp.body)
	}
	return parse_xbox_token(resp.body, 'xbox live authentication')!
}

// authorize_xsts obtains an XSTS token for the Minecraft Java services API.
pub fn (mut c Client) authorize_xsts(xbl_token string) !XboxToken {
	body := json2.encode(map[string]json2.Any{
		'Properties':   json2.Any(map[string]json2.Any{
			'SandboxId':  json2.Any('RETAIL')
			'UserTokens': json2.Any([json2.Any(xbl_token)])
		})
		'RelyingParty': json2.Any('rp://api.minecraftservices.com/')
		'TokenType':    json2.Any('JWT')
	})
	resp := c.post_json(xsts_url, body, {
		'x-xbl-contract-version': '1'
	})!
	if resp.status < 200 || resp.status >= 300 {
		return xbox_error('xsts authorization', resp.status, resp.body)
	}
	return parse_xbox_token(resp.body, 'xsts authorization')!
}

// login_minecraft exchanges an XSTS token for a Minecraft access token.
pub fn (mut c Client) login_minecraft(user_hash string, xsts_token string) !MinecraftToken {
	body := json2.encode(map[string]json2.Any{
		'identityToken': json2.Any('XBL3.0 x=${user_hash};${xsts_token}')
	})
	resp := c.post_json(mc_login_url, body, map[string]string{})!
	if resp.status < 200 || resp.status >= 300 {
		return minecraft_error('minecraft login', resp.status, resp.body)
	}
	o := parse_json_object(resp.body, 'minecraft login')!
	access_token := require_string(o, 'access_token', 'minecraft login')!
	token_type := string_field(o, 'token_type')
	expires_in := i64_field(o, 'expires_in', 0)
	if expires_in <= 0 {
		return AuthError{
			kind:        'minecraft login'
			description: 'login response has no valid expires_in'
		}
	}
	return MinecraftToken{
		access_token: access_token
		token_type:   if token_type != '' { token_type } else { 'Bearer' }
		expires_at:   c.timestamp() + expires_in
	}
}

// get_profile returns the Minecraft profile owning the given access token.
pub fn (mut c Client) get_profile(minecraft_access_token string) !Profile {
	resp := c.get_json(mc_profile_url, {
		'Authorization': 'Bearer ${minecraft_access_token}'
	})!
	if resp.status == 404 {
		return AuthError{
			kind:        'minecraft profile'
			status:      404
			code:        'NOT_FOUND'
			description: 'this account does not own Minecraft or has no Minecraft profile'
		}
	}
	if resp.status < 200 || resp.status >= 300 {
		return minecraft_error('minecraft profile', resp.status, resp.body)
	}
	o := parse_json_object(resp.body, 'minecraft profile')!
	return Profile{
		id:   require_string(o, 'id', 'minecraft profile')!
		name: require_string(o, 'name', 'minecraft profile')!
	}
}

fn (mut c Client) complete_session(client_id string, msa_access_token string, refresh_token string) !Session {
	xbl := c.authenticate_xbox(msa_access_token)!
	xsts := c.authorize_xsts(xbl.token)!
	mc := c.login_minecraft(xsts.user_hash, xsts.token)!
	profile := c.get_profile(mc.access_token)!
	return Session{
		client_id:              client_id
		refresh_token:          refresh_token
		minecraft_access_token: mc.access_token
		expires_at:             mc.expires_at
		profile:                profile
	}
}

// login runs the device-code flow and returns a full Minecraft session.
pub fn (mut c Client) login(on_code DeviceCodeCallback) !Session {
	device := c.request_device_code()!
	on_code(device)
	msa := c.poll_device_code(device)!
	return c.complete_session(c.client_id, msa.access_token, msa.refresh_token)
}

// refresh obtains new Microsoft and Minecraft tokens using the session's refresh token.
pub fn (mut c Client) refresh(session Session) !Session {
	if session.refresh_token == '' {
		return AuthError{
			kind:        'account'
			description: 'no refresh token; sign in with `vinecraft auth login`'
		}
	}
	client_id := if session.client_id != '' { session.client_id } else { c.client_id }
	msa := c.refresh_msa(client_id, session.refresh_token)!
	refresh_token := if msa.refresh_token != '' { msa.refresh_token } else { session.refresh_token }
	return c.complete_session(client_id, msa.access_token, refresh_token)
}

// ensure_session returns the session unchanged while its Minecraft token is
// valid, or refreshes all tokens when it is missing or about to expire.
pub fn (mut c Client) ensure_session(session Session) !Session {
	if session.minecraft_access_token != '' && session.expires_at > c.timestamp() + 60 {
		return session
	}
	return c.refresh(session)
}
