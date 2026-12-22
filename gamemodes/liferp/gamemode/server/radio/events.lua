-- =========================================================================================================
-- LifeRP / server/radio/events.lua
-- Call-in contest: listeners pay to enter, the host picks a winner and keeps a cut.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Events = LifeRP.Core.Extend("radio").To("events")
local Shared = Events.Category().Shared

local QUESTION_MAX = 120
local ANSWER_MAX = 80
local MAX_ENTRIES = 24

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function findEntry(contest, characterId)
    for _, entry in ipairs(contest.entries or {}) do
        if entry.characterId == characterId then return entry end
    end
    return nil
end

local function refundContest(contest, actor, requestId)
    local economy = Core.Service("Economy")
    for _, entry in ipairs(contest.entries or {}) do
        if (tonumber(entry.fee) or 0) > 0 then
            economy.Credit(entry.characterId, entry.fee, "Radio contest refund",
                requestId .. "_" .. tostring(entry.characterId), actor)
            local ply = Core.Service("Players").GetPlayerByCharacterId(entry.characterId)
            if ply then
                economy.SendState(ply)
                Core.Notify(ply, "The radio contest was cancelled and your entry was returned.", "warning")
            end
        end
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function startContest(actor, question, fee, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.startContest")
        if existing then return existing end
        local character = Shared.requireHost(actor)
        if Shared.contest and Shared.contest.open then
            Shared.throw("contest_open", "Finish or cancel the current contest first.")
        end
        question = U.SanitizeChat(question or "", QUESTION_MAX)
        if not question or question == "" then Shared.throw("invalid_question", "Write a contest question.") end
        fee = U.ToInt(fee, 0, 1000000)
        if not fee then Shared.throw("invalid_amount", "Enter a valid entry fee.") end
        Shared.contest = {
            id = Shared.Storage.GenerateId("contest"),
            question = question,
            fee = fee,
            pot = 0,
            open = true,
            hostId = character.id,
            entries = {},
        }
        Shared.saveState()
        Shared.storeRequest(requestId, "radio.startContest", actor, character.id, { contestId = Shared.contest.id })
        Shared.pushState()
        Core.Notify(actor, "Call-in contest started.", "success")
        Core.PushAll("radio.contest", { question = question, fee = fee })
        return U.Ok({ contestId = Shared.contest.id })
    end)
end

local function joinContest(actor, answer, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not actor:Alive() then return U.Err("dead", "Wait until you respawn.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.joinContest")
        if existing then return existing end
        local character = Shared.characterOf(actor)
        if not character then Shared.throw("no_character", "Select a character first.") end
        if character.arrested then Shared.throw("arrested", "You cannot enter while arrested.") end
        local contest = Shared.contest
        if type(contest) ~= "table" or contest.open ~= true then
            Shared.throw("no_contest", "There is no open contest.")
        end
        if not Shared.nearPoweredRadio(actor) and not Shared.isHost(actor) then
            Shared.throw("no_radio", "Stand near a powered radio to call in.")
        end
        if findEntry(contest, character.id) then Shared.throw("already_entered", "You already entered this contest.") end
        if #(contest.entries or {}) >= MAX_ENTRIES then Shared.throw("contest_full", "The contest is full.") end
        answer = U.SanitizeChat(answer or "", ANSWER_MAX)
        if not answer or answer == "" then Shared.throw("invalid_answer", "Write a short answer.") end
        local fee = tonumber(contest.fee) or 0
        local economy = Core.Service("Economy")
        Shared.Storage.Transaction(function()
            if fee > 0 then
                local cash = economy.GetBalance(character.id)
                if cash == nil or cash < fee then Shared.throw("insufficient_funds", "You do not have enough money.") end
                economy.Debit(character.id, fee, "Radio contest entry", requestId, actor)
            end
            contest.entries[#contest.entries + 1] = {
                characterId = character.id,
                name = character.name or "Unknown",
                answer = answer,
                fee = fee,
            }
            contest.pot = (tonumber(contest.pot) or 0) + fee
            Shared.contest = contest
            Shared.saveState()
            Shared.storeRequest(requestId, "radio.joinContest", actor, character.id, { contestId = contest.id })
        end)
        economy.SendState(actor)
        Shared.pushState()
        Core.Notify(actor, "You entered the radio contest.", "success")
        local host = Shared.hostPlayer()
        if host then Core.Notify(host, character.name .. " called in.", "info") end
        return U.Ok({ contestId = contest.id, pot = contest.pot })
    end)
