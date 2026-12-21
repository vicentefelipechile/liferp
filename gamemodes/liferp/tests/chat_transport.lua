-- =========================================================================================================
-- LifeRP / tests/chat_transport.lua
-- Isolated server/client chat transport checks; run on a staging GMod server.
-- =========================================================================================================

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadIsolated(path, realm, core, messages)
    local sources = {}
    if type(path) == "table" then
        for _, item in ipairs(path) do
            sources[#sources + 1] = { source = assert(file.Read("gamemodes/liferp/gamemode/" .. item, "GAME")), name = item }
        end
    else
        sources[1] = { source = assert(file.Read("gamemodes/liferp/gamemode/" .. path, "GAME")), name = path }
    end

    local channels = { IC = "ic", OOC = "ooc", ME = "me", ANO = "ano" }
    local enums = { ChatChannel = channels, Realm = { SERVER = "server", CLIENT = "client" },
        Is = function(_, channel) return channel == "ic" or channel == "ooc" or channel == "me" or channel == "ano" end }
    function enums.Define(name, values)
        local enum = { Values = values }
        for _, value in ipairs(values) do enum[value:upper():gsub("[^%w]", "_")] = value end
        enums[name] = enum
        return enum
    end
    local env = setmetatable({
        SERVER = realm == "server",
        CLIENT = realm == "client",
        LifeRP = {
            Core = core,
            Enums = enums,
            Config = { Get = function(key)
                if key == "chat.enabled_channels" then return { "ic", "ooc", "me", "ano" } end
                if key == "chat.local_radius" then return 500 end
                return nil
            end, OnChange = function() end },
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
    for _, item in ipairs(sources) do
        local chunk = CompileString(item.source, item.name, false)
        assert(type(chunk) == "function", tostring(chunk))
        setfenv(chunk, env)
        chunk()
    end
    return env
end

-- =========================================================================================================
-- Checks
-- =========================================================================================================

local pushed, rendered, hooks, handlers = {}, {}, {}, {}
local function position(x)
    return { x = x, DistToSqr = function(self, other) return (self.x - other.x) ^ 2 end }
end
local player = {
    Nick = function() return "Steam name" end,
    SteamID = function() return "STEAM_0:1:1" end,
    GetPos = function() return position(0) end,
}
local near = { GetPos = function() return position(300) end }
local far = { GetPos = function() return position(800) end }

-- Handle stub mirroring the dot-call handle API (Extend/To/Api/Init/Start/...).
local function makeHandle(capture)
    local handle = { Shared = {}, Service = {} }
    function handle.Requires() end
    function handle.Protected() end
    function handle.Api(name, fn) capture.api[name] = fn end
    function handle.RawApi() end
    function handle.Init(fn) capture.init = fn end
    function handle.Start(fn) capture.start = fn end
    function handle.Stop(fn) capture.stop = fn end
    function handle.Health(fn) capture.health = fn end
    function handle.Action() end
    function handle.Command() end
    function handle.Hook(event, fn) hooks[event] = fn end
    function handle.OnPush(action, fn) handlers[action] = fn end
    function handle.Timer() end
    function handle.TimerSimple() end
    function handle.To() return makeHandle(capture) end
    function handle.Category() return handle end
    function handle.Parent() return handle end
    return handle
end

-- Factory handle for multi-file loads: To/Category share one root Shared per category.
local function makeFactoryHandle(capture, name, rootShared)
    local handle = { Name = name, Shared = rootShared, Service = {} }
    function handle.Requires() end
    function handle.Protected() end
    function handle.Api(apiName, fn) capture.api[apiName] = fn end
    function handle.RawApi() end
    function handle.Init(fn) capture.inits[name] = fn end
    function handle.Start(fn) capture.starts[name] = fn end
    function handle.Stop(fn) capture.stops[name] = fn end
    function handle.Health(fn) capture.healths[name] = fn end
    function handle.Action() end
    function handle.Command() end
    function handle.Hook(event, fn) hooks[event] = fn end
    function handle.OnPush(action, fn) handlers[action] = fn end
    function handle.Timer() end
    function handle.TimerSimple() end
    function handle.OnCleanup() end
    function handle.Log() end
    function handle.Report() end
    function handle.To(child) return makeFactoryHandle(capture, name .. "." .. child, rootShared) end
    function handle.Category()
        local rootName = name:match("^[^.]+")
        capture.roots[rootName] = capture.roots[rootName] or makeFactoryHandle(capture, rootName, rootShared)
        return capture.roots[rootName]
    end
    function handle.Parent() return handle.Category() end
    return handle
end

local serverCapture = { api = {} }
local serverHandle = makeHandle(serverCapture)
local logs = {}
local character = { name = "Role name" }
local serverCore = {
    Extend = function() return serverHandle end,
    Service = function(moduleId)
        if moduleId == "Dimensions" then
            return { SameDimension = function() return true end }
        end
        return { GetCharacter = function() return character end, Touch = function() end }
    end,
    Log = function(moduleId, message, ...)
        logs[#logs + 1] = { moduleId = moduleId, message = select("#", ...) > 0 and string.format(message, ...) or message }
    end,
    Notify = function() end,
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
    Api = serverCapture.api,
    SetService = function() end,
    Service = serverCore.Service,
    Command = function() end,
    Hook = function(event, fn) hooks[event] = fn end,
    OnPush = function(action, fn) handlers[action] = fn end,
    Action = function() end,
}
serverCapture.init(context)
serverCapture.start(context)

assert(server.LifeRP.Internal.Util.Ok and serverCapture.api.Send(player, "ic", "Hello").ok)
assert(pushed[1].action == "chat.message" and pushed[1].data.name == "Role name")
assert(pushed[1].data.channel == "ic" and pushed[1].data.text == "Hello")
assert(#pushed[1].recipients == 2 and pushed[1].recipients[1] == player and pushed[1].recipients[2] == near)
assert(hooks.PlayerSay(player, "/ooc Out of character") == "")
assert(pushed[2].data.channel == "ooc" and pushed[2].data.name == "Steam name")
assert(#pushed[2].recipients == 3)
assert(hooks.PlayerSay(player, "/me waves") == "")
assert(pushed[3].data.channel == "me" and pushed[3].data.text == "waves")
assert(#pushed[3].recipients == 2)
assert(hooks.PlayerSay(player, "/ano Hidden whisper") == "")
assert(pushed[4].data.channel == "ano" and pushed[4].data.text == "Hidden whisper")
assert(pushed[4].data.name == "Anonymous")
assert(pushed[4].data.name ~= "Steam name" and pushed[4].data.name ~= "Role name")
assert(pushed[4].data.steam == nil and pushed[4].data.nick == nil)
assert(#pushed[4].recipients == 3)
assert(#logs == 1 and logs[1].moduleId == "Chat")
assert(string.find(logs[1].message, "Steam name", 1, true) and string.find(logs[1].message, "STEAM_0:1:1", 1, true))
assert(string.find(logs[1].message, "Hidden whisper", 1, true))
assert(serverCapture.api.Send(player, "ano", "Api anonymous").ok)
assert(pushed[5].data.channel == "ano" and pushed[5].data.name == "Anonymous" and pushed[5].data.text == "Api anonymous")
assert(#pushed[5].recipients == 3)
character = nil
assert(hooks.PlayerSay(player, "/ano No character needed") == "")
assert(pushed[6].data.channel == "ano" and pushed[6].data.name == "Anonymous")
assert(#pushed[6].recipients == 3)
assert(serverCapture.api.Send(player, "ano", "Api without character").ok)
assert(pushed[7].data.name == "Anonymous")
assert(not serverCapture.api.Send(player, "me", "needs character").ok)
character = { name = "Role name" }

local clientCapture = { api = {}, inits = {}, starts = {}, stops = {}, healths = {}, roots = {} }
local clientCore = {
    Extend = function(name)
        clientCapture.roots[name] = clientCapture.roots[name] or makeFactoryHandle(clientCapture, name, {})
        return clientCapture.roots[name]
    end,
    On = function(action, fn) handlers[action] = fn end,
}
loadIsolated({ "client/ui.lua", "client/ui/hud.lua" }, "client", clientCore, rendered)
local clientContext = {
    Api = clientCapture.api,
    SetService = function() end,
    Service = function() return nil end,
    Command = function() end,
    Hook = function(event, fn) hooks[event] = fn end,
    OnPush = function(action, fn) handlers[action] = fn end,
    Action = function() end,
    Log = function() end,
    Report = function() end,
}
if clientCapture.inits.ui then clientCapture.inits.ui(clientContext) end
if clientCapture.starts.ui then clientCapture.starts.ui(clientContext) end
if clientCapture.starts["ui.hud"] then clientCapture.starts["ui.hud"](clientContext) end

for _, push in ipairs(pushed) do handlers[push.action](push.data) end
assert(#rendered == 7)
assert(rendered[1][2] == "[IC] " and rendered[1][4] == "Role name")
assert(rendered[2][2] == "[OOC] " and rendered[2][4] == "Steam name")
assert(rendered[3][2] == "* " and rendered[3][4] == "Role name")
assert(rendered[4][2] == "[ANO] " and rendered[4][4] == "Anonymous" and rendered[4][8] == "Hidden whisper")
assert(rendered[5][2] == "[ANO] " and rendered[5][4] == "Anonymous")
assert(rendered[6][2] == "[ANO] " and rendered[6][4] == "Anonymous")
assert(rendered[7][2] == "[ANO] " and rendered[7][4] == "Anonymous")
handlers["chat.message"]({ channel = "ano", name = "Steam name", text = "spoofed identity" })
assert(#rendered == 8 and rendered[8][4] == "Anonymous")
handlers["chat.message"]({ channel = "ic", name = false, text = "bad payload" })
assert(#rendered == 8)

local schema = loadIsolated({ "shared/schema/catalog_validation.lua", "shared/schema/defaults.lua", "shared/schema/entries.lua", "shared/schema/public.lua", "shared/schema/validation.lua" }, "server", serverCore, rendered).LifeRP.ConfigSchema
assert(schema.GetEntry("chat.local_radius").min == 100)
assert(schema.GetEntry("chat.enabled_channels").maxItems == 4)
assert(schema.Normalize({ chat = { rate_max = 8 } }).chat.local_radius == 500)
local defaultChannels = schema.Normalize({}).chat.enabled_channels
assert(#defaultChannels == 4 and defaultChannels[4] == "ano")

local function channelSet(list)
    local seen = {}
    for _, channel in ipairs(list) do seen[channel] = true end
    return seen
end

local migrated = schema.Normalize({ chat = { enabled_channels = { "me", "ic", "ooc" } } }).chat.enabled_channels
local migratedSet = channelSet(migrated)
assert(#migrated == 4 and migratedSet.ic and migratedSet.ooc and migratedSet.me and migratedSet.ano)
local roleplayOnly = schema.Normalize({ chat = { enabled_channels = { "ic", "me" } } }).chat.enabled_channels
assert(#roleplayOnly == 2 and roleplayOnly[1] == "ic" and roleplayOnly[2] == "me")
local icOnly = schema.Normalize({ chat = { enabled_channels = { "ic" } } }).chat.enabled_channels
assert(#icOnly == 1 and icOnly[1] == "ic")
local alreadyEnabled = schema.Normalize({ chat = { enabled_channels = { "ic", "ooc", "me", "ano" } } }).chat.enabled_channels
assert(#alreadyEnabled == 4 and alreadyEnabled[4] == "ano")

print("[LifeRP] Isolated chat transport checks passed.")
