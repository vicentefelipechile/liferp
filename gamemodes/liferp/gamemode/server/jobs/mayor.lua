-- =========================================================================================================
-- LifeRP / server/jobs/mayor.lua
-- Mayor office: elections when the seat is empty, laws + lawboards, lockdowns,
-- wallet/property taxes, the municipal lottery and salary overrides.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Mayor = LifeRP.Core.Extend("jobs").To("mayor")
local Shared = Mayor.Category().Shared

local ELECTION_DURATION = 60
local LOCKDOWN_DURATION = 180
local LOCKDOWN_COOLDOWN = 120
local TAX_INTERVAL = 600
local LOTTERY_DURATION = 300
local LOTTERY_MIN = 30
local LOTTERY_MAX = 250
local MAX_LAWS = 5
local MAX_BOARDS = 5
local LAWBOARD_CLASS = "liferp_lawboard"

local DEFAULT_LAWS = {
    "Do not attack other citizens except in self-defence.",
    "Do not steal or break into people's homes.",
    "Money printers/drugs are illegal.",
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function metaGet(key, fallback)
    local storage = Shared.Storage
    if not storage then return fallback end
    local row = storage.Row("SELECT value FROM liferp_meta WHERE key = " .. storage.Escape(key))
    if not row then return fallback end
    local decoded = storage.JsonDecode(row.value, nil)
    if decoded == nil then return fallback end
    if type(decoded) == "table" and decoded.__lifeRP_scalar then return decoded.value end
    return decoded
end

local function metaSet(key, value)
    local storage = Shared.Storage
    if not storage then return end
    -- util.TableToJSON only encodes tables; wrap scalars so they round-trip.
    local encoded = type(value) == "table" and storage.JsonEncode(value)
        or storage.JsonEncode({ __lifeRP_scalar = true, value = value })
    storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. storage.Escape(key) .. ", " .. storage.Escape(encoded) .. ")")
end

local function notifyAll(message, kind)
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then Core.Notify(ply, message, kind or "info") end
    end
end

local function hasMayorPower(actor)
    if not IsValid(actor) then return false end
    return Core.Service("Players").HasCapability(actor, "mayor.manage") == true
end

local function mayorCharacterId()
    local players = Core.Service("Players")
    for _, ply in ipairs(player.GetAll()) do
        local character = players.GetCharacter(ply)
        if character and character.jobId == "mayor" then return character.id end
    end
    return nil
end

local function getLaws()
    local laws = metaGet("mayor.laws", nil)
    if type(laws) ~= "table" then return U.Copy(DEFAULT_LAWS) end
    return laws
end

local function broadcastLawboard()
    local text = table.concat(getLaws(), "\n")
    for _, ent in ipairs(ents.FindByClass(LAWBOARD_CLASS)) do
        if IsValid(ent) then ent:SetNW2String("LifeRP_Laws", text) end
    end
end

local function setLaws(actor, laws)
    metaSet("mayor.laws", laws)
    broadcastLawboard()
    notifyAll("The mayor updated the city laws. Read the lawboard.", "warning")
end

local function getSalaryOverride(jobId)
    local salaries = metaGet("mayor.salaries", nil)
    if type(salaries) ~= "table" then return nil end
    local value = tonumber(salaries[jobId])
    if value == nil then return nil end
    return value
end

Shared.GetSalaryOverride = getSalaryOverride
Shared.GetLaws = getLaws

-- =========================================================================================================
-- Elections
-- =========================================================================================================

local function electionState()
    local state = metaGet("mayor.election", nil)
    if type(state) ~= "table" then return nil end
    return state
end

local function saveElection(state)
    if state then metaSet("mayor.election", state) else metaSet("mayor.election", {}) end
end