end

local function pickWinner(actor, winnerId, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.pickWinner")
        if existing then return existing end
        local character = Shared.requireHost(actor)
        local contest = Shared.contest
        if type(contest) ~= "table" or contest.open ~= true then
            Shared.throw("no_contest", "There is no open contest.")
        end
        local winner = findEntry(contest, winnerId)
        if not winner then Shared.throw("winner_missing", "Pick someone who entered.") end
        local pot = tonumber(contest.pot) or 0
        local hostPercent = tonumber(Shared.cfg("contest_host_percent", Shared.CONTEST_HOST_PERCENT)) or Shared.CONTEST_HOST_PERCENT
        local winnerCut, hostCut = Shared.contestSplit(pot, hostPercent)
        local economy = Core.Service("Economy")
        Shared.Storage.Transaction(function()
            if winnerCut > 0 then economy.Credit(winner.characterId, winnerCut, "Radio contest prize", requestId, actor) end
            if hostCut > 0 then economy.Credit(character.id, hostCut, "Radio contest host cut", requestId .. "_host", actor) end
            contest.open = false
            contest.winnerId = winner.characterId
            Shared.contest = contest
            Shared.saveState()
            Shared.storeRequest(requestId, "radio.pickWinner", actor, character.id, {
                winnerId = winner.characterId, winnerCut = winnerCut, hostCut = hostCut,
            })
        end)
        economy.SendState(actor)
        local winnerPly = Core.Service("Players").GetPlayerByCharacterId(winner.characterId)
        if winnerPly then
            economy.SendState(winnerPly)
            Core.Notify(winnerPly, "You won the radio contest.", "success")
        end
        Shared.pushState()
        Core.Notify(actor, "Contest winner paid.", "success")
        return U.Ok({ winnerId = winner.characterId, winnerCut = winnerCut, hostCut = hostCut })
    end)
end

local function cancelContest(actor, requestId)
    if not IsValid(actor) then return U.Err("invalid_actor", "Invalid player.") end
    if not U.ValidateRequestId(requestId) then return U.Err("invalid_request", "Invalid request id.") end
    return U.Try(function()
        local existing = Shared.requestResult(requestId, "radio.cancelContest")
        if existing then return existing end
        local character = Shared.requireHost(actor)
        local contest = Shared.contest
        if type(contest) ~= "table" or contest.open ~= true then
            Shared.throw("no_contest", "There is no open contest.")
        end
        Shared.Storage.Transaction(function()
            refundContest(contest, actor, requestId)
            contest.open = false
            Shared.contest = contest
            Shared.saveState()
            Shared.storeRequest(requestId, "radio.cancelContest", actor, character.id, { contestId = contest.id })
        end)
        Shared.pushState()
        Core.Notify(actor, "Contest cancelled.", "success")
        return U.Ok({ contestId = contest.id })
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Events.Start(function()
    Events.Action("radio.startContest", function(ply, data)
        return startContest(ply, data and data.question, data and data.fee, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Events.Action("radio.joinContest", function(ply, data)
        return joinContest(ply, data and data.answer, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Events.Action("radio.pickWinner", function(ply, data)
        return pickWinner(ply, data and data.winnerId, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })

    Events.Action("radio.cancelContest", function(ply, data)
        return cancelContest(ply, data and data.requestId)
    end, { rate = { max = 4, window = 10 } })
end)
