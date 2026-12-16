@[has_globals]
module auth

import io.util
import os

__global auth_test_prompted bool

struct FakeTransport {
mut:
	responses []HttpResponse
	requests  []HttpRequest
	next      int
}

fn (mut t FakeTransport) send(req HttpRequest) !HttpResponse {
	t.requests << req
	if t.next >= t.responses.len {
		return error('unexpected request ${req.method} ${req.url}')
	}
	resp := t.responses[t.next]
	t.next++
	return resp
}

fn make_client(mut t FakeTransport) Client {
	mut c := new_client_with_transport(t)
	c.client_id = 'test-client'
	c.now = 1_700_000_000
	return c
}

fn submit_noop(_ DeviceCode) {}

const device_code_body = '{"device_code":"device-123","user_code":"ABCD-EFGH","verification_uri":"https://www.microsoft.com/link","expires_in":900,"interval":0,"message":"open the link"}'
const msa_token_body = '{"access_token":"msa-access","refresh_token":"msa-refresh","expires_in":3600,"token_type":"Bearer"}'
const xbl_body = '{"Token":"xbl-token","DisplayClaims":{"xui":[{"uhs":"user-hash"}]},"NotAfter":"2030-01-01T00:00:00Z"}'
const xsts_body = '{"Token":"xsts-token","DisplayClaims":{"xui":[{"uhs":"user-hash"}]},"NotAfter":"2030-01-01T00:00:00Z"}'
const mc_login_body = '{"username":"profile-uuid","roles":[],"access_token":"mc-access","token_type":"Bearer","expires_in":86400}'
const profile_body = '{"id":"0123456789abcdef0123456789abcdef","name":"TestUser","skins":[],"capes":[]}'

fn test_full_device_code_login() {
	mut transport := &FakeTransport{
		responses: [
			HttpResponse{
				status: 200
				body:   device_code_body
			},
			HttpResponse{
				status: 400
				body:   '{"error":"authorization_pending","error_description":"waiting for sign-in"}'
			},
			HttpResponse{
				status: 200
				body:   msa_token_body
			},
			HttpResponse{
				status: 200
				body:   xbl_body
			},
			HttpResponse{
				status: 200
				body:   xsts_body
			},
			HttpResponse{
				status: 200
				body:   mc_login_body
			},
			HttpResponse{
				status: 200
				body:   profile_body
			},
		]
	}
	mut c := make_client(mut transport)
	auth_test_prompted = false
	session := c.login(fn (code DeviceCode) {
		auth_test_prompted = true
		assert code.user_code == 'ABCD-EFGH'
		assert code.verification_uri == 'https://www.microsoft.com/link'
	}) or { panic(err) }
	assert auth_test_prompted
	assert session.client_id == 'test-client'
	assert session.refresh_token == 'msa-refresh'
	assert session.minecraft_access_token == 'mc-access'
	assert session.expires_at == 1_700_000_000 + 86400
	assert session.profile.id == '0123456789abcdef0123456789abcdef'
	assert session.profile.name == 'TestUser'
	assert session.profile.uuid() == '01234567-89ab-cdef-0123-456789abcdef'
	assert transport.requests.len == 7
	assert transport.requests[0].url == device_code_url
	assert transport.requests[0].body.contains('scope=XboxLive.signin')
	assert transport.requests[1].url == token_url
	assert transport.requests[1].body.contains('device_code=device-123')
	assert transport.requests[3].url == xbl_user_url
	assert transport.requests[3].body.contains('"RpsTicket":"d=msa-access"')
	assert transport.requests[3].headers['x-xbl-contract-version'] == '1'
	assert transport.requests[4].url == xsts_url
	assert transport.requests[4].body.contains('"UserTokens":["xbl-token"]')
	assert transport.requests[4].body.contains('rp://api.minecraftservices.com/')
	assert transport.requests[5].url == mc_login_url
	assert transport.requests[5].body.contains('XBL3.0 x=user-hash;xsts-token')
	assert transport.requests[6].url == mc_profile_url
	assert transport.requests[6].headers['Authorization'] == 'Bearer mc-access'
}

