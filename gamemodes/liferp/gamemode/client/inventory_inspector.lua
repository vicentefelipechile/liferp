-- =========================================================================================================
-- LifeRP / client/inventory_inspector.lua
-- Detailed target inventory viewer/manipulator opened by the Inventory Inspector SWEP.
-- =========================================================================================================

-- =========================================================================================================
-- Imports
-- =========================================================================================================

local Core = LifeRP.Core
local UI = LifeRP.UI

-- =========================================================================================================
-- Constants
-- =========================================================================================================

local NET_OPEN = "LifeRP.InventoryInspector.Open"
local NET_REFRESH = "LifeRP.InventoryInspector.Refresh"

local inspectorFrame = nil
local inspectorTarget = nil
local currentData = nil
local selectedId = nil

-- =========================================================================================================
-- Helpers
-- =========================================================================================================

local function containerLabel(snapshot, containerId)
    for _, container in ipairs(snapshot.containers or {}) do
        if container.id == containerId then return container.label or container.kind or containerId end
    end
    if snapshot.confiscated and snapshot.confiscated.id == containerId then return "Confiscado" end
    if snapshot.bag and snapshot.bag.id == containerId then return "Mochila" end
    return containerId or "Contenedor"
end

local function locationText(snapshot, item)
    local location = item.location or ""
    if location == "equipment" then return "Equipado" end
    if location == "recovery" then return "Recuperación" end
    if location == "world" then return "En el suelo" end
    if location == "transit" then return "En tránsito" end
    if location == "grid" then
        local label = containerLabel(snapshot, item.containerId)
        if item.x ~= nil and item.y ~= nil then
            return string.format("%s (%d,%d)", tostring(label), tonumber(item.x) or 0, tonumber(item.y) or 0)
        end
        return tostring(label)
    end
    return location ~= "" and tostring(location) or "Desconocida"
end

local function formatItem(snapshot, item)
    local lines = {
        "Nombre: " .. tostring(item.name or item.definitionId or "?"),
        "ID del item: " .. tostring(item.id or "?"),
        "Definición: " .. tostring(item.definitionId or "?"),
        "Cantidad: " .. tostring(item.quantity or 1),
        "Ubicación: " .. locationText(snapshot, item),
        "Tamaño: " .. tostring(item.width or 1) .. "x" .. tostring(item.height or 1) .. (item.rotated and " (rotado)" or ""),
        "Categoría: " .. tostring(item.category or "?"),
        "Clase de arma: " .. (item.weaponClass and item.weaponClass ~= "" and item.weaponClass or "Ninguna"),
        "Apilable: " .. (item.stackable and ("Sí (máx. " .. tostring(item.maxStack or 1) .. ")") or "No"),
        "Ubicación del contenedor: " .. tostring(item.containerId or "N/A"),
        "Descripción: " .. tostring(item.description or ""),
    }
    return table.concat(lines, "\n")
end

