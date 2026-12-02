<?php
/*
 * Tlania PBX
 * Open Source IP Telephony and Unified Communications
 * https://github.com/tlaniapbx
 * Based on Issabel 5
 *
 * Copyright (C) 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * SPDX-FileCopyrightText: 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
/*
 * Pruebas del helper privilegiado prosodygroup (no necesita root ni Prosody).
 * Uso: php tests/prosodygroup_test.php   (termina con 1 ante cualquier FAIL)
 */

define('PROSODYGROUP_NO_MAIN', TRUE);
$done = FALSE;
register_shutdown_function(function () {
    if (!$GLOBALS['done']) {
        echo "FAIL: the helper exited while being loaded (no PROSODYGROUP_NO_MAIN guard)\n";
        exit(1);
    }
});
$helper = __DIR__.'/../setup/usr/share/tlania/privileged/prosodygroup';
ob_start();                 // descartar la línea shebang del script incluido
require $helper;
ob_end_clean();

$fails = 0;
function check($desc, $cond)
{
    global $fails;
    echo ($cond ? 'PASS: ' : 'FAIL: ').$desc."\n";
    if (!$cond) $fails++;
}

$scratch = sys_get_temp_dir().'/prosodygroup_test.'.getmypid();
mkdir($scratch, 0700);

// --- la unidad que maneja el ayudante es la unidad de plataforma de Prosody (unit.prosody del
// repositorio hermano ../tlania-config_helpers): prosody.service en Debian 13 igual que en EL ---
$cfg = getenv('TLANIA_CONFIG_HELPERS') ?: dirname(__DIR__, 2).'/tlania-config_helpers';
if (is_file("$cfg/platform/TlaniaPlatform.class.php") && is_file("$cfg/platform/platform.d/debian13.conf")) {
    require_once "$cfg/platform/TlaniaPlatform.class.php";
    $GLOBALS['TLANIA_PLATFORM_FILE'] = "$cfg/platform/platform.d/debian13.conf";
    $unit = TlaniaPlatform::unit('prosody');
    unset($GLOBALS['TLANIA_PLATFORM_FILE']);
    $src = file_get_contents($helper);
    check("the helper drives the platform unit ($unit)", $unit === 'prosody.service'
        && substr_count($src, "'$unit'") === 2 && !preg_match("/'[A-Za-z0-9_.@-]+\\.service'/", str_replace("'$unit'", '', $src)));
} else {
    check("the platform layer is at $cfg (clone tlania-config_helpers next to this repository)", FALSE);
}

// --- lista de permitidos de nombres de usuario (igual que mod_auth_tlania) ---
foreach (array('admin', 'john.doe', 'user_1', 'a-b', str_repeat('a', 64)) as $ok) {
    check("valid user name '$ok'", prosody_valid_user($ok));
}
foreach (array('', 'bad name', "evil\n[Group]", '-x', '../x', 'a@b', "a'b", str_repeat('a', 65), "admin\n") as $bad) {
    check('invalid user name '.json_encode($bad), !prosody_valid_user($bad));
}

// --- lectura de acl.db ---
$dbPath = "$scratch/acl.db";
$db = new PDO('sqlite:'.$dbPath);
$db->exec('CREATE TABLE acl_user (id INTEGER PRIMARY KEY, name TEXT, md5_password TEXT)');
$ins = $db->prepare('INSERT INTO acl_user (name, md5_password) VALUES (?, ?)');
foreach (array('admin', "evil\n[Other]", 'john.doe', 'bad name', 'admin') as $n) $ins->execute(array($n, 'x'));
$db = NULL;
$before = md5_file($dbPath);
check('read_users returns valid, unique names in id order',
    prosody_read_users($dbPath) === array('admin', 'john.doe'));
check('read_users does not modify acl.db', md5_file($dbPath) === $before);
check('read_users: missing database means no users', prosody_read_users("$scratch/missing.db") === array());
file_put_contents("$scratch/broken.db", 'not a database');
check('read_users: unreadable database is an error (NULL)', @prosody_read_users("$scratch/broken.db") === NULL);

// --- archivo de grupos ---
check('build_groups writes the [Tlania] group with user@tlania lines',
    prosody_build_groups(array('admin', 'john.doe')) === "[Tlania]\nadmin@tlania\njohn.doe@tlania\n");
check('build_groups never writes an invalid name',
    prosody_build_groups(array("x\n[Other]")) === "[Tlania]\n");

$target = "$scratch/sharedgroups.txt";
file_put_contents($target, "old\n");
check('write_atomic replaces the file', prosody_write_atomic($target, "[Tlania]\n") === TRUE
    && file_get_contents($target) === "[Tlania]\n");
check('write_atomic sets mode 0640', (fileperms($target) & 0777) === 0640);
check('write_atomic leaves no temporary file', count(glob("$scratch/.sharedgroups.*")) === 0);
check('write_atomic refuses a missing directory (no system temp fallback)',
    @prosody_write_atomic("$scratch/nodir/sharedgroups.txt", 'x') === FALSE);

