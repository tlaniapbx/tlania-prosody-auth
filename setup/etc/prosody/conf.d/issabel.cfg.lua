-- Installed by issabel-prosody-auth (Prosody 13).
-- Prosody evaluates every conf.d file starting in the global section.

-- mod_auth_issabel lives outside the arch-specific Prosody module dir.
plugin_paths = { "/usr/share/issabel/prosody/modules" }

VirtualHost "issabel"
	-- Issabel web users (acl_user in /var/www/db/acl.db), read-only.
	authentication = "issabel"
	-- Added to the global modules_enabled list for this host only.
	modules_enabled = { "groups", "websocket" }
	-- Shared roster written by /usr/share/issabel/privileged/prosodygroup.
	groups_file = "/etc/prosody/sharedgroups.txt"
	-- Self-signed certificate created by the package if none exists.
	ssl = {
		certificate = "/etc/pki/prosody/issabel.crt";
		key = "/etc/pki/prosody/issabel.key";
	}
