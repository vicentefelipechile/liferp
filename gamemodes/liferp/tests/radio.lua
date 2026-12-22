-- =========================================================================================================
-- LifeRP / tests/radio.lua
-- Isolated radio host catalog, URL and contest-split checks (no GMod engine).
-- =========================================================================================================

local Schema = LifeRP.ConfigSchema

local defaults = Schema.Defaults()
local host
for _, job in ipairs(defaults.jobs) do
    if job.id == "radio_host" then host = job end
end
assert(host, "radio host job must exist")
assert(host.max == 1, "radio host must allow only one person")
assert(host.capabilities[1] == "radio.host", "radio host must carry the radio.host capability")

local radioItem
for _, item in ipairs(defaults.items) do
    if item.id == "portable_radio" then radioItem = item end
end
assert(radioItem and radioItem.purchasable == true, "portable radios must be sold in the F4 shop")
local listedRadioOffer = false
for _, offer in ipairs(defaults.offers) do
    if offer.item_id == "portable_radio" then listedRadioOffer = true end
end
assert(listedRadioOffer, "portable radios must have a shop offer")

local payload = Schema.Defaults()
payload.jobs = { payload.jobs[1] }
payload.items = { payload.items[1] }
payload.categories[4].member_jobs = { "paramedic", "trader" }
local normalized = Schema.Normalize(payload)
local restoredHost, restoredItem, listed = false, false, false
for _, job in ipairs(normalized.jobs) do
    if job.id == "radio_host" then restoredHost = true end
end
for _, item in ipairs(normalized.items) do
    if item.id == "portable_radio" then restoredItem = true end
end
for _, jobId in ipairs(normalized.categories[4].member_jobs or {}) do
    if jobId == "radio_host" then listed = true end
end
assert(restoredHost and restoredItem and listed, "stored catalogs must regain the radio host job and radio item")

local allowedHosts = defaults.radio.image_hosts or {}
assert(#allowedHosts > 0, "radio ads must ship with an image host inventory")

local function hostAllowed(host)
    if type(host) ~= "string" or host == "" then return false end
    host = string.lower(host)
    for _, allowed in ipairs(allowedHosts) do
        local name = string.lower(allowed)
        if host == name or host:sub(-(#name + 1)) == "." .. name then return true end
    end
    return false
end

local function isImageUrl(url)
    if type(url) ~= "string" then return false end
    url = url:match("^%s*(.-)%s*$") or ""
    if #url < 12 or #url > 300 then return false end
    if url:find("%s") then return false end
    if url:match("^https?://[%w%-%._~:/%?#%[%]@!%$&'%(%)%*%+,;=%%]+$") == nil then return false end
    local host = url:match("^https?://([^/%?:]+)")
    return hostAllowed(host)
end

assert(isImageUrl("https://i.imgur.com/banner.png"), "allowlisted image hosts must be accepted")
assert(isImageUrl("https://cdn.discordapp.com/attachments/1/2/banner.png"), "discord image hosts must be accepted")
assert(not isImageUrl("https://example.com/banner.png"), "unknown websites must be rejected")
assert(not isImageUrl("javascript:alert(1)"), "script links must be rejected")
assert(not isImageUrl("not a url"), "plain text must be rejected")

local function contestSplit(pot, hostPercent)
    pot = math.max(0, math.floor(tonumber(pot) or 0))
    hostPercent = math.max(0, math.min(90, math.floor(tonumber(hostPercent) or 30)))
    local hostCut = math.floor(pot * hostPercent / 100)
    return pot - hostCut, hostCut
end

local winnerCut, hostCut = contestSplit(100, 30)
assert(winnerCut == 70 and hostCut == 30, "contest pot must split between winner and host")

print("[LifeRP] Isolated radio host checks passed.")
