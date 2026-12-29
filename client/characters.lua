local characters = {}
EWE = { Characters = characters }

local phase, roster, slots, current, pending, errorText
local index, attempts, view = 1, 0, false
local fallbackAt, fallbackVisible = 0, false

local function clearFallback()
    if not fallbackVisible then return end
    ClearHelp(true)
    fallbackVisible = false
end

local function request(action,data)
    TriggerServerEvent('ewe:request',action,data or {})
end
local function release()
    local ped = PlayerPedId()
    FreezeEntityPosition(ped,false)
    SetEntityVisible(ped,true,false)
    SetPlayerInvincible(PlayerId(),false)
    SetPlayerControl(PlayerId(),true,0)
end
local function hold()
    FreezeEntityPosition(PlayerPedId(),true)
    SetEntityVisible(PlayerPedId(),false,false)
    SetPlayerInvincible(PlayerId(),true)
end

local apply = ApplyCharacterAppearance
exports('IsReady',function() return phase=='ready' end)
exports('GetCharacter',function() return current end)
local function creationFields()
    local blocked=GlobalState.eweEquipmentFields
    if not blocked then return Config.Appearance end
    local fields={}
    for _,f in ipairs(Config.Appearance) do
        if not blocked[f.key] then fields[#fields+1]=f end
    end
    return fields
end
exports('GetRoster',function()
    if phase=='selecting' then return roster,slots,creationFields(),EWECharacterModels end
end)
exports('ClaimSelector',function()
    view = GetInvokingResource() or true
    clearFallback()
end)
exports('CharacterAction',function(action,data)
    if phase=='selecting' then request(action,data) end
end)

local function finishLoading()
    ShutdownLoadingScreen()
    ShutdownLoadingScreenNui()
    DoScreenFadeIn(400)
end

local function failed()
    phase='retry'
    request('failed')
end

local function spawn(c,p)
    clearFallback()
    phase,pending,attempts = 'spawning',c,0
    DoScreenFadeOut(250)
    Wait(300)
    TriggerEvent('ewe:selector:close')
    view = false
    local hash = GetHashKey(EWECharacterModels[c.appearance.model])
    local deadline = GetGameTimer()+10000
    RequestModel(hash)
    while not HasModelLoaded(hash) and GetGameTimer()<deadline do Wait(25) end
    if not HasModelLoaded(hash) then return failed() end
    SetPlayerModel(PlayerId(),hash)
    SetModelAsNoLongerNeeded(hash)
    local ped = PlayerPedId()
    RequestCollisionAtCoord(p.x,p.y,p.z)
    SetEntityCoordsNoOffset(ped,p.x,p.y,p.z,false,false,false)
    NetworkResurrectLocalPlayer(p.x,p.y,p.z,p.heading,true,true,false)
    ped = PlayerPedId()
    hold()
    SetEntityHeading(ped,p.heading)
    apply(ped,c.appearance)
    SetEntityMaxHealth(ped,200)
    SetEntityHealth(ped,c.health>100 and c.health or 200)
    SetPedArmour(ped,c.armour)
    deadline = GetGameTimer()+8000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer()<deadline do
        RequestCollisionAtCoord(p.x,p.y,p.z)
        Wait(50)
    end
    if not HasCollisionLoadedAroundEntity(ped) then return failed() end
    Wait(350)
    request('arrived',{id=c.id})
end

RegisterNetEvent('ewe:session',function(event,a,b)
    if event=='busy' and (phase=='spawning' or phase=='retry') then
        Wait(500)
        if phase=='spawning' then request('arrived',{id=pending.id})
        elseif phase=='retry' then request('failed') end
    elseif event=='list' then
        -- Allow the NUI to initialise before offering keyboard selection.
        if phase ~= 'selecting' then fallbackAt = GetGameTimer() + 2000 end
        phase,roster,slots,index,errorText='selecting',a,b,1,nil
        hold()
        finishLoading()
        TriggerEvent('ewe:selector:open',a,b,creationFields(),EWECharacterModels)
    elseif event=='spawn' then
        if phase~='spawning' then spawn(a,b) end
    elseif event=='ready' then
        local fresh = phase~='ready'
        if b then TriggerEvent('ewe:world:spawn',b) end
        phase,current='ready',a
        release()
        finishLoading()
        if fresh then
            local v = GetEntityCoords(PlayerPedId())
            TriggerEvent('playerSpawned',{x=v.x,y=v.y,z=v.z,heading=GetEntityHeading(PlayerPedId()),model=GetEntityModel(PlayerPedId())})
            TriggerEvent('ewe:player:ready',current)
        end
    elseif event=='appearance' and current then
        current.appearance=a
        apply(PlayerPedId(),a)
        TriggerEvent('ewe:appearance:applied',a)
    elseif event=='sync' and phase=='spawning' then
        attempts=attempts+1
        Wait(500)
        if attempts>12 then failed() else request('arrived',{id=pending.id}) end
    elseif event=='error' or event=='busy' then
        errorText = a or 'Please try again.'
        TriggerEvent('ewe:selector:error',errorText,b or (not a and 'RETRY'))
    end
end)

local function prompt(label)
    AddTextEntry('EWE_NAME',label)
    DisplayOnscreenKeyboard(1,'EWE_NAME','','','','','',36)
    while UpdateOnscreenKeyboard()==0 do Wait(0) end
    return GetOnscreenKeyboardResult()
end
local function fallback()
    fallbackVisible = true
    local c = roster[index]
    local count = #roster + (#roster < slots and 1 or 0)
    local title = c and (c.identity.first..' '..c.identity.last) or 'Create civilian'
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(('EWE  %d/%d   %s~n~Left / Right   •   Enter to select~n~%s'):format(index,count,title,errorText or ''))
    EndTextCommandDisplayHelp(0,false,false,-1)
    if IsControlJustPressed(0,174) then index=(index-2)%count+1 end
    if IsControlJustPressed(0,175) then index=index%count+1 end
    if IsControlJustPressed(0,201) then
        if c then
            request('spawn',{id=c.id,location=c.locations[1].id})
        else
            local first = prompt('First name')
            local last = first and prompt('Last name')
            if last then
                request('create',{identity={first=first,last=last,dob='2000-01-01',gender='Male',nationality='Unspecified'},appearance={model='male'}})
            end
        end
    end
end

function characters.Begin()
    phase = 'loading'
    hold()
end

function characters.IsLoading()
    return phase == 'loading'
end

function characters.ShowLoadingDelay()
    finishLoading()
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName('EWE: Waiting for account storage. Check oxmysql and the server console.')
    EndTextCommandDisplayHelp(0, false, false, 3500)
end

function characters.Run()
    while true do
        if phase=='selecting' and not view and GetGameTimer() >= fallbackAt then
            fallback()
            Wait(0)
        elseif phase=='ready' and Config.Spawn.RespawnSeconds and IsEntityDead(PlayerPedId()) then
            request('respawn')
            Wait(1000)
        else
            Wait(200)
        end
    end
end

AddEventHandler('onClientResourceStop',function(name)
    if view==name then view=false end
    if name==GetCurrentResourceName() then clearFallback() release() DoScreenFadeIn(200) end
end)