// --- recarga mediante prosodyctl shell (arreglos argv, sin shell) ---
function fake_runner(array $codes)
{
    $GLOBALS['calls'] = array();
    return function (array $argv, $capture = FALSE) use (&$codes) {
        $GLOBALS['calls'][] = $argv;
        $c = array_shift($codes);
        return $capture ? (is_array($c) ? $c : array($c, '')) : $c;
    };
}
$run = fake_runner(array(3));
check('reload: prosody not running -> nothing else is run', prosody_reload_groups($run) === TRUE
    && $GLOBALS['calls'] === array(array('/usr/bin/systemctl', '--quiet', 'is-active', 'prosody.service')));
$run = fake_runner(array(0, array(0, "Reloaded on tlania\n")));
check('reload: prosodyctl shell module reload groups tlania', prosody_reload_groups($run) === TRUE
    && $GLOBALS['calls'][1] === array('/usr/bin/prosodyctl', 'shell', 'module', 'reload', 'groups', 'tlania')
    && count($GLOBALS['calls']) === 2);
$run = fake_runner(array(0, array(1, ''), 0));
check('reload: shell failure falls back to systemctl try-restart', @prosody_reload_groups($run) === TRUE
    && $GLOBALS['calls'][2] === array('/usr/bin/systemctl', 'try-restart', 'prosody.service'));
// ejecución real: prosodyctl shell sale con 0 pero imprime "Module reloaded on 0 hosts"
$run = fake_runner(array(0, array(0, "Module reloaded on 0 hosts\n"), 0));
check('reload: exit 0 with "reloaded on 0 hosts" falls back to try-restart', @prosody_reload_groups($run) === TRUE
    && count($GLOBALS['calls']) === 3
    && $GLOBALS['calls'][2] === array('/usr/bin/systemctl', 'try-restart', 'prosody.service'));

// --- Prosody (usuario prosody) lee acl.db, que el framework y tlania-import mantienen en
// 0640 asterisk:asterisk: el ayudante da al archivo el grupo prosody ---
check('acl access: the function exists', function_exists('prosody_grant_acl_read'));
if (function_exists('prosody_grant_acl_read')) {
    $GLOBALS['grp'] = array();
    $chgrp = function ($p, $g) { $GLOBALS['grp'][] = array($p, $g); return TRUE; };
    $acl = "$scratch/acl.db";
    file_put_contents($acl, 'x'); chmod($acl, 0640);
    // el grupo indicado debe existir en el equipo de pruebas: aquí root hace las veces de prosody
    check('acl access: a regular file gets the given group (lchgrp, never through a link)',
        prosody_grant_acl_read($acl, 'root', $chgrp) === TRUE && $GLOBALS['grp'] === array(array($acl, 'root')));
    check('acl access: prosody is the default group and lchgrp the default call',
        preg_match('/function prosody_grant_acl_read\\(\\$dbPath, \\$group = .prosody., \\$chgrp = .lchgrp.\\)/', file_get_contents($helper)) === 1);
    $GLOBALS['grp'] = array();
    $mine = posix_getgrgid(filegroup($acl));
    check('acl access: a file already in the group is left alone',
        prosody_grant_acl_read($acl, $mine['name'], $chgrp) === TRUE && $GLOBALS['grp'] === array());
    $GLOBALS['grp'] = array();
    symlink("$scratch/elsewhere", "$scratch/link.db");
    check('acl access: a symbolic link is refused, nothing changed',
        @prosody_grant_acl_read("$scratch/link.db", 'prosody', $chgrp) === FALSE && $GLOBALS['grp'] === array());
    check('acl access: no acl.db yet: nothing to do',
        prosody_grant_acl_read("$scratch/none.db", 'prosody', $chgrp) === TRUE && $GLOBALS['grp'] === array());
    chmod($acl, 0600);
    check('acl access: a file without group read (stricter mode of the administrator) is reported, mode kept',
        @prosody_grant_acl_read($acl, 'root', $chgrp) === FALSE && (fileperms($acl) & 0777) === 0600);
    check('acl access: an unknown group is refused', @prosody_grant_acl_read($acl, 'no-such-group-x', $chgrp) === FALSE);
}
$src0 = file_get_contents($helper);
check('main grants Prosody read access to acl.db before the roster is rebuilt',
    preg_match('/function prosody_main.*prosody_grant_acl_read\(PROSODY_ACL_DB\).*prosody_read_users/s', $src0) === 1);

// --- main y verificaciones de fuentes ---
check('main rejects any argument', @prosody_main(array('prosodygroup', '; id')) === 1);
$src = file_get_contents($helper);
check('helper: no shell execution functions or backticks',
    !preg_match('/(^|[^a-zA-Z_>:])(exec|system|passthru|shell_exec|popen)\s*\(|`/', $src));
check('helper: no telnet port / nc', strpos($src, '5582') === FALSE && !preg_match('/\bnc\b/', $src));
check('helper: acl.db opened read-only', strpos($src, 'Pdo\\Sqlite::OPEN_READONLY') !== FALSE && strpos($src, 'PDO::SQLITE_OPEN_READONLY') !== FALSE);
check('helper: no /tmp paths', strpos($src, '/tmp') === FALSE);
$out = array();
exec('php -l '.escapeshellarg($helper).' 2>&1', $out, $ret);
check('helper: php -l', $ret === 0);

array_map('unlink', glob("$scratch/*"));
rmdir($scratch);

$done = TRUE;
echo $fails === 0 ? "ALL PASS\n" : "$fails FAILED\n";
exit($fails === 0 ? 0 : 1);
