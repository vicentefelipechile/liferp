# ==========================================================================================================
# LifeRP / tools/test_storage.py
# Isolated SQLite failure checks for server/storage.lua using a mocked GMod sql library.
# ==========================================================================================================

# ==========================================================================================================
# Imports
# ==========================================================================================================

import sqlite3
import tempfile
from contextlib import closing
from pathlib import Path

from lupa.lua51 import LuaRuntime

# ==========================================================================================================
# Constants
# ==========================================================================================================

ROOT = Path(__file__).resolve().parent.parent
STORAGE = ROOT / "gamemodes" / "liferp" / "gamemode" / "server" / "storage.lua"

# ==========================================================================================================
# Mock GMod runtime
# ==========================================================================================================

class Bridge:
    def __init__(self, lua, path):
        self.lua = lua
        self.connection = sqlite3.connect(path, isolation_level=None)
        self.last_error = ""
        self.fail_all = False
        self.fail_substring = None

    def query(self, query):
        if self.fail_all:
            self.last_error = "database unavailable"
            return False
        if self.fail_substring and self.fail_substring in query:
            self.last_error = "simulated failure: " + self.fail_substring
            return False
        try:
            cursor = self.connection.execute(query)
            if cursor.description:
                columns = [item[0] for item in cursor.description]
                rows = []
                for values in cursor.fetchall():
                    row = {}
                    for column, value in zip(columns, values):
                        if value is not None:
                            row[column] = value
                    rows.append(self.lua.table_from(row))
                return self.lua.table_from(rows)
            return None
        except Exception as error:  # sqlite3.Error / OperationalError
            self.last_error = str(error)
            return False

    def last_error_text(self):
        return self.last_error

    def close(self):
        self.connection.close()


def make_runtime(bridge):
    lua = LuaRuntime(unpack_returned_tuples=True)
    bridge.lua = lua
    lua.globals().py_query = bridge.query
    lua.globals().py_last_error = bridge.last_error_text
    lua.execute("""
        LifeRP = { _capture = { api = {} } }
        local function stubHandle()
            local handle = { Shared = {}, Service = {} }
            function handle.To() return stubHandle() end
            function handle.Category() return handle end
            function handle.Parent() return handle end
            function handle.Requires() end
            function handle.Protected() end
            function handle.Api(name, fn) LifeRP._capture.api[name] = fn end
            function handle.RawApi() end
            function handle.Init(fn) LifeRP._capture.init = fn end
            function handle.Start(fn) LifeRP._capture.start = fn end
            function handle.Stop(fn) LifeRP._capture.stop = fn end
            function handle.Health(fn) LifeRP._capture.health = fn end
            function handle.Action() end
            function handle.Hook() end
            function handle.Command() end
            function handle.Timer() end
            function handle.TimerSimple() end
            function handle.OnPush() end
            return handle
        end
        LifeRP.Core = {
            Extend = function() return stubHandle() end,
            Log = function() end,
            Diagnostics = { Report = function(moduleId, code, message)
                LifeRP._diagnostics = LifeRP._diagnostics or {}
                LifeRP._diagnostics[#LifeRP._diagnostics + 1] = { module = moduleId, code = code, message = message }
            end },
        }
        LifeRP.Enums = { Realm = { SERVER = "server" }, OperationStatus = { PENDING = "pending" } }
        LifeRP.Internal = { Util = {
            Thrown = function(code, message) return { code = code, message = message } end,
            IsFiniteNumber = function(value)
                return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
            end,
        } }
        sql = {
            Query = function(query)
                local result = py_query(query)
                return result
            end,
            SQLStr = function(value) return "'" .. string.gsub(tostring(value), "'", "''") .. "'" end,
            LastError = function() return py_last_error() end,
        }
        util = {
            TableToJSON = function(value) return "{}" end,
            JSONToTable = function(value) return {} end,
            SHA1 = function(value) return string.rep("0", 40) end,
        }
        SysTime = function() return 0 end
    """)
    lua.execute(STORAGE.read_text(encoding="utf-8"))
    lua.execute("""
        function _storage_init()
            LifeRP._ctx = { Api = LifeRP._capture.api, SetService = function() end, Log = function() end, Report = function() end }
            LifeRP._capture.init(LifeRP._ctx)
            return LifeRP._ctx
        end
        function _storage_start()
            local ok, err = pcall(LifeRP._capture.start, LifeRP._ctx)
            return ok, err
        end
        function _storage_health()
            return LifeRP._capture.health()
        end
        function _storage_ready()
            return LifeRP._ctx.Api.Ready()
        end
        function _storage_query(query)
            local ok, result = pcall(LifeRP._ctx.Api.Query, query)
            if ok then return true, result end
            return false, result
        end
        function _storage_transaction(statements)
            return pcall(function()
                LifeRP._ctx.Api.Transaction(function()
                    for _, statement in ipairs(statements) do
                        LifeRP._ctx.Api.Query(statement)
                    end
                end)
            end)
        end
        function _storage_diag()
            return LifeRP._diagnostics or {}
        end
    """)
    lua.execute("_storage_init()")
    return lua


