local ModuleBase = require("Buffer.Misc.ModuleBase")
local Language = require("Buffer.Misc.Language")
local Utils = require("Buffer.Misc.Utils")

local Module = ModuleBase:new("dual_blades", {
    demon_gauge = false,
    demon_boost = false,
    auto_dodge = false,
    auto_dodge_cancel = false
})

local WEAPON_DUAL_BLADES = 2 -- app.WeaponDef.TYPE.TWIN_SWORD
local HIT_SUCCESS, HIT_PASS = 0, 2 -- app.Hit.RESULT, PASS doesn't register the hit so the same attack is reported again while it overlaps
local DAMAGE_TYPE_NONE, DAMAGE_TYPE_GESTURE = -1, 5 -- app.HitDef.DAMAGE_TYPE, GESTURE makes the hunter react to a nearby attack without being interrupted
local CONDITION_NONE = 0 -- app.HitDef.CONDITION.NONE
local DODGE_COMMAND_FIRST, DODGE_COMMAND_LAST = 7, 12 -- app.PlayerCommand.TYPE, DODGE to DODGE_RIGHT (which ones are used depends on the action)
local CANCEL_DODGE = 3 -- Cancel index of app.motion_track.WpCancelBase._Dodge, shared by every weapon dodge
local LAYER_BASE = 0 -- app.AppActionDef.LAYER.BASE
local PAD_DODGE = 7 -- app.PlayerKey.PAD.DODGE
local STAMINA_BASIC_DODGE = 2 -- app.HunterStaminaUseTrigger.TYPE_Fixed.BASIC_DODGE
local DODGE_START_FRAMES = 2 -- Invincibility starts at the end of the dodge's first frame, so hits are ignored until the next frame

local dodge_start_frames = 0
local cancel_operation = nil -- Address of the app.cHunterOperation that should cancel into a dodge on its next command update

-- Check if the hit is an attack from a monster or the environment that is worth dodging
local function is_enemy_attack(hit)
    local attack = hit:get_AttackData()
    if not attack then return false end
    local attack_type = attack:get_type_definition()
    if not attack_type:is_a("app.cAttackParamEm") and not attack_type:is_a("app.cAttackParamGimmick") then return false end
    local damage_type = attack:get_field("_DamageType")
    if damage_type == DAMAGE_TYPE_GESTURE then
        -- Only a few of these deal damage or inflict a condition
        return attack:get_field("_Attack") > 0 or attack:get_field("_AttackCond") ~= CONDITION_NONE
    end
    return damage_type ~= DAMAGE_TYPE_NONE
end

-- The game doesn't check stamina when dodging out of a sliding slash (2:35 and 2:39)
local function is_sliding_slash(character)
    local action = character:get_BaseActionController():get_CurrentActionID()
    return action._Category == 2 and (action._Index == 35 or action._Index == 39)
end

-- Check if the current action can be canceled into a dodge, even if it's too early to do so
local function has_dodge_command(operation, command)
    return operation:call("containsCancelIndexInCurrentBTableNoLock(System.Int32, app.AppActionDef.LAYER, app.PlayerCommand.TYPE)", CANCEL_DODGE, LAYER_BASE, command)
end

-- Get the operation if a dodge input would be accepted right now, otherwise nil
local function get_dodge_receiver(character)
    local operation = Utils.get_master_player_info():get_Controller():get_ControllerEntity():get_field("_Operation")
    if operation:get_StopBTable() then return nil end

    local stamina = character:get_HunterStamina()
    if not is_sliding_slash(character)
        and not stamina:call("checkStaminaEnough(app.HunterStaminaUseTrigger.TYPE_Fixed)", STAMINA_BASIC_DODGE) then
        return nil
    end

    local commands = operation:get_CommandController()
    for command = DODGE_COMMAND_FIRST, DODGE_COMMAND_LAST do
        if commands:call("checkCancelMotion(System.Int32)", command) then return operation end
        if Module.data.auto_dodge_cancel and has_dodge_command(operation, command) then return operation end
    end
    return nil
end

-- Add a single press of the dodge button, the game picks the dodge and its direction
local function press_dodge(operation)
    local request = sdk.create_instance("app.PlayerDef.cAdditionalInputRequest")
    request:call(".ctor")
    request:set_field("_Pad", PAD_DODGE)
    request:set_field("_OnTrigger", true)
    request:set_field("_On", true)
    operation:get_CommandController():call("requestAdditinalInput(app.PlayerDef.cAdditionalInputRequest)", request)
    if Module.data.auto_dodge_cancel then cancel_operation = operation:get_address() end
