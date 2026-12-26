-- =========================================================================================================
-- LifeRP / client/character.lua
-- Character selection and creation panel.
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

local Character = LifeRP.Core.Extend("character")
local Shared = Character.Shared

local FRAME_WIDTH = 560
local FRAME_HEIGHT = 540
local PLAY_WIDTH = 100
local CREATE_WIDTH = 112
local NAME_MIN = 3
local NAME_MAX = 32
local SLOT_LABEL_HEIGHT = 24
local CREATE_TITLE_HEIGHT = 26
local CREATE_HINT_HEIGHT = 32
local CREATE_ROW_HEIGHT = 32
local CREATE_CARD_HEIGHT = 122

local Characters = {
    list = {},
    active = nil,
    slots = 1,
    frame = nil,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function closeFrame()
    -- Panel:Remove() only marks the panel for deletion on the next frame,
    -- so OnRemove (not this helper) clears the reference when it actually runs.
    local frame = Characters.frame
    if IsValid(frame) then frame:Remove() end
end

local function requestCharacters()
    local owner = Characters.frame
    Core.Request("players.characters", {}, function(result)
        if not IsValid(owner) or Characters.frame ~= owner or owner:IsMarkedForDeletion() then return end
        if result.ok and type(result.data) == "table" then
            result.data.open = true
            UI.OnCharacters(result.data)
        elseif result.error then
            UI.Notify(result.error.message or "Could not load characters.", "error")
        end
    end)
end

local function selectCharacter(characterId)
    Core.Request("players.select", { characterId = characterId }, function(result)
        if not result.ok then
            UI.Notify(result.error.message or "Could not select that character.", "error")
            return
        end
        closeFrame()
        if UI.InventoryFrame then UI.Close(UI.InventoryFrame) end
        UI.Notify("Character selected.", "success")
    end)
end

local function buildFrame()
    if IsValid(Characters.frame) then Characters.frame:Remove() end
    local frame = UI.Frame("Characters", FRAME_WIDTH, FRAME_HEIGHT)
    Characters.frame = frame
    frame.OnRemove = function(self)
        -- A rebuilt frame is no longer the current one when this runs a frame
        -- later; only the current frame's removal is a real close.
        if Characters.frame ~= self then return end
        Characters.frame = nil
        -- Opened from the F4 menu: closing returns there. Opened by command: closing opens nothing.
        if Characters.returnToMain then
            Characters.returnToMain = false
            UI.OpenMain(UI.CurrentMainTab or "jobs")
        end
    end
    frame.OnKeyCodePressed = function(self, key)
        if key == KEY_F2 then
            closeFrame()
            return
        elseif key == KEY_F4 then
            closeFrame()
            UI.OpenMain(UI.CurrentMainTab or "jobs")
            return
        elseif key == KEY_F1 then
            closeFrame()
            UI.OpenMain("help")
            return
        end
    end

    local viewport = UI.Scroll(frame)
    viewport:Dock(FILL)
    local list = UI.FillScroll(viewport)

    local slots = UI.Label(list, string.format("Characters (%d/%d slots)", #Characters.list, Characters.slots),
        "LifeRP.Subtitle")
    slots:Dock(TOP)
    slots:SetTall(SLOT_LABEL_HEIGHT)
    slots:DockMargin(0, 0, 0, UI.Spacing.sm)

    if #Characters.list == 0 then
        UI.Empty(list, "No characters", "Create a character below.")
    else
        for _, character in ipairs(Characters.list) do
            local row = UI.ItemRow(list)
            row:SetAccent(character.active and UI.Theme.accent or UI.Theme.border)
            row:SetTitle(character.name)
            row:SetDetail(string.format("%s | %s", character.jobName or "Unemployed", UI.Money(character.balance or 0)))
            local play = UI.Button(row, character.active and "Continue" or "Play", function()
                if character.active then
                    closeFrame()
                else
                    selectCharacter(character.id)
                end
            end, "primary")
            row:AddAction(play, PLAY_WIDTH)
        end
    end

    local createPanel = UI.Card(list)
    createPanel:Dock(TOP)
    createPanel:SetTall(CREATE_CARD_HEIGHT)
    createPanel:DockMargin(0, UI.Spacing.sm, 0, 0)

    local title = UI.Label(createPanel, string.format("Create character (%d/%d slots)", #Characters.list, Characters.slots),
        "LifeRP.Subtitle", UI.Theme.text)
    title:Dock(TOP)
    title:SetTall(CREATE_TITLE_HEIGHT)

    local nameRow = vgui.Create("DPanel", createPanel)
    nameRow:Dock(TOP)
    nameRow:SetTall(CREATE_ROW_HEIGHT)
    nameRow:DockMargin(0, UI.Spacing.sm, 0, UI.Spacing.sm)
    nameRow.Paint = function() end

    local nameEntry = UI.TextEntry(nameRow)
    nameEntry:Dock(FILL)
    nameEntry:DockMargin(0, 0, UI.Spacing.sm, 0)
    nameEntry:SetPlaceholderText("Character name (3-32 characters)")

    local create
    create = UI.Button(nameRow, "Create", function()
        local name = nameEntry:GetValue()
        if #string.Trim(name) < NAME_MIN or #name > NAME_MAX then
            UI.Notify("Enter a character name between 3 and 32 characters.", "warning")
            return
        end
        create:SetEnabled(false)
        create:SetText("Creating...")
        Core.Request("players.create", { name = name }, function(result)
            if IsValid(create) then
                create:SetEnabled(#Characters.list < Characters.slots)
                create:SetText("Create")
            end
            if not result.ok then
                UI.Notify(result.error.message or "Could not create the character.", "error")
                return
            end
            if IsValid(nameEntry) then nameEntry:SetText("") end
            UI.Notify("Character created. Select it when ready.", "success")
            if result.data and result.data.characters then
                UI.OnCharacters({
                    characters = result.data.characters,
                    activeCharacterId = Characters.active,
                    slots = Characters.slots,
                    open = true,
                })
            else
                requestCharacters()
            end
        end)
    end, "primary")
    create:Dock(RIGHT)
    create:SetWide(CREATE_WIDTH)
    create:SetEnabled(#Characters.list < Characters.slots)

    local hint = UI.Label(createPanel, #Characters.list >= Characters.slots
        and "All character slots are in use."
        or "Choose a roleplay name (3-32 characters). Money and items are separate for each character.",
        "DermaDefault", UI.Theme.muted)
    hint:Dock(TOP)
    hint:SetTall(CREATE_HINT_HEIGHT)
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

function UI.OnCharacters(data)
    data = data or {}
    Characters.list = type(data.characters) == "table" and data.characters or {}
    Characters.active = data.activeCharacterId
    Characters.slots = tonumber(data.slots) or Characters.slots
    Characters.openRequested = data.open == true

    if Characters.openRequested or not Characters.active then
        buildFrame()
    elseif IsValid(Characters.frame) then
        closeFrame()
    end
end

function UI.OpenCharacters(fromMain)
    Characters.returnToMain = fromMain
    if IsValid(UI.InventoryFrame) then UI.Close(UI.InventoryFrame) end
    if IsValid(Characters.frame) and not Characters.frame:IsMarkedForDeletion() then
        Characters.frame:MakePopup()
        Characters.frame:Center()
        return
    end
    buildFrame()
    requestCharacters()
end

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Character.Init(function(ctx)
    ctx.SetService({ OnCharacters = UI.OnCharacters, OpenCharacters = UI.OpenCharacters })
end)

Character.Start(function(ctx)
    Character.OnPush("players.characters", function(data)
        UI.OnCharacters(data)
    end)
end)
