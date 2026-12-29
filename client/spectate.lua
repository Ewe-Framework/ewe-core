local watching
local function stop()
    local s=watching
    if not s then return end
    watching=nil
    if s.camera then
        RenderScriptCams(false,false,0,true,true)
        DestroyCam(s.camera,false)
        TriggerEvent('ewe:spectate:ended',s.owner)
        return
    end
    NetworkSetInSpectatorMode(false,s.target or PlayerPedId())
    ClearFocus()
    if DoesEntityExist(s.ped) then
        local p=s.pos
        RequestCollisionAtCoord(p.x,p.y,p.z)
        SetEntityCoordsNoOffset(s.ped,p.x,p.y,p.z,false,false,false)
        SetEntityHeading(s.ped,s.heading)
        SetEntityCollision(s.ped,s.collision,true)
        FreezeEntityPosition(s.ped,s.frozen)
        SetEntityVisible(s.ped,s.visible,false)
        SetEntityInvincible(s.ped,EWE.Godmode())
    end
    TriggerEvent('ewe:spectate:ended',s.owner)
end

exports('StopSpectating',stop)
exports('SpectatePlayer',function(d)
    local ped=PlayerPedId()
    if watching or IsPedInAnyVehicle(ped,false) or IsEntityDead(ped) then return false end
    local s={owner=GetInvokingResource(),ped=ped,pos=GetEntityCoords(ped),heading=GetEntityHeading(ped),visible=IsEntityVisible(ped),
        collision=not GetEntityCollisionDisabled(ped),frozen=IsEntityPositionFrozen(ped)}
    watching=s
    -- Network spectator mode moves and hides the observer, so use an orbit camera for self.
    if d.id==GetPlayerServerId(PlayerId()) then
        s.camera=CreateCam('DEFAULT_SCRIPTED_CAMERA',true)
        local yaw,height=math.rad(s.heading),0.55
        local function position()
            local pos=GetEntityCoords(ped)
            SetCamCoord(s.camera,pos.x-3.0*math.sin(yaw),pos.y+3.0*math.cos(yaw),pos.z+height)
            PointCamAtEntity(s.camera,ped,0.0,0.0,0.0,true)
        end
        position()
        RenderScriptCams(true,false,0,true,true)
        CreateThread(function()
            if watching~=s then return end
            TriggerEvent('ewe:spectate:started',s.owner,d.id)
            while watching==s do
                DisableControlAction(0,177,true)
                DisableControlAction(0,1,true)
                DisableControlAction(0,2,true)
                if IsDisabledControlJustPressed(0,177) or PlayerPedId()~=ped or IsEntityDead(ped) then break end
                yaw=yaw-GetDisabledControlNormal(0,1)*4.0
                height=math.max(-0.6,math.min(2.5,height+GetDisabledControlNormal(0,2)*4.0))
                position()
                Wait(0)
            end
            if watching==s then stop() end
        end)
        return true
    end
    CreateThread(function()
        if watching~=s then return end
        SetEntityVisible(ped,false,false)
        FreezeEntityPosition(ped,true)
        SetEntityInvincible(ped,true)
        SetEntityCollision(ped,false,false)
        SetEntityCoordsNoOffset(ped,d.x,d.y,d.z+8.0,false,false,false)
        SetFocusPosAndVel(d.x,d.y,d.z,0.0,0.0,0.0)
        local deadline=GetGameTimer()+8000
        while watching==s do
            local player=GetPlayerFromServerId(d.id)
            local other=player~=-1 and GetPlayerPed(player) or 0
            if other~=0 and DoesEntityExist(other) then
                if s.target~=other then
                    SetFocusEntity(other)
                    NetworkSetInSpectatorMode(true,other)
                    s.target=other
                    TriggerEvent('ewe:spectate:started',s.owner,d.id)
                end
            elseif s.target or GetGameTimer()>deadline then
                TriggerEvent('ewe:spectate:lost',s.owner)
                break
            end
            DisableControlAction(0,177,true)
            if IsDisabledControlJustPressed(0,177) or IsEntityDead(ped) or PlayerPedId()~=ped then break end
            Wait(0)
        end
        if watching==s then stop() end
    end)
    return true
end)

AddEventHandler('onClientResourceStop',function(name)
    if watching and (name==watching.owner or name==GetCurrentResourceName()) then stop() end
end)
AddEventHandler('ewe:player:killing',stop)
