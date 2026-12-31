-- =========================================================================================================
-- LifeRP / client/admin_panel/creditshop.lua
-- Credit Shop tab of the admin panel: unified entry catalog editor and online credit administration.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local Schema = LifeRP.ConfigSchema
local Priv = Enums.Privilege

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local CreditShop = LifeRP.Core.Extend("admin_panel").To("creditshop")
local Shared = CreditShop.Category().Shared

local KINDS = {
    { "playermodel", "Playermodel" },
    { "accessory", "Accessory" },
    { "title", "Title" },
    { "trail", "Trail" },
    { "death_sound", "Death sound" },
    { "kill_card", "Kill card" },
    { "finisher", "Finisher" },
    { "weapon_skin", "Weapon skin" },
    { "special_weapon", "SWEP de un solo uso (item reclamable)" },
    { "permanent_weapon", "Perma SWEP (loadout permanente)" },
    { "job", "Special job" },
    { "bundle", "Bundle" },
    { "case", "Case" },
}

local SLOTS = {
    { "hat", "Hat" }, { "face", "Facemask" }, { "neck", "Neck" }, { "back", "Back" }, { "pet", "Pet" },
}

local GESTURES = {
    { "ACT_GMOD_GESTURE_AGREE", "Agree" },
    { "ACT_GMOD_GESTURE_DISAGREE", "Disagree" },
    { "ACT_GMOD_GESTURE_BECON", "Beckon" },
    { "ACT_GMOD_TAUNT_CHEER", "Taunt" },
    { "ACT_GMOD_GESTURE_WAVE", "Wave" },
}

local FIELD_LABEL_H = 24
local CONTROL_H = 32
local EDITOR_W = 640
local EDITOR_H = 720
local STATUS_H = 96

local activeEditor = nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function payload()
    return Shared.Admin.payload
end

local function entries()
    local data = payload()
    if not data then return {} end
    data.credit_shop = data.credit_shop or {}
    data.credit_shop.entries = data.credit_shop.entries or {}
    return data.credit_shop.entries
end

local function kindLabel(kind)
    for _, option in ipairs(KINDS) do
        if option[1] == kind then return option[2] end
    end
    return kind or "Entry"
end

local function markDirty()
    Shared.markInvalid("credit_shop.entries", true)
end

