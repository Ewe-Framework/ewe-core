local characters = EWE.Characters
local sessions, send = EWE.Sessions, EWE.Send
local spawn = Config.Spawn

local function number(n, min, max)
    return type(n) == 'number' and n >= min and n <= max and n % 1 == 0
end

-- The standalone selector uses four slots until a provider registers its limit.
local maxCharacterSlots = 4
exports('SetMaxCharacterSlots', function(limit)
    assert(number(limit, 1, 65535), 'MaxCharacterSlots must be an integer between 1 and 65535')
    maxCharacterSlots = limit
end)

local function clean(v, optional, maxLength)
    if type(v) ~= 'string' or #v > 120 or v:find('[%c<>]') then return end
    v = v:match('^%s*(.-)%s*$')
    local len = utf8.len(v)
    if len and ((optional and len == 0) or (len >= 2 and len <= (maxLength or 40))) then return v end
end

local function identity(data)
    if type(data) ~= 'table' then return end
    if data.gender ~= 'Male' and data.gender ~= 'Female' then return end
    local result = { gender = data.gender }
    for _, key in ipairs({'first','middle','last','nationality'}) do
        result[key] = clean(data[key] or '', key == 'middle', key == 'nationality' and 64 or 40)
        if not result[key] then return end
    end
    local y,m,d = tostring(data.dob):match('^(%d%d%d%d)%-(%d%d)%-(%d%d)$')
    if not y or tonumber(y)<1900 or data.dob > os.date('%Y-%m-%d') then return end
    y,m,d = tonumber(y),tonumber(m),tonumber(d)
    local leap = y%400==0 or (y%4==0 and y%100~=0)
    local days = {31,leap and 29 or 28,31,30,31,30,31,31,30,31,30,31}
    if not days[m] or d<1 or d>days[m] then return end
    result.dob = data.dob
    return result
end

local creationBlacklist = {}
exports('SetCreationClothingBlacklist',function(config)
    local blocked = {}
    for _,field in ipairs(Config.Appearance) do
        if field.texture then blocked[field.key]={} end
    end
    for category,styles in pairs(config) do
        local ids = assert(blocked[category:lower()],'Unknown clothing category '..category)
        for _,id in ipairs(styles) do
            assert(number(id,0,65535),'Invalid clothing ID for '..category)
            ids[id]=true
        end
    end
    creationBlacklist = blocked
end)

local function appearance(a, model)
    if type(a) ~= 'table' or not EWECharacterModels[model] then return end
    local result = { model = model }
    for _,f in ipairs(Config.Appearance) do
        local value = a[f.key]
        if value == nil then value = f.default end
        if not number(value,f.min,f.max) then return end
        result[f.key] = value
        if f.texture then
            local texture = a[f.texture]
            if texture == nil then texture = 0 end
            if not number(texture,0,65535) then return end
            result[f.texture] = value < 0 and 0 or texture
        elseif f.opacity then
            local opacity = a[f.opacity]
            if opacity == nil then opacity = 100 end
            if not number(opacity,0,100) then return end
            result[f.opacity] = opacity
        end
    end
    return result
end

local creationOutfits
exports('SetCreationOutfits',function(customize,outfits)
    assert(type(customize)=='boolean','Invalid CustomizeOnCreation')
    if customize then creationOutfits=nil return end
    local presets={}
    for _,model in ipairs({'male','female'}) do
        local preset=assert(appearance(outfits[model],model),'Invalid creation outfit for '..model)
        for key,blocked in pairs(creationBlacklist) do
            assert(not blocked[preset[key]],'Blacklisted '..key..' in creation outfit for '..model)
        end
        presets[model]=preset
    end
    creationOutfits=presets
end)

local function valid(p)
    return type(p)=='table' and tonumber(p.x) and tonumber(p.y) and tonumber(p.z)
        and math.abs(p.x)<9000 and math.abs(p.y)<9000 and p.z > -100 and p.z < 1500
        and type(p.heading)=='number'
end

local function point(id,title,v)
    return {id=id,title=title,x=v.x,y=v.y,z=v.z,heading=v.w}
end

local destinations = {point(1,'Default location',spawn.Fallback)}

