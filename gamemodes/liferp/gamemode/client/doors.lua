-- =========================================================================================================
-- LifeRP / client/doors.lua
-- Client door menu: F2 or keys reload opens the aimed door options and management panel.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Doors = LifeRP.Core.Extend("doors")
local Shared = Doors.Shared

local DOOR_CLASSES = {
    prop_door_rotating = true,
    func_door = true,
    func_door_rotating = true,
}
local RANGE = 250
local RANGE_SQR = RANGE * RANGE
local MENU_WIDTH = 360
local MENU_HEADER_HEIGHT = 32
local MENU_PADDING = 12
local TITLE_HEIGHT = 24
local DETAIL_HEIGHT = 22
local INFO_GAP = 4
local CONTENT_GAP = 8
local BUTTON_HEIGHT = 44
local BUTTON_GAP = 6
local TITLE_PROMPT_WIDTH = 360
local TITLE_PROMPT_HEIGHT = 148
local ENTRY_HEIGHT = 32
local PROMPT_BUTTON_WIDTH = 108
local PROMPT_BUTTON_GAP = 8
local PROMPT_BUTTON_HEIGHT = 32
local MAX_TITLE_LENGTH = 48

local menuFrame = nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function closeMenu()
    if not IsValid(menuFrame) then return end
    local frame = menuFrame
    menuFrame = nil
    frame:Remove()
end

local function aimedDoor(ply)
    local trace = ply:GetEyeTrace()
    local ent = trace.Entity
    if not IsValid(ent) then return nil end
    if not DOOR_CLASSES[string.lower(ent:GetClass())] then return nil end
    if ply:GetPos():DistToSqr(ent:GetPos()) > RANGE_SQR then return nil end
    return ent
end

local function hasAccessEntry(access, steamid)
    for _, entry in ipairs(access) do
        if entry.steamid == steamid then return true end
    end
    return false
end

local function playerLabel(ply)
    local character = ply:GetNWString("LifeRP.Character", "")
    if character ~= "" then return character end
    return ply:Nick()
end

