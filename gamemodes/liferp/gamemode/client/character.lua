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
    if IsValid(Characters.frame) then
        Characters.frame:Remove()
        Characters.frame = nil
    end
end

local function requestCharacters()
    local owner = Characters.frame
    Core.Request("players.characters", {}, function(result)
        if not IsValid(owner) or Characters.frame ~= owner then return end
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
    local frame = UI.CreateFrame("Characters", 560, 540)
    Characters.frame = frame
    frame.OnRemove = function(self)
        if Characters.frame == self then Characters.frame = nil end
    end
    frame.OnKeyCodePressed = function(self, key)
        if key == KEY_F2 then
            closeFrame()
            return
        elseif key == KEY_F4 then
            closeFrame()
            if UI.OpenMain then UI.OpenMain(UI.CurrentMainTab or "jobs") end
            return
        elseif key == KEY_F1 then
            closeFrame()
            if UI.OpenMain then UI.OpenMain("help") end
            return
        end
    end

    local viewport = UI.CreateScroll(frame)
    viewport:SetPos(20, 48)
    viewport:SetSize(frame:GetWide() - 40, frame:GetTall() - 68)
    local width = frame:GetWide() - 52
    local listHeight = math.max(110, #Characters.list * 72)
    local listPanel = vgui.Create("DPanel", viewport)
    viewport:AddItem(listPanel)
    listPanel:SetSize(width, listHeight + 232)
    listPanel.Paint = function() end
    local heading = UI.Panel(listPanel, 4, 0, width - 12, 40)
    local slots = UI.Label(heading, string.format("Characters (%d/%d slots)", #Characters.list, Characters.slots),
        "LifeRP.Subtitle")
    slots:SetPos(10, 10)
    slots:SetSize(width - 32, 24)

    if #Characters.list == 0 then
        UI.EmptyState(listPanel, "No characters", "Create a character below.", width, 48)
    else
        local y = 48
        for _, character in ipairs(Characters.list) do
            local row = UI.Panel(listPanel, 4, y, width - 12, 64, character.active and UI.Theme.accent or UI.Theme.border)

            local name = UI.Label(row, UI.FitText(character.name, "LifeRP.Subtitle", width - 160), "LifeRP.Subtitle", UI.Theme.text)
            name:SetPos(12, 8)
            name:SetSize(width - 160, 22)

            local job = UI.Label(row, string.format("%s | %s", character.jobName or "Unemployed", UI.Money(character.balance or 0)),
                "DermaDefault", UI.Theme.muted)
            job:SetPos(12, 34)
            job:SetSize(width - 160, 24)

            local play = UI.Button(row, character.active and "Active" or "Play", function()
                if character.active then
                    closeFrame()
                else
                    selectCharacter(character.id)
                end
            end, "primary")
            play:SetPos(width - 130, 16)
            play:SetSize(100, 36)
            play:SetText(character.active and "Continue" or "Play")

            y = y + 72
        end
    end

    local createPanel = UI.Panel(listPanel, 4, listHeight + 64, width - 12, 142)

    local title = UI.Label(createPanel, string.format("Create character (%d/%d slots)", #Characters.list, Characters.slots),
        "LifeRP.Subtitle", UI.Theme.text)
    title:SetPos(18, 16)
    title:SetSize(width - 48, 26)

    local nameEntry = UI.TextEntry(createPanel)
    nameEntry:SetPos(18, 56)
    nameEntry:SetSize(width - 172, 36)
    nameEntry:SetPlaceholderText("Character name (3-32 characters)")

    local create
    create = UI.Button(createPanel, "Create", function()
        local name = nameEntry:GetValue()
        if #string.Trim(name) < 3 or #name > 32 then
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
    create:SetPos(width - 142, 56)
    create:SetSize(112, 36)
    create:SetEnabled(#Characters.list < Characters.slots)

    local hint = UI.Label(createPanel, #Characters.list >= Characters.slots
        and "All character slots are in use."
        or "Choose a roleplay name (3-32 characters). Money and items are separate for each character.",
        "DermaDefault", UI.Theme.muted)
    hint:SetPos(18, 102)
    hint:SetSize(width - 48, 32)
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

function UI.OpenCharacters()
    if IsValid(UI.InventoryFrame) then UI.Close(UI.InventoryFrame) end
    if IsValid(Characters.frame) then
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
