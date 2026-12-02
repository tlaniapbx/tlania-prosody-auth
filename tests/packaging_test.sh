#!/bin/bash
# Tlania PBX
# Open Source IP Telephony and Unified Communications
# https://github.com/tlaniapbx
# Based on Issabel 5
#
# Copyright (C) 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# SPDX-FileCopyrightText: 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
# SPDX-License-Identifier: GPL-2.0-or-later
# shellcheck disable=SC2016,SC2034  # check() evalúa el texto de su condición más tarde, con eval (ahí se leen las variables)
# .deb construido de tlania-prosody-auth: campos de control, contenido, modos,
# conffiles y scripts de mantenedor leídos con dpkg-deb desde el propio paquete (sin analizar el
# spec), además de las comprobaciones estáticas de la configuración de Prosody, el módulo Lua y el ayudante entregados.
# Paquetes: $TLANIA_DEB_DIR (exportado por .github/ci/deb13.sh). Falla, nunca omite, cuando no está definido.
# Requiere: dpkg-dev, shellcheck, lua5.4 (luac5.4), php-cli, ../tlania-config_helpers.
# Usage: bash tests/packaging_test.sh
set -u
top=$(cd "$(dirname "$0")/.." && pwd)
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "PASS: $*"; }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; fi; }
finish() { echo "tests: pass=$pass fail=$fail"; [ "$fail" -eq 0 ]; exit $?; }

# Compilador de Lua 5.4: luac5.4 en Debian/Arch
LUAC=$(command -v luac5.4 || command -v luac || echo luac5.4)
CONF=$top/setup/etc/prosody/conf.d
MODULE=$top/setup/usr/share/tlania/prosody/modules/mod_auth_tlania.lua
HELPER=$top/setup/usr/share/tlania/privileged/prosodygroup

# --- shipped configuration (source tree) ---------------------------------------------------
# las rutas del certificado de los archivos conf.d estáticos son los valores de la capa de plataforma
# (file.prosody_cert, file.prosody_key) del repositorio hermano ../tlania-config_helpers
CFG=${TLANIA_CONFIG_HELPERS:-$top/../tlania-config_helpers}
if [ -f "$CFG/platform/platform.sh" ] && [ -f "$CFG/platform/platform.d/debian13.conf" ]; then
    PCERT=$(. "$CFG/platform/platform.sh"; TLANIA_PLATFORM_FILE=$CFG/platform/platform.d/debian13.conf platform_get file.prosody_cert)
    PKEY=$(. "$CFG/platform/platform.sh"; TLANIA_PLATFORM_FILE=$CFG/platform/platform.d/debian13.conf platform_get file.prosody_key)
    for f in tlania.cfg.lua websocket.cfg.lua; do
        check "conf.d/$f: certificate = file.prosody_cert ($PCERT)" 'grep -qF "certificate = \"$PCERT\";" "$CONF/$f"'
        check "conf.d/$f: key = file.prosody_key ($PKEY)" 'grep -qF "key = \"$PKEY\";" "$CONF/$f"'
        check "conf.d/$f: exactly one certificate and one key" \
            '[ "$(grep -cE "^[[:space:]]*(certificate|key) = " "$CONF/$f")" = 2 ]'
    done
    check "conf.d: no /etc/pki path" '! grep -rq /etc/pki "$CONF"'
else
    bad "the platform layer is not at $CFG/platform (clone tlania-config_helpers next to this repository or set TLANIA_CONFIG_HELPERS)"
