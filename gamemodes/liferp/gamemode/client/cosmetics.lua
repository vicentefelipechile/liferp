-- =========================================================================================================
-- LifeRP / client/cosmetics.lua
-- Client cosmetics: replicated playermodel accessories, pets, weapon skins, nametags and kill cards.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util

LifeRP.Cosmetics = LifeRP.Cosmetics or {}
local Cosmetics = LifeRP.Cosmetics

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local CosmeticsModule = LifeRP.Core.Extend("cosmetics")
local Shared = CosmeticsModule.Shared

local ACCESSORY_SLOTS = { "hat", "face", "neck", "back", "pet" }
local LABEL_SCALE = 0.32
local LABEL_DISTANCE = 1200
local KILLCARD_LIFETIME = 3

local DEFAULT_BONES = {
    hat = "ValveBiped.Bip01_Head1",
    face = "ValveBiped.Bip01_Head1",
    neck = "ValveBiped.Bip01_Neck1",
    back = "ValveBiped.Bip01_Spine2",
}

local catalogIndex = {}
local jobIndex = {}
local catalogRevision = -1
local skinClasses = {}
local props = {}
local signatures = {}
local petStates = {}
local materialCache = {}
local killCard = nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local catalogDumped = false

local function dumpCatalogStateOnce(entries)
    if catalogDumped then return end
    catalogDumped = true
    local function probe(label, fn)
        if Core._ensureDiagnosticsCompat then Core._ensureDiagnosticsCompat() end
        local diagnostics = Core.Diagnostics
        local ok, value, captured
        if diagnostics and diagnostics.Capture then
            ok, value, captured = diagnostics.Capture(fn)
        else
            ok, value = pcall(fn)
            captured = { error = value }
        end
        if not ok then
            local text = diagnostics and diagnostics.ErrorText and diagnostics.ErrorText(captured.error) or tostring(captured.error)
            return label .. "=THREW:" .. text
        end
        return label .. "=" .. type(value)
    end
    local parts = {
        probe("Get(credit_shop.entries)", function() return LifeRP.Config.Get("credit_shop.entries") end),
        probe("Get(credit_shop)", function() return LifeRP.Config.Get("credit_shop") end),
        probe("Get(jobs)", function() return LifeRP.Config.Get("jobs") end),
        probe("GetPublic().credit_shop", function() return LifeRP.Config.GetPublic().credit_shop end),
        probe("Defaults().credit_shop.entries", function() return LifeRP.ConfigSchema.Defaults().credit_shop.entries end),
        probe("SanitizePublic(Defaults()).credit_shop.entries", function()
            return LifeRP.ConfigSchema.SanitizePublic(LifeRP.ConfigSchema.Defaults()).credit_shop.entries
        end),
        "entriesArg=" .. type(entries),
        "revision=" .. tostring(LifeRP.Config.GetRevision()),
    }
    ErrorNoHalt("[LifeRP][Cosmetics] catalog state: " .. table.concat(parts, " | ") .. "\n")
end