local function snapshotItems(snapshot)
    local list = {}
    for _, item in ipairs(snapshot.equipment or {}) do
        list[#list + 1] = { item = item, group = "Equipado", sort = 1 }
    end
    for _, item in ipairs(snapshot.items or {}) do
        list[#list + 1] = { item = item, group = "Inventario", sort = 2 }
    end
    for _, item in ipairs(snapshot.recovery or {}) do
        list[#list + 1] = { item = item, group = "Recuperación", sort = 3 }
    end
    return list
end

local function requestRefresh()
    if not IsValid(inspectorTarget) or not inspectorTarget:IsPlayer() then
        UI.Notify("El jugador ya no está disponible.", "warning")
        return
    end
    net.Start(NET_REFRESH)
    net.WriteEntity(inspectorTarget)
    net.SendToServer()
end

-- =========================================================================================================
-- Main logic
-- =========================================================================================================

local function openInspector(target, data)
    if IsValid(inspectorFrame) then inspectorFrame:Remove() end
    inspectorTarget = target
    currentData = data
    selectedId = nil

    local frame = UI.Frame("Inventario: " .. tostring(data.name or "Jugador"), 1100, 700)
    inspectorFrame = frame
    frame.OnRemove = function(self)
        if inspectorFrame == self then
            inspectorFrame = nil
            inspectorTarget = nil
            currentData = nil
            selectedId = nil
        end
    end

    local header = UI.Card(frame)
    header:Dock(TOP)
    header:SetTall(116)
    header:DockMargin(0, 0, 0, UI.Spacing.sm)

    local title = UI.Label(header, tostring(data.name or "Jugador") .. "  ·  " .. tostring(data.characterId or ""), "LifeRP.Title", UI.Theme.text)
    title:Dock(TOP)
    title:SetTall(32)

    local meta = UI.Label(header, "Trabajo: " .. tostring(data.jobId or "?") .. "   ·   Armados equipados: " .. tostring(#(data.weapons or {})), "LifeRP.Small", UI.Theme.muted)
    meta:Dock(TOP)
    meta:SetTall(18)

    local weaponNames = {}
    for _, weapon in ipairs(data.weapons or {}) do
        weaponNames[#weaponNames + 1] = weapon.name or weapon.class or "?"
    end
    local weaponsLabel = UI.Label(header, "Armas en mano: " .. (#weaponNames > 0 and table.concat(weaponNames, ", ") or "Ninguna"), "LifeRP.Body", UI.Theme.text)
    weaponsLabel:Dock(TOP)
    weaponsLabel:SetWrap(true)
    weaponsLabel:SetTall(22)

    local hint = UI.Label(header, data.canRepair and "Puedes inspeccionar, devolver a la mochila o eliminar items. Los cambios quedan auditados." or "Modo lectura: necesitas permiso de reparación de inventario para modificar.", "LifeRP.Small", data.canRepair and UI.Theme.good or UI.Theme.warning)
    hint:Dock(TOP)
    hint:SetTall(18)

    local refreshButton = UI.Button(header, "Actualizar", requestRefresh)
    refreshButton:Dock(RIGHT)
    refreshButton:SetWide(120)
    refreshButton:DockMargin(UI.Spacing.sm, 0, 0, 0)

    local body = vgui.Create("DPanel", frame)
    body:Dock(FILL)
    body.Paint = function() end

    local left = UI.Card(body)
    left:Dock(LEFT)
    left:SetWide(480)
    left:DockMargin(0, 0, UI.Spacing.sm, 0)

    local leftTitle = UI.Label(left, "Contenido del inventario", "LifeRP.Subtitle", UI.Theme.text)
    leftTitle:Dock(TOP)
    leftTitle:SetTall(24)
    leftTitle:DockMargin(0, 0, 0, UI.Spacing.xs)

    local right = UI.Card(body)
    right:Dock(FILL)

    local detailTitle = UI.Label(right, "Detalle del item", "LifeRP.Subtitle", UI.Theme.text)
    detailTitle:Dock(TOP)
    detailTitle:SetTall(24)
    detailTitle:DockMargin(0, 0, 0, UI.Spacing.xs)

    local actions = UI.Toolbar(right)
    actions:Dock(BOTTOM)
    actions:DockMargin(0, UI.Spacing.sm, 0, 0)

    local detailText = UI.ReadOnlyText(right, "Selecciona un item de la lista para ver sus detalles.")
    detailText:Dock(FILL)
    detailText:SetMultiline(true)
    detailText:SetEditable(false)

    local selected = nil
    local inspectButton
    local returnButton
    local deleteButton
    local function setSelected(entry)
        selected = entry and entry.item or nil
        selectedId = selected and selected.id or nil
        if not selected then
            detailTitle:SetText("Detalle del item")
            detailText:SetText("Selecciona un item de la lista para ver sus detalles.")
        else
            detailTitle:SetText(string.format("%s  ·  %s", tostring(selected.name or selected.definitionId or "Item"), tostring(selected.id or "")))
            detailText:SetText(formatItem(currentData.snapshot, selected))
        end
        if IsValid(inspectButton) then inspectButton:SetEnabled(selected ~= nil) end
        if IsValid(returnButton) then
            returnButton:SetEnabled(selected ~= nil and currentData.canRepair == true and selected.location ~= "transit")
        end
        if IsValid(deleteButton) then
            deleteButton:SetEnabled(selected ~= nil and currentData.canRepair == true and selected.location ~= "transit")
        end
    end

    if currentData.canInspect then
        inspectButton = UI.Button(actions, "Inspeccionar", function()
            if not selected then return end
            Core.Request("admin.inspectItem", { itemId = selected.id }, function(result)
                if not IsValid(detailText) then return end
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "No se pudo inspeccionar el item.", "error")
                    return
                end
                local text = UI.AdminItemText and UI.AdminItemText(result.data) or util.TableToJSON(result.data or {}, true)
                detailText:SetText(text)
            end)
        end)
        inspectButton:SetWide(130)
        inspectButton:Dock(LEFT)
    end
    if currentData.canRepair then
        returnButton = UI.Button(actions, "Devolver a mochila", function()
            if not selected then return end
            Core.Request("admin.returnItem", { itemId = selected.id }, function(result)
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "No se pudo devolver el item.", "error")
                    return
                end
                UI.Notify("Item devuelto a la mochila.", "success")
                timer.Simple(0.2, requestRefresh)
            end)
        end)
        returnButton:SetWide(190)
        returnButton:Dock(LEFT)
        returnButton:DockMargin(UI.Spacing.sm, 0, 0, 0)

        deleteButton = UI.Button(actions, "Eliminar item", function()
            if not selected then return end
            UI.ConfirmRequest(right, "¿Eliminar permanentemente el item " .. tostring(selected.name or selected.definitionId) .. " (" .. tostring(selected.id) .. ")?", "admin.removeItem", { itemId = selected.id }, function(result)
                if not result.ok then
                    UI.Notify(result.error and result.error.message or "No se pudo eliminar el item.", "error")
                    return
                end
                UI.Notify("Item eliminado del inventario.", "success")
                timer.Simple(0.2, requestRefresh)
            end)
        end, "danger")
        deleteButton:SetWide(150)
        deleteButton:Dock(LEFT)
        deleteButton:DockMargin(UI.Spacing.sm, 0, 0, 0)
    end
    setSelected(nil)

    local scroll = UI.Scroll(left)
    scroll:Dock(FILL)
    local list = UI.FillScroll(scroll)

    local entries = snapshotItems(data.snapshot or {})
    table.sort(entries, function(a, b)
        if a.sort ~= b.sort then return a.sort < b.sort end
        return tostring(a.item.id or "") < tostring(b.item.id or "")
    end)

    if #entries == 0 then
        UI.Empty(list, "Sin items", "Este jugador no tiene items almacenados.")
        return
    end

    for _, entry in ipairs(entries) do
        local item = entry.item
        local row = vgui.Create("DPanel", list)
        row:Dock(TOP)
        row:DockMargin(0, 0, 0, UI.Spacing.xs)
        row:SetTall(52)
        row:SetMouseInputEnabled(true)
        row.Paint = function(self, w, h)
            local chosen = selectedId == item.id
            surface.SetDrawColor(chosen and UI.Theme.accentDark or UI.Theme.panelAlt)
            surface.DrawRect(0, 0, w, h)
            surface.SetDrawColor(chosen and UI.Theme.accent or UI.Theme.border)
            surface.DrawOutlinedRect(0, 0, w, h, 1)
        end
        row.OnMousePressed = function() setSelected(entry) end

        local name = UI.Label(row, string.format("%s  x%s", tostring(item.name or item.definitionId or "Item"), tostring(item.quantity or 1)), "LifeRP.Subtitle", UI.Theme.text)
        name:Dock(TOP)
        name:DockMargin(8, 4, 8, 0)
        name:SetTall(20)
        name:SetMouseInputEnabled(false)

        local sub = UI.Label(row, string.format("%s  ·  %s", tostring(item.definitionId or ""), locationText(data.snapshot or {}, item)), "LifeRP.Small", UI.Theme.muted)
        sub:Dock(TOP)
        sub:DockMargin(8, 0, 8, 0)
        sub:SetTall(18)
        sub:SetMouseInputEnabled(false)
    end
end

net.Receive(NET_OPEN, function()
    local target = net.ReadEntity()
    local raw = net.ReadString()
    local data = util.JSONToTable(raw or "{}")
    if type(data) ~= "table" then return end
    openInspector(IsValid(target) and target or nil, data)
end)