fi
check "conf.d: WebSocket HTTPS through https_ssl" 'grep -q "^https_ssl = {" "$CONF/websocket.cfg.lua"'
check "conf.d: no https_certificate (ignored by Prosody 13)" '! grep -q "^https_certificate" "$CONF/websocket.cfg.lua"'
for f in "$CONF"/*.cfg.lua; do
    check "config: Lua syntax ${f#"$top"/}" '"$LUAC" -p "$f"'
done
check "config: tlania host uses mod_auth_tlania" 'grep -Eq "^[[:space:]]*authentication = \"tlania\"" "$CONF/tlania.cfg.lua"'
check "config: plugin_paths points at the arch-independent module dir" \
    'grep -q "plugin_paths = { \"/usr/share/tlania/prosody/modules\" }" "$CONF/tlania.cfg.lua"'
check "config: plugin_paths is set before any VirtualHost (global)" \
    'awk "/^VirtualHost/{exit 1} /^plugin_paths/{found=1} END{exit !found}" "$CONF/tlania.cfg.lua"'
check "config: no external auth" '! grep -Rq external_auth "$CONF"'
check "config: no deprecated cross_domain_websocket option" '! grep -Rq "^[^-]*cross_domain_websocket" "$CONF"'
check "config: no global authentication override" \
    '! awk "/^VirtualHost/{exit 1} /^[[:space:]]*authentication/{found=1} END{exit !found}" "$CONF/tlania.cfg.lua"'
check "module: Lua 5.4 syntax" '"$LUAC" -p "$MODULE"'
check "module: registers an auth provider" 'grep -q "module:provides(\"auth\", provider)" "$MODULE"'
check "module: reads acl.db through the lua-dbi SQLite3 driver" 'grep -q "DBI.Connect(\"SQLite3\"" "$MODULE"'
check "module: no lpty/lpc/os.execute/io.popen" '! grep -Eq "lpty|lpc|os\.execute|io\.popen" "$MODULE"'
check "module: no string-built SQL" '! grep -Eq "\.\.[[:space:]]*username|username[[:space:]]*\.\." "$MODULE"'
check "helper: php -l" 'php -l "$HELPER"'

# --- el paquete construido ---------------------------------------------------------------------
P=tlania-prosody-auth
[ -n "${TLANIA_DEB_DIR:-}" ] || { bad "TLANIA_DEB_DIR names the directory of the built packages"; finish; }
[ -f "$top/debian/changelog" ] || { bad "debian/changelog exists"; finish; }
ver=$(dpkg-parsechangelog -l "$top/debian/changelog" -S Version 2>/dev/null)
deb=$TLANIA_DEB_DIR/${P}_${ver}_all.deb
[ -n "$ver" ] && [ -f "$deb" ] || { bad "built package ${P}_${ver}_all.deb in $TLANIA_DEB_DIR"; finish; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
dpkg-deb -c "$deb" | awk '{ print $1, $2, $6 }' | sed 's| \./| /|; s|/$||' > "$T/list"
dpkg-deb -e "$deb" "$T/ctl"
has()   { awk '{ print $3 }' "$T/list" | grep -qx "$1"; }
mode()  { awk -v p="$1" '$3 == p { print $1 }' "$T/list"; }
field() { dpkg-deb -f "$deb" "$1"; }

# campos de control
check "version continues the RPM line (1.0-8 -> 1.0.9 or later)" 'dpkg --compare-versions "$ver" ge 1.0.9'
check "changelog distribution trixie (lintian-clean; the suite is set by aptly)" \
    '[ "$(dpkg-parsechangelog -l "$top/debian/changelog" -S Distribution)" = trixie ]'
check "source format 3.0 (native)" '[ "$(cat "$top/debian/source/format")" = "3.0 (native)" ]'
check "Rules-Requires-Root: no" 'grep -qx "Rules-Requires-Root: no" "$top/debian/control"'
check "Architecture: all" '[ "$(field Architecture)" = all ]'
check "Section: net" '[ "$(field Section)" = net ]'
dep=$(field Depends)
for p in prosody lua-dbi-sqlite3 php-cli php8.4-cli php8.4-sqlite3 openssl tlania-config-helpers; do
    check "Depends names $p" 'tr "," "\n" <<< "$dep" | grep -qE "^ *$p( |\$)"'
done
check "Depends prosody (>= 13.0)" 'grep -q "prosody (>= 13.0)" <<< "$dep"'
check "Depends tlania-config-helpers (>= 5.0.0.10) (platform layer)" 'grep -q "tlania-config-helpers (>= 5.0.0.10)" <<< "$dep"'
check "no lua-dbi-mysql (mod_auth_tlania reads the SQLite acl.db)" '! grep -q lua-dbi-mysql <<< "$dep"'
check "no perl, ncat or lua-lpty dependency" '! grep -Eq "perl|ncat|lpty" <<< "$dep"'
check "R3: no Provides/Replaces/Breaks/Conflicts" '[ -z "$(for f in Provides Replaces Breaks Conflicts; do field $f; done)" ]'
check "R3: no relation names issabel or elastix" '! { field Depends; field Recommends; field Suggests; } | grep -qiE "issabel|elastix"'

# contenido
for p in /usr/share/tlania/prosody/modules/mod_auth_tlania.lua /usr/share/tlania/privileged/prosodygroup \
         /etc/prosody/conf.d/tlania.cfg.lua /etc/prosody/conf.d/websocket.cfg.lua; do
    check "ships $p" 'has "$p"'
done
check "helper prosodygroup is 0755" '[ "$(mode /usr/share/tlania/privileged/prosodygroup)" = -rwxr-xr-x ]'
check "Lua module and conf.d snippets are 0644" \
    '[ "$(mode /usr/share/tlania/prosody/modules/mod_auth_tlania.lua)$(mode /etc/prosody/conf.d/tlania.cfg.lua)$(mode /etc/prosody/conf.d/websocket.cfg.lua)" = -rw-r--r---rw-r--r---rw-r--r-- ]'
# Prosody se inicia de nuevo cuando termina con error durante el arranque (condición de carrera con resolv.conf)
DROPIN=/usr/lib/systemd/system/prosody.service.d/tlania.conf
check "ships the prosody.service drop-in $DROPIN (0644)" 'has "$DROPIN" && [ "$(mode "$DROPIN")" = -rw-r--r-- ]'
check "drop-in: [Service] Restart=on-failure with a short RestartSec" \
    'f=$top/setup$DROPIN; grep -qx "\[Service\]" "$f" && grep -qx "Restart=on-failure" "$f" &&
     s=$(sed -n "s/^RestartSec=\([0-9]*\)s\{0,1\}\$/\1/p" "$f") && [ -n "$s" ] && [ "$s" -ge 1 ] && [ "$s" -le 10 ]'
check "drop-in: no other directive (the prosody unit stays Debian's)" \
    '[ "$(grep -cvE "^(#|\$|\[Service\]$|Restart=|RestartSec=)" "$top/setup$DROPIN")" = 0 ]'
check "conffiles: exactly the two conf.d snippets" \
    '[ "$(sort "$T/ctl/conffiles")" = "$(printf "/etc/prosody/conf.d/tlania.cfg.lua\n/etc/prosody/conf.d/websocket.cfg.lua")" ]'
check "does not ship prosody.cfg.lua, sharedgroups.txt or a certificate" \
    '! awk "{print \$3}" "$T/list" | grep -Eq "prosody\.cfg\.lua|sharedgroups|\.(crt|key|pem)\$"'
check "no module installer directory (prosody-auth is not a web module)" '! grep -q module_installer "$T/list"'
check "R9: nothing under /usr/local, /tftpboot or /etc/init.d" '! awk "{print \$3}" "$T/list" | grep -qE "^/(usr/local|tftpboot|etc/init\.d)(/|\$)"'
check "no lib64 path" '! grep -q lib64 "$T/list"'
check "every file root:root in the archive (R7)" '! awk "\$2 != \"root/root\"" "$T/list" | grep -q .'
check "no world-writable file" '! awk "\$1 ~ /^-.......w/" "$T/list" | grep -q .'

# scripts de mantenedor
for s in postinst postrm; do
    check "$s exists" '[ -f "$T/ctl/$s" ]'
done
for s in preinst postinst prerm postrm; do
    [ -f "$T/ctl/$s" ] || continue
    check "$s: POSIX sh with set -e" '[ "$(head -n1 "$T/ctl/$s")" = "#!/bin/sh" ] && grep -qx "set -e" "$T/ctl/$s"'
    check "$s: shellcheck -s sh clean" 'shellcheck -s sh "$T/ctl/$s"'
    check "$s: never runs the menu/DB tools (R5)" '! grep -qE "tlania-(menumerge|menuremove|dbprocess)|installer\.php" "$T/ctl/$s"'
    check "$s: no sed and no append on a file of another package (R6)" '! grep -Eq "(^|[[:space:]])sed[[:space:]]|>>[[:space:]]*[^ ]*prosody\.cfg\.lua" "$T/ctl/$s"'
    check "$s: no hand-written systemctl (R8)" '! grep -Eq "(^|[[:space:]])systemctl[[:space:]]" "$T/ctl/$s"'
    check "$s: rejects an unknown argument" 'grep -q "called with unknown argument" "$T/ctl/$s"'
done
check "postinst: handles configure, abort-* and triggered" \
    'grep -q "^    configure)" "$T/ctl/postinst" && grep -q "abort-upgrade|abort-remove|abort-deconfigure|triggered)" "$T/ctl/postinst"'
check "postrm: handles every R4 case" \
    'grep -q "^    purge)" "$T/ctl/postrm" && grep -q "remove)" "$T/ctl/postrm" && grep -q "upgrade|failed-upgrade|abort-install|abort-upgrade|disappear)" "$T/ctl/postrm"'
check "postinst: certificate paths from the platform layer" \
    'grep -q "platform_get file.prosody_cert" "$T/ctl/postinst" && grep -q "platform_get file.prosody_key" "$T/ctl/postinst"'
check "postinst: certificate created only when neither file exists" 'grep -q "if \[ ! -e \"\$crt\" \] && \[ ! -e \"\$key\" \]" "$T/ctl/postinst"'
check "postinst: key created with umask 077" 'grep -q "umask 077" "$T/ctl/postinst"'
check "postinst: key 0640 group prosody" 'grep -q "chmod 0640 \"\$key\"" "$T/ctl/postinst" && grep -q "chgrp prosody" "$T/ctl/postinst"'
check "postinst: no passphrase or secret on the openssl command line" '! grep -Eq "openssl .*-(pass|passout|passin)" "$T/ctl/postinst"'
check "postinst: builds the shared roster with the prosodygroup helper" 'grep -q "/usr/share/tlania/privileged/prosodygroup" "$T/ctl/postinst"'
check "postinst: try-restart of the prosody unit from the platform layer" \
    'grep -q "platform_get unit.prosody" "$T/ctl/postinst" && grep -q "deb-systemd-invoke try-restart" "$T/ctl/postinst"'
check "postrm: try-restart of prosody on remove (literal unit, R4)" 'grep -q "deb-systemd-invoke try-restart prosody.service" "$T/ctl/postrm"'
check "postrm purge: removes the generated certificate, key and roster" \
    'grep -q "/etc/ssl/tlania/prosody.key" "$T/ctl/postrm" && grep -q "/etc/ssl/tlania/prosody.crt" "$T/ctl/postrm" && grep -q "/etc/prosody/sharedgroups.txt" "$T/ctl/postrm"'
check "postrm: no platform layer (it may be gone at purge, R4)" '! grep -q "platform.sh" "$T/ctl/postrm"'
finish