local function refreshCatalog()
    local revision = LifeRP.Config.GetRevision()
    if revision == catalogRevision then return end
    catalogRevision = revision
    catalogIndex = {}
    jobIndex = {}
    for _, job in ipairs(LifeRP.Config.Get("jobs")) do
        jobIndex[job.id] = job
    end
    skinClasses = {}
    local seenClasses = {}
    local shopEntries = LifeRP.Config.Get("credit_shop.entries")
    if type(shopEntries) ~= "table" then dumpCatalogStateOnce(shopEntries) end
    for _, entry in ipairs(shopEntries or {}) do
        catalogIndex[entry.id] = entry
        if entry.kind == "weapon_skin" and not seenClasses[entry.weapon_class] then
            seenClasses[entry.weapon_class] = true
            skinClasses[#skinClasses + 1] = entry.weapon_class
        end
    end
end

local function entryById(entryId)
    refreshCatalog()
    if entryId == "" then return nil end
    return catalogIndex[entryId]
end

local function materialFor(path)
    local material = materialCache[path]
    if not material then
        material = Material(path)
        materialCache[path] = material
    end
    return material
end

local function entryColor(entry)
    if type(entry.color) ~= "table" then return Color(255, 255, 255) end
    return Color(entry.color[1] or 255, entry.color[2] or 255, entry.color[3] or 255)
end

local function signatureFor(ply)
    local parts = {
        ply:GetNWString("LifeRP.CreditPM", ""),
        ply:GetNWString("LifeRP.CreditTitle", ""),
    }
    for _, slot in ipairs(ACCESSORY_SLOTS) do
        parts[#parts + 1] = ply:GetNWString("LifeRP.Acc." .. slot, "")
    end
    refreshCatalog()
    for _, class in ipairs(skinClasses) do
        parts[#parts + 1] = ply:GetNWString("LifeRP.Skin." .. class, "")
    end
    parts[#parts + 1] = tostring(catalogRevision)
    parts[#parts + 1] = LifeRP.Config.Get("credits.accessories_enabled") and "1" or "0"
    return table.concat(parts, "|")
end

local function removeProps(ply)
    local owned = props[ply]
    if owned then
        for _, ent in pairs(owned) do
            if IsValid(ent) then ent:Remove() end
        end
    end
    props[ply] = nil
    signatures[ply] = nil
    petStates[ply] = nil
end

local function createProp(entry, noDraw)
    local ent = ClientsideModel(entry.model, RENDERGROUP_OPAQUE)
    if not IsValid(ent) then return nil end
    ent:SetNoDraw(noDraw == true)
    ent:SetModelScale(entry.scale or 1)
    ent:SetColor(entryColor(entry))
    if type(entry.sequence) == "string" and entry.sequence ~= "" then
        local sequence = ent:LookupSequence(entry.sequence)
        if sequence >= 0 then ent:ResetSequence(sequence) end
    end
    return ent
end

local function offsetTransform(originPos, originAng, entry)
    local position = originPos
        + originAng:Forward() * (entry.off_x or 0)
        + originAng:Right() * (entry.off_y or 0)
        + originAng:Up() * (entry.off_z or 0)
    local angles = Angle(originAng.p + (entry.ang_p or 0), originAng.y + (entry.ang_y or 0), originAng.r + (entry.ang_r or 0))
    return position, angles
end

local function positionProp(ent, target, entry)
    if not IsValid(ent) or not IsValid(target) or not entry then return end
    local position, angles = nil, nil

    if type(entry.attachment) == "string" and entry.attachment ~= "" then
        local attachmentId = target:LookupAttachment(entry.attachment)
        if attachmentId and attachmentId > 0 then
            local attachment = target:GetAttachment(attachmentId)
            if attachment then
                position, angles = offsetTransform(attachment.Pos, attachment.Ang, entry)
            end
        end
    end

    if not position then
        local boneName = entry.bone
        if type(boneName) ~= "string" or boneName == "" then boneName = DEFAULT_BONES[entry.slot] end
        local bone = boneName and target:LookupBone(boneName) or nil
        if bone then
            target:SetupBones()
            local matrix = target:GetBoneMatrix(bone)
            if matrix then
                position, angles = offsetTransform(matrix:GetTranslation(), matrix:GetAngles(), entry)
            end
        end
    end

    if not position then
        position, angles = offsetTransform(target:GetPos() + Vector(0, 0, 70), target:GetAngles(), entry)
    end
    ent:SetPos(position)
    ent:SetAngles(angles)
end

local function syncPlayer(ply)
    if not IsValid(ply) then return end
    local signature = signatureFor(ply)
    if signatures[ply] == signature then return end
    removeProps(ply)
    signatures[ply] = signature
    props[ply] = {}

    if not LifeRP.Config.Get("credits.accessories_enabled") then return end
    for _, slot in ipairs(ACCESSORY_SLOTS) do
        local entry = entryById(ply:GetNWString("LifeRP.Acc." .. slot, ""))
        if entry then
            local ent = createProp(entry, true)
            if ent then props[ply][slot] = ent end
        end
    end
end

local function drawPet(ply, ent, entry)
    if not ply:Alive() then return end
    local yaw = ply:EyeAngles().y
    local forward = Angle(0, yaw, 0):Forward()
    local right = Angle(0, yaw, 0):Right()
    local side = ply:EntIndex() % 2 == 0 and 48 or -48
    local target = ply:GetPos() - forward * 55 + right * side
        + Vector(0, 0, 26 + math.sin(CurTime() * 3 + ply:EntIndex()) * 4)
    local state = petStates[ply]
    if not state then
        state = { pos = target }
        petStates[ply] = state
    end
    state.pos = state.pos + (target - state.pos) * math.Clamp(FrameTime() * 4, 0, 1)
    ent:SetPos(state.pos)
    ent:SetAngles(Angle(0, yaw + 90 + math.sin(CurTime() * 1.5 + ply:EntIndex()) * 12, 0))
    ent:DrawModel()
end

local function applyWorldSkin(ply, weapon)
    local entry = entryById(ply:GetNWString("LifeRP.Skin." .. weapon:GetClass(), ""))
    local skinsOn = LifeRP.Config.Get("credits.skins_enabled")
    local desiredKey = (entry and entry.id or "") .. ":" .. (skinsOn and "1" or "0") .. ":" .. tostring(catalogRevision)
    if weapon._lifeRPSkinId ~= desiredKey then
        weapon:SetMaterial(entry and skinsOn and entry.material or "")
        weapon._lifeRPSkinId = desiredKey
    end
end

local function drawJobLabel(ply)
    if not LifeRP.Config.Get("credits.nametag_enabled") then return end
    local pmId = ply:GetNWString("LifeRP.CreditPM", "")
    local titleId = ply:GetNWString("LifeRP.CreditTitle", "")
    if pmId == "" and titleId == "" then return end
    if not ply:Alive() then return end
    local localPlayer = LocalPlayer()
    if ply == localPlayer and not ply:ShouldDrawLocalPlayer() then return end
    if IsValid(localPlayer) and ply:GetPos():Distance(localPlayer:GetPos()) > LABEL_DISTANCE then return end

    local lines = {}
    local title = entryById(titleId)
    if title then
        local titleColor = title.mode == "rainbow" and HSVToColor((CurTime() * 0.12) % 1, 1, 1) or entryColor(title)
        lines[#lines + 1] = { text = title.text, color = titleColor }
    end
    lines[#lines + 1] = { text = ply:GetNWString("LifeRP.Character", ply:Nick()), color = Color(255, 255, 255) }
    if pmId ~= "" then
        local jobId = ply:GetNWString("LifeRP.Job", "")
        refreshCatalog()
        local jobName, jobColor = jobId, UI.Theme.muted
        local job = jobIndex[jobId]
        if job then
            jobName = job.name or jobId
            if type(job.color) == "table" then
                jobColor = Color(job.color[1] or 160, job.color[2] or 160, job.color[3] or 160)
            end
        end
        lines[#lines + 1] = { text = jobName, color = jobColor }
    end

    surface.SetFont("LifeRP.Subtitle")
    local width = 0
    for _, line in ipairs(lines) do
        width = math.max(width, surface.GetTextSize(line.text))
    end
    local height = #lines * 20
    local position = ply:GetPos() + Vector(0, 0, 92)
    local angles = Angle(0, localPlayer:EyeAngles().y + 90, 0)
    cam.Start3D2D(position, angles, LABEL_SCALE)
    surface.SetDrawColor(0, 0, 0, 130)
    surface.DrawRect(-width / 2 - 8, -height / 2 - 4, width + 16, height + 8)
    for index, line in ipairs(lines) do
        local color = line.color
        draw.SimpleText(line.text, "LifeRP.Subtitle", 1, -height / 2 + (index - 1) * 20 + 1, Color(0, 0, 0), TEXT_ALIGN_CENTER)
        draw.SimpleText(line.text, "LifeRP.Subtitle", 0, -height / 2 + (index - 1) * 20, color, TEXT_ALIGN_CENTER)
    end
    cam.End3D2D()
end

local function drawPlayerCosmetics(ply)
    if not IsValid(ply) then return end
    local localPlayer = LocalPlayer()
    local drawSelf = ply ~= localPlayer or ply:ShouldDrawLocalPlayer()
    if drawSelf then
        local owned = props[ply] or {}
        for slot, ent in pairs(owned) do
            if IsValid(ent) then
                local entry = entryById(ply:GetNWString("LifeRP.Acc." .. slot, ""))
                if entry then
                    if slot == "pet" then
                        if LifeRP.Config.Get("credits.accessories_enabled") then drawPet(ply, ent, entry) end
                    else
                        positionProp(ent, ply, entry)
                        ent:DrawModel()
                    end
                end
            end
        end
        for _, weapon in ipairs(ply:GetWeapons()) do
            if IsValid(weapon) then applyWorldSkin(ply, weapon) end
        end
    end
    drawJobLabel(ply)
end

local function syncViewModelSkin()
    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end
    local weapon = ply:GetActiveWeapon()
    local viewModel = ply:GetViewModel()
    if not IsValid(weapon) or not IsValid(viewModel) then return end
    local entry = entryById(ply:GetNWString("LifeRP.Skin." .. weapon:GetClass(), ""))
    local skinsOn = LifeRP.Config.Get("credits.skins_enabled")
    local desiredKey = (entry and entry.id or "") .. ":" .. (skinsOn and "1" or "0") .. ":" .. tostring(catalogRevision)
    if viewModel._lifeRPSkinId ~= desiredKey then
        viewModel:SetMaterial(entry and skinsOn and entry.material or "")
        viewModel._lifeRPSkinId = desiredKey
    end
end

local function drawKillCard()
    if not killCard then return end
    local remaining = killCard.endsAt - CurTime()
    if remaining <= 0 then
        killCard = nil
        return
    end
    local material = materialFor(killCard.material)
    local scale = math.Clamp(ScrH() / 1080, 0.8, 1.2)
    local width, height = math.floor(340 * scale), math.floor(190 * scale)
    local x, y = math.floor((ScrW() - width) / 2), math.floor(ScrH() * 0.18)
    local alpha = math.Clamp(remaining, 0, 1) * 255
    surface.SetDrawColor(255, 255, 255, alpha)
    surface.SetMaterial(material)
    surface.DrawTexturedRect(x, y, width, height)
    surface.SetDrawColor(0, 0, 0, alpha * 0.55)
    surface.DrawRect(x, y + height - 30 * scale, width, 30 * scale)
    draw.SimpleText(killCard.victimName, "LifeRP.Subtitle", x + width / 2, y + height - 15 * scale,
        Color(255, 255, 255, alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
end

Cosmetics.EntryById = entryById
Cosmetics.CreateProp = createProp
Cosmetics.PositionProp = positionProp
Cosmetics.RefreshCatalog = refreshCatalog

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

-- =========================================================================================================
-- Registration
-- =========================================================================================================

CosmeticsModule.Init(function(ctx)
    ctx.SetService(Cosmetics)
end)

CosmeticsModule.Start(function()
    CosmeticsModule.Hook("Think", function()
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) then syncPlayer(ply) end
        end
        syncViewModelSkin()
    end)

    CosmeticsModule.Hook("PostPlayerDraw", function(ply)
        drawPlayerCosmetics(ply)
    end)

    CosmeticsModule.Hook("HUDPaint", drawKillCard)

    CosmeticsModule.Hook("SpawnMenuOpened", function()
        if not IsValid(g_SpawnMenu) or not IsValid(g_SpawnMenu.CreateMenu) then return end
        local tabs = g_SpawnMenu.CreateMenu:GetCreationTabs()
        local fallback = nil
        for key, tab in pairs(tabs) do
            local tabButton = tab.Tab
            if IsValid(tabButton) and tabButton:IsVisible() then
                if type(key) == "string" and string.find(string.lower(key), "playermodel", 1, true) then
                    tabButton:SetVisible(false)
                elseif not fallback then
                    fallback = tab
                end
            end
        end
        if fallback and IsValid(fallback.Tab) then
            local sheet = g_SpawnMenu.CreateMenu
            local active = sheet:GetActiveTab()
            local activeButton = active and active.Tab or nil
            if active and not IsValid(activeButton) or (IsValid(activeButton) and not activeButton:IsVisible()) then
                if sheet.SetActiveTab then sheet:SetActiveTab(fallback) end
            end
        end
    end)

    CosmeticsModule.OnPush("credits.killcard", function(payload)
        if type(payload) ~= "table" or type(payload.material) ~= "string" or payload.material == "" then return end
        killCard = {
            material = payload.material,
            victimName = type(payload.victimName) == "string" and payload.victimName or "Unknown",
            endsAt = CurTime() + KILLCARD_LIFETIME,
        }
    end)

    CosmeticsModule.OnCleanup(function()
        for ply in pairs(props) do removeProps(ply) end
        killCard = nil
    end)
end)
