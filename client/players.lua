local god,locked,frozen=false,nil,false
local function setGod(value)
    god=value
    SetPlayerInvincible(PlayerId(),value)
    SetEntityInvincible(PlayerPedId(),value)
end
RegisterNetEvent('ewe:god',function(value)
    if source==65535 then setGod(value) end
end)
function EWE.Godmode() return god end
exports('IsGodmode',EWE.Godmode)
AddEventHandler('ewe:player:ready',function()
    if god then setGod(true) end
end)
RegisterNetEvent('ewe:health',function(heal)
    if source~=65535 then return end
    local ped = PlayerPedId()
    if not heal then
        TriggerEvent('ewe:player:killing')
        setGod(false)
        SetEntityHealth(ped,0)
        return
    end
    local dead=IsEntityDead(ped) or IsPedFatallyInjured(ped)
    if dead then
        local pos,h=GetEntityCoords(ped),GetEntityHeading(ped)
        NetworkResurrectLocalPlayer(pos.x,pos.y,pos.z,h,true,true,false)
        ped=PlayerPedId()
        ClearPedTasksImmediately(ped)
        setGod(god)
    end
    SetEntityHealth(ped,GetEntityMaxHealth(ped))
    ClearPedBloodDamage(ped)
    ResetPedVisibleDamage(ped)
    ClearPedLastDamageBone(ped)
    TriggerEvent('ewe:player:healed',dead)
end)

local function unlock()
    if locked and DoesEntityExist(locked) then FreezeEntityPosition(locked,false) end
    locked=nil
end
RegisterNetEvent('ewe:freeze',function(enabled,selfFreeze)
    if source~=65535 or enabled==frozen then return end
    frozen=enabled
    TriggerEvent('ewe:player:frozen',enabled,selfFreeze)
    if not enabled then return unlock() end
    CreateThread(function()
        while frozen do
            local ped=PlayerPedId()
            local vehicle=GetVehiclePedIsIn(ped,false)
            local entity=vehicle~=0 and GetPedInVehicleSeat(vehicle,-1)==ped and vehicle or ped
            if entity~=locked then unlock() locked=entity end
            FreezeEntityPosition(locked,true)
            DisableAllControlActions(0)
            for _,control in ipairs({1,2,245,249,322}) do EnableControlAction(0,control,true) end
            Wait(0)
        end
    end)
end)
AddEventHandler('onClientResourceStop',function(name)
    if name~=GetCurrentResourceName() then return end
    unlock()
    if god then setGod(false) end
end)
