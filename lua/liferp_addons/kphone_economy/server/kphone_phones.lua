-- =========================================================================================================
-- LifeRP / lua/liferp_addons/kphone_economy/server/kphone_phones.lua
-- Registers the Kometa Phones smartphones in the catalog and credit shop as
-- permanent weapons (Perma SWEP). Buying or equipping one replaces the old
-- phone (including the default Severa 33).
-- =========================================================================================================

local Core = LifeRP.Core

local PHONES = {
    { phone = "classic", name = "Kometa Classic", price = 150, rarity = "common", sort = 401 },
    { phone = "morava",  name = "Morava Q",       price = 200, rarity = "common", sort = 402 },
    { phone = "piksa",   name = "Piksa 10",       price = 250, rarity = "rare",   sort = 403 },
    { phone = "k17",     name = "Kometa 17 Pro",  price = 350, rarity = "rare",   sort = 404 },
    { phone = "duet",    name = "Kometa Duet",    price = 450, rarity = "rare",   sort = 405 },
    { phone = "flip",    name = "Galas Flip",     price = 500, rarity = "epic",   sort = 406 },
    { phone = "nihil",   name = "Nihil One",      price = 600, rarity = "epic",   sort = 407 },
    { phone = "book",    name = "Galas Book",     price = 700, rarity = "epic",   sort = 408 },
    { phone = "ultra",   name = "Galas Ultra",    price = 900, rarity = "legendary", sort = 409 },
}

local function report(code, message)
    Core.Diagnostics.Report("KPhonePhones", code, message)
end

local function buildItems()
    local items = {}
    for _, info in ipairs(PHONES) do
        items[#items + 1] = {
            id = "kphone_" .. info.phone,
            name = info.name,
            category = "Phones",
            description = "Smartphone " .. info.name .. ".",
            model = "models/weapons/kphones/w_" .. info.phone .. ".mdl",
            width = 1, height = 1, container_cols = 0, container_rows = 0,
            stackable = false, max_stack = 1,
            weapon_class = "weapon_kphone_" .. info.phone, adapter = "swep",
            usable = "none", use_health = 0, use_armor = 0, use_sound = "",
            place_class = "", max_owned = 0, direct_purchase = false,
            sell_price = 0, sellable = false, purchasable = false, enabled = true,
            sort = info.sort, price = 0, quantity = 1, jobs = {},
        }
    end
    return items
end

local function buildEntries()
    local entries = {}
    for _, info in ipairs(PHONES) do
        entries[#entries + 1] = {
            id = "phone_" .. info.phone,
            name = info.name,
            description = "Smartphone " .. info.name .. ". Buying or equipping it replaces your current phone.",
            kind = "permanent_weapon",
            item_id = "kphone_" .. info.phone,
            exclusive_group = "phone",
            price = info.price,
            rarity = info.rarity,
            sort = info.sort,
            enabled = true,
            promo_percent = 0,
        }
    end
    return entries
end

local function register()
    local items = buildItems()
    local result = LifeRP.Catalog.RegisterItems(Core.Console, "entity", items)
    if not result.ok then
        report("catalog_register_failed",
            result.error and result.error.message or "Could not register Kometa phone catalog items.")
        return false
    end

    local payload = LifeRP.Config.GetAll()
    payload.credit_shop = type(payload.credit_shop) == "table" and payload.credit_shop or {}
    payload.credit_shop.entries = type(payload.credit_shop.entries) == "table" and payload.credit_shop.entries or {}
    local existing = {}
    for _, entry in ipairs(payload.credit_shop.entries) do
        if type(entry) == "table" and type(entry.id) == "string" then existing[entry.id] = entry end
    end
    local added, updated = 0, 0
    for _, entry in ipairs(buildEntries()) do
        local current = existing[entry.id]
        if not current then
            payload.credit_shop.entries[#payload.credit_shop.entries + 1] = entry
            added = added + 1
        elseif current.exclusive_group == nil or current.exclusive_group == "" then
            current.exclusive_group = entry.exclusive_group
            updated = updated + 1
        end
    end
    if added == 0 and updated == 0 then return true end

    local draft = LifeRP.Config.SaveDraft(Core.Console, payload, LifeRP.Config.GetRevision())
    if not draft.ok then
        report("credit_shop_draft_failed",
            draft.error and draft.error.message or "Could not save the phone credit shop draft.")
        return false
    end
    local published = LifeRP.Config.Publish(Core.Console, draft.data.draftId, draft.data.baseRevision)
    if not published.ok then
        report("credit_shop_publish_failed",
            published.error and published.error.message or "Could not publish the phone credit shop entries.")
        return false
    end
    Core.Log("KPhonePhones", "Added %d and updated %d phone entries in the credit shop at revision %s.",
        added, updated, tostring(published.data and published.data.revision or "?"))
    return true
end

LifeRP.Extensions.Ready(function()
    register()
end)

concommand.Add("liferp_kphone_phones_register", function(ply)
    if IsValid(ply) and not ply:IsAdmin() then return end
    local ok = register()
    if IsValid(ply) then
        Core.Notify(ply, ok and "Kometa Phones credit shop entries registered." or "Could not register Kometa Phones entries.", ok and "info" or "error")
    end
end)
