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
# shellcheck disable=SC2016  # check() evalúa el texto de su condición más tarde, con eval
# Estado instalado y ciclo de vida de dpkg del paquete tlania-prosody-auth construido
# (incluida la llave TLS). Se ejecuta como root sobre el paquete que .github/ci/deb13.sh instaló y
# lo deja instalado: modos del certificado, la llave y el roster generados; prosody.cfg.lua
# idéntico byte por byte; la llave nunca se regenera al reinstalar o actualizar ni cuando solo existe un archivo del
# par; un enlace simbólico plantado como /var/www/db/acl.db se rechaza; remove conserva la llave y
# el roster; purge los elimina junto con los conffiles; una instalación nueva crea un par nuevo.
# Paquetes: $TLANIA_DEB_DIR. Falla, nunca omite, cuando no está definido o no se es root.
set -u
top=$(cd "$(dirname "$0")/.." && pwd)
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "PASS: $*"; }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; return 1; fi; }
finish() { echo "tests: pass=$pass fail=$fail"; [ "$fail" -eq 0 ]; exit $?; }

P=tlania-prosody-auth
[ "$(id -u)" = 0 ] || { bad "runs as root (listed in .github/ci/asroot)"; finish; }
[ -n "${TLANIA_DEB_DIR:-}" ] || { bad "TLANIA_DEB_DIR names the directory of the built packages"; finish; }
ver=$(dpkg-parsechangelog -l "$top/debian/changelog" -S Version 2>/dev/null)
deb=$TLANIA_DEB_DIR/${P}_${ver}_all.deb
[ -f "$deb" ] || { bad "built package ${P}_${ver}_all.deb in $TLANIA_DEB_DIR"; finish; }
command -v sqlite3 >/dev/null || { bad "sqlite3 available (.github/ci/deps)"; finish; }

CRT=/etc/ssl/tlania/prosody.crt
KEY=/etc/ssl/tlania/prosody.key
ROSTER=/etc/prosody/sharedgroups.txt
CFG=/etc/prosody/prosody.cfg.lua
ACL=/var/www/db/acl.db
T=$(mktemp -d)
made_db_dir=
[ -d /var/www/db ] || { mkdir -p /var/www/db; made_db_dir=1; }
[ -e "$ACL" ] && cp -a "$ACL" "$T/acl.db.orig"
cleanup() {
    rm -f "$ACL"
    [ -e "$T/acl.db.orig" ] && cp -a "$T/acl.db.orig" "$ACL"
    [ -n "$made_db_dir" ] && rm -rf /var/www/db
    rm -rf "$T" /tmp/w6-prosody-secret.db
}
trap cleanup EXIT

