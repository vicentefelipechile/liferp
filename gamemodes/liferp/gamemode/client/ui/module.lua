-- =========================================================================================================
-- LifeRP / client/ui/module.lua
-- Module declaration and lifecycle of the UI module.
-- =========================================================================================================

LifeRP.Core.Module("UI", {
    version = "0.1.0",
    realm = Enums.Realm.CLIENT,
    dependencies = { "Config", "HUDStyles" },
    api = { "Open", "Notify", "Refresh" },
    rawApi = { "Open", "Notify", "Refresh" },
    description = "HUD, notifications, menus and client presentation state.",
    reload = "client/ui",

    init = function(ctx)
        ctx.Api.Open = UI.Open
        ctx.Api.Notify = UI.Notify
        ctx.Api.Refresh = UI.Refresh
        ctx.SetService(UI)
    end,

    start = function(ctx)
        ctx.OnPush("chat.message", function(data)
            if type(data) ~= "table" or type(data.name) ~= "string" or type(data.text) ~= "string" then return end
            if data.channel == Enums.ChatChannel.IC then
                chat.AddText(CHAT_PREFIX_COLOR, "[IC] ", CHAT_NAME_COLOR, data.name, CHAT_PREFIX_COLOR, ": ", CHAT_TEXT_COLOR, data.text)
            elseif data.channel == Enums.ChatChannel.OOC then
                chat.AddText(CHAT_PREFIX_COLOR, "[OOC] ", CHAT_NAME_COLOR, data.name, CHAT_PREFIX_COLOR, ": ", CHAT_TEXT_COLOR, data.text)
            elseif data.channel == Enums.ChatChannel.ME then
                chat.AddText(CHAT_ACTION_COLOR, "* ", CHAT_NAME_COLOR, data.name, " ", CHAT_TEXT_COLOR, data.text)
            end
        end)

        ctx.OnPush("core.notify", function(data)
            if type(data) == "table" then UI.Notify(data.message, data.kind) end
        end)

        ctx.OnPush("ui.open", function(data)
            if type(data) ~= "table" or type(data.menu) ~= "string" then return end
            if data.menu == "bank" and UI.OpenBank then
                UI.OpenBank(data.data or {})
            elseif UI.IsWorkPanel and UI.IsWorkPanel(data.menu) and UI.OpenWorkPanel then
                UI.OpenWorkPanel(data.menu, data.data or {})
            else
                UI.Open(data.menu, data.data)
            end
        end)

        ctx.OnPush("players.state", function(data)
            UI.State.character = type(data) == "table" and data.character or nil
        end)

        ctx.OnPush("economy.state", function(data)
            if type(data) ~= "table" then return end
            local balance = tonumber(data.balance)
            if balance ~= nil then
                if hudAnim.lastBalance ~= nil and balance ~= hudAnim.lastBalance then
                    hudAnim.moneyDelta = balance - hudAnim.lastBalance
                    hudAnim.moneyAt = CurTime()
                end
                hudAnim.lastBalance = balance
            end
            UI.State.balance = data.balance
            UI.State.cash = data.cash or data.balance
            UI.State.bank = data.bank or 0
            UI.State.currency = data.currency or UI.State.currency
        end)

        ctx.OnPush("collection.state", function(data)
            if type(data) ~= "table" then return end
            UI.State.collectionNodes = type(data.nodes) == "table" and data.nodes or {}
            UI.State.collectionMap = data.map
            UI.State.collectionServerTime = tonumber(data.serverTime) or os.time()
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("collect") end
        end)

        ctx.OnPush("collection.progress", function(data)
            if type(data) ~= "table" or data.active ~= true then
                UI.State.collectionProgress = nil
                return
            end
            UI.State.collectionProgress = data
        end)

        ctx.OnPush("economy.buyers", function(data)
            if type(data) ~= "table" then return end
            UI.State.buyers = type(data.buyers) == "table" and data.buyers or {}
            UI.State.buyersMap = data.map
            if data.firstIncome then UI.State.firstIncome = data.firstIncome end
            if UI.RefreshWorkPanel then
                UI.RefreshWorkPanel("sell")
                UI.RefreshWorkPanel("collect")
            end
        end)

        ctx.OnPush("zones.state", function(data)
            if type(data) ~= "table" then return end
            UI.State.zonesActive = type(data.active) == "table" and data.active or {}
            UI.State.zonesPreviewEnabled = data.preview == true
            UI.State.zonePreviewZones = type(data.previewZones) == "table" and data.previewZones or nil
        end)

        ctx.OnPush("economy.penalty", function(data)
            if type(data) ~= "table" then return end
            UI.State.lastPenalty = data
            if IsValid(UI.MainFrame) and UI.CurrentMainTab == "character" then
                UI.OpenMain("character")
            end
        end)

        ctx.OnPush("economy.trade", function(data)
            if type(data) ~= "table" then return end
            UI.State.trade = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("trade") end
        end)

        ctx.OnPush("economy.shop", function(data)
            UI.State.ownShop = type(data) == "table" and data or nil
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("market") end
        end)

        ctx.OnPush("economy.shopBuy", function(data)
            if type(data) ~= "table" then return end
            UI.State.shopReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("market") end
        end)

        ctx.OnPush("economy.clandestineReceipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.clandestineReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("clandestine") end
        end)

        ctx.OnPush("economy.craft", function(data)
            UI.State.craft = type(data) == "table" and data or nil
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("craft") end
        end)

        ctx.OnPush("economy.contract", function(data)
            if type(data) ~= "table" then return end
            UI.State.contractsDirty = true
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("contracts") end
        end)

        ctx.OnPush("economy.contractReceipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.lastContractReceipt = data
        end)

        ctx.OnPush("economy.tradeReceipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.tradeReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("trade") end
        end)

        ctx.OnPush("economy.paymentReceipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.paymentReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("pay") end
        end)

        ctx.OnPush("economy.receipt", function(data)
            if type(data) ~= "table" then return end
            UI.State.lastReceipt = data
            if UI.RefreshWorkPanel then UI.RefreshWorkPanel("sell") end
        end)

        ctx.OnPush("jobs.state", function(data)
            if type(data) ~= "table" then return end
            UI.State.job = data.job
            UI.State.idle = data.idle == true
            if UI.State.character then
                if data.job then UI.State.character.jobName = data.job.name end
                UI.State.character.idle = data.idle == true
            end
        end)

        ctx.OnPush("police.state", function(data)
            UI.State.police = type(data) == "table" and data or nil
            UI.State.policeReceivedAt = CurTime()
        end)

        ctx.OnPush("core.module_reloaded", function(data)
            if type(data) == "table" then
                UI.Notify(string.format("Module %s reloaded (generation %d).", tostring(data.module), tonumber(data.generation) or 0), "success")
                UI.Refresh()
            end
        end)

        CreateClientConVar("liferp_hud_style", "neutral", true, true,
            "LifeRP HUD style id (see HUDStyles.List): neutral, synthwave, tactical, arctic.")
        hudAnim.styleKey = GetConVar("liferp_hud_style"):GetString()
        cvars.AddChangeCallback("liferp_hud_style", function(_, _, value)
            hudAnim.styleKey = value
        end, "LifeRP.HUDStyle")

        ctx.Hook("HUDShouldDraw", function(name)
            if HIDDEN_HUD[name] then return false end
        end)

        ctx.Hook("PlayerStartVoice", function(ply)
            if ply == LocalPlayer() then hudAnim.voiceUntil = CurTime() + 0.4 end
        end)

        ctx.Hook("PlayerEndVoice", function(ply)
            if ply == LocalPlayer() then hudAnim.voiceUntil = CurTime() + 0.4 end
        end)

        ctx.Hook("HUDPaint", function()
            local player = LocalPlayer()
            if IsValid(player) and player:Alive() then
                drawHUD()
                drawAmmo(player)
                drawCrosshair(player)
            else
                drawHUD()
            end
            drawNotifications()
        end)

        ctx.Hook("PlayerBindPress", function(ply, bind, pressed)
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
            if ctx.OnCleanup then
                ctx.OnCleanup(function()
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

        timer.Simple(1, function()
            Core.Request("players.characters", {}, function(result)
                if result.ok and type(result.data) == "table" then
                    if UI.OnCharacters then UI.OnCharacters(result.data) end
                end
            end)
        end)
    end,
})

-- World preview of active/draft spatial zones (enabled from the admin zone editor).
if hook and hook.Add then
hook.Add("PostDrawTranslucentRenderables", "LifeRP.ZonePreview", function(drawingDepth, drawingSkybox)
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
            if zone.kind == "exclusion" then
                color = zone.role == "jail" and Color(240, 90, 90) or Color(80, 220, 120)
            end
            render.DrawWireframeBox(center, Angle(0, 0, 0), mins, maxs, color, true)
        end
    end
end)
end
