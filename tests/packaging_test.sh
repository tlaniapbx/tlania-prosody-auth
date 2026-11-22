#!/bin/bash
# Comprobaciones estáticas de empaquetado de tlania-prosody-auth en EL10 (AlmaLinux 10,
# Prosody 13 de EPEL 10, Lua 5.4, PHP 8.5).
# Uso: bash tests/packaging_test.sh   (desde cualquier lugar; termina con 1 ante cualquier FAIL)
set -u

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# Compilador de Lua 5.4: luac5.4 en Debian/Arch, luac simple en EL10 (allí lua es 5.4)
LUAC=$(command -v luac5.4 || command -v luac || echo luac5.4)
SPEC=$REPO/tlania-prosody-auth.spec
CONF=$REPO/setup/etc/prosody/conf.d
MODULE=$REPO/setup/usr/share/tlania/prosody/modules/mod_auth_tlania.lua
HELPER=$REPO/setup/usr/share/tlania/privileged/prosodygroup

fails=0
pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
check() { local d=$1; shift; if "$@" >/dev/null 2>&1; then pass "$d"; else fail "$d"; fi; }
refute() { local d=$1; shift; if "$@" >/dev/null 2>&1; then fail "$d"; else pass "$d"; fi; }

BODY=$(sed '/^%changelog/,$d' "$SPEC")
SCRIPTS=$(sed -n '/^%\(pre\|post\|preun\|postun\)\b/,/^%files/p' "$SPEC")
FILES=$(sed -n '/^%files/,/^%changelog/p' "$SPEC")

# --- spec: dependencias ---
check "spec: requires Prosody 13" grep -Eq '^Requires:[[:space:]]*prosody[[:space:]]*>=[[:space:]]*13' <<<"$BODY"
check "spec: requires lua-dbi" grep -Eq '^Requires:[[:space:]]*lua-dbi' <<<"$BODY"
check "spec: requires php-pdo for the helper" grep -Eq '^Requires:[[:space:]]*php-pdo' <<<"$BODY"
refute "spec: no lua-lpty (not in EL10)" grep -q 'lpty' <<<"$BODY"
refute "spec: no perl modules" grep -Eq '^Requires.*perl' <<<"$BODY"
refute "spec: no nmap-ncat" grep -q 'ncat' <<<"$BODY"
refute "spec: no file requires on /bin or /sbin" grep -Eq '^Requires(\([a-z,]+\))?:[[:space:]]*/(s?bin)/' <<<"$BODY"

# --- spec: arquitectura y rutas ---
check "spec: noarch" grep -Eq '^BuildArch:[[:space:]]*noarch' <<<"$BODY"
refute "spec: no hard-coded /usr/lib64 (noarch)" grep -Eq '/usr/lib64|%\{_libdir\}' <<<"$BODY"
check "spec: module installed in the noarch plugin dir" \
    grep -q '%{_datadir}/tlania/prosody/modules/mod_auth_tlania.lua' <<<"$BODY"
refute "spec: no mod_auth_external" grep -q 'mod_auth_external' <<<"$BODY"

# --- spec: scriptlets ---
refute "spec: no sed edits of prosody.cfg.lua" grep -Eq '(^|[[:space:]])sed[[:space:]]' <<<"$SCRIPTS"
refute "spec: no make in /etc/pki/prosody" grep -Eq '(^|[[:space:]])make[[:space:]]' <<<"$SCRIPTS"
refute "spec: no admin_telnet" grep -q 'admin_telnet' <<<"$BODY"
refute "spec: no service/chkconfig/init.d" grep -Eq '(^|[[:space:]])(service|chkconfig)[[:space:]]|init\.d' <<<"$SCRIPTS"
refute "spec: no backticks or \$( ) in scriptlets" grep -Eq '`|\$\(' <<<"$SCRIPTS"
refute "spec: no /tmp paths" grep -q '/tmp' <<<"$BODY"
refute "spec: no unescaped rpm query tags in scriptlets" grep -Eq '%\{(VERSION|RELEASE|NAME)\}' <<<"$SCRIPTS"
check "spec: conf.d include added only when missing" grep -q '! grep -Eq .*Include' <<<"$SCRIPTS"
check "spec: certificate created only when none exists" \
    grep -Eq 'if \[ ! -e "\$crt" \] && \[ ! -e "\$key" \]' <<<"$SCRIPTS"
check "spec: certificate key created with umask 077" grep -q 'umask 077 && openssl req' <<<"$SCRIPTS"
check "spec: %post restarts prosody with try-restart" grep -q 'systemctl try-restart prosody.service' <<<"$SCRIPTS"
check "spec: %post enables prosody on first install" grep -q 'systemctl enable --now prosody.service' <<<"$SCRIPTS"
# T14.5: the certificate paths of the static conf.d files are the values of the platform layer
# (file.prosody_cert, file.prosody_key) of the sibling checkout ../tlania-config_helpers
CFG=${TLANIA_CONFIG_HELPERS:-$REPO/../tlania-config_helpers}
if [ -f "$CFG/platform/platform.sh" ] && [ -f "$CFG/platform/platform.d/debian13.conf" ]; then
    PCERT=$(. "$CFG/platform/platform.sh"; TLANIA_PLATFORM_FILE=$CFG/platform/platform.d/debian13.conf platform_get file.prosody_cert)
    PKEY=$(. "$CFG/platform/platform.sh"; TLANIA_PLATFORM_FILE=$CFG/platform/platform.d/debian13.conf platform_get file.prosody_key)
    for f in tlania.cfg.lua websocket.cfg.lua; do
        check "conf.d/$f: certificate = file.prosody_cert ($PCERT)" grep -qF "certificate = \"$PCERT\";" "$CONF/$f"
        check "conf.d/$f: key = file.prosody_key ($PKEY)" grep -qF "key = \"$PKEY\";" "$CONF/$f"
        check "conf.d/$f: exactly one certificate and one key" \
            test "$(grep -cE '^[[:space:]]*(certificate|key) = ' "$CONF/$f")" = 2
    done
    refute "conf.d: no /etc/pki path" grep -rq '/etc/pki' "$CONF"
