local types = { [8]='bike',[13]='bike',[14]='boat',[15]='heli',[16]='plane' }

local function vehicleType(model)
    if type(model) ~= 'string' then return end
    local hash = joaat(model)
    if not IsModelInCdimage(hash) or not IsModelAVehicle(hash) then return end
    if IsThisModelAQuadbike(hash) then return 'automobile' end
    local class = GetVehicleClassFromName(hash)
    if class == 21 then return end
    return types[class] or 'automobile'
end

local function vehicleLabel(key)
    if not key or key == '' or key == 'NULL' or key == 'CARNOTFOUND' then return end
    local label = GetLabelText(key)
    if label and label ~= '' and label ~= 'NULL' then return label end
end

local function emptyVehicle(vehicle)
    return IsVehicleSeatFree(vehicle,-1) and GetVehicleNumberOfPassengers(vehicle) == 0
end

local function models()
    local options,seen = {},{}
    for index,name in ipairs(GetAllVehicleModels()) do
        local model = name:lower()
        if not seen[model] and #model <= 64 and model:match('^[%w_%-]+$') and vehicleType(model) then
            seen[model] = true
            local hash = joaat(model)
            local make = vehicleLabel(GetMakeNameFromVehicleModel(hash))
            local label = vehicleLabel(GetDisplayNameFromVehicleModel(hash)) or model
            if make then label = make .. ' ' .. label end
            options[#options+1] = {label=label,value=model}
        end
        if index % 250 == 0 then Wait(0) end
    end
    return options
end

exports('GetVehicleModels',models)
exports('ResolveVehicleType',vehicleType)
exports('GetClosestVehicle',function(range,empty)
    local coords,vehicle=GetEntityCoords(PlayerPedId()),0
    for _,candidate in ipairs(GetGamePool('CVehicle')) do
        local distance=#(GetEntityCoords(candidate)-coords)
        if distance<=range and NetworkGetEntityIsNetworked(candidate) and (not empty or emptyVehicle(candidate)) then
            vehicle,range=candidate,distance
        end
    end
    return vehicle
end)

local function repair(vehicle)
    if not DoesEntityExist(vehicle) or not IsEntityAVehicle(vehicle) or not NetworkHasControlOfEntity(vehicle) then return false end
    SetVehicleFixed(vehicle)
    SetVehicleDeformationFixed(vehicle)
    SetVehicleEngineHealth(vehicle,1000.0)
    SetVehicleBodyHealth(vehicle,1000.0)
    SetVehiclePetrolTankHealth(vehicle,1000.0)
    SetVehicleUndriveable(vehicle,false)
    for _,wheel in ipairs({0,1,2,3,4,5,45,47}) do SetVehicleTyreFixed(vehicle,wheel) end
    return true
end
exports('RepairVehicle',repair)
RegisterNetEvent('ewe:repair',function(net)
    if source==65535 and NetworkDoesEntityExistWithNetworkId(net) then repair(NetToVeh(net)) end
end)

-- Apply locally on every replica. Never take control away from the vehicle's owner.
local tracked,pending={},{}
local function applyDoors(vehicle,instant)
    local states=Entity(vehicle).state.eweVehicleDoors
    if type(states)~='table' then tracked[vehicle]=nil; return end
    local previous=tracked[vehicle]
    local net=VehToNet(vehicle)
    local control=NetworkHasControlOfEntity(vehicle)
    if previous and (previous.net~=net or (control and not previous.control)) then previous=nil end
    local applied={net=net,control=control}
    for index=0,7 do
        local entry=states[tostring(index)]
        if type(entry)=='table' and type(entry.open)=='boolean' and type(entry.revision)=='number'
            and GetIsDoorValid(vehicle,index) and not IsVehicleDoorDamaged(vehicle,index) then
            if not previous or previous[index]~=entry.revision then
                if entry.open then SetVehicleDoorOpen(vehicle,index,false,instant)
                else SetVehicleDoorShut(vehicle,index,instant) end
            end
            applied[index]=entry.revision
        end
    end
    tracked[vehicle]=applied
end

AddStateBagChangeHandler('eweVehicleDoors',nil,function(bag)
    if not bag:match('^entity:') or pending[bag] then return end
    pending[bag]=true
    CreateThread(function()
        -- The handler fires before the bag has committed and sometimes before stream-in.
        Wait(0)
        local deadline=GetGameTimer()+10000
        repeat
            local vehicle=GetEntityFromStateBagName(bag)
            if vehicle~=0 and DoesEntityExist(vehicle) and IsEntityAVehicle(vehicle)
                and NetworkGetEntityIsNetworked(vehicle) then
                applyDoors(vehicle,false)
                break
            end
            Wait(100)
        until GetGameTimer()>=deadline
        pending[bag]=nil
    end)
end)

CreateThread(function()
    -- Include vehicles already streamed when this resource starts.
    for _,vehicle in ipairs(GetGamePool('CVehicle')) do
        if NetworkGetEntityIsNetworked(vehicle) then applyDoors(vehicle,true) end
    end
    while true do
        Wait(1000)
        for vehicle,entry in pairs(tracked) do
            if not DoesEntityExist(vehicle) or not NetworkGetEntityIsNetworked(vehicle)
                or VehToNet(vehicle)~=entry.net then
                tracked[vehicle]=nil
            elseif NetworkHasControlOfEntity(vehicle)~=entry.control then
                applyDoors(vehicle,true)
            end
        end
    end
end)
