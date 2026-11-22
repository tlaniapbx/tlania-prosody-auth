```
  ___               _          _ 
 |_ _|___ ___  __ _| |__   ___| |
  | |/ __/ __|/ _` | '_ \ / _ \ |
  | |\__ \__ \ (_| | |_) |  __/ |
 |___|___/___/\__,_|_.__/ \___|_|
```

Tlania es una distribución y una interfaz gráfica de código abierto para sistemas de comunicaciones unificadas, basada en [Issabel](https://www.issabel.org/ "Sitio de Issabel").

Usa como núcleo el software de PBX de código abierto [Asterisk©](http://www.asterisk.org/ "Página de Asterisk").

Prosody-auth
----

Autenticación y lista de contactos compartida de Tlania para el servidor XMPP Prosody: los
usuarios web de Tlania inician sesión en el dominio XMPP `tlania` con su misma clave y se ven
entre sí en el grupo compartido `Tlania`.

Modernización (rama `modernization`)
----

Este fork porta el paquete a **AlmaLinux 10 + Prosody 13 (EPEL 10) + Lua 5.4 + PHP 8.5**,
junto con los forks `framework`, `firstboot`, `config_helpers`, `tlaniaPBX`, `pbx` y `system`.

- **Autenticación:** el nuevo módulo `mod_auth_tlania` (API de Prosody 13) reemplaza a
  `mod_auth_external` y al script Perl, que necesitaban `lua-lpty` (no existe en EL10). Lee
  `acl_user` de `/var/www/db/acl.db` en modo solo lectura con `lua-dbi` (SQLite3) y consultas
  preparadas y verifica `password_hash` (PBKDF2-HMAC-SHA256 con sal,
  `pbkdf2_sha256$iteraciones$sal$hex`, entre 10000 y 10000000 iteraciones); si el usuario
  todavía no lo tiene, compara el MD5 heredado (`md5_password`), que el framework reemplaza en
  el siguiente ingreso web. Compara en tiempo constante y nunca acepta un hash guardado como
  clave. Las claves con `:` funcionan. Las
  cuentas y claves se administran solo desde la interfaz web.
- **Configuración:** `conf.d/tlania.cfg.lua` define el host `tlania` (autenticación, grupos,
  websocket y certificado) y agrega `/usr/share/tlania/prosody/modules` a `plugin_paths`, por
  lo que el paquete sigue siendo `noarch`. Ya no se edita `prosody.cfg.lua` con `sed`; solo se
  agrega `Include "conf.d/*.cfg.lua"` si falta. `websocket.cfg.lua` publica HTTPS en el puerto
  5281 con `/etc/asterisk/keys/asterisk.pem`.
- **Grupo compartido:** el helper privilegiado `prosodygroup` (lo llama el framework con
  `tlania-helper prosodygroup` al crear o borrar usuarios) no acepta argumentos, reescribe
  `/etc/prosody/sharedgroups.txt` de forma atómica solo con nombres válidos y recarga
  `mod_groups` con `prosodyctl shell module reload groups tlania` (sin `mod_admin_telnet` ni
  `nc`); si falla, reinicia Prosody con `systemctl try-restart`.
- **Certificado:** si no existen `/etc/ssl/tlania/prosody.crt` ni `.key` (rutas de la capa de
  plataforma), el script de instalación del paquete crea uno autofirmado con `openssl`; nunca sobrescribe uno existente.
- **Dependencias:** `prosody >= 13.0`, `lua-dbi`, `php-cli`, `php-pdo`; sin Perl, `nmap-ncat`
  ni `lua-lpty`.

**Pruebas:** `lua5.4 tests/mod_auth_tlania_test.lua`, `php tests/prosodygroup_test.php` y
`bash tests/packaging_test.sh`.


License
----

GPLv2 or Later

>This program is free software; you can redistribute it and/or
>modify it under the terms of the GNU General Public License
>as published by the Free Software Foundation; either version 2
>of the License, or (at your option) any later version.

>This program is distributed in the hope that it will be useful,
>but WITHOUT ANY WARRANTY; without even the implied warranty of
>MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
>GNU General Public License for more details.

>You should have received a copy of the GNU General Public License
>along with this program; if not, write to the Free Software
>Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.

Créditos y licencia
----

Tlania está basada en [Issabel](https://www.issabel.org/) y es software de código abierto. Este repositorio conserva las licencias y los avisos de copyright del software original (ver la etiqueta `License` del paquete y las cabeceras de cada archivo).

La modernización de esta versión (AlmaLinux 10, PHP 8.5, Asterisk 24 y MariaDB 11.8) fue realizada por **Evert Daniel Romero Garrido** ([taniapbx@gmail.com](mailto:taniapbx@gmail.com)).