def table_names(connection):
    return sorted(row[0] for row in connection.execute(
        "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'liferp_%' ORDER BY name"
    ))


def schema_rows(connection):
    try:
        return [row[0] for row in connection.execute("SELECT version FROM liferp_schema ORDER BY version")]
    except sqlite3.Error:
        return None


def check_future_schema(directory):
    path = directory / "future.db"
    with closing(sqlite3.connect(path)) as connection:
        connection.execute("CREATE TABLE liferp_schema (version INTEGER PRIMARY KEY, applied_at INTEGER NOT NULL)")
        connection.executemany("INSERT INTO liferp_schema VALUES (?, 0)", [(1,), (2,), (3,)])
        connection.commit()
    with closing(sqlite3.connect(path)) as connection:
        before = (table_names(connection), schema_rows(connection))

    bridge = Bridge(None, path)
    lua = make_runtime(bridge)
    bridge.lua = lua
    # Rebind the bridge query so row conversion can use this runtime.
    lua.globals().py_query = bridge.query
    ok, error = lua.eval("_storage_start()")
    assert not ok, "future schema was accepted"
    assert error["code"] == "unsupported_schema", error
    assert lua.eval("_storage_ready()") is False
    ok, error = lua.eval("_storage_query('SELECT 1')")
    assert not ok and error["code"] == "storage_unavailable"

    with closing(sqlite3.connect(path)) as connection:
        after = (table_names(connection), schema_rows(connection))
    assert after == before, (before, after)
    bridge.close()


def check_nonsequential_schema(directory):
    path = directory / "gap.db"
    with closing(sqlite3.connect(path)) as connection:
        connection.execute("CREATE TABLE liferp_schema (version INTEGER PRIMARY KEY, applied_at INTEGER NOT NULL)")
        connection.execute("INSERT INTO liferp_schema VALUES (2, 0)")
        connection.commit()
    with closing(sqlite3.connect(path)) as connection:
        before = (table_names(connection), schema_rows(connection))
    bridge = Bridge(None, path)
    lua = make_runtime(bridge)
    ok, error = lua.eval("_storage_start()")
    assert not ok and error["code"] == "invalid_schema_history", error["code"] if error else None
    assert lua.eval("_storage_ready()") is False
    with closing(sqlite3.connect(path)) as connection:
        assert (table_names(connection), schema_rows(connection)) == before
    bridge.close()


