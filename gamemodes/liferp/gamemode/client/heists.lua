-- =========================================================================================================
-- LifeRP / client/heists.lua
-- Client presentation for vault cash, raid alerts, police halo and the wash panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Heists = LifeRP.Core.Extend("heists")
local Shared = Heists.Shared

local HALO_COLOR = Color(255, 255, 255)
local RING_SEGMENTS = 36
local WASH_TITLE_HEIGHT = 24
local WASH_HINT_HEIGHT = 22
local WASH_BUTTON_WIDTH = 160

Shared.state = Shared.state or { vaults = {}, washers = {}, raids = {}, wanted = {} }
Shared.alert = Shared.alert or nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function isPolice()
    local job = UI.State and UI.State.job
    if not job or type(job.capabilities) ~= "table" then return false end
    for _, capability in ipairs(job.capabilities) do
        if capability == "police.arrest" then return true end
    end
    return false
end

local function raidRemaining(raid)
    local remaining = tonumber(raid.remaining) or 0
    local receivedAt = tonumber(Shared.stateReceivedAt) or CurTime()
    if raid.phase == "join" or raid.phase == "hold" then
        remaining = remaining - math.max(0, CurTime() - receivedAt)
    end
    return math.max(0, remaining)
end

local function activeRaidForVault(vaultId)
    for _, raid in ipairs(Shared.state.raids or {}) do
        if raid.vaultId == vaultId then return raid end
    end
    return nil
end

local function drawVaultPanel(ent, ply)
    local WL = LifeRP.WorldLabels
    if not WL then return end
    local currency = UI.State and UI.State.currency or "$"
    local cash = ent:GetNWInt("LifeRP.HeistCash", 0)
    local vaultMax = math.max(1, tonumber(Shared.state.vaultMax) or 50000)
    local raid = activeRaidForVault(ent:GetNWString("LifeRP.HeistVault", ""))
    local accent = Color(86, 190, 176, 255)
    local gauge = { label = "DINERO", value = WL.FormatMoney(cash, currency), fraction = cash / vaultMax, color = accent }
    local boxes, footer

    if raid then
        local remaining = raidRemaining(raid)
        local robbersText = #(raid.robbers or {}) > 0 and table.concat(raid.robbers, ", ") or "Ninguno"
        if #robbersText > 34 then robbersText = string.sub(robbersText, 1, 32) .. "..." end
        accent = Color(255, 82, 72, 255)
        gauge.color = accent
        if raid.phase == "join" then
            boxes = {
                { title = "PRÓXIMO ASALTO", value = WL.FormatTime(remaining), big = true },
                { title = "LADRÓNES", value = robbersText },
            }
            footer = "Reuniendo compañeros para el asalto..."
        else
            boxes = {
                { title = "TIEMPO DE ROBO", value = WL.FormatTime(remaining), big = true },
                { title = "LADRÓNES", value = robbersText },
            }
            footer = "¡ASALTO EN CURSO! La policía fue alertada"
        end
    else
        local minCash = tonumber(Shared.state.vaultMin) or 1000
        boxes = {
            { title = "ESTADO", value = cash >= minCash and "Disponible" or "Sin fondos suficientes" },
            { title = "ROBO", value = "Usa E para asaltar" },
        }
        footer = "LifeRP Bank · Vault"
    end

    local pos, angle, panelScale = WL.BillboardPosition(ent, ply)
    WL.DrawPanel({
        pos = pos, angle = angle, scale = panelScale, width = 470, height = 290,
        title = "LifeRP Bank", subtitle = "BANCO / BANK VAULT", accent = accent,
        gauge = gauge, boxes = boxes, footer = footer,
    })
end

local function drawWasherPanel(ent, ply)
    local WL = LifeRP.WorldLabels
    if not WL then return end
    local percent = math.max(1, math.min(100, tonumber(Shared.state.washPercent) or 100))
    local accent = Color(104, 214, 128, 255)
    local pos, angle, panelScale = WL.BillboardPosition(ent, ply)
    WL.DrawPanel({
        pos = pos, angle = angle, scale = panelScale, width = 440, height = 282,
        title = "LifeRP Bank", subtitle = "LAVADORA / MONEY WASHER", accent = accent,
        gauge = { label = "LAVADO", value = tostring(percent) .. "%", fraction = percent / 100, color = accent },
        boxes = {
            { title = "ESTADO", value = "Lista" },
            { title = "USO", value = "Usa E con bolsas sucias" },
        },
        footer = "Lava el dinero sucio de los asaltos",
    })
end
local function drawRadius(raid)
    local origin = Vector(raid.x or 0, raid.y or 0, (raid.z or 0) + 4)
    local radius = tonumber(raid.radius) or 400
    local last
    for index = 0, RING_SEGMENTS do
        local angle = (index / RING_SEGMENTS) * math.pi * 2
        local point = origin + Vector(math.cos(angle) * radius, math.sin(angle) * radius, 0)
        if last then render.DrawLine(last, point, Color(220, 60, 60), true) end
        last = point
    end
