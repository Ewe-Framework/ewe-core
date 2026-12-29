local travel={}
local function destination(d)
    if d.mode == 'return' then return travel.previous end
    if d.mode == 'coords' then return vector3(d.x,d.y,d.z) end
    local blip = GetFirstBlipInfoId(8)
    if DoesBlipExist(blip) then return GetBlipInfoIdCoord(blip) end
end

local function teleport(d)
    if travel.busy then return false,'FAILED' end
    local target = destination(d)
    if not target then return false,'NO_WAYPOINT' end
    local ped = PlayerPedId()
    local entity = GetVehiclePedIsIn(ped,false)
    if entity == 0 then
        entity = ped
    elseif GetPedInVehicleSeat(entity,-1) ~= ped or not NetworkHasControlOfEntity(entity) then
        return false,'DRIVER'
    end
    local start = GetEntityCoords(entity)
    travel.busy = true
    travel.cleanup = function()
        ClearFocus()
        if DoesEntityExist(entity) then FreezeEntityPosition(entity,false) end
        DoScreenFadeIn(200)
        travel.busy,travel.cleanup = false,nil
    end
    DoScreenFadeOut(150)
    Wait(180)
    FreezeEntityPosition(entity,true)
    local x,y,z = target.x,target.y,target.z
    SetFocusPosAndVel(x,y,z,0.0,0.0,0.0)
    local timeout = GetGameTimer()+5000
    if d.mode == 'waypoint' then
        local found,ground
        repeat
            RequestCollisionAtCoord(x,y,0.0)
            Wait(50)
            found,ground = GetGroundZFor_3dCoord(x,y,1100.0,false)
        until found or GetGameTimer() >= timeout
        if not found then
            travel.cleanup()
            return false,'NO_GROUND'
        end
        z = ground+1.0
    end
    RequestCollisionAtCoord(x,y,z)
    SetEntityCoordsNoOffset(entity,x,y,z,false,false,false)
    timeout = GetGameTimer()+4000
    repeat
        Wait(50)
        RequestCollisionAtCoord(x,y,z)
    until HasCollisionLoadedAroundEntity(entity) or GetGameTimer() >= timeout
    local success = HasCollisionLoadedAroundEntity(entity)
    if success then
        travel.previous = start
    else
        SetEntityCoordsNoOffset(entity,start.x,start.y,start.z,false,false,false)
    end
    travel.cleanup()
    return success,success and start or 'NO_GROUND'
end

exports('TeleportPlayer',teleport)
RegisterNetEvent('ewe:teleport',function(point)
    if source==65535 then teleport(point) end
end)
AddEventHandler('onClientResourceStop',function(name)
    if name==GetCurrentResourceName() and travel.cleanup then travel.cleanup() end
end)
