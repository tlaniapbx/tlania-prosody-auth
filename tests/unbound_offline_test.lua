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
-- FX-111: Prosody must start without network. With no readable /etc/resolv.conf
-- (missing at an offline boot, a dangling symlink, unreadable), libunbound's
-- ub_ctx_resolvconf fails and Prosody dies at "server-started" with
-- net/unbound.lua:65 "bad argument #1 to 'new' (error reading file)".
-- conf.d/tlania.cfg.lua must then set unbound.resolvconf = false.
-- Usage: lua5.4 tests/unbound_offline_test.lua   (exits 1 on any FAIL)

local script_dir = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or ".";
local CFG = script_dir .. "/../setup/etc/prosody/conf.d/tlania.cfg.lua";
local RESOLV = "/etc/resolv.conf";

local passed, failed = 0, 0;
local function check(name, cond)
	if cond then passed = passed + 1; print("PASS: " .. name);
	else failed = failed + 1; print("FAIL: " .. name); end
end

-- A file handle whose read() gives `content` (nil = read error, as for a directory).
local function handle(content)
	return {
		read = function() if content == nil then return nil, "Is a directory", 21 end return content end,
		close = function() return true end,
	};
end

-- Evaluates the snippet the way Prosody's configmanager does: globals become options
-- of the current section, `Lua` is the real global table, VirtualHost switches section.
-- open(path) stands in for io.open.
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

-- 1. Online: resolv.conf readable -> libunbound keeps using it.
local rc, sections, opened = resolvconf_for(function(p)
	if p == RESOLV then return handle("nameserver 192.0.2.53\n") end
	return nil, p .. ": No such file or directory", 2;
end);
check("resolv.conf readable: unbound.resolvconf = true", rc == true);
check("the snippet probes " .. RESOLV, opened[1] == RESOLV);
check("unbound is a global option (set before VirtualHost)",
	type(sections["*"].unbound) == "table" and (sections.tlania or {}).unbound == nil);
check("VirtualHost \"tlania\" settings unchanged", (sections.tlania or {}).authentication == "tlania");

-- 2. Offline boot: resolv.conf missing (or a dangling symlink: open fails the same way).
rc = resolvconf_for(function(p) return nil, p .. ": No such file or directory", 2; end);
check("resolv.conf missing / dangling: unbound.resolvconf = false", rc == false);

-- 3. Not readable by the prosody user.
rc = resolvconf_for(function(p) return nil, p .. ": Permission denied", 13; end);
check("resolv.conf unreadable: unbound.resolvconf = false", rc == false);

-- 4. Opens but cannot be read (a directory).
rc = resolvconf_for(function() return handle(nil); end);
check("resolv.conf not a readable file: unbound.resolvconf = false", rc == false);

-- 5. Empty file (NetworkManager with no DNS) reads fine and libunbound accepts it.
rc = resolvconf_for(function() return handle(""); end);
check("resolv.conf empty: unbound.resolvconf = true", rc == true);

-- 6. The real libunbound accepts the offline setting (what net/unbound.lua passes to new()).
local okreq, lunbound = pcall(require, "lunbound");
check("lua-unbound (lunbound) is available for the test", okreq);
if okreq then
	local conf = { hoststxt = false, resolvconf = false };
	for k, v in pairs(lunbound.config) do if conf[k] == nil then conf[k] = v end end
	local ok, ctx = pcall(lunbound.new, conf);
	check("lunbound.new({resolvconf = false}) succeeds", ok and ctx ~= nil);
	ok = pcall(lunbound.new, { resolvconf = "/nonexistent/fx111-resolv.conf" });
	check("lunbound.new fails on an unreadable resolv.conf (the FX-111 trigger)", not ok);
end

print(("%d passed, %d failed"):format(passed, failed));
os.exit(failed == 0 and 0 or 1);