local function finishElectionIfDue()
    local state = electionState()
    if not state or not state.endsAt then return end
    if Shared.now() < state.endsAt then return end

    local winnerId, winnerVotes = nil, 0
    for candidateId in pairs(state.candidates or {}) do
        local votes = 0
        for _, votedFor in pairs(state.votes or {}) do
            if votedFor == candidateId then votes = votes + 1 end
        end
        if votes > winnerVotes or (votes == winnerVotes and winnerId ~= nil and tostring(candidateId) < tostring(winnerId)) then
            winnerId, winnerVotes = candidateId, votes
        end
    end
    saveElection(nil)

    if not winnerId or winnerVotes <= 0 then
        notifyAll("The mayoral election ended with no votes. The seat stays empty.", "warning")
        return
    end

    local players = Core.Service("Players")
    local winnerPly = players.GetPlayerByCharacterId(winnerId)
    local winnerName = state.candidateNames and state.candidateNames[winnerId] or winnerId
    if IsValid(winnerPly) then
        players.RefreshJob(winnerPly, "mayor")
        players.RefreshLoadout(winnerPly)
        Core.Notify(winnerPly, "You won the mayoral election!", "success")
    end
    notifyAll(string.format("%s won the mayoral election.", winnerName), "success")
end

local function mayorTryElectionCandidate(ply, character)
    if not IsValid(ply) or not character then return nil end
    if mayorCharacterId() then return nil end

    local state = electionState()
    if not state or not state.endsAt or Shared.now() >= state.endsAt then finishElectionIfDue() end
    state = electionState()
    if not state or not state.endsAt then
        state = {
            candidates = {},
            candidateNames = {},
            votes = {},
            endsAt = Shared.now() + ELECTION_DURATION,
        }
        notifyAll("A mayoral election has started! Type /mayor to stand as a candidate, /vote <name> to vote.", "warning")
    end
    state.candidates[character.id] = true
    state.candidateNames[character.id] = ply:Nick()
    saveElection(state)
    Core.Notify(ply, string.format("You are a candidate for mayor. Votes close in %d seconds.", math.max(0, state.endsAt - Shared.now())), "success")
    return U.Ok({ election = true, jobId = "mayor", endsAt = state.endsAt })
end

Shared.MayorTryElectionCandidate = mayorTryElectionCandidate

local function castElectionVote(ply, rawName)
    local state = electionState()
    if not state or not state.endsAt or Shared.now() >= state.endsAt then return false end
    local players = Core.Service("Players")
    local character = players.GetCharacter(ply)
    if not character then return false end
    local query = string.lower(U.Trim(rawName or ""))
    if query == "" then return false end
    for candidateId, candidateName in pairs(state.candidateNames or {}) do
        if string.lower(candidateName) == query or string.find(string.lower(candidateName), query, 1, true) then
            state.votes[character.id] = candidateId
            saveElection(state)
            Core.Notify(ply, string.format("Vote recorded for %s.", candidateName), "success")
            return true
        end
    end
    Core.Notify(ply, "That candidate does not exist.", "error")
    return true
end

Shared.MayorCastVote = castElectionVote

-- =========================================================================================================
-- Taxes, lottery and lockdown
-- =========================================================================================================

local function taxPercent(key, fallback)
    local value = tonumber(metaGet(key, nil))
    if value == nil then return fallback end
    return math.Clamp(value, 0, 5)
end

