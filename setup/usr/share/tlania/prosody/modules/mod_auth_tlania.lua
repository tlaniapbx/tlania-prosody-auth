-- Tlania PBX
-- Open Source IP Telephony and Unified Communications
-- https://github.com/tlaniapbx
-- Based on Issabel 5
--
-- Copyright (C) 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
--
-- This program is free software; you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation; either version 2 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- SPDX-FileCopyrightText: 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
-- SPDX-License-Identifier: GPL-2.0-or-later
-- mod_auth_tlania: proveedor de autenticación de Prosody 13 para Tlania.
--
-- Los usuarios y contraseñas son los usuarios web de Tlania (tabla acl_user en
-- /var/www/db/acl.db). La base de datos se abre en solo lectura mediante lua-dbi
-- (controlador SQLite3) con sentencias preparadas; las cuentas y contraseñas se
-- administran en la interfaz web de Tlania, nunca desde XMPP.
--
-- El framework almacena password_hash =
--   pbkdf2_sha256$<iterations>$<salt>$<derived>
-- (salt: 32 caracteres hex usados como cadena salt de PBKDF2; derived: hex en
-- minúsculas de la salida PBKDF2-HMAC-SHA256 de 32 bytes). Cuando password_hash está definido
-- es la única credencial verificada. En caso contrario se compara el md5_password heredado
-- (MD5 de la contraseña en hex minúsculas); el framework actualiza
-- esa fila en el siguiente inicio de sesión web (este módulo abre acl.db en solo lectura).
-- Las comparaciones son de tiempo constante; ninguno de los valores almacenados se acepta nunca como
-- contraseña.
--
-- Habilítelo por host con:  authentication = "tlania"

local new_sasl = require "util.sasl".new;
local hashes = require "util.hashes";
local hex = require "util.hex";
local DBI = require "DBI";

local db_path = module:get_option_string("tlania_acl_db", "/var/www/db/acl.db");

local USERNAME_MAX = 64;
local PASSWORD_MAX = 1024;
-- Conteos de iteraciones PBKDF2 aceptados (el framework escribe 600000).
local PBKDF2_MIN_ITERATIONS = 10000;
local PBKDF2_MAX_ITERATIONS = 10000000;
local NOT_SUPPORTED = "Accounts and passwords are managed in the Tlania web interface";

-- La misma lista de permitidos que el helper prosodygroup que escribe el roster compartido.
local function valid_username(username)
	return type(username) == "string" and #username <= USERNAME_MAX
		and username:match("^[A-Za-z0-9][A-Za-z0-9._%-]*$") ~= nil;
end

-- Comparación en tiempo constante de dos cadenas de igual longitud.
local function const_equals(a, b)
	if #a ~= #b then return false; end
	local diff = 0;
	for i = 1, #a do
		diff = diff | (a:byte(i) ~ b:byte(i));
	end
	return diff == 0;
end

