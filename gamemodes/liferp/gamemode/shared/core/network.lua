-- =========================================================================================================
-- LifeRP / shared/core/network.lua
-- Chunked net transport: envelopes, transfers, rate limits and dispatch.
-- =========================================================================================================

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
Enums.Define("NetMessage", { "hello", "req", "reply", "push", "protocol_error" })
local Diagnostics = LifeRP.Core.Diagnostics

local NET_C2S = "liferp_net_c2s"
local NET_S2C = "liferp_net_s2c"
local CHUNK_SIZE = 48000
local MAX_CHUNKS = 32
local MAX_TRANSFER_BYTES = CHUNK_SIZE * MAX_CHUNKS
local MAX_DECOMPRESSED = 1024 * 1024
local TRANSFER_TIMEOUT = 15
local REQUEST_TIMEOUT = 25
local DEFAULT_RATE = { max = 12, window = 10 }
local GLOBAL_RATE = { max = 80, window = 10 }

Core._net = Core._net or {
    pending = {},
    pushes = {},
    incoming = {},
    buckets = {},
    sequence = 0,
    handlers = {},
}

local Net = Core._net

local function nextSequence()
    Net.sequence = Net.sequence + 1
    return Net.sequence
end

local function newRequestId()
    return string.format("c%d_%d_%d", os.time(), nextSequence(), math.random(100, 999))
end

local function newTransferId()
    return string.format("t%x_%x", os.time(), math.random(1, 2147483646))
end

local function encode(value)
    local ok, json, captured = Diagnostics.Capture(util.TableToJSON, value)
    if not ok then return nil, captured end
    if type(json) ~= "string" then return nil end
    local compressed = util.Compress(json)
    if not compressed then return nil end
    if #compressed > MAX_TRANSFER_BYTES then return nil end
    return compressed
end

local function decode(data)
    local ok, json = pcall(util.Decompress, data, MAX_DECOMPRESSED)
    if not ok or not json or #json > MAX_DECOMPRESSED then return nil end
    local parsed, value = pcall(util.JSONToTable, json)
    if not parsed or type(value) ~= "table" then return nil end
    return value
end

