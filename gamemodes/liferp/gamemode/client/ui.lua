-- =========================================================================================================
-- LifeRP / client/ui.lua
-- UI category root: client state cache, notifications, HUD lifecycle, push handlers and key bindings.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
LifeRP.UI = LifeRP.UI or {}
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Ui = LifeRP.Core.Extend("ui")
local Shared = Ui.Shared

Ui.Requires("config", "hud_styles")

local NOTIFICATION_LIFETIME = 5
local NOTIFICATION_MARGIN = 18
local HIDDEN_HUD = { CHudHealth = true, CHudAmmo = true, CHudCrosshair = true, CHudSecondaryAmmo = true, CHudBattery = true }
local NO_CROSSHAIR = { weapon_physgun = true, weapon_toolgun = true, weapon_camera = true }
Shared.hudAnim = Shared.hudAnim or { hp = nil, armor = nil, lastBalance = nil, moneyDelta = 0, moneyAt = -10, voiceUntil = 0, styleKey = "neutral" }
local CHAT_PREFIX_COLOR = Color(150, 150, 150)
local CHAT_NAME_COLOR = Color(120, 190, 255)
local CHAT_ACTION_COLOR = Color(235, 200, 120)
local CHAT_TEXT_COLOR = Color(235, 235, 235)



-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function addNotification(message, kind)
    if type(message) ~= "string" or message == "" then return end
    table.insert(UI.Notifications, {
        message = U.Truncate(message, 240),
        kind = kind or "info",
        createdAt = CurTime(),
    })
    while #UI.Notifications > 5 do table.remove(UI.Notifications, 1) end
end


-- =========================================================================================================
-- Main logic
-- =========================================================================================================

UI.State = UI.State or {
    character = nil,
    balance = nil,
    currency = "$",
    job = nil,
    police = nil,
    policeReceivedAt = 0,
    adminCaps = nil,
    collectionNodes = nil,
    collectionMap = nil,
    collectionServerTime = 0,
    collectionProgress = nil,
    collectionRequestId = nil,
    buyers = nil,
    buyersMap = nil,
    sellSnapshot = nil,
    lastReceipt = nil,
    firstIncome = nil,
    zonesActive = nil,
    zonesPreviewEnabled = false,
    zonePreviewZones = nil,
}
UI.Notifications = UI.Notifications or {}

function UI.Notify(message, kind)
    addNotification(message, kind)
end

function UI.Open(menu, data)
    local custom = UI.Menus and UI.Menus[menu]
    if custom then
        custom(data or {})
        return
    end
    if menu == "inventory" and UI.OpenInventory then
        UI.OpenInventory()
    elseif menu == "characters" and UI.OpenCharacters then
        UI.OpenCharacters()
    elseif menu == "admin" and UI.OpenAdminPanel then
        UI.OpenAdminPanel()
    elseif menu == "help" and UI.OpenMain then
        UI.OpenMain("help")
    elseif UI.OpenMain then
        UI.OpenMain(menu)
    end
end

function UI.Refresh()
    local mainOpen = IsValid(UI.MainFrame)
    if mainOpen and UI.OpenMain then
        local tab = UI.CurrentMainTab
        UI.OpenMain(tab)
    end
    if not mainOpen and UI.RefreshInventory then UI.RefreshInventory() end
end

local function notificationColor(kind)
    if kind == Enums.NotifyKind.SUCCESS then return UI.Theme.good end
    if kind == Enums.NotifyKind.WARNING then return UI.Theme.warning end
    if kind == Enums.NotifyKind.ERROR then return UI.Theme.danger end
    return UI.Theme.accent
end

