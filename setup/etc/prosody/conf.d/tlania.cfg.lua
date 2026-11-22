-- Instalado por tlania-prosody-auth (Prosody 13).
-- Prosody evalúa cada archivo de conf.d empezando en la sección global.

-- mod_auth_tlania vive fuera del directorio de módulos de Prosody específico de la arquitectura.
plugin_paths = { "/usr/share/tlania/prosody/modules" }

VirtualHost "tlania"
	-- Usuarios web de Tlania (acl_user en /var/www/db/acl.db), solo lectura.
	authentication = "tlania"
	-- Se agrega a la lista global modules_enabled solo para este host.
	modules_enabled = { "groups", "websocket" }
	-- Roster compartido escrito por /usr/share/tlania/privileged/prosodygroup.
	groups_file = "/etc/prosody/sharedgroups.txt"
	-- Certificado autofirmado creado por el paquete si no existe ninguno.
	-- Paths = file.prosody_cert / file.prosody_key of the platform layer (tests/packaging_test.sh).
	ssl = {
		certificate = "/etc/ssl/tlania/prosody.crt";
		key = "/etc/ssl/tlania/prosody.key";
	}
