local function ready(src)
    local s = EWE.Sessions[src]
    if s and s.state=='ready' and GetPlayerPed(src)~=0 then return s end
end
exports('IsPlayerDead',function(src)
    if ready(src) then return GetEntityHealth(GetPlayerPed(src))<=0 end
end)
exports('HealPlayer',function(src)
    local s = ready(src)
    if not s then return false end
    s.deadAt,s.healingUntil = nil,GetGameTimer()+3000
    TriggerClientEvent('ewe:health',src,true)
    return true
end)
exports('KillPlayer',function(src)
    local s = ready(src)
    if not s then return false end
    s.deadAt,s.healingUntil,s.god = nil,nil,false
    TriggerClientEvent('ewe:health',src,false)
    return true
end)
exports('SetGodmode',function(src,value)
    local s = ready(src)
    if not s or type(value)~='boolean' then return false end
    s.god=value
    TriggerClientEvent('ewe:god',src,value)
    return true
end)
exports('IsGodmode',function(src)
    local s=ready(src)
    return s and s.god==true or false
end)
exports('FreezePlayer',function(src,value,selfFreeze)
    local s = EWE.Sessions[src]
    if not s or type(value)~='boolean' or (value and s.state~='ready') then return false end
    s.frozen=value
    TriggerClientEvent('ewe:freeze',src,value,selfFreeze==true)
    return true
end)
exports('TeleportPlayer',function(src,point)
    local s=ready(src)
    if not s or s.frozen or not point then return false end
    if type(point)~='table' and type(point)~='vector3' and type(point)~='vector4' then return false end
    for _,k in ipairs({'x','y','z'}) do
        if type(point[k])~='number' or not (math.abs(point[k])<=10000) then return false end
    end
    TriggerClientEvent('ewe:teleport',src,{mode='coords',x=point.x,y=point.y,z=point.z})
    return true
end)

-- Keep the real position for autosaves while the spectator streams another area.
exports('TrackSpectator',function(src,enabled)
    local s=EWE.Sessions[src]
    if not s then return end
    if enabled then
        EWE.Characters.Save(s)
        s.spectating=true
    else
        s.spectating=nil
        s.restoringUntil=GetGameTimer()+2000
    end
end)
