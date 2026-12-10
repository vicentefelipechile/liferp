-- =========================================================================================================
-- LifeRP / server/chat.lua
-- IC, OOC and emote channels plus slash-command dispatch and rate limiting.
-- =========================================================================================================

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local CHAT = {}
local buckets = {}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function channelEnabled(channel)
    for _, value in ipairs(LifeRP.Config.Get("chat.enabled_channels") or {}) do
        if value == channel then return true end
    end
    return false
end

local function allowMessage(ply)
    local window = LifeRP.Config.Get("chat.rate_window") or 10
    local maximum = LifeRP.Config.Get("chat.rate_max") or 6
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
    local character = players and players.GetCharacter(ply)
    return character and character.name or nil
end

local function sentBy(ply)
    local players = Core.Service("Players")
    if players and players.GetCharacter then players.Touch(ply) end
end

local function splitArgs(raw)
    local args = {}
    for token in string.gmatch(raw or "", "%S+") do args[#args + 1] = token end
    return args
end

local function broadcast(channel, ply, text)
    local recipients
    if channel ~= Enums.ChatChannel.OOC then
        local origin = ply:GetPos()
        local radius = LifeRP.Config.Get("chat.local_radius") or 500
        recipients = function(other)
            return other == ply or origin:DistToSqr(other:GetPos()) <= radius * radius
        end
    end
    Core.PushAll("chat.message", {
        channel = channel,
        name = channel == Enums.ChatChannel.OOC and ply:Nick() or (characterName(ply) or ply:Nick()),
        text = text,
    }, recipients)
end

local function printHelp(ply)
    local commands = Core.GetCommands()
    ply:ChatPrint("Commands:")
    for _, command in ipairs(commands) do
        if not command.options.hidden then
            ply:ChatPrint(string.format("  /%s - %s", command.name, command.help))
        end
    end
    ply:ChatPrint("Channels: /ooc <text>, /me <action>")
end

local function dispatchCommand(ply, name, raw)
    local entry = Core.GetCommand(name)
    if not entry then
        Core.Notify(ply, "Unknown command: /" .. name, "error")
        return
    end
    sentBy(ply)
    local args = splitArgs(raw)
    local ok, err = pcall(entry.handler, ply, args, raw)
    if not ok then
        Core.Diagnostics.Report("Chat", "command_failed", name .. ": " .. tostring(err))
        Core.Notify(ply, "The command failed.", "error")
    end
end

-- =========================================================================================================
-- Public API
-- =========================================================================================================

function CHAT.Send(actor, channel, text)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not Enums.Is(Enums.ChatChannel, channel) then return U.Err("invalid_channel", "Invalid channel.") end
    if not channelEnabled(channel) then return U.Err("channel_disabled", "That channel is disabled.") end
    if channel ~= Enums.ChatChannel.OOC and not characterName(actor) then
        return U.Err("no_character", "Select a character first.")
    end
    local message = U.SanitizeChat(text, LifeRP.Config.Get("chat.max_length") or 200)
    if not message then return U.Err("invalid_message", "Invalid message.") end
    broadcast(channel, actor, message)
    return U.Ok(true)
end

function CHAT.SendSystem(actor, text)
    if not IsValid(actor) then return false end
    Core.Notify(actor, tostring(text), "info")
    return true
end

-- =========================================================================================================
-- Module
-- =========================================================================================================

LifeRP.Core.Module("Chat", {
    version = "0.2.0",
    realm = Enums.Realm.SERVER,
    dependencies = { "Config", "Players" },
    api = { "Send", "SendSystem" },
    rawApi = { "SendSystem" },
    reload = "server/chat.lua",
    description = "Chat channels, commands and rate limiting.",

    init = function(ctx)
        ctx.Api.Send = CHAT.Send
        ctx.Api.SendSystem = CHAT.SendSystem
        ctx.SetService(CHAT)
    end,

    start = function(ctx)
        ctx.Command("help", "List available commands.", function(ply)
            printHelp(ply)
        end)

        ctx.Hook("PlayerSay", function(ply, text)
            text = U.Trim(text or "")
            if text == "" then return "" end

            local commandName, raw = text:match("^[/!]([%w_%-]+)%s*(.*)$")
            if commandName then
                if not allowMessage(ply) then return "" end
                commandName = string.lower(commandName)

                if commandName == "ooc" then
                    local message = U.SanitizeChat(raw, LifeRP.Config.Get("chat.max_length") or 200)
                    if not message then
                        Core.Notify(ply, "Write a message after /ooc.", "error")
                    elseif not channelEnabled(Enums.ChatChannel.OOC) then
                        Core.Notify(ply, "OOC chat is disabled.", "error")
                    else
                        broadcast(Enums.ChatChannel.OOC, ply, message)
                    end
                    return ""
                end

                if commandName == "me" then
                    local message = U.SanitizeChat(raw, LifeRP.Config.Get("chat.max_length") or 200)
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

            local message = U.SanitizeChat(text, LifeRP.Config.Get("chat.max_length") or 200)
            if not message then return "" end
            sentBy(ply)
            broadcast(Enums.ChatChannel.IC, ply, message)
            return ""
        end)

        ctx.Action("chat.commands", function(ply)
            local list = {}
            for _, command in ipairs(Core.GetCommands()) do
                if not command.options.hidden then
                    list[#list + 1] = { name = command.name, help = command.help }
                end
            end
            return U.Ok(list)
        end, { rate = { max = 2, window = 10 } })

        ctx.Hook("PlayerDisconnected", function(ply)
            buckets[ply] = nil
        end)
    end,

    health = function()
        return {
            channels = LifeRP.Config.Get("chat.enabled_channels"),
            rateMax = LifeRP.Config.Get("chat.rate_max"),
            rateWindow = LifeRP.Config.Get("chat.rate_window"),
        }
    end,
})
