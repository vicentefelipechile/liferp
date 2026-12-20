-- =========================================================================================================
-- LifeRP / entities/weapons/gmod_tool/stools/liferp_heist.lua
-- Admin toolgun: left click places a vault, right click places a washer, reload removes the aimed site.
-- =========================================================================================================

TOOL.Category = "LifeRP"
TOOL.Name = "Heist Sites"
TOOL.Command = nil
TOOL.ConfigName = ""

if CLIENT then
    language.Add("tool.liferp_heist.name", "Heist Sites")
    language.Add("tool.liferp_heist.desc", "Place bank vaults and money washers.")
    language.Add("tool.liferp_heist.0", "Left: vault  Right: washer  Reload: remove aimed site")
end

local function runPlace(ply, method)
    if not SERVER then return true end
    local heists = LifeRP and LifeRP.Heists
    if not heists or not heists[method] then
        if IsValid(ply) then ply:ChatPrint("Heists are unavailable.") end
        return false
    end
    local result = heists[method](ply)
    if IsValid(ply) then
        if result and result.ok then
            ply:ChatPrint("Heist site updated.")
        else
            ply:ChatPrint(result and result.error and result.error.message or "Could not update the heist site.")
        end
    end
    return result and result.ok == true
end

function TOOL:LeftClick(trace)
    if CLIENT then return true end
    if not trace or not trace.Hit then return false end
    return runPlace(self:GetOwner(), "PlaceVault")
end

function TOOL:RightClick(trace)
    if CLIENT then return true end
    if not trace or not trace.Hit then return false end
    return runPlace(self:GetOwner(), "PlaceWasher")
end

function TOOL:Reload(trace)
    if CLIENT then return true end
    return runPlace(self:GetOwner(), "RemoveSite")
end

function TOOL.BuildCPanel(panel)
    panel:Help("Left click places a bank vault. Right click places a washer. Reload removes the aimed site.")
end
