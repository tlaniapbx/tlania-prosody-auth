-- Unit tests for mod_auth_issabel with stubbed Prosody APIs and lua-dbi.
-- Usage: lua5.4 tests/mod_auth_issabel_test.lua   (exits 1 on any FAIL)

local script_dir = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or ".";
local MODULE = script_dir .. "/../setup/usr/share/issabel/prosody/modules/mod_auth_issabel.lua";

-- Precomputed MD5 (hex) of the passwords used below.
local MD5 = {
	["se:cret"] = "a7b76428772471b08056ea872c82c31f",
	["a:b:c"] = "02cc8f08398a4f3113b554e8105ebe4c",
	["wrong"] = "2bda2998d9b0ee197da142a0447f6725",
	["ñandú"] = "97e5094e8302a2129151f075165779e2",
};

-- Fake acl_user table.
local USERS = {
	{ "admin", MD5["se:cret"] },
	{ "colon.user", MD5["a:b:c"] },
	{ "upper", MD5["ñandú"]:upper() },
	{ "bad name", MD5["se:cret"] },
	{ "nohash", "" },
	{ "Operator1", MD5["se:cret"] },
	{ "Twin", MD5["se:cret"] },
	{ "twin", MD5["other"] },
};

local log = { sql = {}, params = {}, connects = 0, readonly = 0 };
local db_down = false;

local function stmt_for(sql)
	local result = {};
	return {
		execute = function (_, ...)
			local params = { ... };
			log.params[#log.params + 1] = params;
			if sql == "PRAGMA query_only = ON" then
				log.readonly = log.readonly + 1;
			elseif sql == "SELECT md5_password FROM acl_user WHERE name = ? COLLATE NOCASE" then
				for _, u in ipairs(USERS) do
					if u[1]:lower() == params[1]:lower() then result[#result + 1] = { u[2] }; end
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
	};
end
package.preload["util.sasl"] = function ()
	return { new = function (realm, profile) return { realm = realm, profile = profile }; end };
end

local provider, provided_as;
module = {
	host = "issabel",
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

-- Every query is a constant prepared statement; values travel as parameters.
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
check("users() lists only valid names", table.concat(listed, ",") == "admin,colon.user,upper,nohash,Operator1,Twin,twin");

check("set_password is not supported", provider.set_password("admin", "x") == nil);
check("create_user is not supported", provider.create_user("new", "x") == nil);
check("delete_user is not supported", provider.delete_user("admin") == nil);
check("get_password is not supported", provider.get_password("admin") == nil);

local sasl = provider.get_sasl_handler();
check("SASL handler for the module host", sasl.realm == "issabel");
check("SASL plain_test accepts the right password", sasl.profile.plain_test(sasl, "admin", "se:cret", "issabel") == true);
check("SASL plain_test rejects a wrong password", sasl.profile.plain_test(sasl, "admin", "wrong", "issabel") == false);
check("SASL offers only plain_test (no stored password exposed)", sasl.profile.plain == nil);

-- Prosody lowercases the SASL username before calling the provider
check("mixed-case Issabel login matches its lowercased JID", provider.test_password("operator1", "se:cret") == true);
check("logins differing only in case are ambiguous and refused", provider.test_password("twin", "se:cret") == nil
	and provider.test_password("twin", "other") == nil);

db_down = true;
check("database unavailable: login fails closed", provider.test_password("admin", "se:cret") == nil);
check("database unavailable: user_exists reports an error", provider.user_exists("admin") == nil);
db_down = false;

if fails == 0 then print("ALL PASS") else print(fails .. " FAILED") end
os.exit(fails == 0 and 0 or 1);
