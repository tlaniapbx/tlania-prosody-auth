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
-- Pruebas unitarias de mod_auth_tlania con APIs de Prosody y lua-dbi simuladas.
-- Uso: lua5.4 tests/mod_auth_tlania_test.lua   (termina con 1 ante cualquier FAIL)

local script_dir = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or ".";
local MODULE = script_dir .. "/../setup/usr/share/tlania/prosody/modules/mod_auth_tlania.lua";

-- MD5 precalculado (hex) de las contraseñas usadas más abajo.
local MD5 = {
	["se:cret"] = "a7b76428772471b08056ea872c82c31f",
	["a:b:c"] = "02cc8f08398a4f3113b554e8105ebe4c",
	["wrong"] = "2bda2998d9b0ee197da142a0447f6725",
	["ñandú"] = "97e5094e8302a2129151f075165779e2",
};

-- PBKDF2-HMAC-SHA256 (hex) de entradas conocidas, calculado con PHP
-- hash_pbkdf2("sha256", pw, salt, iter, 64, false) y con Prosody 13
-- util.hashes.pbkdf2_hmac_sha256 (resultados idénticos). El de 1000 iteraciones
-- es el vector entre lenguajes compartido con las pruebas del framework.
local SALT_A = "00112233445566778899aabbccddeeff";
local SALT_B = "0123456789abcdef0123456789abcdef";
local PBKDF2 = {
	["secret\0" .. SALT_A .. "\0" .. 1000] = "cc06731b408271c0b42e62e7e3e377e07aea6da8a5a966123e3d99a3b6a0f46a",
	["secret\0" .. SALT_A .. "\0" .. 10000] = "5763dc53a1146472f0f51bd445a0e69c8daa5fc7776cf670508a1dde8a065ed2",
	["secret\0" .. SALT_A .. "\0" .. 600000] = "f96a4b7adf8adf97e22b10a125e43dec6533ec64b5982567869d2c0511b3f3f5",
	["secret\0" .. SALT_A .. "\0" .. 10000001] = "f3cddc3ae56f674af7824477e53abe49827fb33a1300355d7da4a69a1dd52f10",
	["se:cret\0" .. SALT_B .. "\0" .. 600000] = "4509129e98abf087c4d8d82950f5a63b7efa90d9e5675407ed2111e60f6647eb",
};
local function phc(iter, salt, pw)
	return ("pbkdf2_sha256$%d$%s$%s"):format(iter, salt, PBKDF2[pw .. "\0" .. salt .. "\0" .. iter]);
end
local HASHED = phc(600000, SALT_B, "se:cret");

-- Tabla acl_user simulada: name, password_hash, md5_password.
local USERS = {
	{ "admin", "", MD5["se:cret"] },
	{ "colon.user", "", MD5["a:b:c"] },
	{ "upper", "", MD5["ñandú"]:upper() },
	{ "bad name", "", MD5["se:cret"] },
	{ "nohash", "", "" },
	{ "Operator1", "", MD5["se:cret"] },
	{ "Twin", "", MD5["se:cret"] },
	{ "twin", "", MD5["other"] },
	{ "hashed", HASHED, "" },
	{ "knocker", HASHED, MD5["se:cret"] },
	{ "stale", HASHED, MD5["wrong"] },
	{ "nullmd5", HASHED, nil },
	{ "min.iter", phc(10000, SALT_A, "secret"), "" },
	{ "std.iter", phc(600000, SALT_A, "secret"), "" },
	{ "low.iter", phc(1000, SALT_A, "secret"), MD5["se:cret"] },
	{ "high.iter", phc(10000001, SALT_A, "secret"), "" },
	{ "bad.salt", "pbkdf2_sha256$600000$" .. ("z"):rep(32) .. "$" .. PBKDF2["se:cret\0" .. SALT_B .. "\0" .. 600000], MD5["se:cret"] },
	{ "short.dk", "pbkdf2_sha256$600000$" .. SALT_B .. "$4509129e", MD5["se:cret"] },
	{ "other.alg", "bcrypt$2y$12$abcdefghijklmnopqrstuv", MD5["se:cret"] },
};

local log = { sql = {}, params = {}, connects = 0, readonly = 0, pbkdf2 = 0 };
local db_down = false;
local old_schema = false; -- acl.db creado antes de la columna password_hash

