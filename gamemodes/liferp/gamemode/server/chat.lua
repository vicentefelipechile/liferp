-- =========================================================================================================
-- LifeRP / server/chat.lua
-- IC, OOC, anonymous and emote channels plus slash-command dispatch and rate limiting for the chat category.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Chat = LifeRP.Core.Extend("chat")
local Shared = Chat.Shared

Chat.Requires("Config", "Players", "Dimensions")

local buckets = {}
local ANONYMOUS_NAME = "Anonymous"

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function channelEnabled(channel)
    for _, value in ipairs(LifeRP.Config.Get("chat.enabled_channels")) do
        if value == channel then return true end
    end
    return false
end

local function allowMessage(ply)
    local window = LifeRP.Config.Get("chat.rate_window")
    local maximum = LifeRP.Config.Get("chat.rate_max")
    local current = os.time()
    local bucket = buckets[ply]
    if not bucket or current - bucket.start >= window then
        bucket = { start = current, count = 0 }
        buckets[ply] = bucket
    end
    if bucket.count >= maximum then
        Core.Notify(ply, "You are sending messages too quickly.", "warning")
        return false
    end
    bucket.count = bucket.count + 1
    return true
end

local function characterName(ply)
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    return character and character.name or nil
end

local function sentBy(ply)
    local players = Core.Service("Players")
    players.Touch(ply)
end

