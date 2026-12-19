-- =========================================================================================================
-- LifeRP / server/properties/zones.lua
-- Spatial zone validation, draft publishing and zone state pushes for the properties category.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local U = LifeRP.Internal.Util
local Enums = LifeRP.Enums
local A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local Zones = LifeRP.Core.Extend("properties").To("zones")
local Shared = Zones.Category().Shared

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function loadDraftZones(map)
    local value = Shared.readZoneMeta(Shared.zoneDraftMetaKey(map))
    if value == nil then return nil end
    if type(value) ~= "table" then return {} end
    return Shared.copyZones(value)
end

local function zoneBoundsValid(zone)
    if type(zone.min) ~= "table" or type(zone.max) ~= "table" then return false, "Zone bounds are required." end
    for _, axis in ipairs({ "x", "y", "z" }) do
        local low, high = tonumber(zone.min[axis]), tonumber(zone.max[axis])
        if not low or not high or low ~= low or high ~= high then return false, "Zone bounds must be finite numbers." end
        if low < Shared.ZONE_LIMITS.minCoord or high > Shared.ZONE_LIMITS.maxCoord then
            return false, string.format("Zone coordinates must stay within %d..%d.", Shared.ZONE_LIMITS.minCoord, Shared.ZONE_LIMITS.maxCoord)
        end
        if high <= low then return false, "Zone maximum must be greater than minimum on every axis." end
        local size = high - low
        if size < Shared.ZONE_LIMITS.minSize then return false, string.format("Zone size must be at least %d units.", Shared.ZONE_LIMITS.minSize) end
        if size > Shared.ZONE_LIMITS.maxSize then return false, string.format("Zone size must be at most %d units.", Shared.ZONE_LIMITS.maxSize) end
    end
    return true
end

local function normaliseBounds(zone, actor, existing)
    local minTable, maxTable = zone.min, zone.max
    if type(minTable) ~= "table" or type(maxTable) ~= "table" then
        if existing and existing.min and existing.max then
            minTable, maxTable = existing.min, existing.max
        else
            local position = IsValid(actor) and actor:GetPos() or Vector(0, 0, 0)
            local aim = IsValid(actor) and actor:GetAimVector() or Vector(1, 0, 0)
            local center = position + aim * 128
            minTable = { x = center.x - 128, y = center.y - 128, z = center.z - 128 }
            maxTable = { x = center.x + 128, y = center.y + 128, z = center.z + 128 }
        end
    end
    local minOut, maxOut = {}, {}
    for _, axis in ipairs({ "x", "y", "z" }) do
        local low = tonumber(minTable[axis])
        local high = tonumber(maxTable[axis])
        if not low or not high then return nil, "Zone bounds need numeric x, y and z." end
        minOut[axis] = low
        maxOut[axis] = high
    end
    return minOut, maxOut
end

