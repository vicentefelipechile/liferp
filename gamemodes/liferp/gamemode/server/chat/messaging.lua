-- =========================================================================================================
-- LifeRP / server/chat/messaging.lua
-- Job group chat, per-job agendas, admin questions/admintell and ammo giving for the chat category.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Messaging = LifeRP.Core.Extend("chat").To("messaging")
local Shared = Messaging.Category().Shared

Shared.questions = Shared.questions or {}

local AGENDA_MAX_LENGTH = 200
local QUESTION_MAX_LENGTH = 200

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function metaGet(key, fallback)
    local row = Shared.Storage.Row("SELECT value FROM liferp_meta WHERE key = " .. Shared.Storage.Escape(key))
    if not row then return fallback end
    local decoded = Shared.Storage.JsonDecode(row.value, nil)
    if decoded == nil then return fallback end
    return decoded
end

local function metaSet(key, value)
    Shared.Storage.Query("INSERT OR REPLACE INTO liferp_meta(key, value) VALUES("
        .. Shared.Storage.Escape(key) .. ", " .. Shared.Storage.Escape(Shared.Storage.JsonEncode(value)) .. ")")
end

local function findPlayerByName(name)
    if not name or name == "" then return nil, "Write a player name." end
    local needle = string.lower(name)
    local partial
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            local nick = string.lower(ply:Nick())
            if nick == needle then return ply end
            if string.find(nick, needle, 1, true) and not partial then partial = ply end
        end
    end
    if partial then return partial end
    return nil, "Player not found: " .. name
end

local function characterOf(ply)
    return Core.Service("Players").GetCharacter(ply)
end

local function jobOf(ply)
    local character = characterOf(ply)
    return character and character.jobId or nil
end

local function canEditAgenda(ply)
    local players = Core.Service("Players")
    return players.HasCapability(ply, "agenda.edit")
        or players.HasCapability(ply, "mayor.manage")
        or players.HasCapability(ply, "police.chief")
end

local function agendaKey(jobId)
    return "agenda." .. jobId
end

local function jobNameOf(jobId)
    for _, job in ipairs(LifeRP.Config.Get("jobs")) do
        if job.id == jobId then return job.name end
    end
    return jobId
end

local function cleanText(args, first, maxLength)
    local text = table.concat(args or {}, " ", first)
    return U.SanitizeChat(text, maxLength)
end

local function featureEnabled(ply, key, label)
    if LifeRP.Config.Get(key) then return true end
    Core.Notify(ply, label .. " is disabled on this server.", "error")
    return false
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function jobChat(ply, args)
    if not featureEnabled(ply, "chat.jobchat_enabled", "Job chat") then return end
    local jobId = jobOf(ply)
    if not jobId then Core.Notify(ply, "Select a character first.", "error") return end
    local message = cleanText(args, 1, LifeRP.Config.Get("chat.max_length"))
    if not message then Core.Notify(ply, "Write a message after /j.", "error") return end
    local prefix = string.format("[%s] %s: ", jobNameOf(jobId), ply:Nick())
    local categories = Core.Service("categories")
    for _, target in ipairs(player.GetAll()) do
        if IsValid(target) then
            local targetJob = jobOf(target)
            if targetJob == jobId or categories.IsAdminJobId(targetJob) then
                target:ChatPrint(prefix .. message)
            end
        end
    end
end

local function readAgenda(ply)
    if not featureEnabled(ply, "chat.agenda_enabled", "Agendas") then return end
    local jobId = jobOf(ply)
    if not jobId then Core.Notify(ply, "Select a character first.", "error") return end
    local text = metaGet(agendaKey(jobId), "")
    if text == "" then
        ply:ChatPrint(string.format("[Agenda — %s] No agenda has been set yet.", jobNameOf(jobId)))
    else
        ply:ChatPrint(string.format("[Agenda — %s] %s", jobNameOf(jobId), text))
    end
end