local function locations(c)
    local list = {}
    local returning = valid(c.position)
    if returning then
        local p = c.position
        list[1] = {id='last', title='Last location', x=p.x,y=p.y,z=p.z,heading=p.heading}
    end
    for _,p in ipairs(destinations) do list[#list+1] = p end
    local default = destinations[spawn.Default] or destinations[1]
    local policy = returning and spawn.Returning or spawn.New
    if policy == 'select' then return list, default end
    return {policy == 'last' and returning and list[1] or default}, default
end

exports('SetSpawnLocations',function(config)
    local points = {}
    for i,entry in ipairs(config) do
        assert(type(entry.Label)=='string' and entry.Label:find('%S') and type(entry.Coords)=='vector4',
            ('Invalid Label or Coords for spawn location %d'):format(i))
        local p = point(i,entry.Label,entry.Coords)
        assert(valid(p),('Invalid coordinates for spawn location %d'):format(i))
        points[i] = p
    end
    assert(#points>0,'Configure at least one spawn location')
    destinations = points
    -- Refresh open selectors when the location provider restarts.
    for _,s in pairs(sessions) do
        if s.state=='selecting' then
            local rows = {}
            for _,c in pairs(s.characters) do
                c.locations = locations(c)
                rows[#rows+1] = c
            end
            table.sort(rows,function(a,b) return a.slot<b.slot end)
            send(s,'list',rows,maxCharacterSlots)
        end
    end
end)

local function list(s)
    local rows = MySQL.query.await('SELECT id,citizen_id AS citizenId,slot,identity_data,appearance,position,health,armour,playtime FROM ewe_characters WHERE account_id=? AND deleted_at IS NULL ORDER BY slot',{s.account})
    s.characters = {}
    for _,c in ipairs(rows) do
        c.identity, c.identity_data = json.decode(c.identity_data), nil
        c.appearance = json.decode(c.appearance)
        c.position = c.position and json.decode(c.position)
        c.locations = locations(c)
        s.characters[c.id] = c
    end
    s.state = 'selecting'
    send(s,'list',rows,maxCharacterSlots)
end

characters.List = list

-- Keep the last sample if the player entity is gone by the time playerDropped runs.
local function snapshot(s)
    local c, ped = s.current, GetPlayerPed(s.src)
    if ped ~= 0 and DoesEntityExist(ped) then
        local v = GetEntityCoords(ped)
        local p = {x=v.x,y=v.y,z=v.z,heading=GetEntityHeading(ped)}
        if not s.spectating and GetGameTimer()>(s.restoringUntil or 0) and valid(p) and GetPlayerRoutingBucket(s.src)==s.bucket then c.position=p end
        c.health,c.armour = GetEntityHealth(ped),GetPedArmour(ped)
    end
end

local function save(s)
    if s.state ~= 'ready' then return end
    snapshot(s)
    local c = s.current
    local now = os.time()
    c.playtime,s.since = c.playtime + now-s.since,now
    MySQL.update('UPDATE ewe_characters SET position=COALESCE(?,position),health=?,armour=?,playtime=? WHERE id=? AND account_id=?',
        {c.position and json.encode(c.position) or nil,c.health,c.armour,c.playtime,c.id,s.account})
end

characters.Save = save

local function sendReady(s,destination)
    -- Optional world providers can attach the destination conditions to this same packet.
    local world
    TriggerEvent('ewe:world:prepareSpawn',s.src,destination,function(value) world=value end)
    send(s,'ready',s.current,world)
end

function characters.Handle(s, action, data)
    if action=='respawn' and s.state=='ready' and spawn.RespawnSeconds then
        local ped=GetPlayerPed(s.src)
        if ped==0 or GetEntityHealth(ped)>0 then return end
        if s.healingUntil and GetGameTimer() < s.healingUntil then return end
        if not s.deadAt then s.deadAt=os.time() end
        if os.time()-s.deadAt < spawn.RespawnSeconds then return end
        save(s)
        local _,fallback=locations(s.current)
        s.current.health,s.current.armour=200,0
        s.state,s.deadAt,s.point,s.fallback='spawning',nil,fallback,fallback
        SetPlayerRoutingBucket(s.src,spawn.BucketBase+s.src)
        return send(s,'spawn',s.current,fallback)
    end
    if action == 'open' then
        if s.state == 'ready' then return sendReady(s,GetPlayerRoutingBucket(s.src)) end
        if s.state == 'spawning' then return send(s,'spawn',s.current,s.point,s.fallback) end
        return list(s)
    end
    if s.state == 'spawning' then
        if action == 'failed' then
            if s.point.id ~= s.fallback.id then
                s.point = s.fallback
                return send(s,'spawn',s.current,s.point)
            end
            list(s)
            return send(s,'error','Spawn failed. Check your connection and try again.','SPAWN_FAILED')
        end
        if action ~= 'arrived' or data.id ~= s.current.id then return end
        local ped = GetPlayerPed(s.src)
        if ped == 0 or #(GetEntityCoords(ped)-vector3(s.point.x,s.point.y,s.point.z)) > 25.0 then
            return send(s,'sync')
        end
        SetPlayerRoutingBucket(s.src,s.bucket)
        s.selectionBucket=nil
        -- A disconnect before the first snapshot should retain the chosen spawn.
        local p = s.point
        s.current.position = {x=p.x,y=p.y,z=p.z,heading=p.heading}
        s.state, s.since = 'ready', os.time()
        sendReady(s,s.bucket)
        TriggerEvent('ewe:player:ready',s.src,s.current.id)
        return
    end
    if s.state ~= 'selecting' then return end
    local c = s.characters[data.id]
    if action == 'create' then
        local info = identity(data.identity)
        local model = info and info.gender:lower()
        local look = model and appearance(creationOutfits and creationOutfits[model] or data.appearance,model)
        if not info or not look then return send(s,'error','Check your identity, date and appearance.','INVALID_CHARACTER') end
        for _,f in ipairs(Config.Appearance) do
            if f.texture and EWE.EquipmentFields and EWE.EquipmentFields[f.key] then
                look[f.key],look[f.texture]=f.default,0
            end
        end
        for key,blocked in pairs(creationBlacklist) do
            if blocked[look[key]] then
                return send(s,'error','This outfit contains a restricted item. Choose another style.','RESTRICTED_OUTFIT')
            end
        end
        -- Count characters in higher slots too if the limit was reduced.
        local taken, count = {}, 0
        for _,row in pairs(s.characters) do
            taken[row.slot] = true
            count = count + 1
        end
        if count >= maxCharacterSlots then
            return send(s,'error','All slots are occupied.','NO_SLOTS')
        end
        local slot = 1
        while taken[slot] do slot = slot + 1 end
        EWE.CitizenIDs.create(s.account,slot,info,look)
        return list(s)
    elseif c and action == 'delete' then
        MySQL.update.await('UPDATE ewe_characters SET deleted_at=NOW(),slot=NULL WHERE account_id=? AND id=? AND deleted_at IS NULL',{s.account,c.id})
        return list(s)
    elseif c and action == 'spawn' then
        local options, fallback = locations(c)
        for _,p in ipairs(options) do
            if p.id == data.location then
                s.state,s.current,s.point,s.fallback = 'spawning',c,p,fallback
                return send(s,'spawn',c,p,fallback)
            end
        end
    end
    send(s,'error','Selection unavailable.','UNAVAILABLE')
end

CreateThread(function()
    while true do
        Wait(spawn.SnapshotSeconds*1000)
        for _,s in pairs(sessions) do
            if s.state=='ready' then snapshot(s) end
        end
    end
end)

CreateThread(function()
    while true do
        Wait(spawn.SaveSeconds*1000)
        for _,s in pairs(sessions) do save(s) end
    end
end)

exports('GetCharacter',function(src)
    local s = sessions[src]
    if s and s.state=='ready' then return s.current end
end)

exports('UpdateAppearance',function(src,patch)
    local s = sessions[src]
    if not s or s.state~='ready' or s.busy or type(patch)~='table' then return false end
    local c = s.current
    local nextLook = appearance(c.appearance, c.appearance.model)
    if not nextLook then return false end
    for _,f in ipairs(Config.Appearance) do
        if f.texture and patch[f.key] ~= nil and patch[f.key] ~= nextLook[f.key] then
            nextLook[f.texture] = 0
        end
    end
    for k,v in pairs(patch) do nextLook[k]=v end
    nextLook = appearance(nextLook, nextLook.model)
    if not nextLook or nextLook.model~=c.appearance.model then return false end
    s.busy = true
    local ok = pcall(MySQL.update.await,'UPDATE ewe_characters SET appearance=? WHERE id=?',{json.encode(nextLook),c.id})
    s.busy = false
    if ok then c.appearance=nextLook send(s,'appearance',nextLook) end
    return ok
end)