local function sendPackets(ply, data)
    if type(data) ~= "string" or #data == 0 then return false end
    local total = math.ceil(#data / CHUNK_SIZE)
    if total < 1 or total > MAX_CHUNKS then return false end

    local transferId = newTransferId()
    local directionMessage = SERVER and NET_S2C or NET_C2S

    for index = 0, total - 1 do
        local chunk = data:sub(index * CHUNK_SIZE + 1, (index + 1) * CHUNK_SIZE)
        net.Start(directionMessage)
        net.WriteString(transferId)
        net.WriteUInt(total, 8)
        net.WriteUInt(index, 8)
        net.WriteUInt(#chunk, 32)
        net.WriteData(chunk, #chunk)
        if SERVER then
            if not IsValid(ply) then return false end
            net.Send(ply)
        else
            net.SendToServer()
        end
    end
    return true
end

local function sendEnvelope(ply, envelope)
    envelope.v = Core.PROTOCOL
    local data, captured = encode(envelope)
    if not data then
        local context = {
            type = envelope.type,
            action = envelope.action,
            expected = "envelope serializes to compressed JSON within " .. MAX_TRANSFER_BYTES .. " bytes",
            help = "check for cyclic tables, functions/userdata or oversized payloads in the action result",
        }
        if captured then
            Diagnostics.ReportCaptured("Core", "encode_failed", captured,
                "could not encode network envelope type=" .. tostring(envelope.type) .. " action=" .. tostring(envelope.action), context)
        else
            Diagnostics.Report("Core", "encode_failed",
                "could not encode network envelope type=" .. tostring(envelope.type) .. " action=" .. tostring(envelope.action), context)
        end
        return false
    end
    return sendPackets(ply, data)
end

local function validatePayload(value, limits)
    limits = limits or {}
    local maxDepth = limits.depth or 8
    local maxKeys = limits.keys or 20000
    local maxString = limits.string or 200000
    local maxBytes = limits.bytes or 768 * 1024
    local seen = {}
    local keys, bytes = 0, 0

    local function walk(current, depth)
        local kind = type(current)
        if kind == "nil" or kind == "boolean" then return true end
        if kind == "number" then
            if not U.IsFiniteNumber(current) then return false, "invalid_number" end
            bytes = bytes + 8
            return bytes <= maxBytes, "payload_too_large"
        end
        if kind == "string" then
            if #current > maxString then return false, "string_too_long" end
            bytes = bytes + #current
            return bytes <= maxBytes, "payload_too_large"
        end
        if kind ~= "table" then return false, "unsupported_type" end
        if depth >= maxDepth then return false, "too_deep" end
        if seen[current] then return false, "cyclic_table" end
        seen[current] = true
        for key, child in pairs(current) do
            keys = keys + 1
            if keys > maxKeys then return false, "too_many_keys" end
            if type(key) ~= "string" and type(key) ~= "number" then return false, "invalid_key_type" end
            if type(key) == "string" and #key > 256 then return false, "key_too_long" end
            bytes = bytes + (type(key) == "string" and #key or 8)
            if bytes > maxBytes then return false, "payload_too_large" end
            local ok, reason = walk(child, depth + 1)
            if not ok then return false, reason end
        end
        seen[current] = nil
        return true
    end

    return walk(value, 0)
end

Core.ValidatePayload = validatePayload

local function allowRequest(ply, action, rate)
    local key = tostring(ply:SteamID64() or ply:EntIndex())
    local bucket = Net.buckets[key]
    if not bucket then
        bucket = { global = { start = CurTime(), count = 0 }, actions = {} }
        Net.buckets[key] = bucket
    end

    local function consume(entry, max, window)
        local current = CurTime()
        if current - entry.start >= window then
            entry.start = current
            entry.count = 0
        end
        if entry.count >= max then return false end
        entry.count = entry.count + 1
        return true
    end

    if not consume(bucket.global, GLOBAL_RATE.max, GLOBAL_RATE.window) then return false end

    local entry = bucket.actions[action]
    if not entry then
        entry = { start = CurTime(), count = 0 }
        bucket.actions[action] = entry
    end
    rate = rate or DEFAULT_RATE
    return consume(entry, rate.max or DEFAULT_RATE.max, rate.window or DEFAULT_RATE.window)
end

local function sendReply(ply, requestId, result)
    if not IsValid(ply) then return end
    if type(result) ~= "table" or type(result.ok) ~= "boolean" then
        Diagnostics.Report("Core", "invalid_handler_result",
            "action handler returned an invalid result (expected a result table with boolean ok)", {
                expected = "handler returns U.Ok/U.Err table or a deferred function, replies pass boolean ok",
                found = type(result),
                help = "fix the handler return path; the client receives internal_error",
            })
        result = U.Err("internal_error", "Handler returned an invalid result.")
    end
    if result.ok then
        sendEnvelope(ply, { type = "reply", id = requestId, ok = true, data = result.data })
    else
        sendEnvelope(ply, { type = "reply", id = requestId, ok = false, error = result.error })
    end
end

local function handleRequest(ply, envelope)
    if not IsValid(ply) then return end
    local action = envelope.action
    local requestId = envelope.id
    if type(action) ~= "string" or #action > 80 or not action:match("^[%a][%w_%-%.]*$") then return end
    if not U.ValidateRequestId(requestId) then return end

    local entry = Core._actions[action]
    if not entry then
        sendReply(ply, requestId, U.Err("unknown_action", "Unknown action: " .. action))
        return
    end

    if not allowRequest(ply, action, entry.rate) then
        sendReply(ply, requestId, U.Err("rate_limited", "Too many requests. Slow down."))
        return
    end

    if not Core.IsGameplayReady() then
        sendReply(ply, requestId, U.Err("server_unavailable", "LifeRP persistence is unavailable. Try again after maintenance."))
        return
    end

    local payload = envelope.data
    if payload == nil then payload = {} end
    if type(payload) ~= "table" then
        sendReply(ply, requestId, U.Err("invalid_payload", "Payload must be a table."))
        return
    end
    local valid, reason = validatePayload(payload)
    if not valid then
        sendReply(ply, requestId, U.Err("invalid_payload", "Malformed payload: " .. tostring(reason)))
        return
    end

    local ok, result, captured = Diagnostics.Capture(entry.handler, ply, payload)
    if not ok then
        Diagnostics.ReportCaptured(entry.owner or "Core", "action_failed", captured,
            "action " .. action .. " raised: " .. Diagnostics.ErrorText(captured.error), {
                action = action,
                owner = entry.owner or "Core",
                actor = tostring(ply:SteamID64() or ply:EntIndex()),
                requestId = requestId,
                expected = "action handler returns a result table or a structured U.Thrown error",
                help = "server console has the full diagnostic; the client only receives internal_error",
                error = captured.error,
            })
        sendReply(ply, requestId, U.Err("internal_error", "The action failed on the server."))
        return
    end

    if type(result) == "function" then
        local replied = false
        local function done(deferredResult)
            if replied then return end
            replied = true
            sendReply(ply, requestId, deferredResult)
        end
        local deferredOk, _, deferredCaptured = Diagnostics.Capture(result, done)
        if not deferredOk then
            Diagnostics.ReportCaptured(entry.owner or "Core", "action_deferred_failed", deferredCaptured,
                "deferred action " .. action .. " raised: " .. Diagnostics.ErrorText(deferredCaptured.error), {
                    action = action,
                    owner = entry.owner or "Core",
                    actor = tostring(ply:SteamID64() or ply:EntIndex()),
                    requestId = requestId,
                    expected = "deferred action function calls done(result) exactly once without raising",
                    error = deferredCaptured.error,
                })
            done(U.Err("internal_error", "The action failed on the server."))
        end
        timer.Simple(REQUEST_TIMEOUT, function()
            if not replied then
                replied = true
                sendReply(ply, requestId, U.Err("timeout", "The server did not finish the request in time."))
            end
        end)
        return
    end

    if type(result) ~= "table" then
        Diagnostics.Report(entry.owner or "Core", "missing_handler_result",
            "action " .. action .. " handler did not return a result table", {
                action = action,
                owner = entry.owner or "Core",
                requestId = requestId,
                expected = "handler returns U.Ok/U.Err table or a deferred function",
                found = type(result),
                help = "fix the handler return path; the client receives internal_error",
            })
        sendReply(ply, requestId, U.Err("internal_error", "Handler did not return a result."))
        return
    end
    sendReply(ply, requestId, result)
end

local function dispatchClient(envelope)
    if Core._ensureDiagnosticsCompat then Core._ensureDiagnosticsCompat() end
    if envelope.type == Enums.NetMessage.REPLY then
        local requestId = envelope.id
        local pending = Net.pending[requestId]
        if not pending then return end
        Net.pending[requestId] = nil
        local result
        if envelope.ok == true then
            result = { ok = true, data = envelope.data }
        else
            local errorInfo = type(envelope.error) == "table" and envelope.error or { code = Enums.NotifyKind.ERROR, message = "Request failed." }
            result = { ok = false, error = errorInfo }
        end
        if type(pending.callback) == "function" then
            local ok, _, captured = Diagnostics.Capture(pending.callback, result)
            if not ok then
                Diagnostics.ReportCaptured("Core", "request_callback_failed", captured,
                    "client callback for request " .. tostring(requestId) .. " raised: " .. Diagnostics.ErrorText(captured.error), {
                        requestId = requestId,
                        expected = "request callback handles the result table without raising",
                        error = captured.error,
                    })
            end
        end
    elseif envelope.type == Enums.NetMessage.PUSH then
        local action = envelope.action
        if type(action) ~= "string" then return end
        local handlers = Core._pushHandlers[action]
        if not handlers then return end
        for _, fn in pairs(handlers) do
            local ok, _, captured = Diagnostics.Capture(fn, envelope.data)
            if not ok then
                Diagnostics.ReportCaptured("Core", "push_handler_failed", captured,
                    "push handler for " .. action .. " raised: " .. Diagnostics.ErrorText(captured.error), {
                        action = action,
                        expected = "push handler consumes envelope.data without raising",
                        error = captured.error,
                    })
            end
        end
    end
end

local function showProtocolError(message)
    Core.ProtocolMismatch = true
    Core.ProtocolMessage = message
    if SERVER then return end
    chat.AddText(Color(255, 90, 90), "[LifeRP] ", Color(255, 255, 255), message)
    LifeRP.UI.Notify(message, Enums.NotifyKind.ERROR)
end

local function processIncoming(ply, data)
    local envelope = decode(data)
    if not envelope then
        Diagnostics.Report("Core", "invalid_envelope", "Dropped malformed network envelope.")
        return
    end

    if envelope.type == Enums.NetMessage.HELLO then
        if SERVER and IsValid(ply) then
            local hello = type(envelope.data) == "table" and envelope.data or {}
            local clientProtocol = tonumber(hello.protocol) or tonumber(envelope.v)
            local clientApi = tonumber(hello.apiVersion)
            if clientProtocol ~= Core.PROTOCOL or clientApi ~= Core.API_VERSION then
                local message = string.format(
                    "LifeRP protocol mismatch: client protocol %s / API %s, server requires protocol %d / API %d. Restart Garry's Mod so the addon updates, then reconnect.",
                    tostring(clientProtocol or "?"), tostring(clientApi or "?"), Core.PROTOCOL, Core.API_VERSION)
                Diagnostics.Report("Core", "protocol_mismatch", message)
                sendEnvelope(ply, { type = Enums.NetMessage.PROTOCOL_ERROR, data = {
                    message = message, serverProtocol = Core.PROTOCOL, serverApi = Core.API_VERSION,
                } })
            end
        end
        return
    end

    if envelope.type == Enums.NetMessage.PROTOCOL_ERROR and not SERVER then
        local info = type(envelope.data) == "table" and envelope.data or {}
        local message = type(info.message) == "string" and info.message
            or "LifeRP protocol mismatch. Restart Garry's Mod so the addon updates, then reconnect."
        showProtocolError(message)
        return
    end

    if envelope.v ~= Core.PROTOCOL then
        Diagnostics.Report("Core", "invalid_envelope", "Dropped malformed network envelope.")
        if SERVER and IsValid(ply) and envelope.type == Enums.NetMessage.REQ then
            local message = string.format(
                "LifeRP protocol mismatch: client protocol %s, server requires protocol %d / API %d. Restart Garry's Mod so the addon updates, then reconnect.",
                tostring(envelope.v), Core.PROTOCOL, Core.API_VERSION)
            sendEnvelope(ply, { type = Enums.NetMessage.PROTOCOL_ERROR, data = {
                message = message, serverProtocol = Core.PROTOCOL, serverApi = Core.API_VERSION,
            } })
        end
        return
    end

    if SERVER then
        if envelope.type ~= "req" then return end
        handleRequest(ply, envelope)
    else
        dispatchClient(envelope)
    end
end

local function sweepTransfers()
    local current = CurTime()
    for key, transfer in pairs(Net.incoming) do
        if current - transfer.created > TRANSFER_TIMEOUT then Net.incoming[key] = nil end
    end
end

local function receivePackets(ply)
    local transferId = net.ReadString()
    local total = net.ReadUInt(8)
    local index = net.ReadUInt(8)
    local length = net.ReadUInt(32)

    if type(transferId) ~= "string" or #transferId == 0 or #transferId > 64 then return end
    if total < 1 or total > MAX_CHUNKS or index >= total then return end
    if length < 1 or length > CHUNK_SIZE then return end

    local chunk = net.ReadData(length)
    if not chunk or #chunk ~= length then return end

    local sender = SERVER and tostring(ply:SteamID64() or ply:EntIndex()) or "server"
    local key = sender .. ":" .. transferId
    local transfer = Net.incoming[key]
    if not transfer then
        local count = 0
        local prefix = sender .. ":"
        for existingKey in pairs(Net.incoming) do
            if existingKey:sub(1, #prefix) == prefix then count = count + 1 end
        end
        if count >= 4 then return end
        transfer = { chunks = {}, received = 0, total = total, size = 0, created = CurTime() }
        Net.incoming[key] = transfer
    end
    if transfer.total ~= total or transfer.chunks[index] then return end

    transfer.chunks[index] = chunk
    transfer.received = transfer.received + 1
    transfer.size = transfer.size + #chunk
    if transfer.size > MAX_TRANSFER_BYTES then
        Net.incoming[key] = nil
        return
    end
    if transfer.received ~= transfer.total then return end

    local ordered = {}
    for i = 0, transfer.total - 1 do
        if not transfer.chunks[i] then
            Net.incoming[key] = nil
            return
        end
        ordered[#ordered + 1] = transfer.chunks[i]
    end
    Net.incoming[key] = nil
    processIncoming(ply, table.concat(ordered))
end

function Core._sendHello()
    if SERVER then return false end
    return sendEnvelope(nil, {
        type = "hello",
        data = { protocol = Core.PROTOCOL, apiVersion = Core.API_VERSION, version = Core.VERSION },
    })
end

function Core._RegisterNetwork()
    if Core._netRegistered then return end
    Core._netRegistered = true

    if SERVER then
        util.AddNetworkString(NET_C2S)
        util.AddNetworkString(NET_S2C)
        net.Receive(NET_C2S, function(_, ply)
            if not IsValid(ply) then return end
            receivePackets(ply)
        end)
    else
        net.Receive(NET_S2C, function()
            receivePackets(nil)
        end)
    end

    timer.Create("LifeRP.Core.NetSweep", 5, 0, sweepTransfers)
end

Core._DEFAULT_RATE = DEFAULT_RATE
Core._REQUEST_TIMEOUT = REQUEST_TIMEOUT
Core._nextSequence = nextSequence
Core._newRequestId = newRequestId
Core._sendEnvelope = sendEnvelope

