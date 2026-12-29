local suggestions = {}

RegisterNetEvent('ewe:commands:sync',function(snapshot)
    if source~=65535 then return end
    suggestions=snapshot
    for name,info in pairs(snapshot) do
        if info then
            TriggerEvent('chat:addSuggestion',name,info.help,info.params)
        else
            TriggerEvent('chat:removeSuggestion',name)
        end
    end
end)

-- Stock chat rediscovers native commands on resource starts, independently of EWE roles.
RegisterNetEvent('chat:addSuggestions',function(batch)
    for _,item in ipairs(batch) do
        local name=item.name
        if suggestions[name]==false then
            SetTimeout(0,function()
                if suggestions[name]==false then TriggerEvent('chat:removeSuggestion',name) end
            end)
        end
    end
end)

AddEventHandler('onClientResourceStop',function(resource)
    if resource~=GetCurrentResourceName() then return end
    for name in pairs(suggestions) do TriggerEvent('chat:removeSuggestion',name) end
end)
