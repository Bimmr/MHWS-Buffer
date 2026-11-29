local ModuleBase = require("Buffer.Misc.ModuleBase")
local Language = require("Buffer.Misc.Language")
local Utils = require("Buffer.Misc.Utils")

local Module = ModuleBase:new("long_sword", {
    aura_level = -1,
    max_aura_gauge = false,
    max_spirit_gauge = false,
})

function Module.create_hooks()
    
    Module:init_stagger("long_sword_handling_update", 10)
    sdk.hook(sdk.find_type_definition("app.cHunterWp03Handling"):get_method("doUpdate"), function(args) 
        if not Module:is_active() then return end
        local managed = sdk.to_managed_object(args[2])
        if not Module:weapon_hook_guard(managed, "app.cHunterWp03Handling") then return end

        if not Module:should_execute_staggered("long_sword_handling_update") then return end

        -- Aura level
        if Module.data.aura_level ~= -1 then
            local current_aura_level = managed:get_field("<AuraLevel>k__BackingField")
            local target_aura_level = Module.data.aura_level
            if current_aura_level == 1 and target_aura_level == 1 then -- If setting to 1 from 0, need to fill the gauge to activate
                managed:get_field("<AuraGauge>k__BackingField"):set_field("_Value", 200)
            end
            managed:set_field("<AuraLevel>k__BackingField", Module.data.aura_level+1)
        end

        -- Max aura gauge
        if Module.data.max_aura_gauge then 
            managed:get_field("<AuraGauge>k__BackingField"):set_field("_Value", 195) 
        end

        -- Max spirit gauge
        if Module.data.max_spirit_gauge then 
            managed:get_field("<RenkiGauge>k__BackingField"):set_field("_Value", 100)
        end

        --? <KabutowariAuraLevel>k__BackingField -- The dropping from the sky attack, not sure what it does besides that it's associated with that
        --? _KijinChargeLv -- Not sure

    end)
end

function Module.add_ui()
    local changed, any_changed = false, false
    local languagePrefix = Module.title .. "."
       
    changed, Module.data.aura_level = imgui.slider_int(Language.get(languagePrefix .. "aura_level"), Module.data.aura_level, -1, 3, Module.data.aura_level == -1 and Language.get("base.disabled") or "%d")   
    any_changed = any_changed or changed

    changed, Module.data.max_aura_gauge = imgui.checkbox(Language.get(languagePrefix .. "max_aura_gauge"), Module.data.max_aura_gauge)
    any_changed = any_changed or changed

    changed, Module.data.max_spirit_gauge = imgui.checkbox(Language.get(languagePrefix .. "max_spirit_gauge"), Module.data.max_spirit_gauge)
    any_changed = any_changed or changed

    return any_changed
end

return Module