end

-- Dodge the hit if possible, returns true if the hit should be ignored
local function try_dodge(hit)
    local character = Utils.get_master_character()
    if character:get_WeaponType() ~= WEAPON_DUAL_BLADES or not character:get_IsWeaponOn() then return false end
    if not is_enemy_attack(hit) then return false end
    if dodge_start_frames > 0 then return true end

    local operation = get_dodge_receiver(character)
    if not operation then return false end
    press_dodge(operation)
    dodge_start_frames = DODGE_START_FRAMES
    return true
end

function Module.create_hooks()
    
    Module:init_stagger("dual_blades_handling_update", 10)
    sdk.hook(sdk.find_type_definition("app.cHunterWp02Handling"):get_method("doUpdate"), function(args) 
        if not Module:is_active() then return end
        local managed = sdk.to_managed_object(args[2])
        if not Module:weapon_hook_guard(managed, "app.cHunterWp02Handling") then return end

        -- weapon_hook_guard also lets NPC hunters through
        if dodge_start_frames > 0 and not managed:get_Hunter():get_HunterStatus():get_IsNpc() then
            dodge_start_frames = dodge_start_frames - 1
        end

        if not Module:should_execute_staggered("dual_blades_handling_update") then return end

        -- Demon Gauge
        if Module.data.demon_gauge then 
            managed:get_field("<KijinGauge>k__BackingField"):set_field("_Value", 1.0)  
        end
        -- Demon Boost Mode
        if Module.data.demon_boost then 
            managed:set_field("<IsMikiriBuff>k__BackingField", true)
            managed:set_field("_MikiriBuffTimer", 20.0)
        end

    end)

    -- Auto Dodge
    sdk.hook(sdk.find_type_definition("app.HunterCharacter"):get_method("doHit_DamagePreProcess"), function(args)
        if not Module.data.auto_dodge then return end
        -- True if the perfect dodge's hitbox was hit, ignoring it would prevent perfect dodges
        if sdk.to_int64(args[4]) & 0xFF ~= 0 then return end
        local character = Utils.get_master_character()
        if not character or character:get_address() ~= sdk.to_int64(args[2]) then return end
        thread.get_hook_storage().hit = sdk.to_managed_object(args[3])
    end, function(retval)
        local hit = thread.get_hook_storage().hit
        if not hit or sdk.to_int64(retval) & 0xFFFFFFFF ~= HIT_SUCCESS then return retval end
        if try_dodge(hit) then return sdk.to_ptr(HIT_PASS) end
        return retval
    end)

    -- Auto Dodge, cancel the current action
    sdk.hook(sdk.find_type_definition("app.cHunterOperation"):get_method("updateCommand"), function(args)
        if not cancel_operation or sdk.to_int64(args[2]) ~= cancel_operation then return end
        cancel_operation = nil
        thread.get_hook_storage().operation = sdk.to_managed_object(args[2])
    end, function(retval)
        local operation = thread.get_hook_storage().operation
        if not operation then return retval end
        -- A dodge pressed too early is still a normal command, it's only missing from the cancel commands
        local result = operation:get_CommandResult()
        for command = DODGE_COMMAND_FIRST, DODGE_COMMAND_LAST do
            if result:checkNormalCommand(command) then result:enableCancelCommand(command) end
        end
        return retval
    end)
end

function Module.add_ui()
    local changed, any_changed = false, false
    local languagePrefix = Module.title .. "."
    
    changed, Module.data.demon_gauge = imgui.checkbox(Language.get(languagePrefix .. "demon_gauge"), Module.data.demon_gauge)
    any_changed = any_changed or changed
    changed, Module.data.demon_boost = imgui.checkbox(Language.get(languagePrefix .. "demon_boost"), Module.data.demon_boost)
    any_changed = any_changed or changed
    changed, Module.data.auto_dodge = imgui.checkbox(Language.get(languagePrefix .. "auto_dodge"), Module.data.auto_dodge)
    any_changed = any_changed or changed
    if Module.data.auto_dodge then
        changed, Module.data.auto_dodge_cancel = imgui.checkbox(Language.get(languagePrefix .. "auto_dodge_cancel"), Module.data.auto_dodge_cancel)
        any_changed = any_changed or changed
    end

    return any_changed
end

function Module.reset()
    -- Implement reset functionality if needed
end

return Module
