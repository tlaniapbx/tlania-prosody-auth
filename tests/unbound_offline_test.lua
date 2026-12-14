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
-- Prosody debe iniciar sin red. Sin un /etc/resolv.conf legible
-- (ausente en un arranque sin conexión, un enlace simbólico colgante, ilegible), ub_ctx_resolvconf
-- de libunbound falla y Prosody termina en "server-started" con
-- net/unbound.lua:65 "bad argument #1 to 'new' (error reading file)".
-- conf.d/tlania.cfg.lua debe entonces establecer unbound.resolvconf = false.
-- Uso: lua5.4 tests/unbound_offline_test.lua   (termina con 1 ante cualquier FAIL)

local script_dir = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or ".";
local CFG = script_dir .. "/../setup/etc/prosody/conf.d/tlania.cfg.lua";
local RESOLV = "/etc/resolv.conf";

local passed, failed = 0, 0;
local function check(name, cond)
	if cond then passed = passed + 1; print("PASS: " .. name);
	else failed = failed + 1; print("FAIL: " .. name); end
end

-- Un manejador de archivo cuyo read() devuelve `content` (nil = error de lectura, como en un directorio).
local function handle(content)
	return {
		read = function() if content == nil then return nil, "Is a directory", 21 end return content end,
		close = function() return true end,
	};
end

-- Evalúa el fragmento como lo hace el configmanager de Prosody: las globales se vuelven opciones
-- de la sección actual, `Lua` es la tabla global real, VirtualHost cambia de sección.
-- open(path) hace las veces de io.open.
local function load_cfg(open)
	local opened = {};
	local fake_io = setmetatable({ open = function(path, mode)
		opened[#opened + 1] = path;
		return open(path, mode);
	end }, { __index = io });
	local fake_G = setmetatable({ io = fake_io }, { __index = _G });
	local sections, current = { ["*"] = {} }, "*";
	local env = setmetatable({
		Lua = fake_G,
		VirtualHost = function(name) current = name; sections[name] = sections[name] or {}; end,
	}, {
		__index = function(_, k) return sections[current][k]; end,
		__newindex = function(_, k, v) sections[current][k] = v; end,
	});
	local chunk, err = loadfile(CFG, "t", env);
	assert(chunk, err);
	chunk();
	return sections, opened;
end

local function resolvconf_for(open)
	local sections, opened = load_cfg(open);
	local u = sections["*"].unbound;
	return u and u.resolvconf, sections, opened;
end

-- 1. En línea: resolv.conf legible -> libunbound sigue usándolo.
local rc, sections, opened = resolvconf_for(function(p)
	if p == RESOLV then return handle("nameserver 192.0.2.53\n") end
	return nil, p .. ": No such file or directory", 2;
end);
check("resolv.conf readable: unbound.resolvconf = true", rc == true);
check("the snippet probes " .. RESOLV, opened[1] == RESOLV);
check("unbound is a global option (set before VirtualHost)",
	type(sections["*"].unbound) == "table" and (sections.tlania or {}).unbound == nil);
check("VirtualHost \"tlania\" settings unchanged", (sections.tlania or {}).authentication == "tlania");

-- 2. Arranque sin conexión: resolv.conf ausente (o un enlace simbólico colgante: open falla igual).
rc = resolvconf_for(function(p) return nil, p .. ": No such file or directory", 2; end);
check("resolv.conf missing / dangling: unbound.resolvconf = false", rc == false);

-- 3. No legible por el usuario prosody.
rc = resolvconf_for(function(p) return nil, p .. ": Permission denied", 13; end);
check("resolv.conf unreadable: unbound.resolvconf = false", rc == false);

-- 4. Se abre pero no se puede leer (un directorio).
rc = resolvconf_for(function() return handle(nil); end);
check("resolv.conf not a readable file: unbound.resolvconf = false", rc == false);

-- 5. Archivo vacío (NetworkManager sin DNS): se lee bien y libunbound lo acepta.
rc = resolvconf_for(function() return handle(""); end);
check("resolv.conf empty: unbound.resolvconf = true", rc == true);

-- 6. El libunbound real acepta el ajuste sin conexión (lo que net/unbound.lua pasa a new()).
local okreq, lunbound = pcall(require, "lunbound");
check("lua-unbound (lunbound) is available for the test", okreq);
if okreq then
	local conf = { hoststxt = false, resolvconf = false };
	for k, v in pairs(lunbound.config) do if conf[k] == nil then conf[k] = v end end
	local ok, ctx = pcall(lunbound.new, conf);
	check("lunbound.new({resolvconf = false}) succeeds", ok and ctx ~= nil);
	ok = pcall(lunbound.new, { resolvconf = "/nonexistent/missing-resolv.conf" });
	check("lunbound.new fails on an unreadable resolv.conf (the trigger of the crash)", not ok);
end

print(("%d passed, %d failed"):format(passed, failed));
os.exit(failed == 0 and 0 or 1);