local function splitArgs(raw)
    local args = {}
    for token in string.gmatch(raw or "", "%S+") do args[#args + 1] = token end
    return args
end

local function isGlobalChannel(channel)
    return channel == Enums.ChatChannel.OOC or channel == Enums.ChatChannel.ANO
end

local function requiresCharacter(channel)
    return channel ~= Enums.ChatChannel.OOC and channel ~= Enums.ChatChannel.ANO
end

local function displayName(channel, ply)
    if channel == Enums.ChatChannel.ANO then return ANONYMOUS_NAME end
    if channel == Enums.ChatChannel.OOC then return ply:Nick() end
    return characterName(ply) or ply:Nick()
end

local function logAnonymous(ply, text)
    local steamId = ply:SteamID() or "unknown"
    Core.Log("Chat", "Anonymous chat from %s (%s): %s", ply:Nick(), steamId, text)
end

local function broadcast(channel, ply, text)
    local recipients
    if not isGlobalChannel(channel) then
        local origin = ply:GetPos()
        local radius = LifeRP.Config.Get("chat.local_radius")
        local dimensions = Core.Service("Dimensions")
        recipients = function(other)
            if not dimensions.SameDimension(ply, other) then return false end
            return other == ply or origin:DistToSqr(other:GetPos()) <= radius * radius
        end
    end
    -- Clients only receive the fixed anonymous label; staff still see the sender in the server log.
    Core.PushAll("chat.message", {
        channel = channel,
        name = displayName(channel, ply),
        text = text,
    }, recipients)
    if channel == Enums.ChatChannel.ANO then logAnonymous(ply, text) end
end

local function printHelp(ply)
    local commands = Core.GetCommands()
    ply:ChatPrint("Commands:")
    for _, command in ipairs(commands) do
        if not command.options.hidden then
            ply:ChatPrint(string.format("  /%s - %s", command.name, command.help))
        end
    end
    ply:ChatPrint("Channels: /ooc <text>, /me <action>, /ano <text>")
end

local function dispatchCommand(ply, name, raw)
    local entry = Core.GetCommand(name)
    if not entry then
        Core.Notify(ply, "Unknown command: /" .. name, "error")
        return
    end
    sentBy(ply)
    local args = splitArgs(raw)
    local ok, err, captured = Core.Diagnostics.Capture(entry.handler, ply, args, raw)
    if not ok then
        Core.Diagnostics.ReportCaptured("Chat", "command_failed", captured, "chat command " .. name .. " raised: " .. Core.Diagnostics.ErrorText(captured.error), { command = name, expected = "entry.handler(ply, args, raw) completes without raising", found = Core.Diagnostics.ErrorText(captured.error), error = captured.error })
        Core.Notify(ply, "The command failed.", "error")
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function send(actor, channel, text)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not Enums.Is(Enums.ChatChannel, channel) then return U.Err("invalid_channel", "Invalid channel.") end
    if not channelEnabled(channel) then return U.Err("channel_disabled", "That channel is disabled.") end
    if requiresCharacter(channel) and not characterName(actor) then
        return U.Err("no_character", "Select a character first.")
    end
    local message = U.SanitizeChat(text, LifeRP.Config.Get("chat.max_length"))
    if not message then return U.Err("invalid_message", "Invalid message.") end
    broadcast(channel, actor, message)
    return U.Ok(true)
end

local function sendSystem(actor, text)
    if not IsValid(actor) then return false end
    Core.Notify(actor, tostring(text), "info")
    return true
end

Shared.Send = send
Shared.SendSystem = sendSystem

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Chat.Api("Send", send)
Chat.RawApi("SendSystem")
Chat.Api("SendSystem", sendSystem)

Chat.Init(function(ctx)
    ctx.SetService(Shared)
end)

Chat.Health(function()
    return {
        channels = LifeRP.Config.Get("chat.enabled_channels"),
        rateMax = LifeRP.Config.Get("chat.rate_max"),
        rateWindow = LifeRP.Config.Get("chat.rate_window"),
    }
end)

Chat.Start(function()
    Chat.Command("help", "List available commands.", function(ply)
        printHelp(ply)
    end)

    Chat.Hook("PlayerSay", function(ply, text)
        text = U.Trim(text or "")
        if text == "" then return "" end

        local commandName, raw = text:match("^[/!]([%w_%-]+)%s*(.*)$")
        if commandName then
            if not allowMessage(ply) then return "" end
            commandName = string.lower(commandName)

            if commandName == "ooc" then
                local message = U.SanitizeChat(raw, LifeRP.Config.Get("chat.max_length"))
                if not message then
                    Core.Notify(ply, "Write a message after /ooc.", "error")
                elseif not channelEnabled(Enums.ChatChannel.OOC) then
                    Core.Notify(ply, "OOC chat is disabled.", "error")
                else
                    broadcast(Enums.ChatChannel.OOC, ply, message)
                end
                return ""
            end

            if commandName == "ano" then
                local message = U.SanitizeChat(raw, LifeRP.Config.Get("chat.max_length"))
                if not message then
                    Core.Notify(ply, "Write a message after /ano.", "error")
                elseif not channelEnabled(Enums.ChatChannel.ANO) then
                    Core.Notify(ply, "Anonymous chat is disabled.", "error")
                else
                    broadcast(Enums.ChatChannel.ANO, ply, message)
                end
                return ""
            end

            if commandName == "me" then
                local message = U.SanitizeChat(raw, LifeRP.Config.Get("chat.max_length"))
                if not message then
                    Core.Notify(ply, "Write an action after /me.", "error")
                elseif not channelEnabled(Enums.ChatChannel.ME) then
                    Core.Notify(ply, "Emotes are disabled.", "error")
                elseif not characterName(ply) then
                    Core.Notify(ply, "Select a character first.", "error")
                else
                    broadcast(Enums.ChatChannel.ME, ply, message)
                end
                return ""
            end

            dispatchCommand(ply, commandName, raw)
            return ""
        end

        if not allowMessage(ply) then return "" end
        if not channelEnabled(Enums.ChatChannel.IC) then
            Core.Notify(ply, "IC chat is disabled.", "error")
            return ""
        end
        if not characterName(ply) then
            Core.Notify(ply, "Select a character before speaking in character.", "error")
            return ""
        end

        local message = U.SanitizeChat(text, LifeRP.Config.Get("chat.max_length"))
        if not message then return "" end
        sentBy(ply)
        broadcast(Enums.ChatChannel.IC, ply, message)
        return ""
    end)

    Chat.Action("chat.commands", function(ply)
        local list = {}
        for _, command in ipairs(Core.GetCommands()) do
            if not command.options.hidden then
                list[#list + 1] = { name = command.name, help = command.help }
            end
        end
        return U.Ok(list)
    end, { rate = { max = 2, window = 10 } })

    Chat.Hook("PlayerDisconnected", function(ply)
        buckets[ply] = nil
    end)
end)
