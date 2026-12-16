module auth

import json2
import os

const account_file = 'account.json'

// default_account_path returns the per-user path for saved credentials.
pub fn default_account_path() !string {
	return os.join_path(os.user_config_dir()!, 'vinecraft', account_file)
}

pub fn account_exists(path string) bool {
	return os.exists(path)
}

struct StoredProfile {
	id   string
	name string
}

struct StoredAccount {
	version                int = 1
	client_id              string
	refresh_token          string
	minecraft_access_token string
	expires_at             i64
	profile                StoredProfile
}

// save_account writes the account with owner-only permissions.
pub fn save_account(path string, session Session) ! {
	dir := os.dir(path)
	if dir != '' && dir != '.' {
		os.mkdir_all(dir, mode: 0o700)!
	}
	data := json2.encode(StoredAccount{
		version:                1
		client_id:              session.client_id
		refresh_token:          session.refresh_token
		minecraft_access_token: session.minecraft_access_token
		expires_at:             session.expires_at
		profile:                StoredProfile{
			id:   session.profile.id
			name: session.profile.name
		}
	}) + '\n'
	tmp := path + '.tmp'
	mut f := os.open_file(tmp, 'w', 0o600)!
	f.write_string(data) or {
		f.close()
		os.rm(tmp) or {}
		return err
	}
	f.close()
	os.chmod(tmp, 0o600)!
	os.rename(tmp, path) or {
		os.rm(tmp) or {}
		return err
	}
}

// load_account reads a saved account.
pub fn load_account(path string) !Session {
	text := os.read_file(path) or {
		return AuthError{
			kind:        'account'
			description: 'cannot read ${path}: ${err.msg()}'
		}
	}
	stored := json2.decode[StoredAccount](text) or {
		return AuthError{
			kind:        'account'
			description: 'invalid account file ${path}: ${err.msg()}'
		}
	}
	if stored.version != 1 {
		return AuthError{
			kind:        'account'
			description: 'unsupported account file version ${stored.version} in ${path}'
		}
	}
	if stored.refresh_token == '' {
		return AuthError{
			kind:        'account'
			description: 'account file ${path} has no refresh token'
		}
	}
	return Session{
		client_id:              stored.client_id
		refresh_token:          stored.refresh_token
		minecraft_access_token: stored.minecraft_access_token
		expires_at:             stored.expires_at
		profile:                Profile{
			id:   stored.profile.id
			name: stored.profile.name
		}
	}
}

// remove_account deletes saved credentials if present.
pub fn remove_account(path string) ! {
	if os.exists(path) {
		os.rm(path)!
	}
}
