-- A sync resource can handle these local requests and call CancelEvent()
-- to take over delivery. Otherwise send a single command to current clients.
local function dispatch(action,...)
    local event='ewe:world:'..action
    TriggerEvent(event,...)
    if not WasEventCanceled() then TriggerClientEvent(event,-1,...) end
    return true
end

exports('GetWeatherTypes',function() return Config.World.Types end)

local function validTime(hour,minute,second)
    return type(hour)=='number' and type(minute)=='number' and type(second)=='number'
        and math.tointeger(hour)~=nil and math.tointeger(minute)~=nil and math.tointeger(second)~=nil
        and hour>=0 and hour<=23 and minute>=0 and minute<=59 and second>=0 and second<=59
end

local monthDays={31,28,31,30,31,30,31,31,30,31,30,31}
local function validDate(day,month,year)
    if type(day)~='number' or type(month)~='number' or type(year)~='number'
        or not math.tointeger(day) or not math.tointeger(month) or not math.tointeger(year)
        or year<1898 or year>2499 or month<1 or month>12 then return false end
    local days=monthDays[month]
    if month==2 and year%4==0 and (year%100~=0 or year%400==0) then days=29 end
    return day>=1 and day<=days
end
exports('IsValidDate',validDate)
exports('SetDate',function(day,month,year)
    if not validDate(day,month,year) then return false end
    return dispatch('setDate',day,month,year)
end)

local function validWeather(name)
    for _,kind in ipairs(Config.World.Types) do
        if name==kind then return true end
    end
    return false
end
exports('IsValidTime',validTime)
exports('IsValidWeather',validWeather)

exports('SetTime',function(hour,minute)
    if not validTime(hour,minute,0) then return false end
    return dispatch('setTime',hour,minute)
end)

exports('SetWeather',function(name,seconds)
    if seconds==nil then seconds=Config.World.TransitionSeconds end
    if type(seconds)~='number' or not (seconds>=0 and seconds<=300) or not validWeather(name) then return false end
    return dispatch('setWeather',name,seconds)
end)
