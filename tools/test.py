# ==========================================================================================================
# LifeRP / tools/test.py
# Parse Lua sources and execute isolated transport checks without a GMod process.
# ==========================================================================================================

# ==========================================================================================================
# Imports
# ==========================================================================================================

from pathlib import Path

from lupa.lua51 import LuaRuntime

# ==========================================================================================================
# Constants
# ==========================================================================================================

ROOT = Path(__file__).resolve().parent.parent
GAMEMODE = ROOT / "gamemodes" / "liferp"

# ==========================================================================================================
# Checks
# ==========================================================================================================

lua = LuaRuntime(unpack_returned_tuples=True)
parse = lua.eval("function(source, name) local _, err = loadstring(source, name); return err end")
sources = sorted(GAMEMODE.rglob("*.lua"))
for source in sources:
    error = parse(source.read_text(encoding="utf-8"), str(source.relative_to(ROOT)))
    if error:
        raise SyntaxError(error)

lua.globals().file = lua.table_from({
    "Read": lambda path, realm: (ROOT / path).read_text(encoding="utf-8")
})
lua.execute("""
    CompileString = function(source, name)
        local chunk, err = loadstring(source, name)
        return chunk or err
    end
    Color = function(r, g, b) return { r = r, g = g, b = b } end
    LifeRP = LifeRP or {}
    local function stubHandle(name, shared)
        local handle = { Name = name, Shared = shared or {}, Service = {} }
        function handle.To(child) return stubHandle(name .. "." .. child, handle.Shared) end
        function handle.Category() return handle end
        function handle.Parent() return handle end
        function handle.Requires() end
        function handle.Protected() end
        function handle.Api() end
        function handle.RawApi() end
        function handle.Init() end
        function handle.Start() end
        function handle.Stop() end
        function handle.Health() end
        function handle.Action() end
        function handle.Hook() end
        function handle.Command() end
        function handle.Timer() end
        function handle.TimerSimple() end
        function handle.OnPush() end
        return handle
    end
    LifeRP.Core = LifeRP.Core or {}
    LifeRP.Core.Extend = function(name) return stubHandle(name) end
""")
lua.execute((GAMEMODE / "tests" / "chat_transport.lua").read_text(encoding="utf-8"))
lua.execute((GAMEMODE / "gamemode" / "shared" / "base" / "grid.lua").read_text(encoding="utf-8"))
lua.execute((GAMEMODE / "tests" / "grid_capacity.lua").read_text(encoding="utf-8"))
lua.execute((GAMEMODE / "tests" / "dimensions.lua").read_text(encoding="utf-8"))
lua.execute((GAMEMODE / "tests" / "entity_metadata.lua").read_text(encoding="utf-8"))
lua.execute((GAMEMODE / "tests" / "ownership.lua").read_text(encoding="utf-8"))

schema_lua = LuaRuntime(unpack_returned_tuples=True)
schema_lua.execute("""
    LifeRP = { Internal = {} }
    local handles = {}
    local function stubHandle(name, shared)
        if handles[name] then return handles[name] end
        local handle = { Name = name, Shared = shared or {}, Service = {} }
        function handle.To(child) return stubHandle(name .. "." .. child, handle.Shared) end
        function handle.Category() return handle end
        function handle.Parent() return handle end
        function handle.Requires() end
        function handle.Protected() end
        function handle.Api() end
        function handle.RawApi() end
        function handle.Init() end
        function handle.Start() end
        function handle.Stop() end
        function handle.Health() end
        function handle.Action() end
        function handle.Hook() end
        function handle.Command() end
        function handle.Timer() end
        function handle.TimerSimple() end
        function handle.OnPush() end
        handles[name] = handle
        return handle
    end
    LifeRP.Core = { Extend = function(name) return stubHandle(name) end }
""")
base_order = ("enums.lua", "grid.lua", "privileges.lua", "util.lua")
for name in base_order:
    schema_lua.execute((GAMEMODE / "gamemode" / "shared" / "base" / name).read_text(encoding="utf-8"))
schema_order = ("catalog_validation.lua", "defaults.lua", "entries.lua", "public.lua", "validation.lua")
for name in schema_order:
    schema_lua.execute((GAMEMODE / "gamemode" / "shared" / "schema" / name).read_text(encoding="utf-8"))
schema_lua.execute((GAMEMODE / "tests" / "job_templates.lua").read_text(encoding="utf-8"))
schema_lua.execute((GAMEMODE / "tests" / "radio.lua").read_text(encoding="utf-8"))
schema_lua.execute((GAMEMODE / "tests" / "ownership.lua").read_text(encoding="utf-8"))
schema_lua.execute("""
    LifeRP.Config = LifeRP.Config or {}
""")
schema_lua.execute((GAMEMODE / "gamemode" / "shared" / "categories.lua").read_text(encoding="utf-8"))
schema_lua.execute((GAMEMODE / "tests" / "categories.lua").read_text(encoding="utf-8"))
schema_lua.execute((GAMEMODE / "gamemode" / "shared" / "weapons.lua").read_text(encoding="utf-8"))
schema_lua.execute((GAMEMODE / "tests" / "weapons.lua").read_text(encoding="utf-8"))
print(f"Parsed {len(sources)} Lua files and passed the chat transport, grid/capacity, dimension, entity metadata, ownership, job template, radio host, category and weapon checks.")