local function openPlayerPicker(entries, onPick)
    local menu = DermaMenu()
    if #entries == 0 then
        menu:AddOption("No players available", function() end)
    else
        for _, entry in ipairs(entries) do
            menu:AddOption(entry.name, function() onPick(entry) end)
        end
    end
    menu:Open()
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function openMenu(ent)
    local UI = LifeRP.UI
    local ownership = Core.Service("ownership")
    local owner = ownership.GetDoorOwner(ent)
    local locked = ownership.GetDoorLocked(ent)
    local doorTitle = owner and ownership.GetDoorTitle(ent) or ""
    local access = owner and ownership.GetDoorAccess(ent) or {}
    local price = owner and ownership.GetDoorPrice(ent) or 0
    local mySteam = LocalPlayer():SteamID64()
    local isOwner = owner ~= nil and owner.steamid == mySteam
    local hasAccess = isOwner or (owner ~= nil and hasAccessEntry(access, mySteam))
    if owner and not hasAccess then return end
    closeMenu()

    local frame
    local titleLabel
    local detail
    local lockButton
    local buttons = {}
    local busy = false

    local function titleText()
        if owner then
            if doorTitle ~= "" then
                return UI.FitText(doorTitle, "LifeRP.Subtitle", MENU_WIDTH - MENU_PADDING * 2)
            end
            return isOwner and "Your door" or "Owned door"
        end
        return "Unowned door"
    end

    local function detailText()
        if not owner then
            return "Price: " .. UI.Money(LifeRP.Config.Get("doors.price"))
        end
        local status = locked and "Locked" or "Unlocked"
        if isOwner then return "Status: " .. status end
        local suffix = IsValid(player.GetBySteamID64(owner.steamid)) and "" or " (Disconnected)"
        return UI.FitText("Owner: " .. owner.name .. suffix .. " · " .. status, "LifeRP.Body", MENU_WIDTH - MENU_PADDING * 2)
    end

    local function refreshView()
        if not IsValid(frame) then return end
        if IsValid(titleLabel) then titleLabel:SetText(titleText()) end
        if IsValid(detail) then detail:SetText(detailText()) end
        if IsValid(lockButton) then lockButton:SetText(locked and "Unlock door" or "Lock door") end
        for _, button in ipairs(buttons) do
            if IsValid(button) then button:SetEnabled(not busy) end
        end
    end

    local function sendRequest(action, payload, onSuccess)
        if busy then return end
        busy = true
        refreshView()
        Core.Request(action, payload, function(result)
            busy = false
            if result.ok then
                if onSuccess then onSuccess(result.data) end
            else
                UI.Notify(result.error.message, "error")
            end
            refreshView()
        end)
    end

    local function requestLock(wantLocked)
        sendRequest("doors.lock", { locked = wantLocked }, function(data)
            locked = data.locked
        end)
    end

    local function buyDoor()
        sendRequest("doors.buy", {}, function()
            closeMenu()
        end)
    end

    local function addCoOwner()
        local entries = {}
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) and ply ~= LocalPlayer() then
                local steamid = ply:SteamID64()
                if steamid ~= owner.steamid and not hasAccessEntry(access, steamid) then
                    entries[#entries + 1] = { steamid = steamid, name = playerLabel(ply) }
                end
            end
        end
        openPlayerPicker(entries, function(entry)
            sendRequest("doors.addAccess", { target = entry.steamid }, function(data)
                access = data.access
            end)
        end)
    end

    local function removeCoOwner()
        local entries = {}
        for _, entry in ipairs(access) do
            entries[#entries + 1] = { steamid = entry.steamid, name = entry.name }
        end
        openPlayerPicker(entries, function(entry)
            sendRequest("doors.removeAccess", { target = entry.steamid }, function(data)
                access = data.access
            end)
        end)
    end

    local function openTitlePrompt()
        local prompt = UI.Frame("Door title", TITLE_PROMPT_WIDTH, TITLE_PROMPT_HEIGHT)
        local content = prompt:GetContent()
        local entry = UI.TextEntry(content)
        entry:Dock(TOP)
        entry:SetTall(ENTRY_HEIGHT)
        entry:SetText(doorTitle)
        local actions = vgui.Create("DPanel", content)
        actions:Dock(BOTTOM)
        actions:SetTall(PROMPT_BUTTON_HEIGHT)
        actions.Paint = function() end
        local function submit()
            local value = U.Truncate(entry:GetText() or "", MAX_TITLE_LENGTH)
            sendRequest("doors.setTitle", { title = value }, function(data)
                doorTitle = data.title
                if IsValid(prompt) then prompt:Remove() end
            end)
        end
        entry.OnEnter = submit
        local cancel = UI.Button(actions, "Cancel", function() prompt:Remove() end)
        cancel:Dock(RIGHT)
        cancel:SetWide(PROMPT_BUTTON_WIDTH)
        cancel:DockMargin(PROMPT_BUTTON_GAP, 0, 0, 0)
        local save = UI.Button(actions, "Save", submit, "primary")
        save:Dock(RIGHT)
        save:SetWide(PROMPT_BUTTON_WIDTH)
    end

    local function confirmSell()
        local percent = LifeRP.Config.Get("doors.sell_percent")
        local refund = math.floor(price * percent / 100)
        UI.ConfirmAction(frame, "Sell this door for " .. UI.Money(refund) .. "?", function()
            sendRequest("doors.sell", {}, function()
                closeMenu()
            end)
        end, { title = "Sell door", confirm = "Sell", cancel = "Keep", danger = true })
    end

    local specs = {}
    if isOwner then
        specs[#specs + 1] = {
            text = locked and "Unlock door" or "Lock door",
            callback = function() requestLock(not locked) end,
            tone = "primary",
            lock = true,
        }
        specs[#specs + 1] = { text = "Add co-owner", callback = addCoOwner }
        specs[#specs + 1] = { text = "Remove co-owner", callback = removeCoOwner }
        specs[#specs + 1] = { text = "Set title", callback = openTitlePrompt }
        specs[#specs + 1] = { text = "Sell door", callback = confirmSell }
    elseif owner then
        specs[#specs + 1] = {
            text = locked and "Unlock door" or "Lock door",
            callback = function() requestLock(not locked) end,
            tone = "primary",
            lock = true,
        }
    else
        specs[#specs + 1] = { text = "Buy door", callback = buyDoor, tone = "primary" }
    end

    local height = MENU_HEADER_HEIGHT + MENU_PADDING * 2 + TITLE_HEIGHT + INFO_GAP + DETAIL_HEIGHT
        + CONTENT_GAP + #specs * BUTTON_HEIGHT + (#specs - 1) * BUTTON_GAP
    frame = UI.Frame("Door Options", MENU_WIDTH, height)
    menuFrame = frame
    frame.OnRemove = function(self)
        if menuFrame == self then menuFrame = nil end
    end
    frame.OnKeyCodePressed = function(_, key)
        if key == KEY_F2 or key == KEY_ESCAPE then closeMenu() end
    end

    local content = frame:GetContent()
    titleLabel = UI.Label(content, titleText(), "LifeRP.Subtitle")
    titleLabel:Dock(TOP)
    titleLabel:SetTall(TITLE_HEIGHT)
    titleLabel:SetWrap(false)
    titleLabel:SetMouseInputEnabled(false)

    detail = UI.Label(content, detailText(), "LifeRP.Body", UI.Theme.muted)
    detail:Dock(TOP)
    detail:SetTall(DETAIL_HEIGHT)
    detail:DockMargin(0, INFO_GAP, 0, CONTENT_GAP)
    detail:SetWrap(false)
    detail:SetMouseInputEnabled(false)

    for index, spec in ipairs(specs) do
        local button = UI.Button(content, spec.text, spec.callback, spec.tone)
        button:Dock(TOP)
        button:SetTall(BUTTON_HEIGHT)
        button:DockMargin(0, 0, 0, index < #specs and BUTTON_GAP or 0)
        if spec.lock then lockButton = button end
        buttons[#buttons + 1] = button
    end
    refreshView()
end

local function toggleMenu()
    if IsValid(menuFrame) then
        closeMenu()
        return true
    end
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return false end
    local ent = aimedDoor(ply)
    if not ent then return false end
    openMenu(ent)
    return true
end

Shared.ToggleMenu = toggleMenu

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Doors.Init(function(ctx)
    ctx.SetService(Shared)
end)

Doors.Start(function()
    Doors.Hook("PlayerBindPress", function(_, bind, pressed)
        if not pressed or bind ~= "gm_showteam" then return end
        toggleMenu()
        return true
    end)
end)