fn test_device_code_poll_errors() {
	mut transport := &FakeTransport{
		responses: [
			HttpResponse{
				status: 400
				body:   '{"error":"authorization_declined","error_description":"user declined"}'
			},
		]
	}
	mut c := make_client(mut transport)
	c.poll_device_code(DeviceCode{
		device_code: 'device-123'
		expires_in:  900
		interval:    0
	}) or {
		err_text := err.msg()
		assert err_text.contains('authorization_declined')
		assert err_text.contains('user declined')
		return
	}
	assert false
}

fn test_xsts_requires_xbox_profile() {
	mut transport := &FakeTransport{
		responses: [
			HttpResponse{
				status: 401
				body:   '{"Identity":"0","XErr":2148916233,"Message":"no xbox account"}'
			},
		]
	}
	mut c := make_client(mut transport)
	c.authorize_xsts('xbl-token') or {
		err_text := err.msg()
		assert err_text.contains('2148916233')
		assert err_text.contains('does not have an Xbox profile')
		return
	}
	assert false
}

fn test_profile_404_means_no_minecraft_ownership() {
	mut transport := &FakeTransport{
		responses: [
			HttpResponse{
				status: 404
				body:   '{"path":"/minecraft/profile","error":"NOT_FOUND"}'
			},
		]
	}
	mut c := make_client(mut transport)
	c.get_profile('mc-access') or {
		err_text := err.msg()
		assert err_text.contains('does not own Minecraft')
		return
	}
	assert false
}

fn test_ensure_session_refreshes_expired_token() {
	mut transport := &FakeTransport{
		responses: [
			HttpResponse{
				status: 200
				body:   '{"access_token":"new-msa","refresh_token":"rotated-refresh","expires_in":3600}'
			},
			HttpResponse{
				status: 200
				body:   xbl_body
			},
			HttpResponse{
				status: 200
				body:   xsts_body
			},
			HttpResponse{
				status: 200
				body:   mc_login_body
			},
			HttpResponse{
				status: 200
				body:   profile_body
			},
		]
	}
	mut c := make_client(mut transport)
	expired := Session{
		client_id:              'saved-client'
		refresh_token:          'old-refresh'
		minecraft_access_token: 'old-mc'
		expires_at:             c.now - 10
		profile:                Profile{
			id:   'old'
			name: 'OldName'
		}
	}
	session := c.ensure_session(expired) or { panic(err) }
	assert session.refresh_token == 'rotated-refresh'
	assert session.minecraft_access_token == 'mc-access'
	assert session.client_id == 'saved-client'
	assert transport.requests[0].body.contains('client_id=saved-client')
	assert transport.requests[0].body.contains('refresh_token=old-refresh')

	fresh := Session{
		client_id:              'saved-client'
		refresh_token:          'rotated-refresh'
		minecraft_access_token: 'mc-access'
		expires_at:             c.now + 3600
		profile:                Profile{
			id:   '0123456789abcdef0123456789abcdef'
			name: 'TestUser'
		}
	}
	same := c.ensure_session(fresh) or { panic(err) }
	assert same.minecraft_access_token == 'mc-access'
	assert transport.requests.len == 5
}

fn test_account_store_roundtrip_and_permissions() {
	dir := util.temp_dir(pattern: 'vinecraft-auth-*') or { panic(err) }
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'nested', 'account.json')
	session := Session{
		client_id:              'test-client'
		refresh_token:          'refresh-token'
		minecraft_access_token: 'mc-token'
		expires_at:             1234567890
		profile:                Profile{
			id:   '0123456789abcdef0123456789abcdef'
			name: 'TestUser'
		}
	}
	assert !account_exists(path)
	save_account(path, session) or { panic(err) }
	assert account_exists(path)
	assert !os.exists(path + '.tmp')
	$if !windows {
		assert os.inode(path).bitmask() == 0o600
	}
	loaded := load_account(path) or { panic(err) }
	assert loaded.client_id == session.client_id
	assert loaded.refresh_token == session.refresh_token
	assert loaded.minecraft_access_token == session.minecraft_access_token
	assert loaded.expires_at == session.expires_at
	assert loaded.profile.id == session.profile.id
	assert loaded.profile.name == session.profile.name
	remove_account(path) or { panic(err) }
	assert !account_exists(path)
}
