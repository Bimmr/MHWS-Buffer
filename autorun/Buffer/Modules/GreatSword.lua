local ModuleBase = require("Buffer.Misc.ModuleBase")
local Language = require("Buffer.Misc.Language")
local Utils = require("Buffer.Misc.Utils")

local Module = ModuleBase:new("great_sword", {
    true_charge_boost = false,
    charge_level = -1,
    instant_charge = false
})

function Module.create_hooks()
    
    Module:init_stagger("great_sword_handling_update", 10)
    sdk.hook(sdk.find_type_definition("app.cHunterWp00Handling"):get_method("doUpdate"), function(args) 
        if not Module:is_active() then return end
        local managed = sdk.to_managed_object(args[2])
        if not Module:weapon_hook_guard(managed, "app.cHunterWp00Handling") then return end

        -- Charge level
        if Module.data.charge_level >= 0 and managed:get_field("_ChargeTimer") > 0 then
            managed:set_field("_ChargeLevel", Module.data.charge_level)
        end

        if not Module:should_execute_staggered("great_sword_handling_update") then return end

        -- True charge boost
        if Module.data.true_charge_boost then 
            managed:set_field("_IsSpiritSlashEnhanced", true) 
        end

         -- Instant charge
        if Module.data.instant_charge then 
            managed:set_field("_ChargeTimer", 3)
            managed:set_field("_ChargeLevel", 3)
        end
        

    end)
end

function Module.add_ui()
    local changed, any_changed = false, false
    local languagePrefix = Module.title .. "."

    changed, Module.data.charge_level = imgui.slider_int(Language.get(languagePrefix .. "charge_level"), Module.data.charge_level, -1, 3, Module.data.charge_level == -1 and Language.get("base.disabled") or "%d")
    any_changed = any_changed or changed  
       
    changed, Module.data.true_charge_boost = imgui.checkbox(Language.get(languagePrefix .. "true_charge_boost"), Module.data.true_charge_boost)
    Utils.tooltip(Language.get(languagePrefix .. "true_charge_boost_tooltip"))
    any_changed = any_changed or changed
    
    changed, Module.data.instant_charge = imgui.checkbox(Language.get(languagePrefix .. "instant_charge"), Module.data.instant_charge)
    any_changed = any_changed or changed 

    return any_changed
end

return Module
