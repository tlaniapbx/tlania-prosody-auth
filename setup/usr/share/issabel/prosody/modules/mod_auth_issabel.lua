-- mod_auth_issabel: Prosody 13 authentication provider for Issabel.
--
-- Users and passwords are the Issabel web users (table acl_user in
-- /var/www/db/acl.db). The database is opened read-only through lua-dbi
-- (SQLite3 driver) with prepared statements; accounts and passwords are
-- managed in the Issabel web interface, never from XMPP.
--
-- The framework stores password_hash =
--   pbkdf2_sha256$<iterations>$<salt>$<derived>
-- (salt: 32 hex chars used as the PBKDF2 salt string; derived: lowercase
-- hex of the 32-byte PBKDF2-HMAC-SHA256 output). When password_hash is set
-- it is the only credential checked. Otherwise the legacy md5_password
-- (lowercase hex MD5 of the password) is compared; the framework upgrades
-- that row at the next web login (this module opens acl.db read-only).
-- Comparisons are constant-time; neither stored value is ever accepted as
-- a password.
--
-- Enable it per host with:  authentication = "issabel"

local new_sasl = require "util.sasl".new;
local hashes = require "util.hashes";
local hex = require "util.hex";
local DBI = require "DBI";

local db_path = module:get_option_string("issabel_acl_db", "/var/www/db/acl.db");

local USERNAME_MAX = 64;
local PASSWORD_MAX = 1024;
-- Accepted PBKDF2 iteration counts (the framework writes 600000).
local PBKDF2_MIN_ITERATIONS = 10000;
local PBKDF2_MAX_ITERATIONS = 10000000;
local NOT_SUPPORTED = "Accounts and passwords are managed in the Issabel web interface";

-- Same allowlist as the prosodygroup helper that writes the shared roster.
local function valid_username(username)
	return type(username) == "string" and #username <= USERNAME_MAX
		and username:match("^[A-Za-z0-9][A-Za-z0-9._%-]*$") ~= nil;
end

-- Constant-time comparison of two strings of equal length.
local function const_equals(a, b)
	if #a ~= #b then return false; end
	local diff = 0;
	for i = 1, #a do
		diff = diff | (a:byte(i) ~ b:byte(i));
	end
	return diff == 0;
end

-- Runs one read-only query and returns all rows (arrays), or nil, err
-- without logging the query error.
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

-- Same as try_query, logging failures.
local function query(sql, ...)
	local rows, err = try_query(sql, ...);
	if not rows then
		module:log("error", "Query on %s failed: %s", db_path, tostring(err));
	end
	return rows, err;
end

-- Returns the user's credentials { password_hash, md5_password }, false
-- when the user does not exist, nil on error. Prosody nodepreps
-- (lowercases) the SASL username, so the Issabel login is matched
-- case-insensitively; two logins differing only in case are ambiguous and
-- refused. An acl.db older than the password_hash column is read with the
-- md5-only query.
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
		module:log("warn", "Login %s matches several Issabel users (case), refused", username);
		return nil, "Ambiguous user";
	end
	return { rows[1][1], rows[1][2] };
end

-- Verifies password against a pbkdf2_sha256$<iter>$<salt>$<derived> value.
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

-- Verifies password against the legacy unsalted MD5 (hex) value.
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
