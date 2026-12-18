-- =========================================================================================================
-- LifeRP / server/inventory/config.lua
-- Configuration application: container sizes and definition refresh.
-- =========================================================================================================

function applyContainerSizes(payload)
    local bagCols = tonumber(payload.inventory.bag_cols) or 6
    local bagRows = tonumber(payload.inventory.bag_rows) or 4
    local pocketCols = tonumber(payload.inventory.pocket_cols) or 4
    local pocketRows = tonumber(payload.inventory.pocket_rows) or 2
    local confCols = tonumber(payload.inventory.confiscated_cols) or 8
    local confRows = tonumber(payload.inventory.confiscated_rows) or 8
    local changedCharacters = {}

    Storage.Transaction(function()
        local containers = Storage.Query("SELECT * FROM liferp_containers")
        for _, container in ipairs(containers) do
            local targetCols, targetRows
            if container.kind == BAG_KIND then
                targetCols, targetRows = bagCols, bagRows
            elseif container.kind == POCKET_KIND then
                targetCols, targetRows = pocketCols, pocketRows
            elseif container.kind == CONFISCATED_KIND then
                targetCols, targetRows = confCols, confRows
            end

            if targetCols and (tonumber(container.cols) ~= targetCols or tonumber(container.rows) ~= targetRows) then
                Storage.Query(string.format(
                    "UPDATE liferp_containers SET cols = %d, rows = %d, revision = revision + 1, updated_at = %d WHERE id = %s",
                    targetCols, targetRows, now(), Storage.Escape(container.id)
                ))
                local items = Storage.Query("SELECT * FROM liferp_items WHERE location = " .. Storage.Escape(LOCATION.GRID)
                    .. " AND container_id = " .. Storage.Escape(container.id))
                local rows = rowsToItems(items)
                for _, item in ipairs(Grid.Overflowing(rows, targetCols, targetRows)) do
                    Storage.Query("UPDATE liferp_items SET location = " .. Storage.Escape(LOCATION.RECOVERY)
                        .. ", container_id = NULL, grid_x = NULL, grid_y = NULL, revision = revision + 1, updated_at = "
                        .. now() .. " WHERE id = " .. Storage.Escape(item.id))
                    changedCharacters[item.characterId] = true
                end
            end
        end
    end)

    for characterId in pairs(changedCharacters) do notifyCharacter(characterId) end
end

function applyConfig(payload)
    applyContainerSizes(payload)
    refreshDefinitions(payload)
end