end

local function requestId()
    return string.format("wash.%d.%d", os.time(), math.random(100000, 999999))
end

local function buildWash(scroll)
    local content = UI.FillScroll(scroll)
    local title = UI.Label(content, "Wash dirty money bags from a bank heist.", "LifeRP.Subtitle", UI.Theme.text)
    title:Dock(TOP)
    title:SetTall(WASH_TITLE_HEIGHT)
    local hint = UI.Label(content, "Stand next to the washer. The payout uses the configured wash percent.", "LifeRP.Body", UI.Theme.muted)
    hint:Dock(TOP)
    hint:SetTall(WASH_HINT_HEIGHT)
    hint:DockMargin(0, UI.Spacing.xs, 0, UI.Spacing.md)
    local actions = UI.Toolbar(content)
    local wash = UI.Button(actions, "Wash bags", function()
        Core.Request("heists.wash", { requestId = requestId() }, function(result)
            if result.ok then
                UI.Notify("Dirty money washed.", "success")
            else
                UI.Notify(result.error and result.error.message or "Could not wash the bags.", "error")
            end
        end)
    end)
    wash:SetWide(WASH_BUTTON_WIDTH)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function applyState(data)
    if type(data) ~= "table" then return end
    Shared.state = data
    Shared.stateReceivedAt = CurTime()
    local holding = false
    for _, raid in ipairs(data.raids or {}) do
        if raid.phase == "hold" then holding = true break end
    end
    if not holding then Shared.alert = nil end
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Heists.Start(function()
    Heists.OnPush("heists.state", applyState)

    Heists.OnPush("heists.alert", function(data)
        if type(data) ~= "table" then return end
        Shared.alert = data
        if isPolice() then
            UI.Notify("Bank alarm: a heist is in progress.", "warning")
        end
    end)

    Heists.Hook("InitPostEntity", function()
        Core.Request("heists.state", {}, function(result)
            if result.ok then applyState(result.data) end
        end)
    end)

    Heists.Hook("PostDrawTranslucentRenderables", function(drawingDepth, drawingSkybox)
        if drawingDepth or drawingSkybox then return end
        local player = LocalPlayer()
        if not IsValid(player) then return end
        for _, ent in ipairs(ents.GetAll()) do
            if IsValid(ent) and player:GetPos():Distance(ent:GetPos()) <= 900 then
                if ent:GetNWString("LifeRP.HeistVault", "") ~= "" then
                    drawVaultPanel(ent, player)
                elseif ent:GetNWString("LifeRP.HeistWasher", "") ~= "" then
                    drawWasherPanel(ent, player)
                end
            end
        end
        for _, raid in ipairs(Shared.state.raids or {}) do
            if raid.phase == "hold" or raid.phase == "join" then drawRadius(raid) end
        end
    end)

    Heists.Hook("PreDrawHalos", function()
        if not isPolice() then return end
        local targets = {}
        local now = CurTime()
        for _, raid in ipairs(Shared.state.raids or {}) do
            if (tonumber(raid.haloUntil) or 0) > now then
                for _, ent in ipairs(ents.GetAll()) do
                    if IsValid(ent) and ent:GetNWString("LifeRP.HeistVault", "") == raid.vaultId then
                        targets[#targets + 1] = ent
                    end
                end
            end
        end
        if Shared.alert and (tonumber(Shared.alert.haloUntil) or 0) > now then
            for _, ent in ipairs(ents.GetAll()) do
                if IsValid(ent) and ent:GetNWString("LifeRP.HeistVault", "") == Shared.alert.vaultId then
                    targets[#targets + 1] = ent
                end
            end
        end
        if #targets > 0 then halo.Add(targets, HALO_COLOR, 4, 4, 2, true, true) end
    end)

    Heists.Hook("HUDPaint", function()
        if not isPolice() then return end
        local active
        for _, raid in ipairs(Shared.state.raids or {}) do
            if raid.phase == "hold" then active = raid break end
        end
        if not active then
            Shared.alert = nil
            return
        end
        local text = "BANK HEIST IN PROGRESS"
        draw.SimpleText(text, "LifeRP.Title", ScrW() / 2, 48, Color(255, 230, 230), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
        local wanted = Shared.state.wanted or {}
        if #wanted > 0 then
            draw.SimpleText("Marked robbery suspects: " .. tostring(#wanted), "LifeRP.Subtitle",
                ScrW() / 2, 84, Color(255, 200, 120), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
        end
    end)

    UI.RegisterWorkPanel("wash", { title = "Money Washer", build = buildWash })
end)