local function stmt_for(sql)
	local result = {};
	return {
		execute = function (_, ...)
			local params = { ... };
			log.params[#log.params + 1] = params;
			if sql == "PRAGMA query_only = ON" then
				log.readonly = log.readonly + 1;
			elseif sql == "SELECT password_hash, md5_password FROM acl_user WHERE name = ? COLLATE NOCASE" then
				for _, u in ipairs(USERS) do
					if u[1]:lower() == params[1]:lower() then result[#result + 1] = { u[2], u[3] }; end
				end
			elseif sql == "SELECT md5_password FROM acl_user WHERE name = ? COLLATE NOCASE" then
				for _, u in ipairs(USERS) do
					if u[1]:lower() == params[1]:lower() then result[#result + 1] = { u[3] }; end
				end
			elseif sql == "SELECT name FROM acl_user" then
				for _, u in ipairs(USERS) do result[#result + 1] = { u[1] }; end
			else
				return false, "unexpected SQL";
			end
			return true;
		end,
		rows = function ()
			local i = 0;
			return function () i = i + 1; return result[i]; end
		end,
		close = function () end,
	};
end

package.preload["DBI"] = function ()
	return {
		Connect = function (driver, path)
			log.connects = log.connects + 1;
			log.driver, log.path = driver, path;
			if db_down then return nil, "unable to open database file"; end
			return {
				autocommit = function () return true; end,
				prepare = function (_, sql)
					log.sql[#log.sql + 1] = sql;
					if old_schema and sql:find("password_hash", 1, true) then
						return nil, "no such column: password_hash";
					end
					return stmt_for(sql);
				end,
				close = function () end,
			};
		end,
	};
end
package.preload["util.hashes"] = function ()
	return {
		md5 = function (data, hex)
			assert(hex == true, "md5 must be requested as hex");
			return MD5[data] or ("0"):rep(32);
		end,
		-- PBKDF2 guiado por tabla: salida cruda de 32 bytes solo para las entradas conocidas.
		pbkdf2_hmac_sha256 = function (password, salt, iterations)
			log.pbkdf2 = log.pbkdf2 + 1;
			assert(math.type(iterations) == "integer", "iterations must be an integer");
			local hex = PBKDF2[password .. "\0" .. salt .. "\0" .. iterations] or ("ff"):rep(32);
			return (hex:gsub("%x%x", function (h) return string.char(tonumber(h, 16)); end));
		end,
	};
end
package.preload["util.hex"] = function ()
	local function to(s) return (s:gsub(".", function (c) return ("%02x"):format(c:byte()); end)); end
	return { encode = to, to = to };
end
package.preload["util.sasl"] = function ()
	return { new = function (realm, profile) return { realm = realm, profile = profile }; end };
end

local provider, provided_as;
module = {
	host = "tlania",
	log = function () end,
	get_option_string = function (_, _, default) return default; end,
	provides = function (_, kind, p) provided_as, provider = kind, p; end,
};

local chunk = assert(loadfile(MODULE));
chunk();

local fails = 0;
local function check(desc, cond)
	if cond then print("PASS: " .. desc) else print("FAIL: " .. desc); fails = fails + 1; end
end
local function no_query(desc, fn)
	local before = log.connects;
	fn();
	check(desc, log.connects == before);
end

check("module provides an auth provider", provided_as == "auth" and type(provider) == "table");
check("reads /var/www/db/acl.db with the SQLite3 driver",
	(provider.test_password("admin", "se:cret") and log.driver == "SQLite3"
		and log.path == "/var/www/db/acl.db") == true);

check("correct password (with ':') authenticates", provider.test_password("admin", "se:cret") == true);
check("password made of ':' separated parts authenticates", provider.test_password("colon.user", "a:b:c") == true);
check("upper-case stored hash and UTF-8 password authenticate", provider.test_password("upper", "ñandú") == true);
check("wrong password is rejected", provider.test_password("admin", "wrong") == nil);
check("stored hash is not accepted as the password (no pass-the-hash)",
	provider.test_password("admin", MD5["se:cret"]) == nil);
check("upper-case stored hash is not accepted as the password",
	provider.test_password("upper", MD5["ñandú"]:upper()) == nil);
check("unknown user is rejected", provider.test_password("nobody", "se:cret") == nil);
check("empty stored hash is rejected", provider.test_password("nohash", "") == nil);
check("empty password is rejected", provider.test_password("admin", "") == nil);
check("password longer than 1024 bytes is rejected", provider.test_password("admin", ("x"):rep(1025)) == nil);

for _, bad in ipairs({ "admin' OR '1'='1", "../admin", "", "bad name", "-admin", ("a"):rep(65), "admin\0" }) do
	no_query(("invalid username %q is rejected before any query"):format(bad), function ()
		check(("invalid username %q fails"):format(bad), provider.test_password(bad, "se:cret") == nil);
	end);
end

-- Toda consulta es una sentencia preparada constante; los valores viajan como parámetros.
local concatenated = false;
for _, sql in ipairs(log.sql) do
	if sql:find("admin", 1, true) or sql:find("'", 1, true) then concatenated = true; end
end
check("no SQL built by concatenation", not concatenated);
check("connections are switched to query_only", log.readonly == log.connects);

check("user_exists: existing user", provider.user_exists("admin") == true);
check("user_exists: missing user", provider.user_exists("nobody") == false);
check("user_exists: invalid name", provider.user_exists("x y") == nil);

local listed = {};
for name in provider.users() do listed[#listed + 1] = name; end
check("users() lists only valid names", table.concat(listed, ",")
	== "admin,colon.user,upper,nohash,Operator1,Twin,twin,hashed,knocker,stale,nullmd5,min.iter,std.iter,low.iter,high.iter,bad.salt,short.dk,other.alg");

check("set_password is not supported", provider.set_password("admin", "x") == nil);
check("create_user is not supported", provider.create_user("new", "x") == nil);
check("delete_user is not supported", provider.delete_user("admin") == nil);
check("get_password is not supported", provider.get_password("admin") == nil);

local sasl = provider.get_sasl_handler();
check("SASL handler for the module host", sasl.realm == "tlania");
check("SASL plain_test accepts the right password", sasl.profile.plain_test(sasl, "admin", "se:cret", "tlania") == true);
check("SASL plain_test rejects a wrong password", sasl.profile.plain_test(sasl, "admin", "wrong", "tlania") == false);
check("SASL offers only plain_test (no stored password exposed)", sasl.profile.plain == nil);

-- Prosody pasa a minúsculas el nombre de usuario SASL antes de llamar al proveedor
check("mixed-case Tlania login matches its lowercased JID", provider.test_password("operator1", "se:cret") == true);
check("logins differing only in case are ambiguous and refused", provider.test_password("twin", "se:cret") == nil
	and provider.test_password("twin", "other") == nil);

-- password_hash (PBKDF2-HMAC-SHA256): cuando está definido, es la única credencial
check("hashed user: correct password authenticates", provider.test_password("hashed", "se:cret") == true);
check("hashed user: wrong password is rejected", provider.test_password("hashed", "wrong") == nil);
check("hashed user: stored password_hash is not accepted as the password",
	provider.test_password("hashed", HASHED) == nil);
check("hashed user: MD5 of the password is not accepted (no pass-the-hash)",
	provider.test_password("hashed", MD5["se:cret"]) == nil);
check("portknock user (hash + md5): correct password authenticates", provider.test_password("knocker", "se:cret") == true);
check("portknock user: md5_password is not accepted as the password", provider.test_password("knocker", MD5["se:cret"]) == nil);
check("password_hash set: legacy md5_password is ignored", provider.test_password("stale", "wrong") == nil
	and provider.test_password("stale", "se:cret") == true);
check("password_hash set and md5_password NULL: authenticates", provider.test_password("nullmd5", "se:cret") == true);
check("10000 iterations (minimum) authenticates", provider.test_password("min.iter", "secret") == true);
check("600000 iterations authenticates", provider.test_password("std.iter", "secret") == true);
local calls = log.pbkdf2;
check("1000 iterations (below the minimum) is refused, even with a matching md5",
	provider.test_password("low.iter", "secret") == nil and provider.test_password("low.iter", "se:cret") == nil);
check("10000001 iterations (above the maximum) is refused", provider.test_password("high.iter", "secret") == nil);
check("out-of-range iterations never reach PBKDF2", log.pbkdf2 == calls);
check("malformed salt is refused without md5 fallback", provider.test_password("bad.salt", "se:cret") == nil);
check("short derived key is refused without md5 fallback", provider.test_password("short.dk", "se:cret") == nil);
check("unknown hash algorithm is refused without md5 fallback", provider.test_password("other.alg", "se:cret") == nil);

-- acl.db anterior a la columna password_hash: consulta solo de md5
old_schema = true;
local before_sql = #log.sql;
check("old schema: legacy md5 login still works", provider.test_password("admin", "se:cret") == true);
check("old schema: falls back to the md5_password query",
	log.sql[#log.sql - 1] == "SELECT md5_password FROM acl_user WHERE name = ? COLLATE NOCASE" or
	log.sql[#log.sql] == "SELECT md5_password FROM acl_user WHERE name = ? COLLATE NOCASE");
check("old schema: wrong password is rejected", provider.test_password("admin", "wrong") == nil);
check("old schema: user_exists works", provider.user_exists("admin") == true and provider.user_exists("nobody") == false);
check("old schema: queries were issued", #log.sql > before_sql);
old_schema = false;

db_down = true;
check("database unavailable: login fails closed", provider.test_password("admin", "se:cret") == nil);
check("database unavailable: user_exists reports an error", provider.user_exists("admin") == nil);
db_down = false;

if fails == 0 then print("ALL PASS") else print(fails .. " FAILED") end
os.exit(fails == 0 and 0 or 1);
