%define modname prosody-auth

Summary: Issabel authentication and shared roster for the Prosody XMPP server
Name: issabel-prosody-auth
Version: 1.0
Release: 7
License: GPL-3.0-or-later
Source0: issabel-%{modname}-%{version}.tar.gz
Group: System/Administration
Vendor: Issabel Foundation
BuildArch: noarch

AutoReqProv: no

Requires: prosody >= 13.0
# mod_auth_issabel lee acl.db mediante lua-dbi (driver SQLite3).
Requires: lua-dbi
# helper privilegiado prosodygroup (PDO SQLite, proc_open).
Requires: php-cli
Requires: php-pdo
Requires(post): prosody
Requires(post): php-cli
Requires(post): php-pdo
Requires(post): openssl
Requires(post): systemd
Requires(postun): systemd

%description
Authenticates Prosody (XMPP) users of the "issabel" virtual host against the
Issabel web users (acl.db) and publishes them as a shared roster group.

%prep
%setup -c -q

%build

%install
rm -rf %{buildroot}
cd issabel-%{modname}-%{version}
install -D -m 0644 setup/usr/share/issabel/prosody/modules/mod_auth_issabel.lua \
    %{buildroot}%{_datadir}/issabel/prosody/modules/mod_auth_issabel.lua
install -D -m 0755 setup/usr/share/issabel/privileged/prosodygroup \
    %{buildroot}%{_datadir}/issabel/privileged/prosodygroup
install -D -m 0644 setup/etc/prosody/conf.d/issabel.cfg.lua \
    %{buildroot}%{_sysconfdir}/prosody/conf.d/issabel.cfg.lua
install -D -m 0644 setup/etc/prosody/conf.d/websocket.cfg.lua \
    %{buildroot}%{_sysconfdir}/prosody/conf.d/websocket.cfg.lua
touch %{buildroot}%{_sysconfdir}/prosody/sharedgroups.txt

%post
# La configuración de distro de Prosody normalmente ya incluye conf.d; agregar el include
# solo cuando falta (idempotente, sin otra edición de prosody.cfg.lua).
cfg=%{_sysconfdir}/prosody/prosody.cfg.lua
if [ -f "$cfg" ] && ! grep -Eq '^[[:space:]]*Include[[:space:]]*\(?[[:space:]]*["'"'"'](%{_sysconfdir}/prosody/)?conf\.d/\*\.cfg\.lua' "$cfg"; then
    printf '\n-- Added by issabel-prosody-auth\nInclude "conf.d/*.cfg.lua"\n' >> "$cfg"
fi

# Certificado autofirmado para el host "issabel"; nunca sobrescribir uno.
crt=%{_sysconfdir}/pki/prosody/issabel.crt
key=%{_sysconfdir}/pki/prosody/issabel.key
if [ ! -e "$crt" ] && [ ! -e "$key" ]; then
    mkdir -p %{_sysconfdir}/pki/prosody
    if ( umask 077 && openssl req -x509 -newkey rsa:3072 -nodes -days 3650 \
            -subj "/CN=issabel" -addext "subjectAltName=DNS:issabel" \
            -keyout "$key" -out "$crt" ) >/dev/null 2>&1; then
        chgrp prosody "$crt" "$key"
        chmod 0640 "$key"
        chmod 0644 "$crt"
    else
        rm -f "$crt" "$key"
        echo "issabel-prosody-auth: could not create $crt" >&2
    fi
fi

# Roster compartido desde los usuarios de Issabel (conserva un archivo existente si acl.db
# no se puede leer), luego reiniciar Prosody para cargar plugin_paths y el host.
%{_datadir}/issabel/privileged/prosodygroup || :
if [ ! -e %{_sysconfdir}/prosody/sharedgroups.txt ]; then
    printf '[Issabel]\n' > %{_sysconfdir}/prosody/sharedgroups.txt
    chgrp prosody %{_sysconfdir}/prosody/sharedgroups.txt
    chmod 0640 %{_sysconfdir}/prosody/sharedgroups.txt
fi
if [ $1 -eq 1 ]; then
    # Primera instalación: Prosody no se habilita por su propio paquete; XMPP es parte
    # de Issabel, así que habilitarlo (e iniciarlo cuando systemd está en ejecución).
    if [ -d /run/systemd/system ]; then
        systemctl enable --now prosody.service >/dev/null 2>&1 || :
    else
        systemctl enable prosody.service >/dev/null 2>&1 || :
    fi
fi
systemctl try-restart prosody.service >/dev/null 2>&1 || :

%postun
systemctl try-restart prosody.service >/dev/null 2>&1 || :

%files
%defattr(-, root, root, -)
%dir %{_datadir}/issabel/prosody
%dir %{_datadir}/issabel/prosody/modules
%{_datadir}/issabel/prosody/modules/mod_auth_issabel.lua
%{_datadir}/issabel/privileged/prosodygroup
%config(noreplace) %{_sysconfdir}/prosody/conf.d/issabel.cfg.lua
%config(noreplace) %{_sysconfdir}/prosody/conf.d/websocket.cfg.lua
%ghost %attr(0640, root, prosody) %{_sysconfdir}/prosody/sharedgroups.txt

%changelog
* Sat Nov 21 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 1.0-7
- Packager line removed (it pointed to info@issabel.org).
- License tag in SPDX form (GPL-3.0-or-later), matching the license texts and source headers (license text file added).

* Wed Nov 18 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 1.0-6
- mod_auth_issabel verifies acl_user.password_hash
  (pbkdf2_sha256$iterations$salt$hex, PBKDF2-HMAC-SHA256, 10000 to
  10000000 iterations, constant-time compare); when it is set the MD5 is
  ignored. Users without it still log in with the legacy md5_password, and
  an acl.db without the column is read with the MD5-only query.

* Mon Nov 16 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 1.0-5
- Enable prosody.service on first install; WebSocket HTTPS uses the
  package's issabel.crt/key through https_ssl (Prosody 13 ignored
  https_certificate); group reload checks prosodyctl output (exit 0 on
  zero hosts); logins matched case-insensitively, ambiguous ones refused.

* Mon Nov 16 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 1.0-4
- Port to AlmaLinux 10 with Prosody 13 and Lua 5.4: new mod_auth_issabel
  (lua-dbi, read-only acl.db, prepared statements, MD5 of the password
  compared in constant time, no pass-the-hash) replaces mod_auth_external
  and the Perl helper; configuration only for the "issabel" host with
  plugin_paths in /usr/share (noarch); prosodygroup rewrites the shared
  roster atomically and reloads it with prosodyctl shell (no
  mod_admin_telnet, no nc); self-signed certificate with openssl, never
  overwritten; no sed edits of prosody.cfg.lua beyond an idempotent
  conf.d include; drops perl, nmap-ncat and lua requirements.