local function normaliseDoors(doors, actor, linkLookedDoor)
    local list, seen = {}, {}
    if type(doors) == "table" then
        for _, key in ipairs(doors) do
            if type(key) ~= "string" or #key < 8 or #key > 128 or U.HasControlCharacters(key) then
                return nil, "Door keys must be 8-128 visible characters."
            end
            if not seen[key] then seen[key] = true; list[#list + 1] = key end
        end
    elseif doors ~= nil then
        return nil, "Doors must be a list of keys."
    end
    if linkLookedDoor and IsValid(actor) then
        local trace = actor:GetEyeTrace()
        local ent = trace and trace.Entity
        if not Shared.isDoor(ent) then return nil, "Look at a door to link it." end
        local key = Shared.ensureDoor(ent)
        if not key then return nil, "That door cannot be linked." end
        if not seen[key] then seen[key] = true; list[#list + 1] = key end
    end
    if #list > Shared.ZONE_LIMITS.maxDoors then return nil, "Too many linked doors (maximum 64)." end
    return list
end

local function buildZone(data, actor, existing)
    if type(data) ~= "table" then return nil, "Zone data is required." end
    local zone = existing and Shared.copyZone(existing) or {}
    local name = data.name ~= nil and U.Trim(tostring(data.name)) or tostring(zone.name or "")
    if #name < 1 or #name > 48 or U.HasControlCharacters(name) then
        return nil, "Zone name must be 1-48 visible characters."
    end
    local kind = data.kind ~= nil and tostring(data.kind) or tostring(zone.kind or Enums.ZoneKind.PROPERTY)
    if kind ~= Enums.ZoneKind.PROPERTY and kind ~= Enums.ZoneKind.EXCLUSION then return nil, "Zone kind must be property or exclusion." end
    local role = nil
    if kind == Enums.ZoneKind.EXCLUSION then
        role = data.role ~= nil and tostring(data.role) or tostring(zone.role or "")
        if role ~= Enums.ZoneRole.SPAWN and role ~= Enums.ZoneRole.JAIL then return nil, "Exclusion zones must be spawn or jail." end
    end
    local doors, doorsError = normaliseDoors(data.doors ~= nil and data.doors or zone.doors or {}, actor, data.linkLookedDoor == true)
    if not doors then return nil, doorsError or "Door keys are invalid." end
    local minTable, maxTable = normaliseBounds({ min = data.min or zone.min, max = data.max or zone.max }, actor, existing)
    if not minTable then return nil, maxTable end
    zone.name, zone.kind, zone.role = name, kind, role
    zone.min, zone.max, zone.doors = minTable, maxTable, doors
    local ok, message = zoneBoundsValid(zone)
    if not ok then return nil, message end
    zone.updatedAt = Shared.now()
    return zone
end

local function zonesOverlap(a, b)
    return a.min.x < b.max.x and a.max.x > b.min.x
        and a.min.y < b.max.y and a.max.y > b.min.y
        and a.min.z < b.max.z and a.max.z > b.min.z
end

local function validateZoneList(zones)
    local errors, warnings, overlaps = {}, {}, {}
    if type(zones) ~= "table" then
        errors[#errors + 1] = { key = "zones", message = "Zones must be a list." }
        return errors, warnings, overlaps
    end
    if #zones > Shared.ZONE_LIMITS.maxZones then
        errors[#errors + 1] = { key = "zones", message = "Too many zones on this map (maximum 200)." }
    end
    local ids, names, valid = {}, {}, {}
    for index, zone in ipairs(zones) do
        local prefix = "zones[" .. index .. "]"
        if type(zone) ~= "table" then
            errors[#errors + 1] = { key = prefix, message = "Zone entry is not a table." }
        else
            if type(zone.id) ~= "string" or zone.id == "" then
                errors[#errors + 1] = { key = prefix .. ".id", message = "Zone id is required." }
            elseif ids[zone.id] then
                errors[#errors + 1] = { key = prefix .. ".id", zoneId = zone.id, message = "Duplicate zone id: " .. zone.id }
            else
                ids[zone.id] = true
            end
            local name = tostring(zone.name or "")
            if #name < 1 or #name > 48 or U.HasControlCharacters(name) then
                errors[#errors + 1] = { key = prefix .. ".name", zoneId = zone.id, message = "Invalid zone name." }
            elseif names[name:lower()] then
                errors[#errors + 1] = { key = prefix .. ".name", zoneId = zone.id, message = "Duplicate zone name: " .. name }
            else
                names[name:lower()] = true
            end
            if zone.kind ~= Enums.ZoneKind.PROPERTY and zone.kind ~= Enums.ZoneKind.EXCLUSION then
                errors[#errors + 1] = { key = prefix .. ".kind", zoneId = zone.id, message = "Invalid zone kind." }
            elseif zone.kind == Enums.ZoneKind.EXCLUSION and zone.role ~= "spawn" and zone.role ~= "jail" then
                errors[#errors + 1] = { key = prefix .. ".role", zoneId = zone.id, message = "Exclusion zones must be spawn or jail." }
            end
            local okBounds, boundsMessage = zoneBoundsValid(zone)
            if not okBounds then
                errors[#errors + 1] = { key = prefix .. ".bounds", zoneId = zone.id, message = boundsMessage }
            end
            local doorsOk = type(zone.doors) == "table" and #zone.doors <= Shared.ZONE_LIMITS.maxDoors
            local seenDoors = {}
            if doorsOk then
                for _, key in ipairs(zone.doors) do
                    if type(key) ~= "string" or #key < 8 or #key > 128 or U.HasControlCharacters(key) or seenDoors[key] then
                        doorsOk = false
                        break
                    end
                    seenDoors[key] = true
                end
            end
            if not doorsOk then
                errors[#errors + 1] = { key = prefix .. ".doors", zoneId = zone.id, message = "Invalid linked door keys." }
            end
            if okBounds and type(zone.min) == "table" and type(zone.max) == "table" then
                valid[#valid + 1] = zone
            end
        end
    end
    for i = 1, #valid do
        for j = i + 1, #valid do
            local a, b = valid[i], valid[j]
            if zonesOverlap(a, b) then
                local hard = a.kind == b.kind
                local message = string.format("Overlap between %s (%s) and %s (%s).", tostring(a.name), tostring(a.id), tostring(b.name), tostring(b.id))
                overlaps[#overlaps + 1] = { a = a.id, b = b.id, severity = hard and "error" or "warning", message = message }
                if hard then
                    errors[#errors + 1] = { key = "overlap", zoneId = a.id, otherZoneId = b.id, message = message }
                else
                    warnings[#warnings + 1] = { key = "overlap", zoneId = a.id, otherZoneId = b.id, message = message }
                end
            end
        end
    end
    return errors, warnings, overlaps
end

local function zoneStatePayload(map, includeDraft)
    local active = Shared.loadActiveZones(map)
    local draft = includeDraft and loadDraftZones(map) or nil
    local view = draft or active
    local errors, warnings, overlaps = validateZoneList(view)
    return {
        map = map,
        active = active,
        draft = draft,
        preview = Shared.zonePreviewEnabled,
        validation = { ok = #errors == 0, errors = errors, warnings = warnings, overlaps = overlaps },
        limits = Shared.ZONE_LIMITS,
    }
end

local function broadcastZoneState()
    local map = game.GetMap()
    local publicPayload = {
        map = map,
        active = Shared.loadActiveZones(map),
        preview = Shared.zonePreviewEnabled,
        previewZones = Shared.zonePreviewEnabled and loadDraftZones(map) or nil,
    }
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then Core.Push(ply, "zones.state", publicPayload) end
    end
end

local function requireZoneEditor(actor)
    if not IsValid(actor) or not A.Can(actor, Enums.Privilege.CONFIG_EDIT) then
        return U.Err("not_authorized", "You are not allowed to edit spatial zones.")
    end
    return nil
end

local function audit(actor, action, target, data)
    if not (LifeRP.Admin and LifeRP.Admin.Audit) then return end
    local ok, err = pcall(LifeRP.Admin.Audit, actor, action, target, data)
    if not ok then Core.Diagnostics.Report("properties.zones", "audit_failed", tostring(err)) end
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function zonesList(actor)
    local denied = requireZoneEditor(actor)
    if denied then return denied end
    return U.Ok(zoneStatePayload(game.GetMap(), true))
end

local function zonesDraftAdd(actor, data)
    local denied = requireZoneEditor(actor)
    if denied then return denied end
    local map = game.GetMap()
    local zone, message = buildZone(data, actor, nil)
    if not zone then return U.Err("invalid_zone", message) end
    local draft = loadDraftZones(map) or Shared.loadActiveZones(map)
    repeat
        zone.id = "zone_" .. util.SHA1(string.format("%s|%s|%.2f|%.2f|%.2f|%d|%d", map, zone.name,
            zone.min.x, zone.min.y, zone.min.z, Shared.now(), math.random(1, 1000000000))):sub(1, 16)
    until true
    local exists = false
    for _, existing in ipairs(draft) do if existing.id == zone.id then exists = true end end
    if exists then zone.id = zone.id .. "_" .. tostring(#draft + 1) end
    draft[#draft + 1] = zone
    Shared.Storage.Transaction(function() Shared.writeZoneMeta(Shared.zoneDraftMetaKey(map), draft) end)
    broadcastZoneState()
    return U.Ok(zoneStatePayload(map, true))
end

local function zonesDraftUpdate(actor, zoneId, data)
    local denied = requireZoneEditor(actor)
    if denied then return denied end
    if type(zoneId) ~= "string" or zoneId == "" then return U.Err("invalid_zone", "Zone id is required.") end
    local map = game.GetMap()
    local draft = loadDraftZones(map) or Shared.loadActiveZones(map)
    local targetIndex
    for index, existing in ipairs(draft) do if existing.id == zoneId then targetIndex = index break end end
    if not targetIndex then return U.Err("zone_not_found", "That zone is not in the draft.") end
    local zone, message = buildZone(data, actor, draft[targetIndex])
    if not zone then return U.Err("invalid_zone", message) end
    zone.id = zoneId
    draft[targetIndex] = zone
    Shared.Storage.Transaction(function() Shared.writeZoneMeta(Shared.zoneDraftMetaKey(map), draft) end)
    broadcastZoneState()
    return U.Ok(zoneStatePayload(map, true))
end

local function zonesDraftRemove(actor, zoneId)
    local denied = requireZoneEditor(actor)
    if denied then return denied end
    if type(zoneId) ~= "string" or zoneId == "" then return U.Err("invalid_zone", "Zone id is required.") end
    local map = game.GetMap()
    local draft = loadDraftZones(map) or Shared.loadActiveZones(map)
    local found, kept = false, {}
    for _, existing in ipairs(draft) do
        if existing.id == zoneId then found = true else kept[#kept + 1] = existing end
    end
    if not found then return U.Err("zone_not_found", "That zone is not in the draft.") end
    Shared.Storage.Transaction(function() Shared.writeZoneMeta(Shared.zoneDraftMetaKey(map), kept) end)
    broadcastZoneState()
    return U.Ok(zoneStatePayload(map, true))
end

local function zonesDraftDiscard(actor)
    local denied = requireZoneEditor(actor)
    if denied then return denied end
    local map = game.GetMap()
    Shared.Storage.Transaction(function() Shared.deleteZoneMeta(Shared.zoneDraftMetaKey(map)) end)
    broadcastZoneState()
    return U.Ok(zoneStatePayload(map, true))
end

local function zonesPreview(actor)
    local denied = requireZoneEditor(actor)
    if denied then return denied end
    return U.Ok(zoneStatePayload(game.GetMap(), true))
end

local function zonesSetPreview(actor, enabled)
    local denied = requireZoneEditor(actor)
    if denied then return denied end
    Shared.zonePreviewEnabled = enabled == true
    broadcastZoneState()
    return U.Ok(zoneStatePayload(game.GetMap(), true))
end

local function zonesPublish(actor)
    local denied = requireZoneEditor(actor)
    if denied then return denied end
    local map = game.GetMap()
    local draft = loadDraftZones(map)
    if draft == nil then return U.Err("no_zone_draft", "There is no zone draft to publish.") end
    local errors, warnings, overlaps = validateZoneList(draft)
    if #errors > 0 then
        return U.Err("invalid_zones", "Zone draft is invalid; active zones were not replaced.", errors)
    end
    Shared.Storage.Transaction(function()
        Shared.writeZoneMeta(Shared.zoneMetaKey(map), draft)
        Shared.deleteZoneMeta(Shared.zoneDraftMetaKey(map))
    end)
    audit(actor, "zones.publish", map, {
        count = #draft, warnings = #warnings, overlaps = #overlaps,
    })
    broadcastZoneState()
    return U.Ok({
        map = map, zones = draft, count = #draft, warnings = warnings, overlaps = overlaps,
        active = Shared.copyZones(draft),
    })
end

local function zonesActive(map)
    return Shared.loadActiveZones(map or game.GetMap())
end

Shared.ZonesList = zonesList
Shared.ZonesDraftAdd = zonesDraftAdd
Shared.ZonesDraftUpdate = zonesDraftUpdate
Shared.ZonesDraftRemove = zonesDraftRemove
Shared.ZonesDraftDiscard = zonesDraftDiscard
Shared.ZonesPreview = zonesPreview
Shared.ZonesSetPreview = zonesSetPreview
Shared.ZonesPublish = zonesPublish
Shared.ZonesActive = zonesActive
Shared.loadDraftZones = loadDraftZones
Shared.buildZone = buildZone
Shared.validateZoneList = validateZoneList
Shared.zoneStatePayload = zoneStatePayload
Shared.broadcastZoneState = broadcastZoneState
Shared.requireZoneEditor = requireZoneEditor

-- =========================================================================================================
-- Registration
-- =========================================================================================================

Zones.Start(function()
    Zones.Action("zones.list", function(ply)
        return zonesList(ply)
    end, { rate = { max = 8, window = 10 } })

    Zones.Action("zones.preview", function(ply)
        return zonesPreview(ply)
    end, { rate = { max = 8, window = 10 } })

    Zones.Action("zones.draftAdd", function(ply, data)
        return zonesDraftAdd(ply, data)
    end, { rate = { max = 8, window = 10 } })

    Zones.Action("zones.draftUpdate", function(ply, data)
        return zonesDraftUpdate(ply, data and data.id, data)
    end, { rate = { max = 8, window = 10 } })

    Zones.Action("zones.draftRemove", function(ply, data)
        return zonesDraftRemove(ply, data and data.id)
    end, { rate = { max = 8, window = 10 } })

    Zones.Action("zones.draftDiscard", function(ply)
        return zonesDraftDiscard(ply)
    end, { rate = { max = 4, window = 10 } })

    Zones.Action("zones.setPreview", function(ply, data)
        return zonesSetPreview(ply, data and data.enabled == true)
    end, { rate = { max = 6, window = 10 } })

    Zones.Action("zones.publish", function(ply)
        return zonesPublish(ply)
    end, { rate = { max = 3, window = 10 } })
end)