local function runTaxes()
    local economy = Core.Service("Economy")
    local players = Core.Service("Players")
    local mayorId = mayorCharacterId()
    local walletPct = taxPercent("mayor.tax_wallet_pct", 2)
    local propertyPct = taxPercent("mayor.tax_property_pct", 2)

    local lastWallet = tonumber(metaGet("mayor.last_wallet_tax", 0)) or 0
    if Shared.now() - lastWallet >= TAX_INTERVAL then
        metaSet("mayor.last_wallet_tax", Shared.now())
        if walletPct > 0 then
            for _, ply in ipairs(player.GetAll()) do
                if IsValid(ply) and ply:Alive() then
                    local character = players.GetCharacter(ply)
                    if character then
                        local balance = economy.balanceOf and economy.balanceOf(character.id) or 0
                        local amount = math.floor(balance * walletPct / 100)
                        if amount > 0 then
                            local ok = pcall(economy.Debit, character.id, amount, "Wallet tax", Shared.Storage.GenerateId("wtax"), Core.Console)
                            if ok and mayorId and mayorId ~= character.id then
                                pcall(economy.Credit, mayorId, amount, "Wallet tax collected", Shared.Storage.GenerateId("wtaxc"), Core.Console)
                            end
                            Core.Notify(ply, string.format("Wallet tax paid: %d.", amount), "info")
                        end
                    end
                end
            end
        end
    end

    local lastProperty = tonumber(metaGet("mayor.last_property_tax", 0)) or 0
    if propertyPct > 0 and Shared.now() - lastProperty >= TAX_INTERVAL then
        metaSet("mayor.last_property_tax", Shared.now())
        local onlineJobs = {}
        for _, ply in ipairs(player.GetAll()) do
            local character = players.GetCharacter(ply)
            if character then onlineJobs[character.id] = character.jobId end
        end
        local rows = Shared.Storage.Query("SELECT price AS price, owner_character_id AS character_id"
            .. " FROM liferp_properties"
            .. " WHERE owner_character_id IS NOT NULL AND owner_character_id <> ''")
        if rows then
            for _, row in ipairs(rows) do
                if (onlineJobs[row.character_id] or "citizen") == "citizen" then
                    local amount = math.floor((tonumber(row.price) or 0) * propertyPct / 100)
                    if amount > 0 then
                        local ok = pcall(economy.Debit, row.character_id, amount, "Property tax", Shared.Storage.GenerateId("ptax"), Core.Console)
                        if ok and mayorId and mayorId ~= row.character_id then
                            pcall(economy.Credit, mayorId, amount, "Property tax collected", Shared.Storage.GenerateId("ptaxc"), Core.Console)
                        end
                    end
                end
            end
        end
    end
end

local function lotteryState()
    local state = metaGet("mayor.lottery", nil)
    if type(state) ~= "table" or not state.cost then return nil end
    return state
end