st()     { stat -c '%U:%G %a' "$1" 2>/dev/null; }
sum()    { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
status() { dpkg-query -W -f='${db:Status-Status}' "$P" 2>/dev/null; }
acl_db() { # <archivo> <usuario>...: un acl.db con las columnas acl_user que lee prosodygroup
    local f=$1; shift
    rm -f "$f"; sqlite3 "$f" "CREATE TABLE acl_user (id INTEGER PRIMARY KEY, name TEXT, md5_password TEXT);"
    for u in "$@"; do sqlite3 "$f" "INSERT INTO acl_user (name, md5_password) VALUES ('$u', '');"; done
}
cfg_md5=$(dpkg-query -W -f='${Conffiles}\n' prosody | awk -v f="$CFG" '$1 == f { print $2 }')

# --- estado instalado -----------------------------------------------------------------------
check "package installed" '[ "$(status)" = installed ]'
check "certificate created root:prosody 0644" '[ "$(st "$CRT")" = "root:prosody 644" ]'
check "key created root:prosody 0640 (never world-readable)" '[ "$(st "$KEY")" = "root:prosody 640" ]'
check "key and certificate are a pair" \
    '[ "$(openssl x509 -noout -pubkey -in "$CRT" | sha256sum)" = "$(openssl pkey -pubout -in "$KEY" | sha256sum)" ]'
check "certificate for CN tlania" 'openssl x509 -noout -subject -in "$CRT" | grep -q "CN *= *tlania"'
check "shared roster root:prosody 0640" '[ "$(st "$ROSTER")" = "root:prosody 640" ]'
check "shared roster starts with the [Tlania] group" '[ "$(head -n1 "$ROSTER")" = "[Tlania]" ]'
check "R6: prosody.cfg.lua byte-identical to the file of the prosody package" '[ -n "$cfg_md5" ] && [ "$(md5sum < "$CFG" | cut -d" " -f1)" = "$cfg_md5" ]'
check "stock prosody.cfg.lua includes conf.d/*.cfg.lua (no append needed)" 'grep -q "^Include \"conf.d/\*.cfg.lua\"" "$CFG"'
check "conf.d snippets are conffiles of the package" \
    '[ "$(dpkg-query -W -f="\${Conffiles}\n" "$P" | awk "NF {print \$1}" | sort | xargs)" = "/etc/prosody/conf.d/tlania.cfg.lua /etc/prosody/conf.d/websocket.cfg.lua" ]'

# --- configurar de nuevo: roster desde acl.db, llave conservada ----------------------------------------
key_sum=$(sum "$KEY"); crt_sum=$(sum "$CRT")
acl_db "$ACL" alice "bad name" bob
dpkg -i "$deb" > "$T/reinstall.log" 2>&1
check "reinstall (configure with the old version) succeeds" '[ "$(status)" = installed ]'
check "key not regenerated on reinstall/upgrade" '[ "$(sum "$KEY")" = "$key_sum" ] && [ "$(sum "$CRT")" = "$crt_sum" ]'
check "roster lists the valid acl.db users only" '[ "$(cat "$ROSTER")" = "$(printf "[Tlania]\nalice@tlania\nbob@tlania")" ]'
check "roster still root:prosody 0640 after the helper rewrote it" '[ "$(st "$ROSTER")" = "root:prosody 640" ]'

# regla de seguridad como root: un enlace plantado en /var/www/db, propiedad de asterisk, no se abre como root
acl_db /tmp/w6-prosody-secret.db leaked
rm -f "$ACL"; ln -s /tmp/w6-prosody-secret.db "$ACL"
dpkg -i "$deb" > "$T/link.log" 2>&1
check "configure succeeds with a symbolic link as acl.db" '[ "$(status)" = installed ]'
check "acl.db symbolic link refused (no user of the link target in the roster)" '! grep -q leaked "$ROSTER" && grep -q "symbolic link" "$T/link.log"'
rm -f "$ACL"

# solo existe un archivo del par: no se crea ni se sobrescribe nada
mv "$CRT" "$T/crt"
dpkg -i "$deb" > "$T/half.log" 2>&1
check "only the key present: no certificate created, key untouched" '[ ! -e "$CRT" ] && [ "$(sum "$KEY")" = "$key_sum" ]'
mv "$T/crt" "$CRT"

# --- remove conserva los archivos generados -------------------------------------------------------
dpkg -r "$P" > "$T/remove.log" 2>&1
check "remove: package config-files" '[ "$(status)" = config-files ]'
check "remove: key and certificate kept" '[ "$(sum "$KEY")" = "$key_sum" ] && [ "$(sum "$CRT")" = "$crt_sum" ]'
check "remove: shared roster kept" '[ -f "$ROSTER" ]'
check "remove: conf.d snippets kept (conffiles)" '[ -f /etc/prosody/conf.d/tlania.cfg.lua ]'
check "remove: module and helper gone" '[ ! -e /usr/share/tlania/prosody/modules/mod_auth_tlania.lua ] && [ ! -e /usr/share/tlania/privileged/prosodygroup ]'
dpkg -i "$deb" > "$T/again.log" 2>&1
check "reinstall after remove keeps the key" '[ "$(status)" = installed ] && [ "$(sum "$KEY")" = "$key_sum" ]'

# --- purge elimina lo que el paquete generó ------------------------------------------------
dpkg --purge "$P" > "$T/purge.log" 2>&1
rc=$?
check "purge exits 0 and the package is gone" '[ "$rc" = 0 ] && [ -z "$(status)" ]'
check "purge: key and certificate deleted" '[ ! -e "$KEY" ] && [ ! -e "$CRT" ]'
check "purge: shared roster deleted" '[ ! -e "$ROSTER" ]'
check "purge: conf.d snippets deleted" '[ ! -e /etc/prosody/conf.d/tlania.cfg.lua ] && [ ! -e /etc/prosody/conf.d/websocket.cfg.lua ]'
check "purge: prosody.cfg.lua untouched" '[ "$(md5sum < "$CFG" | cut -d" " -f1)" = "$cfg_md5" ]'

# --- fresh install: a new pair, left installed ---------------------------------------------
dpkg -i "$deb" > "$T/fresh.log" 2>&1
check "fresh install after purge" '[ "$(status)" = installed ]'
check "fresh install: a new key 0640 root:prosody" '[ "$(st "$KEY")" = "root:prosody 640" ] && [ "$(sum "$KEY")" != "$key_sum" ]'
finish
