module main

import os
import vinecraft.app
import vinecraft.assets
import vinecraft.cli
import vinecraft.network

fn main() {
	if os.args.len > 1 && os.args[1] == 'auth' {
		code := run_auth_command(os.args[2..])
		if code != 0 { exit(code) }
		return
	}
	opt := cli.parse(os.args[1..]) or {
		eprintln(err)
		exit(2)
	}
	if opt.help {
		print(cli.usage)
		return
	}
	if opt.server != '' {
		client := network.connect(opt.server, network.ConnectConfig{
			username: opt.username
		}) or {
			eprintln('error: ${err}')
			exit(1)
		}
		defer {
			client.free()
		}
		return
	}
	if opt.export_pack != '' {
		assets.export_builtin_pack_zip(opt.export_pack) or {
			eprintln('error: ${err}')
			exit(1)
		}
		println('wrote ${opt.export_pack}')
		return
	}
	code := app.run(opt)
	if code != 0 { exit(code) }
}