local function drawLottery()
    local state = lotteryState()
    if not state then return false end
    metaSet("mayor.lottery", {})
    local entrants = {}
    for characterId in pairs(state.entrants or {}) do entrants[#entrants + 1] = characterId end
    if #entrants == 0 then
        notifyAll("The city lottery ended with no entrants.", "warning")
        return true
    end
    local winnerId = entrants[math.random(#entrants)]
    local economy = Core.Service("Economy")
    pcall(economy.Credit, winnerId, state.pot or 0, "City lottery prize", Shared.Storage.GenerateId("lottery"), Core.Console)
    local winnerPly = Core.Service("Players").GetPlayerByCharacterId(winnerId)
    local winnerName = IsValid(winnerPly) and winnerPly:Nick() or tostring(winnerId)
    notifyAll(string.format("%s won the city lottery and received %d.", winnerName, state.pot or 0), "success")
    return true
end

local function tick()
    finishElectionIfDue()

    local lockdownUntil = tonumber(metaGet("mayor.lockdown_until", 0)) or 0
    local wasLocked = metaGet("mayor.lockdown_active", false) == true
    if wasLocked and Shared.now() >= lockdownUntil then
        metaSet("mayor.lockdown_active", false)
        metaSet("mayor.lockdown_cooldown_until", Shared.now() + LOCKDOWN_COOLDOWN)
        notifyAll("The lockdown has been lifted.", "success")
    end

    local lottery = lotteryState()
    if lottery and lottery.endsAt and Shared.now() >= lottery.endsAt then drawLottery() end

    runTaxes()
end

local function resetMayorStateOnStart()
    -- Mayoral session state does not survive a restart (AGENTS.md §6.2): laws,
    -- salary overrides and tax rates return to config defaults, any lottery
    -- pot is refunded to its entrants, and election/lockdown are cleared.
    local lottery = lotteryState()
    if lottery then
        local economy = Core.Service("Economy")
        for characterId in pairs(lottery.entrants or {}) do
            pcall(economy.Credit, characterId, lottery.cost or 0, "City lottery refund", Shared.Storage.GenerateId("lotteryrefund"), Core.Console)
        end
    end
    local keys = {
        "mayor.laws", "mayor.salaries", "mayor.tax_wallet_pct", "mayor.tax_property_pct",
        "mayor.last_wallet_tax", "mayor.last_property_tax", "mayor.election", "mayor.lottery",
        "mayor.lockdown_active", "mayor.lockdown_until", "mayor.lockdown_cooldown_until",
    }
    Shared.Storage.Transaction(function()
        for _, key in ipairs(keys) do
            Shared.Storage.Query("DELETE FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(key))
        end
    end)
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Mayor.Start(function()
    resetMayorStateOnStart()
    Mayor.Timer(5, 0, tick)

    Mayor.Command("mayor", "Stand as a candidate for mayor (when the seat is empty).", function(ply)
        local character = Core.Service("Players").GetCharacter(ply)
        if not character then
            Core.Notify(ply, "Select a character first.", "error")
            return
        end
        local result = mayorTryElectionCandidate(ply, character)
        if not result then Core.Notify(ply, "The mayor seat is not empty.", "warning") end
    end)

    Mayor.Command("vote", "Vote in the mayoral election (or the demote vote). Usage: /vote <name>|yes|no", function(ply, args)
        if castElectionVote(ply, args[1]) then return end
        local police = Core.Service("Police")
        if police and police.CastDemoteVote then
            local result = police.CastDemoteVote(ply, string.lower(args[1] or ""))
            if result and not result.ok then Core.Notify(ply, result.error.message, "error") end
        else
            Core.Notify(ply, "There is no election or vote in progress.", "warning")
        end
    end)

    Mayor.Command("mayorlaw", "Add a city law (mayor only). Usage: /mayorlaw <text>", function(ply, args)
        if not hasMayorPower(ply) then Core.Notify(ply, "Only the mayor can do that.", "error") return end
        local text = U.SanitizeChat(table.concat(args or {}, " "), 160)
        if not text or text == "" then Core.Notify(ply, "Write the law text.", "warning") return end
        local laws = getLaws()
        if #laws >= MAX_LAWS then Core.Notify(ply, "The law list is full.", "error") return end
        laws[#laws + 1] = text
        setLaws(ply, laws)
    end)

    Mayor.Command("clearlaws", "Reset the city laws to the defaults (mayor only).", function(ply)
        if not hasMayorPower(ply) then Core.Notify(ply, "Only the mayor can do that.", "error") return end
        setLaws(ply, U.Copy(DEFAULT_LAWS))
    end)

    Mayor.Command("lawboard", "Place a law board showing the city laws (mayor only).", function(ply)
        if not hasMayorPower(ply) then Core.Notify(ply, "Only the mayor can do that.", "error") return end
        if #ents.FindByClass(LAWBOARD_CLASS) >= MAX_BOARDS then Core.Notify(ply, "Too many law boards.", "error") return end
        local ent = ents.Create(LAWBOARD_CLASS)
        if not IsValid(ent) then Core.Notify(ply, "Could not create the law board.", "error") return end
        local pos = ply:GetPos() + ply:GetAimVector() * 60
        pos.z = ply:GetPos().z
        ent:SetPos(pos)
        ent:SetAngles(Angle(0, ply:EyeAngles().y, 0))
        ent:Spawn()
        if ent.CPPISetOwner then ent:CPPISetOwner(ply) end
        ent:SetNW2String("LifeRP_Laws", table.concat(getLaws(), "\n"))
        Core.Notify(ply, "Law board placed.", "success")
    end)

    Mayor.Command("lockdown", "Start or lift the city lockdown (mayor only).", function(ply)
        if not hasMayorPower(ply) then Core.Notify(ply, "Only the mayor can do that.", "error") return end
        local active = metaGet("mayor.lockdown_active", false) == true
        if active then
            metaSet("mayor.lockdown_active", false)
            metaSet("mayor.lockdown_until", Shared.now())
            metaSet("mayor.lockdown_cooldown_until", Shared.now() + LOCKDOWN_COOLDOWN)
            notifyAll("The lockdown has been lifted by the mayor.", "success")
            return
        end
        local cooldownUntil = tonumber(metaGet("mayor.lockdown_cooldown_until", 0)) or 0
        if Shared.now() < cooldownUntil then
            Core.Notify(ply, string.format("Lockdown is on cooldown for %d more seconds.", cooldownUntil - Shared.now()), "warning")
            return
        end
        metaSet("mayor.lockdown_active", true)
        metaSet("mayor.lockdown_until", Shared.now() + LOCKDOWN_DURATION)
        notifyAll("LOCKDOWN: all citizens must return to their homes immediately. The police will enforce it.", "warning")
    end)

    Mayor.Command("lottery", "Start the city lottery (mayor) or draw it. Usage: /lottery [cost]", function(ply, args)
        if not hasMayorPower(ply) then Core.Notify(ply, "Only the mayor can do that.", "error") return end
        if lotteryState() then
            if drawLottery() then Core.Notify(ply, "Lottery drawn.", "success") end
            return
        end
        local cost = U.ToInt(args[1], LOTTERY_MIN, LOTTERY_MAX)
        if not cost then
            Core.Notify(ply, string.format("Usage: /lottery <cost between %d and %d>", LOTTERY_MIN, LOTTERY_MAX), "warning")
            return
        end
        metaSet("mayor.lottery", { cost = cost, pot = 0, entrants = {}, endsAt = Shared.now() + LOTTERY_DURATION })
        notifyAll(string.format("The mayor opened the city lottery! Entry costs %d. Type /lotteryjoin to enter.", cost), "success")
    end)

    Mayor.Command("lotteryjoin", "Enter the city lottery.", function(ply)
        local state = lotteryState()
        if not state then Core.Notify(ply, "There is no lottery in progress.", "warning") return end
        local character = Core.Service("Players").GetCharacter(ply)
        if not character then Core.Notify(ply, "Select a character first.", "error") return end
        if state.entrants[character.id] then Core.Notify(ply, "You already entered the lottery.", "warning") return end
        local economy = Core.Service("Economy")
        local ok, err = pcall(economy.Debit, character.id, state.cost, "Lottery entry", Shared.Storage.GenerateId("lotteryjoin"), ply)
        if not ok then
            Core.Notify(ply, "You cannot afford the lottery entry.", "error")
            return
        end
        state.entrants[character.id] = true
        state.pot = (state.pot or 0) + state.cost
        metaSet("mayor.lottery", state)
        Core.Notify(ply, string.format("Entered the lottery for %d. Good luck!", state.cost), "success")
    end)

    Mayor.Command("settax", "Set a tax percent (mayor only). Usage: /settax wallet|property <0-5>", function(ply, args)
        if not hasMayorPower(ply) then Core.Notify(ply, "Only the mayor can do that.", "error") return end
        local kind = string.lower(args[1] or "")
        local pct = tonumber(args[2])
        if (kind ~= "wallet" and kind ~= "property") or pct == nil then
            Core.Notify(ply, "Usage: /settax wallet|property <0-5>", "warning")
            return
        end
        metaSet(kind == "wallet" and "mayor.tax_wallet_pct" or "mayor.tax_property_pct", math.Clamp(pct, 0, 5))
        Core.Notify(ply, "Tax updated.", "success")
    end)

    Mayor.Command("setsalary", "Override a job salary (mayor only). Usage: /setsalary <jobId> <amount>", function(ply, args)
        if not hasMayorPower(ply) then Core.Notify(ply, "Only the mayor can do that.", "error") return end
        local job = Shared.jobById(args[1])
        local amount = U.ToInt(args[2], 0, 100000)
        if not job or amount == nil then
            Core.Notify(ply, "Usage: /setsalary <jobId> <amount>", "warning")
            return
        end
        local salaries = metaGet("mayor.salaries", {}) or {}
        salaries[job.id] = amount
        metaSet("mayor.salaries", salaries)
        Core.Notify(ply, string.format("Salary for %s set to %d.", job.name, amount), "success")
    end)
end)
