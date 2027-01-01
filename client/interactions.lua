-- One proximity scan and one on-screen prompt for all registered resources.
local entries,serial={},0

exports('AddInteraction',function(options)
    local owner=GetInvokingResource()
    assert(owner and type(options)=='table' and type(options.label)=='string' and options.onSelect)
    assert((options.coords and 1 or 0)+(options.models and 1 or 0)+(options.entity and 1 or 0)==1,
        'Specify coords, entity or object models')
    local distance=options.distance or 2.0
    assert(type(distance)=='number' and distance>0)
    local hashes={}
    for _,model in ipairs(options.models or {}) do
        hashes[#hashes+1]=type(model)=='string' and joaat(model) or model
    end
    serial=serial+1
    entries[serial]={owner=owner,options=options,hashes=hashes,distance=distance}
    return serial
end)

exports('RemoveInteraction',function(id)
    if entries[id] and entries[id].owner==GetInvokingResource() then entries[id]=nil end
end)

AddEventHandler('onClientResourceStop',function(resource)
    for id,entry in pairs(entries) do
        if entry.owner==resource then entries[id]=nil end
    end
end)

local function position(entry,entity)
    if entity then
        if not DoesEntityExist(entity) then return end
        return GetEntityCoords(entity)+(entry.options.offset or vector3(0,0,0))
    end
    return entry.options.coords
end

local function allowed(entry,entity)
    local check=entry.options.canInteract
    if not check then return true end
    local ok,result=pcall(check,entity)
    return ok and result
end

local function closest(pos)
    local best,id,entity=math.huge
    local function consider(key,entry,target)
        local point=position(entry,target)
        if not point then return end
        local distance=#(pos-point)
        if distance<=entry.distance and distance<best and allowed(entry,target) then
            best,id,entity=distance,key,target
        end
    end
    for key,entry in pairs(entries) do
        local o=entry.options
        if o.models then
            local radius=entry.distance+(o.offset and #o.offset or 0)
            for _,hash in ipairs(entry.hashes) do
                local obj=GetClosestObjectOfType(pos.x,pos.y,pos.z,radius,hash,false,false,false)
                if obj~=0 then consider(key,entry,obj) end
            end
        else
            consider(key,entry,o.entity)
        end
    end
    return id,entity
end

local function prompt(point,label)
    local visible,x,y=GetScreenCoordFromWorldCoord(point.x,point.y,point.z)
    if not visible then return end
    SetTextFont(4)
    SetTextScale(0.0,0.38)
    SetTextCentre(true)
    SetTextColour(255,255,255,255)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName('[~INPUT_PICKUP~] '..label)
    EndTextCommandDisplayText(x,y)
    return IsControlJustReleased(0,38)
end

CreateThread(function()
    local id,entity,scanAt=nil,nil,0
    while true do
        local ped=PlayerPedId()
        if not next(entries) or IsNuiFocused() or IsPauseMenuActive() or IsEntityDead(ped) then
            id,scanAt=nil,0
            Wait(300)
        else
            local pos,now=GetEntityCoords(ped),GetGameTimer()
            if now>=scanAt then
                id,entity=closest(pos)
                scanAt=now+200
            end
            local entry=entries[id]
            local point=entry and position(entry,entity)
            if point and #(pos-point)<=entry.distance then
                local o=entry.options
                if prompt(o.promptCoords or point,o.label) and allowed(entry,entity) then
                    local ok,err=pcall(o.onSelect,entity)
                    if not ok then print(('Interaction failed (%s): %s'):format(entry.owner,err)) end
                    id,scanAt=nil,0
                end
                Wait(0)
            else
                Wait(200)
            end
        end
    end
end)
