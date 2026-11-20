-- Instalado por issabel-prosody-auth (Prosody 13).
-- Prosody evalúa cada archivo de conf.d empezando en la sección global.

-- mod_auth_issabel vive fuera del directorio de módulos de Prosody específico de la arquitectura.
plugin_paths = { "/usr/share/issabel/prosody/modules" }

VirtualHost "issabel"
	-- Usuarios web de Issabel (acl_user en /var/www/db/acl.db), solo lectura.
	authentication = "issabel"
	-- Se agrega a la lista global modules_enabled solo para este host.
	modules_enabled = { "groups", "websocket" }
	-- Roster compartido escrito por /usr/share/issabel/privileged/prosodygroup.
	groups_file = "/etc/prosody/sharedgroups.txt"
	-- Certificado autofirmado creado por el paquete si no existe ninguno.
	ssl = {
		certificate = "/etc/pki/prosody/issabel.crt";
		key = "/etc/pki/prosody/issabel.key";
	}
