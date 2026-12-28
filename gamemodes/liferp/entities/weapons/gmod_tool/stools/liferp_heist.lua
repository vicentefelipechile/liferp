-- =========================================================================================================
-- LifeRP / entities/weapons/gmod_tool/stools/liferp_heist.lua
-- Admin toolgun: left click places a vault, right click places a washer, reload removes the aimed site.
-- Heist numbers and models are configured in F4 > Admin > Configuration > Heists (schema heists.*).
-- =========================================================================================================

TOOL.Category = "LifeRP"
TOOL.Tab = "LifeRP"
TOOL.AddToMenu = false
TOOL.Name = "Heist Sites"
TOOL.Command = nil
TOOL.ConfigName = ""

local buildCPanel

if CLIENT then
    language.Add("tool.liferp_heist.name", "Heist Sites")
    language.Add("tool.liferp_heist.desc", "Place bank vaults and money washers.")
    language.Add("tool.liferp_heist.0", "Left: vault  Right: washer  Reload: remove aimed site")
end

local function runPlace(ply, method)
    if not SERVER then return true end
    local result = LifeRP.Heists[method](ply)
    ply:ChatPrint(result.ok and "Heist site updated." or result.error.message)
    return result.ok
end

function TOOL:LeftClick(trace)
    if CLIENT then return true end
    if not trace.Hit then return false end
    return runPlace(self:GetOwner(), "PlaceVault")
end

function TOOL:RightClick(trace)
    if CLIENT then return true end
    if not trace.Hit then return false end
    return runPlace(self:GetOwner(), "PlaceWasher")
end

function TOOL:Reload(trace)
    if CLIENT then return true end
    return runPlace(self:GetOwner(), "RemoveSite")
end

if CLIENT then
    local ghost = nil

    local function removeGhost()
        if IsValid(ghost) then ghost:Remove() end
        ghost = nil
    end

    local function ghostFor(ply)
        local model = ply:KeyDown(IN_ATTACK2)
            and LifeRP.Config.Get("heists.washer_model")
            or LifeRP.Config.Get("heists.vault_model")
        if IsValid(ghost) and ghost:GetModel() == model then return ghost end
        removeGhost()
        ghost = ClientsideModel(model)
        if IsValid(ghost) then
            ghost:Spawn()
            ghost:SetRenderMode(RENDERMODE_TRANSALPHA)
            ghost:SetColor(Color(255, 200, 80, 130))
        end
        return ghost
    end

    function TOOL:Deploy()
        removeGhost()
    end

    function TOOL:Holster()
        removeGhost()
    end

    function TOOL:Think()
        local ply = self:GetOwner()
        local view = ghostFor(ply)
        if not IsValid(view) then return end
        local trace = ply:GetEyeTrace()
        if not trace.Hit then
            view:SetNoDraw(true)
            return
        end
        view:SetNoDraw(false)
        view:SetPos(trace.HitPos + Vector(0, 0, 2))
        view:SetAngles(Angle(0, ply:EyeAngles().y, 0))
    end

    hook.Add("PopulateToolMenu", "LifeRPToolsAdmin_liferp_heist", function()
        local ply = LocalPlayer()
        if not IsValid(ply) or not (ply:IsAdmin() or ply:IsSuperAdmin()) then return end
        spawnmenu.AddToolMenuOption("LifeRP", "LifeRP", "liferp_heist", "Heist Sites", "gmod_tool liferp_heist", "liferp_heist", buildCPanel)
    end)

    -- PopulateToolMenu runs on OnGamemodeLoaded, before the local player's
    -- group is known, so the admin check above can miss on the first build.
    -- Rebuild the menu once when it is first opened with the group known.
    local rebuilt = false
    hook.Add("SpawnMenuOpened", "LifeRPToolsAdmin_rebuild", function()
        if rebuilt then return end
        local ply = LocalPlayer()
        if not IsValid(ply) or not (ply:IsAdmin() or ply:IsSuperAdmin()) then return end
        rebuilt = true
        timer.Simple(0, function() RunConsoleCommand("spawnmenu_reload") end)
    end)
end

function TOOL.BuildCPanel(panel)
    panel:Help("Left click places a bank vault (ghost). Hold right mouse to preview a washer, right click places it. Reload removes the aimed site.")
    panel:Help("Vault cash, timers, police minimum and models: F4 > Admin > Configuration > Heists.")
end

buildCPanel = TOOL.BuildCPanel
