local Weapons = LifeRP.Core.Extend("weapons")
local Shared = Weapons.Shared

assert(Shared.FIELD_DEFS and #Shared.FIELD_DEFS == 6, "weapons must define six multiplier fields")
for _, definition in ipairs(Shared.FIELD_DEFS) do
    assert(definition.min <= 1 and 1 <= definition.max, "default multiplier must be inside every field range: " .. definition.key)
    assert(definition.min < definition.max, "field range must be non-empty: " .. definition.key)
end
assert(Shared.EXCLUDED.liferp_pocket == true, "pocket tool must be excluded from weapon tuning")
assert(Shared.EXCLUDED.weapon_physgun == true, "physgun must be excluded from weapon tuning")
assert(Shared.EXCLUDED.weapon_pistol == nil, "combat weapons must not be excluded")

local tfaBase = {
    damage = 20, rpm = 600, delay = 0.1, spread = 0.02, kickUp = 0.5, kickDown = 0.3,
    clipSize = 30, reloadTime = 2,
}
local tfaApplied = Shared.ComputeApplied(tfaBase, {
    damage_mult = 1, fire_rate_mult = 2, spread_mult = 0.5, recoil_mult = 3,
    clip_mult = 1.5, reload_mult = 4, automatic = -1,
})
assert(tfaApplied.rpm == 1200, "TFA fire rate must scale RPM from the captured base")
assert(math.abs(tfaApplied.delay - 0.05) < 0.000001, "TFA delay must be recomputed as 60 / RPM")
assert(math.abs(tfaApplied.spread - 0.01) < 0.000001, "spread must scale from the captured base")
assert(math.abs(tfaApplied.kickUp - 1.5) < 0.000001, "recoil must scale kick fields from the captured base")
assert(tfaApplied.clipSize == 45, "clip size must scale and round from the captured base")
assert(math.abs(tfaApplied.reloadTime - 0.5) < 0.000001, "reload time must divide by the reload multiplier")

local swepBase = { delay = 0.2, cone = 0.04, clipSize = 12 }
local swepApplied = Shared.ComputeApplied(swepBase, {
    damage_mult = 1, fire_rate_mult = 0.5, spread_mult = 2, recoil_mult = 1,
    clip_mult = 1, reload_mult = 1, automatic = 1,
})
assert(math.abs(swepApplied.delay - 0.4) < 0.000001, "standard SWEP delay must divide by the fire rate multiplier")
assert(math.abs(swepApplied.cone - 0.08) < 0.000001, "standard SWEP cone must scale with spread")
assert(swepApplied.automatic == true, "automatic force-on must apply")
assert(swepApplied.rpm == nil, "weapons without RPM must not gain one")

local rounded = Shared.ComputeApplied({ clipSize = 7 }, {
    damage_mult = 1, fire_rate_mult = 1, spread_mult = 1, recoil_mult = 1,
    clip_mult = 1.5, reload_mult = 1, automatic = -1,
})
assert(rounded.clipSize == 11, "clip size must round half up")

assert(Shared.IsDefaultTweak(Shared.DEFAULT_TWEAK), "default tweak must be detected as unmodified")
assert(not Shared.IsDefaultTweak({ damage_mult = 2 }), "changed damage must be detected as modified")
assert(not Shared.IsDefaultTweak({ automatic = 1 }), "forced automatic must be detected as modified")

local valid, code = Shared.ValidateTweak({
    damageMult = 1.5, fireRateMult = 1, spreadMult = 1,
    recoilMult = 1, clipMult = 1, reloadMult = 1,
})
assert(valid ~= nil and code == nil, "complete in-range payload must validate")
assert(valid.damage_mult == 1.5 and valid.automatic == -1, "validated tweak must use storage keys and default automatic")

local outOfRange = Shared.ValidateTweak({
    damageMult = 99, fireRateMult = 1, spreadMult = 1,
    recoilMult = 1, clipMult = 1, reloadMult = 1,
})
assert(outOfRange == nil, "out-of-range multiplier must be rejected")

local missing = Shared.ValidateTweak({ damageMult = 1 })
assert(missing == nil, "payload with missing multipliers must be rejected")

local badAutomatic = Shared.ValidateTweak({
    damageMult = 1, fireRateMult = 1, spreadMult = 1,
    recoilMult = 1, clipMult = 1, reloadMult = 1, automatic = 2,
})
assert(badAutomatic == nil, "automatic outside -1/0/1 must be rejected")

local Schema = LifeRP.ConfigSchema
assert(Schema.byKey["weapons.enabled"] ~= nil, "weapons.enabled schema entry must exist")
assert(Schema.byKey["weapons.enabled"].type == "bool", "weapons.enabled must be a bool entry")
assert(Schema.byKey["weapons.enabled"].public == true, "weapons.enabled must be visible to clients")
assert(Schema.Defaults().weapons.enabled == true, "default payload must enable the weapons module")