local function validateCandidate(candidate)
    local result = Schema.Validate(candidate)
    if result.ok then return true, result.payload end
    local messages = {}
    for _, issue in ipairs(result.errors) do
        messages[#messages + 1] = tostring(issue.key) .. ": " .. tostring(issue.message)
    end
    return false, table.concat(messages, "  ·  ")
end

local function summaryFor(entry)
    local parts = {
        kindLabel(entry.kind),
        string.format("%d credits", entry.price or 0),
        entry.rarity or "common",
        entry.enabled == false and "Disabled" or "Enabled",
    }
    if entry.kind == "accessory" then parts[#parts + 1] = "Slot: " .. (entry.slot or "") end
    if entry.kind == "weapon_skin" then parts[#parts + 1] = entry.weapon_class or "" end
    if entry.kind == "special_weapon" or entry.kind == "permanent_weapon" then parts[#parts + 1] = entry.item_id or "" end
    if entry.kind == "job" then parts[#parts + 1] = entry.job_id or "" end
    if entry.kind == "bundle" then parts[#parts + 1] = string.format("%d contents", #(entry.contents or {})) end
    if entry.kind == "case" then parts[#parts + 1] = string.format("%d drops", #(entry.drops or {})) end
    return table.concat(parts, " · ")
end

local function firstEligibleItemId()
    for _, item in ipairs(LifeRP.Catalog.ItemsFromPayload(payload() or {})) do
        if item.purchasable == false and item.id ~= "pocket" and item.weapon_class ~= "liferp_pocket"
            and type(item.weapon_class) == "string" and item.weapon_class ~= "" then
            return item.id
        end
    end
    return nil
end

local function firstWeaponClass()
    for _, item in ipairs(LifeRP.Catalog.ItemsFromPayload(payload() or {})) do
        if type(item.weapon_class) == "string" and item.weapon_class ~= "" then return item.weapon_class end
    end
    return "weapon_pistol"
end

local function blankEntry(kind)
    local entry = {
        id = "",
        name = "",
        description = "",
        kind = kind,
        price = 100,
        promo_percent = 0,
        rarity = "common",
        sort = 10,
        enabled = true,
        color = { 255, 255, 255 },
    }
    if kind == "playermodel" then
        entry.model = "models/player/Group01/male_07.mdl"
    elseif kind == "accessory" then
        entry.slot = "hat"
        entry.model = "models/props_c17/briefcase001a.mdl"
        entry.bone = "ValveBiped.Bip01_Head1"
        entry.attachment = ""
        entry.off_x, entry.off_y, entry.off_z = 0, 0, 0
        entry.ang_p, entry.ang_y, entry.ang_r = 0, 0, 0
        entry.scale = 1
        entry.sequence = ""
    elseif kind == "title" then
        entry.text = "Title"
        entry.mode = "solid"
    elseif kind == "trail" then
        entry.material = "particle/particle_smoke.vmt"
    elseif kind == "death_sound" then
        entry.sound = "ambient/water/water_splash2.wav"
    elseif kind == "kill_card" then
        entry.material = ""
    elseif kind == "finisher" then
        entry.gesture = "ACT_GMOD_GESTURE_AGREE"
        entry.effect = ""
        entry.sound = ""
    elseif kind == "weapon_skin" then
        entry.weapon_class = firstWeaponClass()
        entry.material = ""
    elseif kind == "special_weapon" or kind == "permanent_weapon" then
        entry.item_id = firstEligibleItemId()
    elseif kind == "job" then
        entry.job_id = payload().jobs and payload().jobs[1] and payload().jobs[1].id or ""
    elseif kind == "bundle" then
        entry.contents = {}
    elseif kind == "case" then
        entry.drops = {}
    end
    return entry
end

local function passClicks(panel)
    if not IsValid(panel) then return end
    for _, child in ipairs(panel:GetChildren()) do
        child:SetMouseInputEnabled(false)
        passClicks(child)
    end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function buildCreditShop(sheet)
    if not payload() then return end
    local scroll = UI.Scroll(sheet)
    scroll:Dock(FILL)
    local content = Shared.createContent(scroll)
    local editable = Shared.can(Priv.CONFIG_EDIT)

    local function sectionTitle(text)
        local label = UI.Label(content, text, "LifeRP.Subtitle")
        label:Dock(TOP)
        label:SetTall(24)
        label:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.xs)
        return label
    end

    -- Online player administration (immediate actions, not part of the config draft).
    sectionTitle("Online players")
    local adminPlayer = UI.Toolbar(content)
    local playerCombo = UI.ComboBox(adminPlayer)
    playerCombo:SetWide(220)
    local selectedSteam = nil
    for index, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            local steam = tostring(ply:SteamID64())
            playerCombo:AddChoice(ply:Nick(), steam)
            if index == 1 and not selectedSteam then
                selectedSteam = steam
                playerCombo:SetValue(ply:Nick())
            end
        end
    end
    if not selectedSteam then playerCombo:SetValue("No players online") end
    playerCombo.OnSelect = function(_, _, _, steam) selectedSteam = steam end

    local deltaEntry = UI.TextEntry(adminPlayer)
    deltaEntry:SetWide(110)
    deltaEntry:SetPlaceholderText("Delta (+/-)")

    local reasonEntry = UI.TextEntry(adminPlayer)
    reasonEntry:SetWide(180)
    reasonEntry:SetPlaceholderText("Reason")

    local adjust = UI.Button(adminPlayer, "Adjust credits", function()
        if not selectedSteam then UI.Notify("Select a player.", "error") return end
        local delta = tonumber(deltaEntry:GetValue())
        if not delta or delta ~= math.floor(delta) then UI.Notify("Enter an integer credit delta.", "error") return end
        Core.Request("credits.adminAdjust", {
            steamid = selectedSteam,
            delta = delta,
            reason = reasonEntry:GetValue(),
            requestId = UI.RequestId(),
        }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not adjust credits.", "error")
                return
            end
            UI.Notify(string.format("Credits adjusted. Balance: %d.", result.data.balance or 0), "success")
        end)
    end, "primary")
    adjust:SetWide(140)
    adjust:SetEnabled(editable)

    local grantBar = UI.Toolbar(content)
    local entryCombo = UI.ComboBox(grantBar)
    entryCombo:SetWide(240)
    local selectedEntryId = nil
    for index, entry in ipairs(entries()) do
        entryCombo:AddChoice(entry.name or entry.id, entry.id)
        if index == 1 then
            selectedEntryId = entry.id
            entryCombo:SetValue(entry.name or entry.id)
        end
    end
    if not selectedEntryId then entryCombo:SetValue("No entries yet") end
    entryCombo.OnSelect = function(_, _, _, entryId) selectedEntryId = entryId end

    local qtyEntry = UI.TextEntry(grantBar)
    qtyEntry:SetWide(80)
    qtyEntry:SetPlaceholderText("Qty")
    qtyEntry:SetText("1")

    local grant = UI.Button(grantBar, "Grant owned", function()
        if not selectedSteam or not selectedEntryId then UI.Notify("Select a player and an entry.", "error") return end
        Core.Request("credits.adminGrant", {
            steamid = selectedSteam, entryId = selectedEntryId, quantity = tonumber(qtyEntry:GetValue()),
        }, function(result)
            if not result.ok then UI.Notify(result.error and result.error.message or "Could not grant.", "error") return end
            UI.Notify("Entry granted.", "success")
        end)
    end)
    grant:SetWide(130)
    grant:SetEnabled(editable)

    local revoke = UI.Button(grantBar, "Revoke owned", function()
        if not selectedSteam or not selectedEntryId then UI.Notify("Select a player and an entry.", "error") return end
        Core.Request("credits.adminRevoke", { steamid = selectedSteam, entryId = selectedEntryId }, function(result)
            if not result.ok then UI.Notify(result.error and result.error.message or "Could not revoke.", "error") return end
            UI.Notify("Entry revoked.", "success")
        end)
    end, "danger")
    revoke:SetWide(140)
    revoke:SetEnabled(editable)

    -- Blocked bodygroups (immediate server-side list, not part of the config draft).
    sectionTitle("Blocked bodygroups")
    local blockedBar = UI.Toolbar(content)
    local blockedModelEntry = UI.TextEntry(blockedBar)
    blockedModelEntry:SetWide(340)
    blockedModelEntry:SetPlaceholderText("Playermodel (.mdl)")
    local blockedGroupEntry = UI.TextEntry(blockedBar)
    blockedGroupEntry:SetWide(180)
    blockedGroupEntry:SetPlaceholderText("Group name or id")
    local blockedSubEntry = UI.TextEntry(blockedBar)
    blockedSubEntry:SetWide(220)
    blockedSubEntry:SetPlaceholderText("Submodel name/id (empty = whole group)")

    local blockedListPanel = vgui.Create("DPanel", content)
    blockedListPanel:Dock(TOP)
    blockedListPanel.Paint = function() end
    blockedListPanel.PerformLayout = function(self) self:SizeToChildren(false, true) end

    local function blockedValue(raw)
        local text = U.Trim(raw or "")
        if text == "" then return nil end
        local number = tonumber(text)
        if number ~= nil and number == math.floor(number) then return number end
        return text
    end

    local renderBlocked
    renderBlocked = function(list)
        if not IsValid(blockedListPanel) then return end
        blockedListPanel:Clear()
        if #list == 0 then
            UI.Empty(blockedListPanel, "No blocked bodygroups", "Players can use every bodygroup option on every model.")
        end
        for index, entry in ipairs(list) do
            local row = vgui.Create("DPanel", blockedListPanel)
            row:Dock(TOP)
            row:SetTall(32)
            row:DockMargin(0, 0, 0, UI.Spacing.xs)
            row.Paint = function() end
            local label = UI.Label(row, string.format("%s · group %s · %s",
                entry.model or "", tostring(entry.group),
                entry.sub == nil and "whole group" or tostring(entry.sub)), "LifeRP.Body")
            label:Dock(FILL)
            local remove = UI.Button(row, "Remove", function()
                UI.ConfirmAction(scroll, "Stop blocking this bodygroup?", function()
                    Core.Request("credits.adminBodygroupUnblock", { index = index }, function(result)
                        if not result.ok then
                            UI.Notify(result.error and result.error.message or "Could not unblock that bodygroup.", "error")
                            return
                        end
                        renderBlocked(result.data.blocked or {})
                        UI.Notify("Bodygroup unblocked.", "success")
                    end)
                end)
            end, "danger")
            remove:Dock(RIGHT)
            remove:SetWide(100)
            remove:SetEnabled(editable)
        end
        blockedListPanel:InvalidateLayout(true)
    end

    local blockButton = UI.Button(blockedBar, "Block", function()
        local model = U.Trim(blockedModelEntry:GetValue() or "")
        local group = blockedValue(blockedGroupEntry:GetValue())
        if model == "" or group == nil then
            UI.Notify("Enter a playermodel path and a bodygroup name or id.", "error")
            return
        end
        Core.Request("credits.adminBodygroupBlock", {
            model = model, group = group, sub = blockedValue(blockedSubEntry:GetValue()),
        }, function(result)
            if not result.ok then
                UI.Notify(result.error and result.error.message or "Could not block that bodygroup.", "error")
                return
            end
            renderBlocked(result.data.blocked or {})
            UI.Notify("Bodygroup blocked for every player.", "success")
        end)
    end, "danger")
    blockButton:SetWide(110)
    blockButton:SetEnabled(editable)

    Core.Request("credits.adminBodygroups", {}, function(result)
        if result.ok and type(result.data) == "table" then renderBlocked(result.data.blocked or {}) end
    end)

    -- Catalog editor.
    sectionTitle("Catalog entries (save draft, then publish from the footer)")
    local addBar = UI.Toolbar(content)
    local kindCombo = UI.ComboBox(addBar)
    kindCombo:SetWide(200)
    local selectedKind = KINDS[1][1]
    for index, option in ipairs(KINDS) do
        kindCombo:AddChoice(option[2], option[1])
        if index == 1 then kindCombo:SetValue(option[2]) end
    end
    kindCombo.OnSelect = function(_, _, _, kind) selectedKind = kind end

    local searchEntry = UI.TextEntry(content)
    searchEntry:Dock(TOP)
    searchEntry:SetTall(32)
    searchEntry:DockMargin(0, 0, 0, UI.Spacing.sm)
    searchEntry:SetPlaceholderText("Search entries")

    local listPanel = vgui.Create("DPanel", content)
    listPanel:Dock(TOP)
    listPanel.Paint = function() end
    listPanel.PerformLayout = function(self) self:SizeToChildren(false, true) end

    local rowById = {}
    local render
    local function applySearch()
        local query = string.lower(searchEntry:GetValue() or "")
        for _, row in pairs(rowById) do
            if IsValid(row.panel) then
                row.panel:SetVisible(query == "" or string.find(row.searchText, query, 1, true) ~= nil)
            end
        end
        listPanel:InvalidateLayout(true)
    end

    local function openEditor(original, isNew)
        if IsValid(activeEditor) then activeEditor:Remove() end
        local record = U.Copy(original)
        local frame = UI.Frame((isNew and "Add credit shop entry" or "Edit credit shop entry"), EDITOR_W, EDITOR_H)
        activeEditor = frame

        local actions = UI.Toolbar(frame)
        actions:Dock(BOTTOM)
        actions:DockMargin(0, UI.Spacing.sm, 0, 0)
        local status = UI.ReadOnlyText(frame, "")
        status:Dock(BOTTOM)
        status:SetTall(0)
        status:SetVisible(false)
        local editorScroll = UI.Scroll(frame)
        editorScroll:Dock(FILL)
        local editorContent = UI.FillScroll(editorScroll)
        local getters = {}

        local function fieldBlock(label, controlTall)
            local block = vgui.Create("DPanel", editorContent)
            block:Dock(TOP)
            block:DockMargin(0, 0, 0, UI.Spacing.sm)
            block.Paint = function() end
            local labelPanel = UI.Label(block, label)
            labelPanel:Dock(TOP)
            labelPanel:SetTall(FIELD_LABEL_H)
            block:SetTall(FIELD_LABEL_H + controlTall + UI.Spacing.xs)
            return block
        end

        local function addText(key, label, value, multiline)
            local block = fieldBlock(label, multiline and 90 or CONTROL_H)
            local control = UI.TextEntry(block)
            control:Dock(TOP)
            control:SetTall(multiline and 90 or CONTROL_H)
            control:SetText(value == nil and "" or tostring(value))
            if multiline then control:SetMultiline(true) end
            getters[key] = function() return control:GetValue() end
            return control
        end

        local function addNumber(key, label, value)
            local block = fieldBlock(label, CONTROL_H)
            local control = UI.TextEntry(block)
            control:Dock(TOP)
            control:SetTall(CONTROL_H)
            control:SetText(tostring(value == nil and "" or value))
            getters[key] = function()
                local raw = control:GetValue()
                return tonumber(raw) or raw
            end
            return control
        end

        local function addBool(key, label, value)
            local block = fieldBlock(label, 24)
            local control = vgui.Create("DCheckBox", block)
            control:Dock(TOP)
            control:SetSize(24, 24)
            control:SetChecked(value == true)
            getters[key] = function() return control:GetChecked() end
            return control
        end

        local function addChoice(key, label, value, choices)
            local block = fieldBlock(label, CONTROL_H)
            local control = UI.ComboBox(block)
            control:Dock(TOP)
            control:SetTall(CONTROL_H)
            local selected = value
            for _, option in ipairs(choices) do
                control:AddChoice(option[2], option[1])
                if option[1] == value then control:SetValue(option[2]) selected = option[1] end
            end
            if control:GetValue() == "" or control:GetValue() == nil then
                control:SetValue(choices[1] and choices[1][2] or "")
                selected = choices[1] and choices[1][1] or selected
            end
            control.OnSelect = function(_, _, _, data) selected = data end
            getters[key] = function() return selected end
            return control
        end

        local function addColor(key, label, value)
            local block = fieldBlock(label, 150)
            local control = vgui.Create("DColorMixer", block)
            control:Dock(TOP)
            control:SetTall(150)
            control:SetPalette(false)
            control:SetAlphaBar(false)
            control:SetWangs(true)
            local color = value or { 255, 255, 255 }
            control:SetColor(Color(color[1] or 255, color[2] or 255, color[3] or 255))
            getters[key] = function()
                local picked = control:GetColor()
                return { math.floor(picked.r + 0.5), math.floor(picked.g + 0.5), math.floor(picked.b + 0.5) }
            end
            return control
        end

        local function addContents(key, label, isCase)
            local block = fieldBlock(label, 120)
            local rowsHost = vgui.Create("DPanel", block)
            rowsHost:Dock(TOP)
            rowsHost.Paint = function() end
            rowsHost.PerformLayout = function(self) self:SizeToChildren(false, true) end
            local working = U.Copy(record[key] or {})
            local rowWidgets = {}

            local function eligibleChoices()
                local choices = {}
                for _, candidate in ipairs(entries()) do
                    if candidate.kind ~= "bundle" and candidate.kind ~= "case" and candidate.id ~= record.id then
                        choices[#choices + 1] = { candidate.id, candidate.name or candidate.id }
                    end
                end
                return choices
            end

            local function renderRows()
                rowsHost:Clear()
                rowWidgets = {}
                for index, rowData in ipairs(working) do
                    local row = UI.Toolbar(rowsHost)
                    row:SetTall(36)
                    local combo = UI.ComboBox(row)
                    combo:SetWide(220)
                    local selected = rowData.entry_id
                    for _, option in ipairs(eligibleChoices()) do
                        combo:AddChoice(option[2], option[1])
                        if option[1] == selected then combo:SetValue(option[2]) end
                    end
                    combo.OnSelect = function(_, _, _, data)
                        selected = data
                        rowData.entry_id = data
                    end

                    local weightEntry = nil
                    if isCase then
                        weightEntry = UI.TextEntry(row)
                        weightEntry:SetWide(90)
                        weightEntry:SetPlaceholderText("Weight")
                        weightEntry:SetText(tostring(rowData.weight or 1))
                    end
                    local qtyEntry = UI.TextEntry(row)
                    qtyEntry:SetWide(80)
                    qtyEntry:SetPlaceholderText("Qty")
                    qtyEntry:SetText(tostring(rowData.quantity or 1))

                    local remove = UI.Button(row, "Remove", function()
                        table.remove(working, index)
                        renderRows()
                    end, "danger")
                    remove:SetWide(84)
                    rowWidgets[index] = { qtyEntry = qtyEntry, weightEntry = weightEntry }
                end
                block:SetTall(FIELD_LABEL_H + 40 + (#working * 36) + UI.Spacing.xs)
                rowsHost:InvalidateLayout(true)
            end

            local add = UI.Button(block, "Add row", function()
                local first = eligibleChoices()[1]
                if isCase then
                    working[#working + 1] = { entry_id = first and first[1] or "", weight = 1, quantity = 1 }
                else
                    working[#working + 1] = { entry_id = first and first[1] or "", quantity = 1 }
                end
                renderRows()
            end)
            add:Dock(TOP)
            add:SetTall(32)
            renderRows()

            getters[key] = function()
                local values = {}
                for index, rowData in ipairs(working) do
                    local widgets = rowWidgets[index]
                    local value = { entry_id = rowData.entry_id, quantity = tonumber(widgets.qtyEntry:GetValue()) or widgets.qtyEntry:GetValue() }
                    if isCase then value.weight = tonumber(widgets.weightEntry:GetValue()) or widgets.weightEntry:GetValue() end
                    values[#values + 1] = value
                end
                return values
            end
        end

        if not isNew then
            addText("id", "Stable identifier (cannot change)", record.id):SetEnabled(false)
        else
            addText("id", "Stable identifier", record.id)
        end
        addText("name", "Name", record.name)
        addText("description", "Description", record.description, true)
        addNumber("price", "Price in credits", record.price)
        addNumber("promo_percent", "Promotion percent (0-90)", record.promo_percent)
        addText("rarity", "Rarity label", record.rarity or "common")
        addNumber("sort", "Display order", record.sort)
        addBool("enabled", "Enabled (for sale)", record.enabled ~= false)

        if record.kind == "playermodel" then
            addText("model", "Playermodel path (.mdl)", record.model)
        elseif record.kind == "accessory" then
            addChoice("slot", "Slot", record.slot, SLOTS)
            addText("model", "Model path (.mdl)", record.model)
            addText("bone", "Bone name (empty = slot default)", record.bone)
            addText("attachment", "Attachment name (optional)", record.attachment)
            addText("sequence", "Model sequence (optional)", record.sequence)
            addNumber("off_x", "Offset X (forward)", record.off_x)
            addNumber("off_y", "Offset Y (right)", record.off_y)
            addNumber("off_z", "Offset Z (up)", record.off_z)
            addNumber("ang_p", "Angle pitch", record.ang_p)
            addNumber("ang_y", "Angle yaw", record.ang_y)
            addNumber("ang_r", "Angle roll", record.ang_r)
            addNumber("scale", "Scale", record.scale)
            addColor("color", "Color", record.color)
        elseif record.kind == "title" then
            addText("text", "Title text", record.text)
            addChoice("mode", "Mode", record.mode, { { "solid", "Solid color" }, { "rainbow", "Rainbow" } })
            addColor("color", "Color", record.color)
        elseif record.kind == "trail" then
            addText("material", "Trail material path", record.material)
            addColor("color", "Trail color", record.color)
        elseif record.kind == "death_sound" then
            addText("sound", "Death sound path (under sound/)", record.sound)
        elseif record.kind == "kill_card" then
            addText("material", "Kill card material path", record.material)
        elseif record.kind == "finisher" then
            addChoice("gesture", "Gesture on kill", record.gesture, GESTURES)
            addText("effect", "Particle effect name (optional)", record.effect)
            addText("sound", "Sound on kill (optional)", record.sound)
        elseif record.kind == "weapon_skin" then
            local classes, seen = {}, {}
            for _, item in ipairs(LifeRP.Catalog.ItemsFromPayload(payload() or {})) do
                if type(item.weapon_class) == "string" and item.weapon_class ~= "" and not seen[item.weapon_class] then
                    seen[item.weapon_class] = true
                    classes[#classes + 1] = { item.weapon_class, (item.name or item.weapon_class) .. " (" .. item.weapon_class .. ")" }
                end
            end
            addChoice("weapon_class", "Weapon class", record.weapon_class, classes)
            addText("material", "Skin material path", record.material)
        elseif record.kind == "special_weapon" or record.kind == "permanent_weapon" then
            local choices = {}
            for _, item in ipairs(LifeRP.Catalog.ItemsFromPayload(payload() or {})) do
                if item.purchasable == false and item.id ~= "pocket" and item.weapon_class ~= "liferp_pocket"
                    and type(item.weapon_class) == "string" and item.weapon_class ~= "" then
                    choices[#choices + 1] = { item.id, item.name or item.id }
                end
            end
            if #choices > 0 then
                addChoice("item_id", "Weapon item (not purchasable with money)", record.item_id, choices)
            else
                addText("item_id", "Weapon item (no eligible item: create one with purchasable off)", record.item_id)
            end
        elseif record.kind == "job" then
            local choices = {}
            for _, job in ipairs(payload().jobs or {}) do choices[#choices + 1] = { job.id, job.name or job.id } end
            addChoice("job_id", "Special job", record.job_id, choices)
        elseif record.kind == "bundle" then
            addContents("contents", "Bundle contents", false)
        elseif record.kind == "case" then
            addContents("drops", "Case drops (weight decides odds)", true)
        end

        local save = UI.Button(actions, "Apply to draft", function()
            local value = U.Copy(record)
            for keyName, getter in pairs(getters) do value[keyName] = getter() end
            if not isNew then value.id = record.id end
            local candidate = U.Copy(payload())
            candidate.credit_shop = candidate.credit_shop or {}
            local candidateEntries = candidate.credit_shop.entries or {}
            if isNew then
                candidateEntries[#candidateEntries + 1] = value
            else
                for index, current in ipairs(candidateEntries) do
                    if current.id == record.id then candidateEntries[index] = value break end
                end
            end
            candidate.credit_shop.entries = candidateEntries
            local ok, result = validateCandidate(candidate)
            if not ok then
                status:SetText(tostring(result))
                status:SetTextColor(UI.Theme.danger)
                status:SetVisible(true)
                status:SetTall(STATUS_H)
                status:DockMargin(0, UI.Spacing.sm, 0, 0)
                return
            end
            payload().credit_shop.entries = result.credit_shop.entries
            markDirty()
            frame:Remove()
            if IsValid(listPanel) then render() end
        end, "primary")
        save:SetWide(180)
        save:SetEnabled(editable)
        local cancel = UI.Button(actions, "Cancel", function() frame:Remove() end)
        cancel:SetWide(120)
        local think = frame.Think
        frame.Think = function(self)
            if think then think(self) end
            if not IsValid(scroll) then self:Remove() end
        end
    end

    local add = UI.Button(addBar, "Add entry", function()
        openEditor(blankEntry(selectedKind), true)
    end, "primary")
    add:SetWide(130)
    add:SetEnabled(editable)

    render = function()
        if not IsValid(listPanel) then return end
        listPanel:Clear()
        rowById = {}
        local list = entries()
        if #list == 0 then
            UI.Empty(listPanel, "No credit shop entries", "Add the first entry above. Players earn credits from time, daily rewards, jobs and kills.")
        end
        for _, entry in ipairs(list) do
            local row = UI.ItemRow(listPanel)
            row:SetTall(64)
            row:SetTitle(entry.name or entry.id)
            row:SetDetail(summaryFor(entry))
            passClicks(row:GetLead())
            passClicks(row:GetBody())
            row:SetCursor("hand")
            row.OnMousePressed = function() if editable then openEditor(entry, false) end end

            local edit = UI.Button(row, "Edit", function() openEditor(entry, false) end)
            row:AddAction(edit, 84)
            local remove = UI.Button(row, "Remove", function()
                UI.ConfirmAction(scroll, "Remove " .. (entry.name or entry.id) .. " from the draft?", function()
                    local candidate = U.Copy(payload())
                    local remaining = {}
                    for _, current in ipairs(candidate.credit_shop.entries or {}) do
                        if current.id ~= entry.id then remaining[#remaining + 1] = current end
                    end
                    candidate.credit_shop.entries = remaining
                    local ok, result = validateCandidate(candidate)
                    if not ok then UI.Notify(tostring(result), "error") return end
                    payload().credit_shop.entries = result.credit_shop.entries
                    markDirty()
                    render()
                end)
            end, "danger")
            row:AddAction(remove, 100)
            remove:SetEnabled(editable)
            edit:SetEnabled(editable)
            rowById[entry.id] = {
                panel = row,
                searchText = string.lower((entry.name or "") .. " " .. (entry.id or "") .. " " .. kindLabel(entry.kind)),
            }
        end
        listPanel:InvalidateLayout(true)
        applySearch()
    end

    searchEntry:SetUpdateOnType(true)
    searchEntry.OnValueChange = function() applySearch() end
    render()
end

Shared.buildCreditShop = buildCreditShop

-- =========================================================================================================
-- Registration
-- =========================================================================================================

CreditShop.Start(function()
end)
