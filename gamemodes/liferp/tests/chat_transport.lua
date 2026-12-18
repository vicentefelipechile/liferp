-- =========================================================================================================
-- LifeRP / tests/chat_transport.lua
-- Isolated server/client chat transport checks; run on a staging GMod server.
-- =========================================================================================================

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadIsolated(path, realm, core, messages)
    local source
    if type(path) == "table" then
        local parts = {}
        for index, item in ipairs(path) do
            parts[index] = assert(file.Read("gamemodes/liferp/gamemode/" .. item, "GAME"))
        end
        source = table.concat(parts, "\n")
        path = table.concat(path, "+")
    else
        source = assert(file.Read("gamemodes/liferp/gamemode/" .. path, "GAME"))
    end
    local chunk = CompileString(source, path, false)
    assert(type(chunk) == "function", tostring(chunk))

    local channels = { IC = "ic", OOC = "ooc", ME = "me" }
    local env = setmetatable({
        SERVER = realm == "server",
        CLIENT = realm == "client",
        LifeRP = {
            Core = core,
            Enums = { ChatChannel = channels, Realm = { SERVER = "server", CLIENT = "client" },
                Is = function(_, channel) return channel == "ic" or channel == "ooc" or channel == "me" end },
            Config = { Get = function(key)
                if key == "chat.enabled_channels" then return { "ic", "ooc", "me" } end
                if key == "chat.local_radius" then return 500 end
                return nil
            end },
            Internal = { Util = {
                Copy = function(value)
                    if type(value) ~= "table" then return value end
                    local copy = {}
                    for key, child in pairs(value) do copy[key] = child end
                    return copy
                end,
                Err = function(code) return { ok = false, error = { code = code } } end,
                IsArray = function(value) return #value > 0 end,
                Ok = function(data) return { ok = true, data = data } end,
                SanitizeChat = function(value) return value end,
                Trim = function(value) return value:match("^%s*(.-)%s*$") end,
            } },
            UI = {},
        },
        IsValid = function(value) return value ~= nil end,
        chat = { AddText = function(...)
            assert(realm == "client", "server called client-only chat.AddText")
            messages[#messages + 1] = { ... }
        end },
        concommand = { Add = function() end },
        CreateClientConVar = function() end,
        GetConVar = function() return { GetString = function() return "neutral" end, GetInt = function() return 0 end } end,
        cvars = { AddChangeCallback = function() end },
        timer = { Simple = function() end },
    }, { __index = _G })
    setfenv(chunk, env)
    chunk()
    return env
end

-- =========================================================================================================
-- Checks
-- =========================================================================================================

local pushed, rendered, hooks, handlers = {}, {}, {}, {}
local serverSpec
local function position(x)
    return { x = x, DistToSqr = function(self, other) return (self.x - other.x) ^ 2 end }
end
local player = { Nick = function() return "Steam name" end, GetPos = function() return position(0) end }
local near = { GetPos = function() return position(300) end }
local far = { GetPos = function() return position(800) end }
local serverCore = {
    Module = function(_, spec) serverSpec = spec end,
    Service = function()
        return { GetCharacter = function() return { name = "Role name" } end, Touch = function() end }
    end,
    PushAll = function(action, data, predicate)
        local recipients = {}
        for _, recipient in ipairs({ player, near, far }) do
            if not predicate or predicate(recipient) then recipients[#recipients + 1] = recipient end
        end
        pushed[#pushed + 1] = { action = action, data = data, recipients = recipients }
    end,
}
local server = loadIsolated("server/chat.lua", "server", serverCore, rendered)
local context = {
    Api = {},
    SetService = function() end,
    Command = function() end,
    Hook = function(event, fn) hooks[event] = fn end,
    OnPush = function(action, fn) handlers[action] = fn end,
    Action = function() end,
}
serverSpec.init(context)
serverSpec.start(context)

assert(server.LifeRP.Internal.Util.Ok and context.Api.Send(player, "ic", "Hello").ok)
assert(pushed[1].action == "chat.message" and pushed[1].data.name == "Role name")
assert(pushed[1].data.channel == "ic" and pushed[1].data.text == "Hello")
assert(#pushed[1].recipients == 2 and pushed[1].recipients[1] == player and pushed[1].recipients[2] == near)
assert(hooks.PlayerSay(player, "/ooc Out of character") == "")
assert(pushed[2].data.channel == "ooc" and pushed[2].data.name == "Steam name")
assert(#pushed[2].recipients == 3)
assert(hooks.PlayerSay(player, "/me waves") == "")
assert(pushed[3].data.channel == "me" and pushed[3].data.text == "waves")
assert(#pushed[3].recipients == 2)

local clientSpec
local clientCore = {
    Module = function(_, spec) clientSpec = spec end,
    On = function(action, fn) handlers[action] = fn end,
}
loadIsolated({ "client/ui/context.lua", "client/ui/hud.lua", "client/ui/module.lua" }, "client", clientCore, rendered)
clientSpec.start(context)

for _, push in ipairs(pushed) do handlers[push.action](push.data) end
assert(#rendered == 3)
assert(rendered[1][2] == "[IC] " and rendered[1][4] == "Role name")
assert(rendered[2][2] == "[OOC] " and rendered[2][4] == "Steam name")
assert(rendered[3][2] == "* " and rendered[3][4] == "Role name")
handlers["chat.message"]({ channel = "ic", name = false, text = "bad payload" })
assert(#rendered == 3)

local schema = loadIsolated({ "shared/schema/entries.lua", "shared/schema/defaults.lua", "shared/schema/validation.lua", "shared/schema/catalog_validation.lua", "shared/schema/public.lua" }, "server", serverCore, rendered).LifeRP.ConfigSchema
assert(schema.GetEntry("chat.local_radius").min == 100)
assert(schema.Normalize({ chat = { rate_max = 8 } }).chat.local_radius == 500)

print("[LifeRP] Isolated chat transport checks passed.")