local function writeAgenda(ply, args)
    if not featureEnabled(ply, "chat.agenda_enabled", "Agendas") then return end
    local jobId = jobOf(ply)
    if not jobId then Core.Notify(ply, "Select a character first.", "error") return end
    if not canEditAgenda(ply) then
        Core.Notify(ply, "Only job leaders (mayor, police chief) can edit the agenda.", "error")
        return
    end
    local text = cleanText(args, 1, AGENDA_MAX_LENGTH)
    if not text then Core.Notify(ply, "Write the agenda text after /setagenda.", "error") return end
    metaSet(agendaKey(jobId), text)
    LifeRP.Admin.Audit(ply, "chat.agenda", jobId, { length = #text })
    Core.Notify(ply, "Agenda updated.", "success")
end

local function askQuestion(ply, args)
    if not featureEnabled(ply, "chat.questions_enabled", "Admin questions") then return end
    if characterOf(ply) == nil then Core.Notify(ply, "Select a character first.", "error") return end
    local text = cleanText(args, 1, QUESTION_MAX_LENGTH)
    if not text then Core.Notify(ply, "Write your question after /question.", "error") return end
    Shared.questions[ply] = { text = text, at = os.time() }
    LifeRP.Admin.Audit(ply, "chat.question", ply:SteamID64(), { length = #text })
    Core.Notify(ply, "Your question was sent to the admins. Use /questions is admin-only; wait for a reply.", "success")
    for _, admin in ipairs(player.GetAll()) do
        if IsValid(admin) and admin:IsAdmin() then
            admin:ChatPrint(string.format("[Question] %s: %s — reply with /answer %s <text>", ply:Nick(), text, ply:Nick()))
        end
    end
end

local function listQuestions(ply)
    if not featureEnabled(ply, "chat.questions_enabled", "Admin questions") then return end
    if not ply:IsAdmin() then Core.Notify(ply, "Only admins can list questions.", "error") return end
    local any = false
    for asker, data in pairs(Shared.questions) do
        if IsValid(asker) then
            any = true
            ply:ChatPrint(string.format("[Question] %s: %s", asker:Nick(), data.text))
        end
    end
    if not any then Core.Notify(ply, "No pending questions.", "info") end
end

local function answerQuestion(ply, args)
    if not featureEnabled(ply, "chat.questions_enabled", "Admin questions") then return end
    if not ply:IsAdmin() then Core.Notify(ply, "Only admins can answer questions.", "error") return end
    local target, message = findPlayerByName(args[1])
    if not target then Core.Notify(ply, message, "error") return end
    local text = cleanText(args, 2, QUESTION_MAX_LENGTH)
    if not text then Core.Notify(ply, "Write the answer after the player name.", "error") return end
    Shared.questions[target] = nil
    target:ChatPrint(string.format("[Admin reply] %s", text))
    LifeRP.Admin.Audit(ply, "chat.answer", target:SteamID64(), { length = #text })
    Core.Notify(ply, "Answer sent.", "success")
end

local function adminTell(ply, args)
    if not featureEnabled(ply, "chat.admintell_enabled", "Admin tell") then return end
    if not ply:IsAdmin() then Core.Notify(ply, "Only admins can use /admintell.", "error") return end
    local target, message = findPlayerByName(args[1])
    if not target then Core.Notify(ply, message, "error") return end
    local text = cleanText(args, 2, QUESTION_MAX_LENGTH)
    if not text then Core.Notify(ply, "Write the message after the player name.", "error") return end
    target:ChatPrint(string.format("[Admin] %s", text))
    LifeRP.Admin.Audit(ply, "chat.admintell", target:SteamID64(), { length = #text })
end

local function giveAmmo(ply, args)
    if not featureEnabled(ply, "chat.giveammo_enabled", "Give ammo") then return end
    local target, message = findPlayerByName(args[1])
    if not target then Core.Notify(ply, message, "error") return end
    if target == ply then Core.Notify(ply, "You cannot give ammo to yourself.", "error") return end
    local weapon = ply:GetActiveWeapon()
    if not IsValid(weapon) then Core.Notify(ply, "Hold a weapon first.", "error") return end
    local ammoType = weapon:GetPrimaryAmmoType()
    if ammoType < 0 then Core.Notify(ply, "This weapon has no ammo to give.", "error") return end
    local amount = math.floor(tonumber(args[2]) or 0)
    local reserve = ply:GetAmmoCount(ammoType)
    if amount <= 0 or amount > reserve then
        Core.Notify(ply, string.format("Invalid amount. You carry %d reserve ammo for this weapon.", reserve), "error")
        return
    end
    ply:RemoveAmmo(amount, ammoType)
    target:GiveAmmo(amount, ammoType, true)
    Core.Notify(ply, string.format("Gave %d ammo to %s.", amount, target:Nick()), "success")
    Core.Notify(target, string.format("%s gave you %d ammo.", ply:Nick(), amount), "success")
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Messaging.Init(function(ctx)
    Shared.Storage = ctx.Service("Storage")
end)

Messaging.Start(function()
    Messaging.Command("j", "Send a message to your job group chat.", jobChat)
    Messaging.Command("jobchat", "Send a message to your job group chat.", jobChat)
    Messaging.Command("agenda", "Read your job agenda.", readAgenda)
    Messaging.Command("setagenda", "Set your job agenda (job leaders only).", writeAgenda)
    Messaging.Command("question", "Ask the admins a question. Usage: /question <text>", askQuestion)
    Messaging.Command("questions", "List pending player questions (admins only).", listQuestions)
    Messaging.Command("answer", "Answer a player's question (admins only). Usage: /answer <name> <text>", answerQuestion)
    Messaging.Command("admintell", "Send a private admin message. Usage: /admintell <name> <text>", adminTell)
    Messaging.Command("giveammo", "Give reserve ammo of your current weapon. Usage: /giveammo <name> <amount>", giveAmmo)

    Messaging.Hook("PlayerDisconnected", function(ply)
        Shared.questions[ply] = nil
    end)
end)
