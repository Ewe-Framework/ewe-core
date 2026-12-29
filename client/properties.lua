-- Flat, JSON-safe tuning data. Plate text and damage are deliberately separate APIs.
local performance={[11]=true,[12]=true,[13]=true,[15]=true,[16]=true}
local function group(slot)
    if slot==48 then return 'PAINT' end
    if performance[slot] then return 'PERFORMANCE' end
    if slot==23 or slot==24 then return 'WHEELS' end
    return 'BODYWORK'
end

local function prepare(v)
    if not DoesEntityExist(v) or not IsEntityAVehicle(v) then return false end
    if GetVehicleModKit(v)~=0 then SetVehicleModKit(v,0) end
    return true
end
local function rgb(r,g,b) return ('#%02x%02x%02x'):format(r,g,b) end

-- Native toggle results can be booleans or integer flags.
local function enabled(value)
    return value==true or value==1
end

local function options(v)
    if not prepare(v) then return end
    local list={}
    local function add(category,key,value,min,max,label)
        list[#list+1]={group=category,key=key,value=value,min=min,max=max,label=label}
    end
    local a,b=GetVehicleColours(v)
    local pearl,rim=GetVehicleExtraColours(v)
    add('PAINT','primary',a,0,160)
    add('PAINT','secondary',b,0,160)
    add('PAINT','primaryRGB',enabled(GetIsVehiclePrimaryColourCustom(v)) and rgb(GetVehicleCustomPrimaryColour(v)) or false)
    add('PAINT','secondaryRGB',enabled(GetIsVehicleSecondaryColourCustom(v)) and rgb(GetVehicleCustomSecondaryColour(v)) or false)
    add('PAINT','pearl',pearl,0,160)
    add('WHEELS','rim',rim,0,160)
    add('WHEELS','wheelType',GetVehicleWheelType(v),0,12)
    add('WHEELS','tyreSmoke',enabled(IsToggleModOn(v,20)))
    add('WHEELS','tyreSmokeRGB',rgb(GetVehicleTyreSmokeColor(v)))
    local plateCount=GetNumberOfVehicleNumberPlates()
    if plateCount>0 then add('PLATE','plateStyle',GetVehicleNumberPlateTextIndex(v),0,plateCount-1) end
    add('BODYWORK','tint',GetVehicleWindowTint(v),-1,6)
    add('PERFORMANCE','turbo',enabled(IsToggleModOn(v,18)))
    add('LIGHTS','xenon',enabled(IsToggleModOn(v,22)))
    local light=GetVehicleXenonLightsColor(v)
    add('LIGHTS','xenonColour',light==255 and -1 or light,-1,12)
    for i=0,3 do add('LIGHTS','neon'..i,enabled(IsVehicleNeonLightEnabled(v,i))) end
    add('LIGHTS','neonRGB',rgb(GetVehicleNeonLightsColour(v)))
    local count=GetVehicleLiveryCount(v)
    if count>0 then add('PAINT','livery',GetVehicleLivery(v),-1,count-1) end
    for i=0,49 do
        local n=GetNumVehicleMods(v,i)
        if n>0 and i~=18 and i~=20 and i~=22 then
            local name=GetModSlotName(v,i)
            local label=name and name~='' and GetLabelText(name)
            add(group(i),'mod'..i,GetVehicleMod(v,i),-1,n-1,label and label~='NULL' and label or nil)
            if i==23 or i==24 then add('WHEELS','custom'..i,enabled(GetVehicleModVariation(v,i))) end
        end
    end
    for i=0,20 do
        if DoesExtraExist(v,i) then add('EXTRAS','extra'..i,enabled(IsVehicleExtraTurnedOn(v,i))) end
    end
    return list
end

local function snapshot(v)
    local list=options(v)
    if not list then return end
    local result={model=GetEntityModel(v)}
    for _,item in ipairs(list) do result[item.key]=item.value end
    return result
end

local function colour(v,key,value)
    local primary=key=='primaryRGB'
    if value==false then
        if primary then ClearVehicleCustomPrimaryColour(v) else ClearVehicleCustomSecondaryColour(v) end
        return
    end
    local r,g,b=tonumber(value:sub(2,3),16),tonumber(value:sub(4,5),16),tonumber(value:sub(6),16)
    if primary then SetVehicleCustomPrimaryColour(v,r,g,b)
    elseif key=='secondaryRGB' then SetVehicleCustomSecondaryColour(v,r,g,b)
    elseif key=='tyreSmokeRGB' then SetVehicleTyreSmokeColor(v,r,g,b)
    else
        -- The vehicle-wide suppression flag is separate from the four side switches.
        DisableVehicleNeonLights(v,false)
        SetVehicleNeonLightsColour(v,r,g,b)
    end
end

local function apply(v,key,value)
    local i=tonumber(key:match('%d+$'))
    if key:match('RGB$') then colour(v,key,value)
    elseif key=='primary' or key=='secondary' then
        local a,b=GetVehicleColours(v)
        if key=='primary' then a=value ClearVehicleCustomPrimaryColour(v)
        else b=value ClearVehicleCustomSecondaryColour(v) end
        SetVehicleColours(v,a,b)
    elseif key=='pearl' or key=='rim' then
        local a,b=GetVehicleExtraColours(v)
        SetVehicleExtraColours(v,key=='pearl' and value or a,key=='rim' and value or b)
    elseif key=='livery' then SetVehicleLivery(v,value)
    elseif key=='plateStyle' then SetVehicleNumberPlateTextIndex(v,value)
    elseif key=='tyreSmoke' then ToggleVehicleMod(v,20,value)
    elseif key=='tint' then SetVehicleWindowTint(v,value)
    elseif key=='turbo' or key=='xenon' then ToggleVehicleMod(v,key=='turbo' and 18 or 22,value)
    elseif key=='xenonColour' then SetVehicleXenonLightsColor(v,value)
    elseif key:match('^neon') then
        if value then
            DisableVehicleNeonLights(v,false)
            local r,g,b=GetVehicleNeonLightsColour(v)
            if r+g+b==0 then r,g,b=255,255,255 end
            SetVehicleNeonLightsColour(v,r,g,b)
        end
        SetVehicleNeonLightEnabled(v,i,value)
    elseif key:match('^extra') then SetVehicleExtra(v,i,not value)
    elseif key:match('^custom') then SetVehicleMod(v,i,GetVehicleMod(v,i),value)
    elseif value==-1 then RemoveVehicleMod(v,i)
    else SetVehicleMod(v,i,value,(i==23 or i==24) and enabled(GetVehicleModVariation(v,i)) or false) end
end

local function valid(item,x)
    if item.key:match('RGB$') then
        return (x==false and (item.key=='primaryRGB' or item.key=='secondaryRGB')) or (type(x)=='string' and x:match('^#%x%x%x%x%x%x$'))
    end
    if item.min then return type(x)=='number' and math.tointeger(x) and x>=item.min and x<=item.max end
    return type(x)=='boolean'
end

local function set(v,props)
    if type(props)~='table' or not prepare(v) or not NetworkHasControlOfEntity(v)
        or (props.model and props.model~=GetEntityModel(v)) then return false end
    -- Different wheel types have different rim counts. Validate against the requested type.
    local old=GetVehicleWheelType(v)
    local changed=props.wheelType~=nil and props.wheelType~=old
    local wheels={}
    local function restoreWheels()
        SetVehicleWheelType(v,old)
        for slot,wheel in pairs(wheels) do
            if GetNumVehicleMods(v,slot)>0 then SetVehicleMod(v,slot,wheel.style,wheel.custom) end
        end
    end
    if changed then
        for slot=23,24 do
            wheels[slot]={style=GetVehicleMod(v,slot),custom=enabled(GetVehicleModVariation(v,slot))}
        end
        if not valid({key='wheelType',min=0,max=12},props.wheelType) then return false end
        SetVehicleWheelType(v,props.wheelType)
        if GetVehicleWheelType(v)~=props.wheelType or GetNumVehicleMods(v,23)==0 then
            restoreWheels()
            return false
        end
    end
    local list=options(v)
    local known={model=true}
    for _,item in ipairs(list) do known[item.key]=valid(item,props[item.key]) end
    for k in pairs(props) do
        if not known[k] then
            if changed then restoreWheels() end
            return false
        end
    end
    for _,item in ipairs(list) do
        local k=item.key
        if changed and (k=='mod23' or k=='mod24') then
            -- The game needs a style applied even if its index is unchanged.
            local slot=k=='mod23' and 23 or 24
            local style=props[k] or wheels[slot].style
            if props[k]==nil and (style<0 or style>item.max) then style=0 end
            if style==-1 then RemoveVehicleMod(v,slot)
            else SetVehicleMod(v,slot,style,wheels[slot].custom) end
        elseif k~='wheelType' and props[k]~=nil and (item.value~=props[k] or k=='primary' or k=='secondary' or k:match('RGB$') or k:match('^custom')) then
            apply(v,k,props[k])
        end
    end
    return true
end

-- Steppers can encounter holes inside the advertised range. Keep exact property
-- writes separate so loading a saved vehicle never substitutes a different mod.
local function setAvailable(v,key,requested)
    if not prepare(v) or not NetworkHasControlOfEntity(v) then return false end
    local item
    for _,option in ipairs(options(v)) do
        if option.key==key then item=option break end
    end
    if not item or not item.min or not valid(item,requested) then return false end
    local old=item.value
    if requested==old then return true end
    local step=requested>old and 1 or -1
    local limit=step==1 and item.max or item.min
    local slot=tonumber(key:match('^mod(%d+)$'))
    local function read()
        if slot then return GetVehicleMod(v,slot) end
        if key=='livery' then return GetVehicleLivery(v) end
        if key=='tint' then return GetVehicleWindowTint(v) end
    end
    if key=='wheelType' then
        for candidate=requested,limit,step do
            if set(v,{wheelType=candidate}) then return true end
        end
        return true -- End of the available range. The original wheels are still fitted.
    end
    if not slot and key~='livery' and key~='tint' then return false end
    for candidate=requested,limit,step do
        apply(v,key,candidate)
        if read()==candidate then return true end
    end
    if read()~=old then apply(v,key,old) end
    return true
end

exports('SetAvailableVehicleMod',setAvailable)
exports('GetVehicleModOptions',options)
exports('GetVehicleProperties',snapshot)
exports('SetVehicleProperties',set)
exports('SetVehicleMod',function(v,key,value)
    if type(key)~='string' or key=='model' or value==nil then return false end
    if key=='tyreSmokeRGB' then return set(v,{tyreSmoke=true,tyreSmokeRGB=value}) end
    return set(v,{[key]=value})
end)
exports('MaxVehiclePerformance',function(v)
    local props={turbo=true}
    for _,item in ipairs(options(v) or {}) do
        if item.group=='PERFORMANCE' and item.max then props[item.key]=item.max end
    end
    return set(v,props)
end)
exports('ResetVehicleMods',function(v)
    local props={turbo=false,xenon=false,tyreSmoke=false,tint=0}
    for _,item in ipairs(options(v) or {}) do
        local k=item.key
        if k:match('^mod') or k=='livery' then props[k]=-1
        elseif k:match('^neon%d') then props[k]=false end
    end
    return set(v,props)
end)