-- Ejecuta una consulta de solo lectura y devuelve todas las filas (arreglos), o nil, err
-- sin registrar el error de la consulta.
local function try_query(sql, ...)
	local dbh, err = DBI.Connect("SQLite3", db_path);
	if not dbh then
		module:log("error", "Cannot open %s: %s", db_path, tostring(err));
		return nil, err;
	end
	dbh:autocommit(true);
	local rows, qerr = nil, nil;
	local guard = dbh:prepare("PRAGMA query_only = ON");
	if guard and guard:execute() then
		guard:close();
		local stmt, perr = dbh:prepare(sql);
		if stmt then
			local ok, eerr = stmt:execute(...);
			if ok then
				rows = {};
				for row in stmt:rows(false) do
					rows[#rows + 1] = row;
				end
			else
				qerr = eerr;
			end
			stmt:close();
		else
			qerr = perr;
		end
	else
		if guard then guard:close(); end
		qerr = "cannot make the connection read-only";
	end
	dbh:close();
	if not rows then return nil, qerr; end
	return rows;
end

-- Igual que try_query, registrando los fallos.
local function query(sql, ...)
	local rows, err = try_query(sql, ...);
	if not rows then
		module:log("error", "Query on %s failed: %s", db_path, tostring(err));
	end
	return rows, err;
end

-- Devuelve las credenciales del usuario { password_hash, md5_password }, false
-- cuando el usuario no existe, nil ante un error. Prosody aplica nodeprep
-- (minúsculas) al nombre de usuario SASL, por lo que el login de Tlania se compara
-- sin distinguir mayúsculas; dos logins que solo difieren en mayúsculas son ambiguos y
-- se rechazan. Un acl.db anterior a la columna password_hash se lee con la
-- consulta solo de md5.
local function stored_credentials(username)
	local rows, err = try_query("SELECT password_hash, md5_password FROM acl_user WHERE name = ? COLLATE NOCASE", username);
	if not rows and tostring(err):find("no such column", 1, true) then
		rows, err = query("SELECT md5_password FROM acl_user WHERE name = ? COLLATE NOCASE", username);
		if rows then
			for i, row in ipairs(rows) do rows[i] = { "", row[1] }; end
		end
	elseif not rows then
		module:log("error", "Query on %s failed: %s", db_path, tostring(err));
	end
	if not rows then return nil, err; end
	if rows[1] == nil then return false; end
	if rows[2] ~= nil then
		module:log("warn", "Login %s matches several Tlania users (case), refused", username);
		return nil, "Ambiguous user";
	end
	return { rows[1][1], rows[1][2] };
end

-- Verifica la contraseña contra un valor pbkdf2_sha256$<iter>$<salt>$<derived>.
local function verify_pbkdf2(password, stored)
	local iter, salt, derived = stored:match("^pbkdf2_sha256%$(%d+)%$(%x+)%$(%x+)$");
	if not iter or #iter > 9 or #salt ~= 32 or #derived ~= 64 then
		return false;
	end
	iter = math.tointeger(tonumber(iter));
	if not iter or iter < PBKDF2_MIN_ITERATIONS or iter > PBKDF2_MAX_ITERATIONS then
		return false;
	end
	local dk = hashes.pbkdf2_hmac_sha256(password, salt, iter);
	return type(dk) == "string" and const_equals(hex.encode(dk), derived:lower());
end

-- Verifica la contraseña contra el MD5 (hex) heredado sin salt.
local function verify_md5(password, stored)
	if type(stored) ~= "string" or #stored ~= 32 or not stored:match("^%x+$") then
		return false;
	end
	return const_equals(hashes.md5(password, true), stored:lower());
end

local provider = {};

function provider.test_password(username, password)
	if not valid_username(username) then
		return nil, "Invalid username";
	end
	if type(password) ~= "string" or #password == 0 or #password > PASSWORD_MAX then
		return nil, "Auth failed";
	end
	local creds = stored_credentials(username);
	if type(creds) ~= "table" then
		return nil, "Auth failed";
	end
	local password_hash, md5_password = creds[1], creds[2];
	local ok;
	if type(password_hash) == "string" and password_hash ~= "" then
		ok = verify_pbkdf2(password, password_hash);
	else
		ok = verify_md5(password, md5_password);
	end
	if ok then return true; end
	return nil, "Auth failed";
end

function provider.user_exists(username)
	if not valid_username(username) then return nil, "Invalid username"; end
	local creds = stored_credentials(username);
	if creds == nil then return nil, "Database error"; end
	return creds ~= false;
end

function provider.users()
	local rows = query("SELECT name FROM acl_user") or {};
	local i = 0;
	return function ()
		while true do
			i = i + 1;
			local row = rows[i];
			if row == nil then return nil; end
			if valid_username(row[1]) then return row[1]; end
		end
	end
end

function provider.get_password()
	return nil, NOT_SUPPORTED;
end

function provider.set_password()
	return nil, NOT_SUPPORTED;
end

function provider.create_user()
	return nil, NOT_SUPPORTED;
end

function provider.delete_user()
	return nil, NOT_SUPPORTED;
end

function provider.get_sasl_handler()
	return new_sasl(module.host, {
		plain_test = function (_, username, password)
			return provider.test_password(username, password) == true, true;
		end;
	});
end

module:provides("auth", provider);
