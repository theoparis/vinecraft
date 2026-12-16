module main

import vinecraft.auth

const auth_usage = 'Vinecraft Microsoft account authentication

Usage: vinecraft auth <command>
  login [--client-id <id>]  Sign in with a Microsoft account using the device code flow
  status                    Show the signed-in account, refreshing the session if needed
  logout                    Remove the saved account

Environment: VINECRAFT_CLIENT_ID overrides the Microsoft OAuth client ID.
'

fn auth_client(client_id string) auth.Client {
	if client_id != '' {
		return auth.new_client_with_client_id(client_id)
	}
	return auth.new_client()
}

fn auth_login(args []string) int {
	mut client_id := ''
	mut i := 0
	for i < args.len {
		match args[i] {
			'--client-id' {
				if i + 1 >= args.len {
					eprintln('auth login: missing value for --client-id')
					return 2
				}
				client_id = args[i + 1]
				i++
			}
			else {
				eprintln('auth login: unknown option ${args[i]}')
				return 2
			}
		}
		i++
	}
	mut client := auth_client(client_id)
	session := client.login(fn (code auth.DeviceCode) {
		if code.message != '' {
			println(code.message)
		} else {
			println('Open ${code.verification_uri} and enter code ${code.user_code}')
		}
	}) or {
		eprintln('auth login: ${err}')
		return 1
	}
	path := auth.default_account_path() or {
		eprintln('auth login: ${err}')
		return 1
	}
	auth.save_account(path, session) or {
		eprintln('auth login: ${err}')
		return 1
	}
	println('signed in as ${session.profile.name} (${session.profile.uuid()})')
	return 0
}

fn auth_status() int {
	path := auth.default_account_path() or {
		eprintln('auth status: ${err}')
		return 1
	}
	if !auth.account_exists(path) {
		println('not signed in')
		return 1
	}
	saved := auth.load_account(path) or {
		eprintln('auth status: ${err}')
		return 1
	}
	mut client := auth_client(saved.client_id)
	session := client.ensure_session(saved) or {
		eprintln('auth status: ${err}')
		return 1
	}
	if session.client_id != saved.client_id || session.refresh_token != saved.refresh_token
		|| session.minecraft_access_token != saved.minecraft_access_token
		|| session.expires_at != saved.expires_at || session.profile.id != saved.profile.id
		|| session.profile.name != saved.profile.name {
		auth.save_account(path, session) or {
			eprintln('auth status: ${err}')
			return 1
		}
	}
	println('signed in as ${session.profile.name} (${session.profile.uuid()})')
	return 0
}

fn auth_logout() int {
	path := auth.default_account_path() or {
		eprintln('auth logout: ${err}')
		return 1
	}
	auth.remove_account(path) or {
		eprintln('auth logout: ${err}')
		return 1
	}
	println('signed out')
	return 0
}

fn run_auth_command(args []string) int {
	if args.len == 0 {
		eprintln(auth_usage)
		return 2
	}
	match args[0] {
		'login' { return auth_login(args[1..]) }
		'status' { return auth_status() }
		'logout' { return auth_logout() }
		'help', '--help', '-h' {
			println(auth_usage)
			return 0
		}
		else {
			eprintln('auth: unknown command ${args[0]}')
			eprintln(auth_usage)
			return 2
		}
	}
}