def check_unavailable(directory):
    path = directory / "unavailable.db"
    with closing(sqlite3.connect(path)) as connection:
        connection.execute("CREATE TABLE sentinel (value TEXT)")
        connection.execute("INSERT INTO sentinel VALUES ('keep')")
        connection.commit()
    bridge = Bridge(None, path)
    lua = make_runtime(bridge)
    bridge.lua = lua
    lua.globals().py_query = bridge.query
    bridge.fail_all = True
    ok, error = lua.eval("_storage_start()")
    assert not ok and error["code"] == "database_error", error
    assert lua.eval("_storage_ready()") is False
    health = lua.eval("_storage_health()")
    assert "database unavailable" in health["lastError"]
    ok, error = lua.eval("_storage_query('INSERT INTO sentinel VALUES (\\'changed\\')')")
    assert not ok and error["code"] == "storage_unavailable"
    with closing(sqlite3.connect(path)) as connection:
        assert connection.execute("SELECT value FROM sentinel").fetchall() == [("keep",)]
        assert table_names(connection) == []
    bridge.close()


def check_failed_migration(directory):
    path = directory / "migration.db"
    bridge = Bridge(None, path)
    lua = make_runtime(bridge)
    lua.globals().py_query = bridge.query
    bridge.fail_substring = "CREATE TABLE IF NOT EXISTS liferp_accounts"
    ok, error = lua.eval("_storage_start()")
    assert not ok and error["code"] == "database_error", error
    assert lua.eval("_storage_ready()") is False
    health = lua.eval("_storage_health()")
    assert "simulated failure" in health["lastError"], health
    with closing(sqlite3.connect(path)) as connection:
        tables = table_names(connection)
        assert tables == ["liferp_schema"], tables
        assert schema_rows(connection) == []
    ok, error = lua.eval("_storage_query('CREATE TABLE should_not_exist (id INTEGER)')")
    assert not ok and error["code"] == "storage_unavailable"
    bridge.close()


def check_write_failure_and_rollback(directory):
    path = directory / "write.db"
    bridge = Bridge(None, path)
    lua = make_runtime(bridge)
    lua.globals().py_query = bridge.query
    ok, error = lua.eval("_storage_start()")
    assert ok, error
    assert lua.eval("_storage_ready()") is True
    assert lua.eval("_storage_health()")["schemaVersion"] == 2
    ok, error = lua.eval("_storage_query(\"INSERT INTO liferp_characters(id,steamid,name,job_id,created_at) VALUES('c1','s1','One','citizen',1)\")")
    assert ok, error
    bridge.fail_substring = "UPDATE liferp_characters"
    ok, error = lua.eval("""
        _storage_transaction({
            "INSERT INTO liferp_characters(id,steamid,name,job_id,created_at) VALUES('c2','s2','Two','citizen',2)",
            "UPDATE liferp_characters SET name='Changed' WHERE id='c1'",
        })
    """)
    assert not ok, "write failure was not raised"
    assert error["code"] == "database_error", error
    bridge.fail_substring = None
    ok, rows = lua.eval("_storage_query('SELECT id,name FROM liferp_characters ORDER BY id')")
    assert ok and len(rows) == 1 and rows[1]["id"] == "c1" and rows[1]["name"] == "One", rows
    ok, error = lua.eval("_storage_query(\"UPDATE liferp_characters SET name='After' WHERE id='c1'\")")
    assert ok, error
    ok, rows = lua.eval("_storage_query(\"SELECT name FROM liferp_characters WHERE id='c1'\")")
    assert rows[1]["name"] == "After", rows
    # Failed COMMIT must roll back the transaction as well.
    bridge.fail_substring = "COMMIT"
    ok, error = lua.eval("""
        _storage_transaction({
            "UPDATE liferp_characters SET name='Uncommitted' WHERE id='c1'",
        })
    """)
    assert not ok and error["code"] == "database_error", error
    bridge.fail_substring = None
    ok, rows = lua.eval("_storage_query(\"SELECT name FROM liferp_characters WHERE id='c1'\")")
    assert rows[1]["name"] == "After", rows
    bridge.close()


# ==========================================================================================================
# Entry point
# ==========================================================================================================

with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as directory:
    work = Path(directory)
    check_future_schema(work)
    check_nonsequential_schema(work)
    check_unavailable(work)
    check_failed_migration(work)
    check_write_failure_and_rollback(work)

print("Isolated storage failure checks passed.")
