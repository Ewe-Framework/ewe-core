-- Apply explicit commands through the multiplayer clock without running a sync loop.
local function setTime(hour,minute,second)
    NetworkOverrideClockTime(hour,minute,second)
end

exports('SetTime',setTime)
exports('ClearTimeOverride',function()
    NetworkClearClockTimeOverride()
end)

RegisterNetEvent('ewe:world:setTime',function(hour,minute)
    if source~=65535 then return end
    setTime(hour,minute,0)
    TriggerEvent('ewe:world:applied','time')
end)

-- Public dates use months 1-12. The game clock uses months 0-11.
local function getDate()
    return GetClockDayOfMonth(),GetClockMonth()+1,GetClockYear()
end
local function setDate(day,month,year)
    SetClockDate(day,month-1,year)
end
exports('GetDate',getDate)
exports('SetDate',setDate)
RegisterNetEvent('ewe:world:setDate',function(day,month,year)
    if source~=65535 then return end
    setDate(day,month,year)
    TriggerEvent('ewe:world:applied','date')
end)

-- A newer command or freeze invalidates an outstanding transition.
local transition
local function setWeather(name,seconds)
    transition=nil
    ClearOverrideWeather()
    ClearWeatherTypePersist()
    if seconds>0 then
        local pending={name=name}
        transition=pending
        SetWeatherTypeOvertimePersist(name,seconds+0.0)
        SetTimeout(math.floor(seconds*1000),function()
            if transition~=pending then return end
            transition=nil
            SetWeatherTypeNowPersist(name)
            TriggerEvent('ewe:world:applied','weather')
        end)
    else
        SetWeatherTypeNowPersist(name)
    end
end

exports('SetWeather',setWeather)
exports('SetWeatherBlend',function(previous,current,progress)
    transition=nil
    ClearOverrideWeather()
    ClearWeatherTypePersist()
    SetWeatherTypeTransition(joaat(previous),joaat(current),progress+0.0)
end)

RegisterNetEvent('ewe:world:setWeather',function(name,seconds)
    if source~=65535 then return end
    setWeather(name,seconds)
    TriggerEvent('ewe:world:applied','weather')
end)

exports('GetWorld',function()
    local hash=GetNextWeatherTypeHashName()
    local current={hour=GetClockHours(),minute=GetClockMinutes(),second=GetClockSeconds(),transition=Config.World.TransitionSeconds}
    current.day,current.month,current.year=getDate()
    for _,name in ipairs(Config.World.Types) do
        if joaat(name)==hash then current.weather=name break end
    end
    if transition then current.weather=transition.name end
    return current
end)

-- The calling resource owns the lifetime of each lock.
exports('FreezeTime',function(hour,minute,second)
    setTime(hour,minute,second)
    PauseClock(true)
end)
exports('UnfreezeTime',function()
    PauseClock(false)
end)
exports('FreezeWeather',function(name)
    setWeather(name,0)
    SetOverrideWeather(name)
end)
exports('UnfreezeWeather',function()
    ClearOverrideWeather()
    ClearWeatherTypePersist()
end)
