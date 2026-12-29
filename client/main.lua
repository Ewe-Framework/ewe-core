local characters = EWE.Characters

CreateThread(function()
    while not NetworkIsSessionStarted() do Wait(100) end
    if GetResourceState('spawnmanager') == 'started' then
        exports.spawnmanager:setAutoSpawn(false)
    end
    characters.Begin()
    local deadline = GetGameTimer() + 30000
    while characters.IsLoading() do
        if GetGameTimer() > deadline then
            characters.ShowLoadingDelay()
        end
        TriggerServerEvent('ewe:request', 'open', {})
        for i = 1, 30 do
            Wait(100)
            if not characters.IsLoading() then break end
        end
    end
    characters.Run()
end)
