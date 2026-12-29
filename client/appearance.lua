local function countStyles(ped,f)
    if f.kind == 'prop' then return GetNumberOfPedPropDrawableVariations(ped,f.id) end
    return GetNumberOfPedDrawableVariations(ped,f.id)
end

local function countTextures(ped,f,style)
    if f.kind == 'prop' then return GetNumberOfPedPropTextureVariations(ped,f.id,style) end
    return GetNumberOfPedTextureVariations(ped,f.id,style)
end

local function swatches(count,read)
    local values = {}
    for i=0,math.min(count,64)-1 do
        local r,g,b = read(i)
        values[i+1] = ('#%02x%02x%02x'):format(r,g,b)
    end
    return values
end

-- Read once per preview model. Arrays start at 1 here and become zero-indexed in NUI.
local function catalogue(ped)
    local options = {
        hair = swatches(GetNumHairColors(),GetPedHairRgbColor),
        makeup = swatches(GetNumMakeupColors(),GetPedMakeupRgbColor),
        textures = {}, overlays = {}, parents = {}
    }
    for _,f in ipairs(Config.Appearance) do
        if f.texture then
            local textures = {}
            for style=0,countStyles(ped,f)-1 do
                textures[style+1] = math.max(1,countTextures(ped,f,style))
            end
            options.textures[f.key] = textures
        elseif f.kind == 'overlay' then
            options.overlays[f.key] = GetPedHeadOverlayNum(f.id)
        elseif f.kind == 'parent' then
            local ids = {}
            for _,group in ipairs({f.id,f.id+2}) do
                local start = GetPedHeadBlendFirstIndex(group)
                for i=0,GetPedHeadBlendNumHeads(group)-1 do ids[#ids+1]=start+i end
            end
            options.parents[f.key] = ids
        end
    end
    return options
end
exports('GetAppearanceOptions',catalogue)

local function applyWearable(ped,f,style,texture)
    if style < 0 or style >= countStyles(ped,f) then
        if f.kind=='prop' then ClearPedProp(ped,f.id) end
        return
    end
    if texture < 0 or texture >= countTextures(ped,f,style) then texture=0 end
    if f.kind=='prop' then
        SetPedPropIndex(ped,f.id,style,texture,true)
    else
        SetPedComponentVariation(ped,f.id,style,texture,0)
    end
end

function ApplyCharacterAppearance(ped,a,previous)
    local old = previous or {}
    if not previous then SetPedDefaultComponentVariation(ped) end
    local blend = old.father~=a.father or old.mother~=a.mother or old.blend~=a.blend or old.skin~=a.skin
    if blend then
        SetPedHeadBlendData(ped,a.father,a.mother,0,a.father,a.mother,0,a.blend/100,a.skin/100,0.0,false)
    end
    for _,f in ipairs(Config.Appearance) do
        local value = a[f.key] or f.default
        local changed = not previous or old[f.key]~=value
        if f.texture and (changed or old[f.texture]~=a[f.texture]) then
            applyWearable(ped,f,value,a[f.texture] or 0)
        elseif f.kind=='feature' and (blend or changed) then
            SetPedFaceFeature(ped,f.id,value/100)
        elseif f.kind=='overlay' and (blend or changed or old[f.opacity]~=a[f.opacity] or old[f.colour]~=a[f.colour]) then
            if value<0 or value>=GetPedHeadOverlayNum(f.id) then
                SetPedHeadOverlay(ped,f.id,255,0.0)
            else
                SetPedHeadOverlay(ped,f.id,value,(a[f.opacity] or 100)/100)
                if f.colour then
                    local colour = a[f.colour] or 0
                    SetPedHeadOverlayColor(ped,f.id,f.tint,colour,colour)
                end
            end
        end
    end
    if blend or old.eyes~=a.eyes then SetPedEyeColor(ped,a.eyes) end
    if blend or old.hair~=a.hair or old.hairTexture~=a.hairTexture or old.colour~=a.colour or old.highlight~=a.highlight then
        SetPedHairColor(ped,a.colour,a.highlight)
    end
end
exports('ApplyAppearance',ApplyCharacterAppearance)
