local types = { automobile=true, bike=true, boat=true, heli=true, plane=true, trailer=true, submarine=true }

local function plateText(vehicle)
    return (GetVehicleNumberPlateText(vehicle) or ''):match('^%s*(.-)%s*$')
end

local function valid(vehicle)
    return vehicle and vehicle ~= 0 and DoesEntityExist(vehicle) and GetEntityType(vehicle)==2
end

local function doorIndex(index)
    return type(index)=='number' and math.tointeger(index) and index>=0 and index<=7
end

local function networkVehicle(vehicle)
    if type(vehicle)~='number' or not math.tointeger(vehicle) or not valid(vehicle) then return false end
    local net=NetworkGetNetworkIdFromEntity(vehicle)
    return net~=nil and net>0
end

-- Use string keys so a sparse set of zero-based GTA door indices survives msgpack.
local function doorStates(vehicle)
    local current=Entity(vehicle).state.eweVehicleDoors
    local states={}
    if type(current)=='table' then
        for index=0,7 do
            local key=tostring(index)
            local entry=current[key]
            if type(entry)=='table' and type(entry.open)=='boolean' and type(entry.revision)=='number' then
                states[key]={open=entry.open,revision=entry.revision}
            end
        end
    end
    return states
end

local function setDoors(vehicle,changes)
    if not networkVehicle(vehicle) or type(changes)~='table' or not next(changes) then return false end
    local states=doorStates(vehicle)
    for index,open in pairs(changes) do
        if not doorIndex(index) or type(open)~='boolean' then return false end
        local key=tostring(index)
        -- Repeating an explicit request also works after GTA physically moved the door.
        states[key]={open=open,revision=(states[key] and states[key].revision or 0)+1}
    end
    Entity(vehicle).state:set('eweVehicleDoors',states,true)
    return true
end

local function setDoor(vehicle,index,open)
    if not doorIndex(index) or type(open)~='boolean' then return false end
    return setDoors(vehicle,{[index]=open})
end

local function isOpen(vehicle,index)
    if not doorIndex(index) or not networkVehicle(vehicle) then return nil end
    local entry=doorStates(vehicle)[tostring(math.tointeger(index))]
    if entry then return entry.open end
    -- The server position native only covers indices 0 through 6.
    return index<=6 and (GetVehicleDoorStatus(vehicle,index) or 0)>0
end

exports('SetVehicleDoors',setDoors)
exports('SetVehicleDoor',setDoor)
exports('OpenVehicleDoor',function(vehicle,index) return setDoor(vehicle,index,true) end)
exports('CloseVehicleDoor',function(vehicle,index) return setDoor(vehicle,index,false) end)
exports('IsVehicleDoorOpen',isOpen)
exports('ToggleVehicleDoor',function(vehicle,index)
    local open=isOpen(vehicle,index)
    if open==nil then return false end
    return setDoor(vehicle,index,not open),not open
end)

exports('GetVehiclePlate',function(vehicle)
    if valid(vehicle) then return plateText(vehicle) end
end)

exports('SetVehiclePlate',function(vehicle,text)
    if not valid(vehicle) or type(text)~='string' or #text>8 or not text:match('^[A-Za-z0-9 ]+$')
        or not text:find('[A-Za-z0-9]') then return false end
    local net=NetworkGetNetworkIdFromEntity(vehicle)
    local plate=text:match('^ *(.-) *$'):upper()
    if plateText(vehicle)==plate then return true end
    SetVehicleNumberPlateText(vehicle,plate)
    -- The owning client applies the RPC. Wait for OneSync to report the new text.
    local deadline = GetGameTimer()+2000
    repeat
        Wait(50)
        if not DoesEntityExist(vehicle) or NetworkGetNetworkIdFromEntity(vehicle) ~= net then break end
        if plateText(vehicle)==plate then return true end
    until GetGameTimer()>=deadline
    return false
end)

exports('DeleteVehicle',function(vehicle,ped)
    if not valid(vehicle) then return false,'DELETE_MISSING' end
    for _,other in ipairs(GetAllPeds()) do
        if other ~= ped and GetVehiclePedIsIn(other,false) == vehicle then return false,'DELETE_OCCUPIED' end
    end
    DeleteEntity(vehicle)
    local deadline = GetGameTimer()+1000
    while DoesEntityExist(vehicle) and GetGameTimer() < deadline do Wait(50) end
    if DoesEntityExist(vehicle) then return false,'DELETE_FAILED' end
    return true
end)

exports('SpawnVehicle',function(model,kind,pos,heading,bucket)
    if type(model)~='string' or #model>64 or not model:match('^[%w_%-]+$') or not types[kind] then return end
    local vehicle=CreateVehicleServerSetter(joaat(model),kind,pos.x,pos.y,pos.z,heading or 0.0)
    if vehicle==0 or not DoesEntityExist(vehicle) then return end
    SetEntityRoutingBucket(vehicle,bucket or 0)
    local net=NetworkGetNetworkIdFromEntity(vehicle)
    if not net or net==0 then DeleteEntity(vehicle) return end
    return vehicle,net
end)

exports('RepairVehicle',function(vehicle)
    if not valid(vehicle) then return false end
    local owner=NetworkGetEntityOwner(vehicle)
    if owner<=0 then return false end
    TriggerClientEvent('ewe:repair',owner,NetworkGetNetworkIdFromEntity(vehicle))
    return true
end)
