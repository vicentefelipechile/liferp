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
""")
lua.execute((GAMEMODE / "tests" / "chat_transport.lua").read_text(encoding="utf-8"))
lua.execute((GAMEMODE / "gamemode" / "shared" / "grid.lua").read_text(encoding="utf-8"))
lua.execute("""
    local Grid = LifeRP.Internal.Grid
    local items = {
        { id = "a", x = 2, y = 1, w = 1, h = 1 },
        { id = "b", x = 5, y = 3, w = 1, h = 1 },
    }
    assert(Grid.CanPlace(items, 6, 4, 0, 0, 1, 1, "a"))
    assert(not Grid.CanPlace(items, 6, 4, 5, 3, 1, 1, "a"))
""")
print(f"Parsed {len(sources)} Lua files and passed the chat transport checks.")