else
    fail "the platform layer is not at $CFG/platform (clone tlania-config_helpers next to this repository or set TLANIA_CONFIG_HELPERS)"
fi
check "conf.d: WebSocket HTTPS through https_ssl" grep -q '^https_ssl = {' "$CONF/websocket.cfg.lua"
refute "conf.d: no https_certificate (ignored by Prosody 13)" grep -q '^https_certificate' "$REPO/setup/etc/prosody/conf.d/websocket.cfg.lua"
check "spec: %post builds the shared roster" grep -q 'privileged/prosodygroup' <<<"$SCRIPTS"

# --- spec: %files ---
check "%files: root-owned by default" grep -Eq '^%defattr\(-, *root, *root' <<<"$FILES"
check "%files: conf.d snippets are noreplace config" \
    grep -Eq '^%config\(noreplace\) %\{_sysconfdir\}/prosody/conf.d/tlania.cfg.lua' <<<"$FILES"
check "%files: generated roster is %ghost" grep -Eq '^%ghost .*sharedgroups.txt' <<<"$FILES"
refute "%files: no globs" grep -Eq '\*' <<<"$FILES"
refute "%files: does not own /etc/prosody or /etc/pki/prosody" \
    grep -Eq '^(%dir )?(%\{_sysconfdir\}|/etc)/(pki/)?prosody/?$' <<<"$FILES"
check "%changelog: has an entry for this release" \
    grep -Eq "^\* .* - $(sed -n 's/^Version:[[:space:]]*//p' "$SPEC")-$(sed -n 's/^Release:[[:space:]]*//p' "$SPEC")\$" "$SPEC"
# D5: the package continues the version line of its old name, which it obsoletes below
# this Version-Release and provides (a dnf upgrade replaces the old package).
VR="$(sed -n 's/^Version:[[:space:]]*//p' "$SPEC")-$(sed -n 's/^Release:[[:space:]]*//p' "$SPEC")"
SUFFIX=$(sed -n 's/^Name:[[:space:]]*tlania-//p' "$SPEC")
OLDNAME=$(sed -n "s/^Obsoletes:[[:space:]]*\([a-z]*-$SUFFIX\)[[:space:]]*<[[:space:]]*$VR\$/\1/p" "$SPEC")
check "spec: Obsoletes <old>-$SUFFIX < $VR" test -n "$OLDNAME" -a "$OLDNAME" != "tlania-$SUFFIX"
check "spec: Provides $OLDNAME = %{version}-%{release}" grep -qx "Provides: $OLDNAME = %{version}-%{release}" "$SPEC"

# --- fragmentos de configuración ---
for f in "$CONF"/*.cfg.lua; do
    check "config: Lua syntax ${f#"$REPO"/}" "$LUAC" -p "$f"
done
check "config: tlania host uses mod_auth_tlania" grep -Eq '^[[:space:]]*authentication = "tlania"' "$CONF/tlania.cfg.lua"
check "config: plugin_paths points at the noarch module dir" \
    grep -q 'plugin_paths = { "/usr/share/tlania/prosody/modules" }' "$CONF/tlania.cfg.lua"
check "config: plugin_paths is set before any VirtualHost (global)" \
    awk '/^VirtualHost/{exit 1} /^plugin_paths/{found=1} END{exit !found}' "$CONF/tlania.cfg.lua"
refute "config: no external auth" grep -Rq 'external_auth' "$CONF"
refute "config: no deprecated cross_domain_websocket option" grep -Rq '^[^-]*cross_domain_websocket' "$CONF"
refute "config: no global authentication override" \
    awk '/^VirtualHost/{exit 1} /^[[:space:]]*authentication/{found=1} END{exit !found}' "$CONF/tlania.cfg.lua"

# --- módulo Lua ---
check "module: Lua 5.4 syntax" "$LUAC" -p "$MODULE"
check "module: registers an auth provider" grep -q 'module:provides("auth", provider)' "$MODULE"
refute "module: no lpty/lpc/os.execute/io.popen" grep -Eq 'lpty|lpc|os\.execute|io\.popen' "$MODULE"
refute "module: no string-built SQL" grep -Eq '\.\.[[:space:]]*username|username[[:space:]]*\.\.' "$MODULE"

# --- helper ---
check "helper: php -l" php -l "$HELPER"

if [ "$fails" -eq 0 ]; then echo "ALL PASS"; else echo "$fails FAILED"; fi
[ "$fails" -eq 0 ]
