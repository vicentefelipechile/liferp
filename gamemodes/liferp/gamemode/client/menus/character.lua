-- =========================================================================================================
-- LifeRP / client/menus/character.lua
-- Character tab inside F4: list, selection and creation (replaces the standalone characters modal).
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
local CharacterPage = LifeRP.Core.Extend("menus").To("character")
local Shared = CharacterPage.Category().Shared

local PLAY_WIDTH = 110
local CREATE_WIDTH = 112
local NAME_MIN = 3
local NAME_MAX = 32
local HEADER_HEIGHT = 26
local CREATE_CARD_HEIGHT = 122

local Characters = {
    list = {},
    active = nil,
    slots = 1,
    page = nil,
    listHost = nil,
    createButton = nil,
}

-- =========================================================================================================
-- Helpers
-- =========================================================================================================
local function refreshCharacterList()
    if not IsValid(Characters.listHost) then return end
    Characters.listHost:Clear()

    local slots = UI.Label(Characters.listHost, string.format("Characters (%d/%d slots)", #Characters.list, Characters.slots),
        "LifeRP.Subtitle")
    slots:Dock(TOP)
    slots:SetTall(HEADER_HEIGHT)
    slots:DockMargin(0, 0, 0, UI.Spacing.sm)

    if #Characters.list == 0 then
        UI.Empty(Characters.listHost, "No characters", "Create a character below.")
    else
        for _, character in ipairs(Characters.list) do
            local row = UI.ItemRow(Characters.listHost)
            row:SetAccent(character.active and UI.Theme.accent or UI.Theme.border)
            row:SetTitle(character.name)
            row:SetDetail(string.format("%s | %s", character.jobName or "Unemployed", UI.Money(character.balance or 0)))
            local play = UI.Button(row, character.active and "Continue" or "Play", function()
                if character.active then
                    UI.Close(UI.MainFrame)
                    return
                end
                Core.Request("players.select", { characterId = character.id }, function(result)
                    if not result.ok then
                        UI.Notify(result.error.message or "Could not select that character.", "error")
                        return
                    end
                    UI.Close(UI.MainFrame)
                    if UI.InventoryFrame then UI.Close(UI.InventoryFrame) end
                    UI.Notify("Character selected.", "success")
                end)
            end, "primary")
            row:AddAction(play, PLAY_WIDTH)
        end
    end

    if IsValid(Characters.createButton) then
        Characters.createButton:SetEnabled(#Characters.list < Characters.slots)
    end
    Characters.listHost:InvalidateLayout(true)
end

local function requestCharacters()
    Core.Request("players.characters", {}, function(result)
        if not result.ok or type(result.data) ~= "table" then return end
        UI.OnCharacters(result.data)
    end)
end

local function buildCharacters(page)
    page:Clear()
    Characters.page = page

    local scroll = UI.Scroll(page)
    scroll:Dock(FILL)
    local content = UI.FillScroll(scroll)

    Characters.listHost = vgui.Create("DPanel", content)
    Characters.listHost:Dock(TOP)
    Characters.listHost.Paint = function() end
    Characters.listHost.PerformLayout = function(self) self:SizeToChildren(false, true) end

    local createPanel = UI.Card(content)
    createPanel:Dock(TOP)
    createPanel:SetTall(CREATE_CARD_HEIGHT)
    createPanel:DockMargin(0, UI.Spacing.sm, 0, 0)

    local title = UI.Label(createPanel, "Create character", "LifeRP.Subtitle", UI.Theme.text)
    title:Dock(TOP)
    title:SetTall(HEADER_HEIGHT)

    local nameRow = vgui.Create("DPanel", createPanel)
    nameRow:Dock(TOP)
    nameRow:SetTall(32)
    nameRow:DockMargin(0, UI.Spacing.xs, 0, UI.Spacing.sm)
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
                })
            else
                requestCharacters()
            end
        end)
    end, "primary")
    create:Dock(RIGHT)
    create:SetWide(CREATE_WIDTH)
    Characters.createButton = create

    local hint = UI.Label(createPanel, "Choose a roleplay name (3-32 characters). Money and items are separate for each character.",
        "LifeRP.Body", UI.Theme.muted)
    hint:Dock(TOP)
    hint:SetTall(36)
    hint:SetWrap(true)

    refreshCharacterList()
    requestCharacters()
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================
function UI.OnCharacters(data)
    data = data or {}
    Characters.list = type(data.characters) == "table" and data.characters or {}
    Characters.active = data.activeCharacterId
    Characters.slots = tonumber(data.slots) or Characters.slots

    if IsValid(Characters.page) then refreshCharacterList() end

    if data.open == true or not Characters.active then
        UI.OpenMain("character")
    end
end

function UI.OpenCharacters()
    UI.OpenMain("character")
end

Shared.buildCharacters = buildCharacters

-- =========================================================================================================
-- Registration
-- =========================================================================================================
CharacterPage.Init(function(ctx)
    ctx.SetService({ OnCharacters = UI.OnCharacters, OpenCharacters = UI.OpenCharacters })
end)

CharacterPage.Start(function(ctx)
    CharacterPage.OnPush("players.characters", function(data)
        UI.OnCharacters(data)
    end)
    CharacterPage.OnCleanup(function()
        Characters.page = nil
        Characters.listHost = nil
        Characters.createButton = nil
    end)
end)