local function wrapLines(text, maxWidth, font)
    surface.SetFont(font)
    local lines = {}
    local current = ""
    for word in string.gmatch(text, "%S+") do
        if surface.GetTextSize(word) > maxWidth then
            if current ~= "" then lines[#lines + 1] = current end
            current = ""
            for character in string.gmatch(word, "[%z\1-\127\194-\244][\128-\191]*") do
                if surface.GetTextSize(current .. character) > maxWidth and current ~= "" then
                    lines[#lines + 1] = current
                    current = ""
                end
                current = current .. character
            end
        else
            local candidate = current == "" and word or (current .. " " .. word)
            if surface.GetTextSize(candidate) > maxWidth and current ~= "" then
                lines[#lines + 1] = current
                current = word
            else
                current = candidate
            end
        end
    end
    if current ~= "" then lines[#lines + 1] = current end
    return lines
end

Shared.NOTIFICATION_LIFETIME = NOTIFICATION_LIFETIME
Shared.NOTIFICATION_MARGIN = NOTIFICATION_MARGIN
Shared.NO_CROSSHAIR = NO_CROSSHAIR
Shared.wrapLines = wrapLines
Shared.notificationColor = notificationColor

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Ui.RawApi("Open")
Ui.Api("Open", UI.Open)
Ui.RawApi("Notify")
Ui.Api("Notify", UI.Notify)
Ui.RawApi("Refresh")
Ui.Api("Refresh", UI.Refresh)

Ui.Init(function(ctx)
    ctx.SetService(UI)
end)

Ui.Start(function(ctx)
        Ui.OnPush("chat.message", function(data)
            if type(data) ~= "table" or type(data.name) ~= "string" or type(data.text) ~= "string" then return end
            if data.channel == Enums.ChatChannel.IC then
                chat.AddText(CHAT_PREFIX_COLOR, "[IC] ", CHAT_NAME_COLOR, data.name, CHAT_PREFIX_COLOR, ": ", CHAT_TEXT_COLOR, data.text)
            elseif data.channel == Enums.ChatChannel.OOC then
                chat.AddText(CHAT_PREFIX_COLOR, "[OOC] ", CHAT_NAME_COLOR, data.name, CHAT_PREFIX_COLOR, ": ", CHAT_TEXT_COLOR, data.text)
            elseif data.channel == Enums.ChatChannel.ME then
                chat.AddText(CHAT_ACTION_COLOR, "* ", CHAT_NAME_COLOR, data.name, " ", CHAT_TEXT_COLOR, data.text)
            elseif data.channel == Enums.ChatChannel.ANO then
                chat.AddText(CHAT_PREFIX_COLOR, "[ANO] ", CHAT_NAME_COLOR, "Anonymous", CHAT_PREFIX_COLOR, ": ", CHAT_TEXT_COLOR, data.text)
            end
        end)

        Ui.OnPush("core.notify", function(data)
            if type(data) == "table" then UI.Notify(data.message, data.kind) end
        end)

        Ui.OnPush("ui.open", function(data)
            if type(data) ~= "table" or type(data.menu) ~= "string" then return end
            if data.menu == "bank" and UI.OpenBank then
                UI.OpenBank(data.data or {})
            elseif UI.IsWorkPanel and UI.IsWorkPanel(data.menu) and UI.OpenWorkPanel then
                UI.OpenWorkPanel(data.menu, data.data or {})
            else
                UI.Open(data.menu, data.data)
            end
        end)

        Ui.OnPush("players.state", function(data)
            UI.State.character = type(data) == "table" and data.character or nil
        end)

        Ui.OnPush("economy.state", function(data)
            if type(data) ~= "table" then return end
            local balance = tonumber(data.balance)
            if balance ~= nil then
                if Shared.hudAnim.lastBalance ~= nil and balance ~= Shared.hudAnim.lastBalance then
                    Shared.hudAnim.moneyDelta = balance - Shared.hudAnim.lastBalance
                    Shared.hudAnim.moneyAt = CurTime()
                end
                Shared.hudAnim.lastBalance = balance
            end
            UI.State.balance = data.balance
            UI.State.cash = data.cash or data.balance
            UI.State.bank = data.bank or 0
            UI.State.currency = data.currency or UI.State.currency
        end)

        Ui.OnPush("collection.state", function(data)
            if type(data) ~= "table" then return end
            UI.State.collectionNodes = type(data.nodes) == "table" and data.nodes or {}
            UI.State.collectionMap = data.map
            UI.State.collectionServerTime = tonumber(data.serverTime) or os.time()
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("collect") end
        end)

        Ui.OnPush("collection.progress", function(data)
            if type(data) ~= "table" or data.active ~= true then
                UI.State.collectionProgress = nil
                return
            end
            UI.State.collectionProgress = data
        end)

        Ui.OnPush("economy.buyers", function(data)
            if type(data) ~= "table" then return end
            UI.State.buyers = type(data.buyers) == "table" and data.buyers or {}
            UI.State.buyersMap = data.map
            if data.firstIncome then UI.State.firstIncome = data.firstIncome end
            if UI.RefreshWorkPanel then
                UI.RefreshWorkPanel("sell")
                UI.RefreshWorkPanel("collect")
            end
        end)

        Ui.OnPush("zones.state", function(data)
            if type(data) ~= "table" then return end
            UI.State.zonesActive = type(data.active) == "table" and data.active or {}
            UI.State.zonesPreviewEnabled = data.preview == true
            UI.State.zonePreviewZones = type(data.previewZones) == "table" and data.previewZones or nil
        end)

        Ui.OnPush("economy.penalty", function(data)
            if type(data) ~= "table" then return end
            UI.State.lastPenalty = data
            if IsValid(UI.MainFrame) and UI.CurrentMainTab == "character" then
                UI.OpenMain("character")
            end
        end)

        Ui.OnPush("economy.trade", function(data)
            if type(data) ~= "table" then return end
            UI.State.trade = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("trade") end
        end)

        Ui.OnPush("economy.shop", function(data)
            UI.State.ownShop = type(data) == "table" and data or nil
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("market") end
        end)

        Ui.OnPush("economy.shopBuy", function(data)
            if type(data) ~= "table" then return end
            UI.State.shopReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("market") end
        end)

        Ui.OnPush("economy.clandestineReceipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.clandestineReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("clandestine") end
        end)

        Ui.OnPush("economy.craft", function(data)
            UI.State.craft = type(data) == "table" and data or nil
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("craft") end
        end)

        Ui.OnPush("economy.contract", function(data)
            if type(data) ~= "table" then return end
            UI.State.contractsDirty = true
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("contracts") end
        end)

        Ui.OnPush("economy.contractReceipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.lastContractReceipt = data
        end)

        Ui.OnPush("economy.tradeReceipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.tradeReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("trade") end
        end)

        Ui.OnPush("economy.paymentReceipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.paymentReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("pay") end
        end)

        Ui.OnPush("economy.receipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.lastReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("sell") end
        end)

        Ui.OnPush("jobs.state", function(data)
            if type(data) ~= "table" then return end
            UI.State.job = data.job
            UI.State.idle = data.idle == true
            if UI.State.character then
                if data.job then UI.State.character.jobName = data.job.name end
                UI.State.character.idle = data.idle == true
            end
        end)

        Ui.OnPush("police.state", function(data)
            UI.State.police = type(data) == "table" and data or nil
            UI.State.policeReceivedAt = CurTime()
        end)

        Ui.OnPush("core.module_reloaded", function(data)
            if type(data) == "table" then
                UI.Notify(string.format("Module %s reloaded (generation %d).", tostring(data.module), tonumber(data.generation) or 0), "success")
                UI.Refresh()
            end
        end)

        CreateClientConVar("liferp_hud_style", "neutral", true, true,
            "LifeRP HUD style id (see HUDStyles.List): neutral, synthwave, tactical, arctic.")
        Shared.hudAnim.styleKey = GetConVar("liferp_hud_style"):GetString()
        cvars.AddChangeCallback("liferp_hud_style", function(_, _, value)
            Shared.hudAnim.styleKey = value
        end, "LifeRP.HUDStyle")

        Ui.Hook("HUDShouldDraw", function(name)
            if HIDDEN_HUD[name] then return false end
        end)

        Ui.Hook("PlayerStartVoice", function(ply)
            if ply == LocalPlayer() then Shared.hudAnim.voiceUntil = CurTime() + 0.4 end
        end)

        Ui.Hook("PlayerEndVoice", function(ply)
            if ply == LocalPlayer() then Shared.hudAnim.voiceUntil = CurTime() + 0.4 end
        end)

        Ui.Hook("HUDPaint", function()
            local player = LocalPlayer()
            if IsValid(player) and player:Alive() then
                Shared.drawHUD()
                Shared.drawAmmo(player)
                Shared.drawCrosshair(player)
            else
                Shared.drawHUD()
            end
            Shared.drawNotifications()
        end)

        Ui.Hook("PlayerBindPress", function(ply, bind, pressed)
            if not pressed then return end
            if bind == "gm_showhelp" then
                if IsValid(UI.InventoryFrame) then UI.Close(UI.InventoryFrame) end
                if IsValid(UI.MainFrame) and UI.CurrentMainTab == "help" then
                    UI.Close(UI.MainFrame)
                elseif UI.OpenMain then
                    UI.OpenMain("help")
                end
                return true
            elseif bind == "gm_showspare2" then
                if IsValid(UI.InventoryFrame) then UI.Close(UI.InventoryFrame) end
                if IsValid(UI.MainFrame) then
                    UI.Close(UI.MainFrame)
                elseif UI.OpenMain then
                    UI.OpenMain(UI.CurrentMainTab or "jobs")
                end
                return true
            elseif bind == "gm_showteam" then
                if IsValid(UI.InventoryFrame) then UI.Close(UI.InventoryFrame) end
                if UI.OpenCharacters then UI.OpenCharacters() end
                return true
            end
        end)

        if LifeRP.Config and LifeRP.Config.OnChange then
            LifeRP.Config.OnChange("LifeRP.UI", function()
                UI.Refresh()
            end)
            if Ui.OnCleanup then
                Ui.OnCleanup(function()
                    LifeRP.Config.OnChange("LifeRP.UI", nil)
                end)
            end
        end

        concommand.Add("liferp_menu", function(_, _, args)
            if UI.OpenMain then UI.OpenMain(args[1] or "jobs") end
        end)
        concommand.Add("liferp_inventory", function()
            if UI.ToggleInventory then UI.ToggleInventory()
            elseif UI.OpenInventory then UI.OpenInventory() end
        end)
        concommand.Add("liferp_character", function()
            if UI.OpenCharacters then UI.OpenCharacters() end
        end)
        concommand.Add("liferp_admin", function()
            if UI.OpenAdminPanel then UI.OpenAdminPanel() end
        end)

        Ui.TimerSimple(1, function()
            Core.Request("players.characters", {}, function(result)
                if result.ok and type(result.data) == "table" then
                    if UI.OnCharacters then UI.OnCharacters(result.data) end
                end
            end)
        end)
    Ui.Hook("PostDrawTranslucentRenderables", function(drawingDepth, drawingSkybox)
        if drawingDepth or drawingSkybox then return end
        local state = LifeRP.UI and LifeRP.UI.State
        if not state or not state.zonesPreviewEnabled then return end
        local zones = state.zonePreviewZones or state.zonesActive or {}
        for _, zone in ipairs(zones) do
            local low, high = zone.min, zone.max
            if type(low) == "table" and type(high) == "table" then
                local center = Vector((low.x + high.x) / 2, (low.y + high.y) / 2, (low.z + high.z) / 2)
                local mins = Vector(low.x - center.x, low.y - center.y, low.z - center.z)
                local maxs = Vector(high.x - center.x, high.y - center.y, high.z - center.z)
                local color = Color(80, 160, 255)
                if zone.kind == Enums.ZoneKind.EXCLUSION then
                    color = zone.role == Enums.ZoneRole.JAIL and Color(240, 90, 90) or Color(80, 220, 120)
                end
                render.DrawWireframeBox(center, Angle(0, 0, 0), mins, maxs, color, true)
            end
        end
    end)
end)
