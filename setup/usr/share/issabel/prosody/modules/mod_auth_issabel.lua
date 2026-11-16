-- mod_auth_issabel: Prosody 13 authentication provider for Issabel.
--
-- Users and passwords are the Issabel web users (table acl_user in
-- /var/www/db/acl.db). The database is opened read-only through lua-dbi
-- (SQLite3 driver) with prepared statements; accounts and passwords are
-- managed in the Issabel web interface, never from XMPP.
--
-- The framework stores md5_password = lowercase hex MD5 of the password.
-- A login is accepted only when MD5(password) matches the stored value
-- (constant-time compare); the stored hash itself is never accepted as
-- a password.
--
-- Enable it per host with:  authentication = "issabel"

local new_sasl = require "util.sasl".new;
local hashes = require "util.hashes";
local DBI = require "DBI";

local db_path = module:get_option_string("issabel_acl_db", "/var/www/db/acl.db");

local USERNAME_MAX = 64;
local PASSWORD_MAX = 1024;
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

-- Runs one read-only query and returns all rows (arrays), or nil, err.
local function query(sql, ...)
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
	if not rows then
		module:log("error", "Query on %s failed: %s", db_path, tostring(qerr));
		return nil, qerr;
	end
	return rows;
end

-- Returns the stored hash, false when the user does not exist, nil on error.
-- Prosody nodepreps (lowercases) the SASL username, so the Issabel login is
-- matched case-insensitively; two logins differing only in case are
-- ambiguous and refused.
local function stored_hash(username)
	local rows, err = query("SELECT md5_password FROM acl_user WHERE name = ? COLLATE NOCASE", username);
	if not rows then return nil, err; end
	if rows[1] == nil then return false; end
	if rows[2] ~= nil then
		module:log("warn", "Login %s matches several Issabel users (case), refused", username);
		return nil, "Ambiguous user";
	end
	return rows[1][1];
end

local provider = {};

function provider.test_password(username, password)
	if not valid_username(username) then
		return nil, "Invalid username";
	end
	if type(password) ~= "string" or #password == 0 or #password > PASSWORD_MAX then
		return nil, "Auth failed";
	end
	local stored = stored_hash(username);
	if type(stored) ~= "string" or not stored:match("^%x+$") or #stored ~= 32 then
		return nil, "Auth failed";
	end
	if const_equals(hashes.md5(password, true), stored:lower()) then
		return true;
	end
	return nil, "Auth failed";
end

function provider.user_exists(username)
	if not valid_username(username) then return nil, "Invalid username"; end
	local stored = stored_hash(username);
	if stored == nil then return nil, "Database error"; end
	return stored ~= false;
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
